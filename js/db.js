/* École des Prédicateurs : lien entre l'application et la base de données (Supabase).
   - Sans configuration (js/config.js vide) : DB.actif = false, l'application reste en démonstration.
   - Avec configuration : écran de connexion, chargement des données en un seul appel
     (fonction etat_ecole de la base), puis chaque modification est enregistrée aussitôt.
   Les droits (direction, enseignant, étudiant…) sont vérifiés par la base elle-même. */
(function () {
  'use strict';
  const cfg = window.ECOLE_CONFIG || {};
  const DB = {
    actif: !!(cfg.supabaseUrl && cfg.supabaseAnonKey && window.supabase),
    client: null,
    ecoleId: null, promotionId: null,
    ids: { inscription: {}, etudiantDeInscription: {}, seances: {}, note: {}, assemblee: {}, criteres: [] },
    app: null      // { S, render, toast, CRIT } fournis par l'application au démarrage
  };
  window.DB = DB;
  if (!DB.actif) return;

  DB.client = window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
  });

  const MODE = { presentiel: 'Présentiel', en_ligne: 'En ligne' };
  const nombre = v => v == null ? undefined : Number(v);

  /* ---------- Données de la base -> état de l'application ---------- */
  DB.appliquer = function (S, e) {
    DB.ecoleId = e.ecole.id;
    DB.promotionId = e.promotion.id;
    const p = e.promotion;
    S.promo = { nom: p.nom, coursDebut: p.cours_debut, coursFin: p.cours_fin, evalDebut: p.eval_debut, evalFin: p.eval_fin,
                delib: p.date_deliberation, remise: p.date_remise, lieu: p.lieu || '' };
    S.seuil = Number(e.ecole.seuil_validation);
    S.prereqs = e.conditions.map(c => ({ id: c.id, label: c.libelle }));
    DB.ids.criteres = e.criteres.map(c => c.id);
    if (DB.app && DB.app.CRIT && e.criteres.length) DB.app.CRIT.splice(0, DB.app.CRIT.length, ...e.criteres.map(c => c.libelle));
    DB.ids.assemblee = Object.fromEntries(e.assemblees.map(a => [a.nom, a.id]));
    S.teachers = e.enseignants.map(t => ({ id: t.id, titre: t.titre, prenom: t.prenom, nom: t.nom, assemblee: t.assemblee || '' }));

    DB.ids.seances = {};
    S.modules = e.modules.map(m => {
      DB.ids.seances[m.id] = m.seances.map(s => s.id);
      const x = { id: m.id, moduleId: m.module_id, code: m.code, nom: m.nom || '', groupe: m.groupe, heures: m.heures, coef: Number(m.coef),
                  prof: m.prof, prereq: m.prereq, exam: m.exam, mode: MODE[m.mode] || 'Présentiel',
                  seances: m.seances.map(s => ({ date: s.date, slot: s.slot })) };
      if (m.session != null) x.session = m.session;
      if (m.desc) x.desc = m.desc;
      return x;
    });

    DB.ids.inscription = {}; DB.ids.etudiantDeInscription = {};
    S.students = e.etudiants.map(s => {
      DB.ids.inscription[s.id] = s.inscription_id;
      DB.ids.etudiantDeInscription[s.inscription_id] = s.id;
      return { id: s.id, prenom: s.prenom, nom: s.nom, assemblee: s.assemblee || '' };
    });

    S.candidates = e.candidatures.map(c => ({ id: c.id, prenom: c.prenom, nom: c.nom, assemblee: c.assemblee || '', depot: c.depot,
      recommandePar: c.recommandePar, nn: c.nn, formations: c.formations, checks: c.checks || {}, statut: c.statut }));

    S.grades = {}; DB.ids.note = {};
    e.notes.forEach(n => {
      const sid = DB.ids.etudiantDeInscription[n.inscription]; if (!sid) return;
      const k = sid + '|' + n.pm, g = {};
      if (n.ecrit != null) g.ecrit = nombre(n.ecrit);
      if (n.diction != null) g.pratique = nombre(n.diction);
      const grille = DB.ids.criteres.map(id => n.grille && n.grille[id]);
      if (grille.length && grille.every(v => v != null)) g.grille = grille.map(Number);
      S.grades[k] = g; DB.ids.note[k] = n.id;
    });

    S.att = {};
    const ordreSeance = {};
    Object.entries(DB.ids.seances).forEach(([pm, ids]) => ids.forEach((id, k) => { ordreSeance[id] = [pm, k]; }));
    e.presences.forEach(p => {
      const sid = DB.ids.etudiantDeInscription[p.inscription], o = ordreSeance[p.seance];
      if (sid && o) S.att[`${o[0]}|${o[1]}|${sid}`] = p.statut;
    });

    const roles = e.mes_roles || [];
    DB.roles = roles.includes('direction') || roles.includes('secretariat') ? ['direction'] : [];
    if (roles.includes('enseignant') && e.moi.enseignant_id) DB.roles.push('enseignant');
    if (roles.includes('etudiant') && e.moi.etudiant_id) DB.roles.push('etudiant');
    S.me = { teacher: e.moi.enseignant_id, student: e.moi.etudiant_id };
    if (!DB.roles.includes(S.role)) S.role = DB.roles[0];
    return DB.roles.length > 0;
  };

  DB.charger = async function (promotionId) {
    const { S } = DB.app;
    const { data, error } = await DB.client.rpc('etat_ecole', promotionId ? { p_promotion: promotionId } : {});
    if (error) throw error;
    if (!data) return false;
    const ok = DB.appliquer(S, data);
    await DB.chargerEcoles();
    return ok;
  };

  /* ---------- Écoles accessibles : passer d'un district à l'autre ---------- */
  DB.ecoles = [];
  DB.chargerEcoles = async function () {
    const { S } = DB.app;
    const { data, error } = await DB.client.rpc('mes_ecoles');
    DB.ecoles = (!error && Array.isArray(data)) ? data : [];
    const ici = DB.ecoles.find(e => e.ecole_id === DB.ecoleId);
    if (ici) S.district = ici.district;
    const sel = document.getElementById('sel-district');
    if (!sel) return;
    const ouvrables = DB.ecoles.filter(e => e.promotion_id);
    sel.innerHTML = ouvrables.map(e => `<option value="${echapper(e.promotion_id)}" ${e.ecole_id === DB.ecoleId ? 'selected' : ''}>${echapper(e.district)}</option>`).join('')
      || `<option>${echapper(S.district || '')}</option>`;
    sel.disabled = ouvrables.length < 2;
    if (!sel.dataset.branche) {
      sel.dataset.branche = '1';
      sel.addEventListener('change', async () => {
        const { S, render, toast } = DB.app;
        sel.disabled = true;
        try {
          const ok = await DB.charger(sel.value);
          if (!ok) { toast('Vous n\'avez pas accès à cette école.'); return; }
          S.view = ({ direction: 'dashboard', enseignant: 'tdash', etudiant: 'parcours' })[S.role];
          barreUtilisateur(DB.email || '');
          render(); window.scrollTo(0, 0);
          toast('École ouverte : ' + S.district);
        } catch (err) { console.error(err); toast('Impossible d\'ouvrir cette école pour le moment.'); }
        finally { sel.disabled = (DB.ecoles.filter(e => e.promotion_id).length < 2); }
      });
    }
  };

  /* ---------- Enregistrements ---------- */
  // Exécute une écriture ; en cas d'échec, prévient et recharge l'état réel depuis la base.
  async function sauver(promesse, okMsg) {
    try {
      const r = await promesse;
      if (r && r.error) throw r.error;
      return r;
    } catch (err) {
      console.error(err);
      DB.app.toast('Enregistrement impossible : ' + (err.message || 'erreur réseau'));
      try { await DB.charger(); DB.app.render(); } catch (e) { /* hors ligne */ }
      return null;
    }
  }
  const t = nom => DB.client.from(nom);
  const inscr = sid => DB.ids.inscription[sid];

  DB.presence = (pm, k, sid, statut) => sauver(
    t('presences').upsert({ seance_id: DB.ids.seances[pm][k], inscription_id: inscr(sid), statut }, { onConflict: 'seance_id,inscription_id' }));

  async function assurerNote(sid, pm, champs) {
    const r = await sauver(t('notes').upsert({ promotion_module_id: pm, inscription_id: inscr(sid), ...champs },
      { onConflict: 'promotion_module_id,inscription_id' }).select('id').single());
    if (r && r.data) DB.ids.note[sid + '|' + pm] = r.data.id;
    return r && r.data && r.data.id;
  }
  DB.noteEcrit = (sid, pm, ecrit) => assurerNote(sid, pm, { ecrit: ecrit == null ? null : ecrit });
  DB.grille = async (sid, pm, valeurs) => {
    const id = DB.ids.note[sid + '|' + pm] || await assurerNote(sid, pm, {});
    if (!id) return;
    return sauver(t('notes_diction').upsert(DB.ids.criteres.map((c, i) => ({ note_id: id, critere_id: c, valeur: valeurs[i] })),
      { onConflict: 'note_id,critere_id' }));
  };

  DB.statutCandidature = (id, statut) => sauver(t('candidatures').update({ statut }).eq('id', id));
  DB.admettre = id => sauver(DB.client.rpc('admettre_candidature', { p_candidature: id }));
  DB.conditionCandidature = (cid, condId, remplie) => sauver(
    t('candidature_conditions').upsert({ candidature_id: cid, condition_id: condId, remplie }, { onConflict: 'candidature_id,condition_id' }));
  DB.nouvelleCandidature = c => sauver(t('candidatures').insert({ id: c.id, ecole_id: DB.ecoleId, prenom: c.prenom, nom: c.nom,
    assemblee_id: DB.ids.assemblee[c.assemblee] || null, date_nouvelle_naissance: c.nn, formations_suivies: c.formations }));

  DB.nouveauModule = async m => {
    const r = await sauver(t('modules').insert({ id: m.moduleId, ecole_id: DB.ecoleId, code: 'M' + Date.now().toString(36).toUpperCase(),
      nom: m.nom, groupe: 'autre', heures: m.heures, coefficient: m.coef, mode: 'presentiel' }));
    if (!r) return;
    await sauver(t('promotion_modules').insert({ id: m.id, promotion_id: DB.promotionId, module_id: m.moduleId, enseignant_id: m.prof || null }));
    const requis = m.prereq.map(pm => (DB.app.S.modules.find(x => x.id === pm) || {}).moduleId).filter(Boolean);
    if (requis.length) await sauver(t('module_prerequis').insert(requis.map(r => ({ module_id: m.moduleId, requis_id: r }))));
  };
  DB.renommerModule = (moduleId, nom) => sauver(t('modules').update({ nom }).eq('id', moduleId));
  DB.ajouterCondition = (id, libelle, ordre) => sauver(t('conditions_admission').insert({ id, ecole_id: DB.ecoleId, libelle, ordre }));
  DB.retirerCondition = id => sauver(t('conditions_admission').update({ actif: false }).eq('id', id));
  DB.seuil = v => sauver(t('ecoles').update({ seuil_validation: v }).eq('id', DB.ecoleId));

  /* ---------- Connexion ---------- */
  const echapper = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  function ecranConnexion(message) {
    let el = document.getElementById('connexion');
    if (!el) { el = document.createElement('div'); el.id = 'connexion'; el.className = 'modal-back'; el.style.zIndex = 60; document.body.appendChild(el); }
    el.hidden = false;
    el.innerHTML = `<div class="modal" role="dialog" aria-modal="true" aria-labelledby="cx-titre">
      <form id="cx-form"><div class="modal-b" style="align-items:stretch">
        <div style="display:flex;gap:12px;align-items:center"><img src="logo.png" alt="" width="48" height="48"><div><h2 id="cx-titre">École des Prédicateurs</h2><p class="small muted" style="margin:0">Connectez-vous pour continuer</p></div></div>
        ${message ? `<div class="note"><span>${echapper(message)}</span></div>` : ''}
        <div class="field"><label for="cx-email">Adresse e-mail</label><input id="cx-email" type="email" autocomplete="username" required></div>
        <div class="field"><label for="cx-mdp">Mot de passe</label><input id="cx-mdp" type="password" autocomplete="current-password" required></div>
        <button class="btn primary" type="submit">Se connecter</button>
        <button class="link small" type="button" id="cx-oubli" style="align-self:flex-start">Mot de passe oublié ?</button>
      </div></form></div>`;
    el.querySelector('#cx-email').focus();
    el.querySelector('#cx-form').addEventListener('submit', async ev => {
      ev.preventDefault(); ev.stopPropagation();
      const email = el.querySelector('#cx-email').value.trim(), password = el.querySelector('#cx-mdp').value;
      const bouton = el.querySelector('button[type=submit]'); bouton.disabled = true; bouton.textContent = 'Connexion…';
      const { error } = await DB.client.auth.signInWithPassword({ email, password });
      if (error) return ecranConnexion('Adresse ou mot de passe incorrect.');
      ouvrir();
    });
    el.querySelector('#cx-oubli').addEventListener('click', async () => {
      const email = el.querySelector('#cx-email').value.trim();
      if (!email) return ecranConnexion('Saisissez d\'abord votre adresse e-mail, puis touchez « Mot de passe oublié ? ».');
      await DB.client.auth.resetPasswordForEmail(email, { redirectTo: location.href.split('#')[0] });
      ecranConnexion('Si cette adresse a un compte, un lien pour choisir un nouveau mot de passe vient de lui être envoyé.');
    });
  }

  // Après le lien « mot de passe oublié » reçu par e-mail : choisir un nouveau mot de passe.
  function ecranNouveauMdp(message) {
    let el = document.getElementById('connexion');
    if (!el) { el = document.createElement('div'); el.id = 'connexion'; el.className = 'modal-back'; el.style.zIndex = 60; document.body.appendChild(el); }
    el.hidden = false;
    el.innerHTML = `<div class="modal" role="dialog" aria-modal="true" aria-labelledby="mdp-titre"><form id="mdp-form"><div class="modal-b">
        <h2 id="mdp-titre">Nouveau mot de passe</h2>
        ${message ? `<div class="note"><span>${echapper(message)}</span></div>` : ''}
        <div class="field"><label for="mdp-1">Nouveau mot de passe (8 caractères au moins)</label><input id="mdp-1" type="password" autocomplete="new-password" minlength="8" required></div>
        <button class="btn primary" type="submit">Enregistrer</button></div></form></div>`;
    el.querySelector('#mdp-1').focus();
    el.querySelector('#mdp-form').addEventListener('submit', async ev => {
      ev.preventDefault(); ev.stopPropagation();
      const { error } = await DB.client.auth.updateUser({ password: el.querySelector('#mdp-1').value });
      if (error) return ecranNouveauMdp('Mot de passe non modifié : ' + error.message);
      DB.app.toast('Mot de passe modifié'); ouvrir();
    });
  }

  function barreUtilisateur(email) {
    const proto = document.querySelector('.proto');
    if (proto) proto.innerHTML = `${echapper(email)} · <button class="link small" id="cx-sortir" style="color:inherit">Se déconnecter</button>`;
    const b = document.getElementById('cx-sortir');
    if (b) b.addEventListener('click', async () => { await DB.client.auth.signOut(); location.reload(); });
    document.querySelectorAll('#roles button').forEach(x => { x.hidden = !DB.roles.includes(x.dataset.role); });
    const r = document.getElementById('roles'); if (r) r.hidden = DB.roles.length < 2;
  }

  async function ouvrir() {
    const { S, render } = DB.app;
    const { data } = await DB.client.auth.getSession();
    if (!data.session) return ecranConnexion();
    try {
      const ok = await DB.charger();
      if (!ok) return ecranConnexion('Votre compte n\'a pas encore d\'accès à une école. Demandez à la direction de l\'école de vous l\'ouvrir.');
    } catch (err) {
      console.error(err);
      return ecranConnexion('Impossible de joindre la base de données. Vérifiez votre connexion Internet puis réessayez.');
    }
    const cx = document.getElementById('connexion'); if (cx) cx.hidden = true;
    S.view = ({ direction: 'dashboard', enseignant: 'tdash', etudiant: 'parcours' })[S.role];
    DB.email = data.session.user.email;
    barreUtilisateur(DB.email);
    render();
  }

  DB.demarrer = function (app) {
    DB.app = app;
    DB.client.auth.onAuthStateChange((evenement) => {
      if (evenement === 'PASSWORD_RECOVERY') ecranNouveauMdp();
    });
    return ouvrir();
  };
})();
