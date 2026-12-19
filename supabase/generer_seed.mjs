// Génère supabase/seed.sql à partir des données de démonstration (fictives) de index.html.
// Usage : node supabase/generer_seed.mjs > supabase/seed.sql
// Le fichier produit sert UNIQUEMENT à remplir une base de test ou de démonstration.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const debut = html.indexOf('/* ---------- Utilitaires ---------- */');
const fin = html.indexOf('/* ---------- Accesseurs ---------- */');
const code = html.slice(debut, fin).replace(/^const \$ = .*$/m, '').replace(/^const esc = .*$/m, '');
const S = new Function('window', code + '; return S;')({});

const uid = k => { const h = createHash('md5').update('ecole-predicateurs:' + k).digest('hex');
  return `${h.slice(0,8)}-${h.slice(8,12)}-4${h.slice(13,16)}-a${h.slice(17,20)}-${h.slice(20,32)}`; };
const q = v => v == null ? 'null' : typeof v === 'number' ? String(v) : typeof v === 'boolean' ? String(v) : `'${String(v).replace(/'/g, "''")}'`;
const out = [];
const ins = (table, cols, rows) => { if (!rows.length) return;
  out.push(`insert into public.${table} (${cols.join(', ')}) values\n  ${rows.map(r => '(' + r.map(q).join(', ') + ')').join(',\n  ')};`); };

out.push('-- Données de démonstration FICTIVES (générées par generer_seed.mjs). Ne pas charger dans la base de production.');
out.push('begin;');
const bureau = uid('bureau'), zone = uid('zone'), gabon = uid('gabon'), estuaire = uid('estuaire'), ecole = uid('ecole');
ins('entites_eglise', ['id','parent_id','type','nom'], [
  [bureau, null, 'bureau', 'Bureau Afrique'], [zone, bureau, 'zone', 'Zone ecclésiastique'],
  [gabon, zone, 'pays', 'Gabon'], [estuaire, gabon, 'district', "District de l'Estuaire"]]);
ins('ecoles', ['id','district_id','nom','seuil_validation'], [[ecole, estuaire, "École des Prédicateurs · District de l'Estuaire", S.seuil]]);

const assemblees = [...new Set([...S.teachers, ...S.students, ...S.candidates].map(p => p.assemblee))];
const ass = n => uid('ass:' + n);
ins('assemblees', ['id','district_id','nom'], assemblees.map(n => [ass(n), estuaire, n]));
ins('enseignants', ['id','ecole_id','titre','prenom','nom','assemblee_id'], S.teachers.map(t => [uid(t.id), ecole, t.titre, t.prenom, t.nom, ass(t.assemblee)]));
ins('conditions_admission', ['id','ecole_id','libelle','ordre'], S.prereqs.map((p,i) => [uid(p.id), ecole, p.label, i]));
const CRIT = ['Fidélité au texte biblique','Structure et clarté du message','Élocution et posture',"Application à la vie de l'assemblée"];
ins('criteres_diction', ['id','ecole_id','libelle','bareme','ordre'], CRIT.map((c,i) => [uid('crit' + i), ecole, c, 5, i]));

const p = S.promo, promo = uid('promo2026');
ins('promotions', ['id','ecole_id','nom','cours_debut','cours_fin','eval_debut','eval_fin','date_deliberation','date_remise','lieu','statut'],
  [[promo, ecole, p.nom, p.coursDebut, p.coursFin, p.evalDebut, p.evalFin, p.delib, p.remise, p.lieu, 'en_cours']]);
ins('modules', ['id','ecole_id','code','nom','groupe','session_no','heures','coefficient','mode','description'],
  S.modules.map(m => [uid('mod:' + m.id), ecole, m.id, m.nom, m.groupe, m.session ?? null, m.heures, m.coef, 'presentiel', m.desc ?? null]));
ins('module_prerequis', ['module_id','requis_id'], S.modules.flatMap(m => m.prereq.map(r => [uid('mod:' + m.id), uid('mod:' + r)])));
const pm = id => uid('pm:' + id);
ins('promotion_modules', ['id','ecole_id','promotion_id','module_id','enseignant_id','date_examen'],
  S.modules.map(m => [pm(m.id), ecole, promo, uid('mod:' + m.id), uid(m.prof), m.exam]));
