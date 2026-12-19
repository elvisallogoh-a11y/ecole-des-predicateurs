-- Jeu de données de CHARGE pour tester la tenue à 5 000 utilisateurs (base de test uniquement).
-- 50 écoles de district × 100 étudiants = 5 000 étudiants, chacun avec son compte,
-- 8 modules, 24 séances, toutes les présences et les notes.
\set QUIET on
begin;
create index if not exists users_email on auth.users (email);
insert into public.entites_eglise (id, parent_id, type, nom) values (gen_random_uuid(), null, 'bureau', 'Bureau charge');
insert into public.entites_eglise (parent_id, type, nom) select id, 'zone', 'Zone charge' from public.entites_eglise where nom = 'Bureau charge';
insert into public.entites_eglise (parent_id, type, nom) select id, 'pays', 'Pays charge' from public.entites_eglise where nom = 'Zone charge';
insert into public.entites_eglise (parent_id, type, nom) select e.id, 'district', 'District ' || g from public.entites_eglise e, generate_series(1,50) g where e.nom = 'Pays charge';
insert into public.ecoles (district_id, nom) select id, 'École ' || nom from public.entites_eglise where nom like 'District %' and nom not like 'District de%';
insert into public.promotions (ecole_id, nom, cours_debut, cours_fin, eval_debut, eval_fin, date_deliberation, date_remise, statut)
  select id, 'Promotion 2026', '2026-08-29', '2026-11-14', '2026-11-17', '2026-12-12', '2026-12-15', '2026-12-20', 'en_cours' from public.ecoles where nom like 'École District %';
insert into public.enseignants (ecole_id, titre, prenom, nom) select id, 'Frère', 'Prof', 'N' || g from public.ecoles, generate_series(1,5) g where nom like 'École District %';
insert into public.modules (ecole_id, code, nom, groupe, session_no, heures, coefficient)
  select id, 'SB' || g, 'Session ' || g, 'seminaire', g, 9, 1 from public.ecoles, generate_series(1,8) g where nom like 'École District %';
insert into public.promotion_modules (promotion_id, module_id, enseignant_id, date_examen)
  select p.id, m.id, (select e.id from public.enseignants e where e.ecole_id = p.ecole_id order by e.nom limit 1 offset (m.session_no % 5)), '2026-11-20'
  from public.promotions p join public.modules m on m.ecole_id = p.ecole_id where p.ecole_id in (select id from public.ecoles where nom like 'École District %');
insert into public.seances (promotion_module_id, ordre, date_seance, creneau)
  select pm.id, k, '2026-08-29'::date + k * 7, 'Matin · 9 h' from public.promotion_modules pm, generate_series(0,2) k
  where pm.ecole_id in (select id from public.ecoles where nom like 'École District %');
-- 5 000 comptes étudiants
insert into auth.users (id, email) select gen_random_uuid(), 'etu' || g || '@charge.invalid' from generate_series(1,5000) g;
insert into public.etudiants (ecole_id, user_id, prenom, nom)
  select ec.id, u.id, 'Etudiant', 'N' || u.n
  from (select id, substring(email from 4 for position('@' in email) - 4)::int as n from auth.users where email like 'etu%@charge.invalid') u
  join (select id, row_number() over (order by nom) as r from public.ecoles where nom like 'École District %') ec on ec.r = ((u.n - 1) / 100) + 1;
insert into public.roles_utilisateurs (user_id, role, ecole_id) select user_id, 'etudiant', ecole_id from public.etudiants where prenom = 'Etudiant';
insert into public.inscriptions (promotion_id, etudiant_id) select p.id, e.id from public.etudiants e join public.promotions p on p.ecole_id = e.ecole_id where e.prenom = 'Etudiant';
alter table public.presences disable trigger journal;
alter table public.notes disable trigger journal;
insert into public.presences (seance_id, inscription_id, statut)
  select s.id, i.id, (array['P','P','P','P','P','P','E','A'])[1 + floor(random() * 8)]::public.statut_presence
  from public.seances s join public.promotion_modules pm on pm.id = s.promotion_module_id join public.inscriptions i on i.promotion_id = pm.promotion_id
  where s.ecole_id in (select id from public.ecoles where nom like 'École District %');
insert into public.notes (promotion_module_id, inscription_id, ecrit, diction)
  select pm.id, i.id, round((8 + random() * 12)::numeric, 2), round((8 + random() * 12)::numeric, 2)
  from public.promotion_modules pm join public.inscriptions i on i.promotion_id = pm.promotion_id
  where pm.ecole_id in (select id from public.ecoles where nom like 'École District %');
alter table public.presences enable trigger journal;
alter table public.notes enable trigger journal;
commit;
analyze;
select (select count(*) from public.etudiants) etudiants, (select count(*) from public.presences) presences, (select count(*) from public.notes) notes;