ins('seances', ['id','ecole_id','promotion_module_id','ordre','date_seance','creneau'],
  S.modules.flatMap(m => m.seances.map((s,k) => [uid(`se:${m.id}:${k}`), ecole, pm(m.id), k, s.date, s.slot])));

// Les étudiants inscrits ont un dossier de candidature admis (historique cohérent).
ins('candidatures', ['id','ecole_id','prenom','nom','assemblee_id','date_depot','recommande_par','date_nouvelle_naissance','formations_suivies','statut'], [
  ...S.students.map(s => [uid('cand:' + s.id), ecole, s.prenom, s.nom, ass(s.assemblee), '2026-06-15', "Pasteur de l'assemblée", null, 3, 'attente']),
  ...S.candidates.map(c => [uid(c.id), ecole, c.prenom, c.nom, ass(c.assemblee), c.depot, c.recommandePar, c.nn, c.formations, 'attente'])]);
ins('candidature_conditions', ['candidature_id','condition_id','ecole_id','remplie'], [
  ...S.students.flatMap(s => S.prereqs.map(pr => [uid('cand:' + s.id), uid(pr.id), ecole, true])),
  ...S.candidates.flatMap(c => S.prereqs.map(pr => [uid(c.id), uid(pr.id), ecole, !!c.checks[pr.id]]))]);
out.push(`update public.candidatures set statut = 'admis' where id in (${S.students.map(s => q(uid('cand:' + s.id))).join(', ')});`);
ins('etudiants', ['id','ecole_id','candidature_id','prenom','nom','assemblee_id'], S.students.map(s => [uid(s.id), ecole, uid('cand:' + s.id), s.prenom, s.nom, ass(s.assemblee)]));
const insc = sid => uid('insc:' + sid);
ins('inscriptions', ['id','ecole_id','promotion_id','etudiant_id'], S.students.map(s => [insc(s.id), ecole, promo, uid(s.id)]));

ins('presences', ['seance_id','inscription_id','ecole_id','statut'], Object.entries(S.att).map(([k,v]) => { const [mid, i, sid] = k.split('|'); return [uid(`se:${mid}:${i}`), insc(sid), ecole, v]; }));
const notes = Object.entries(S.grades).filter(([,g]) => g.ecrit != null || g.pratique != null);
ins('notes', ['id','ecole_id','promotion_module_id','inscription_id','ecrit','diction'], notes.map(([k,g]) => { const [sid, mid] = k.split('|'); return [uid('note:' + k), ecole, pm(mid), insc(sid), g.ecrit ?? null, g.pratique ?? null]; }));

// Comptes de test (mot de passe à définir dans Supabase Auth) : un par rôle.
const comptes = [['direction', 'direction'], ['secretariat', 'secretariat'], ['enseignant', 'enseignant'], ['etudiant', 'etudiant'], ['coordonnateur', 'coordonnateur']];
out.push('-- Comptes de test : à créer dans Supabase Auth (Authentication > Users) avec ces adresses, puis relancer la fin de ce fichier.');
out.push(`do $$ begin if exists (select 1 from auth.users where email like 'test.%@ecole-predicateurs.invalid') then`);
comptes.forEach(([r]) => out.push(`  insert into public.profils (id, prenom, nom) select id, 'Test', '${r}' from auth.users where email = 'test.${r}@ecole-predicateurs.invalid' on conflict do nothing;`));
comptes.filter(([r]) => r !== 'coordonnateur').forEach(([r]) => out.push(`  insert into public.roles_utilisateurs (user_id, role, ecole_id) select id, '${r}', '${ecole}' from auth.users where email = 'test.${r}@ecole-predicateurs.invalid' on conflict do nothing;`));
out.push(`  insert into public.roles_utilisateurs (user_id, role, entite_id) select id, 'coordonnateur', '${gabon}' from auth.users where email = 'test.coordonnateur@ecole-predicateurs.invalid' on conflict do nothing;`);
out.push(`  update public.enseignants set user_id = (select id from auth.users where email = 'test.enseignant@ecole-predicateurs.invalid') where id = '${uid(S.me.teacher)}';`);
out.push(`  update public.etudiants set user_id = (select id from auth.users where email = 'test.etudiant@ecole-predicateurs.invalid') where id = '${uid(S.me.student)}';`);
out.push('end if; end $$;');
out.push('commit;');
console.log(out.join('\n\n'));
