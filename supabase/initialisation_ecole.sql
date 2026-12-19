-- =====================================================================
-- École des Prédicateurs · Création de l'école réelle (à exécuter UNE fois, après installation.sql)
-- Crée : Bureau Afrique > zone > Gabon > District de l'Estuaire, l'école, la Promotion 2026 vide,
-- les conditions d'admission et la grille de diction de l'application (provisoires, modifiables
-- ensuite dans l'écran Paramètres), et le programme : Prérequis, Éthique, 6 sessions.
-- Les assemblées, enseignants et étudiants se saisissent ensuite (lignes à compléter en bas).
-- =====================================================================
begin;

with
bureau   as (insert into public.entites_eglise (type, nom) values ('bureau', 'Bureau Afrique') returning id),
zone     as (insert into public.entites_eglise (parent_id, type, nom) select id, 'zone', 'Zone ecclésiastique' from bureau returning id),
pays     as (insert into public.entites_eglise (parent_id, type, nom) select id, 'pays', 'Gabon' from zone returning id),
district as (insert into public.entites_eglise (parent_id, type, nom) select id, 'district', 'District de l''Estuaire' from pays returning id)
insert into public.ecoles (district_id, nom, seuil_validation)
select id, 'École des Prédicateurs · District de l''Estuaire', 10 from district;

-- Raccourci vers l'école créée
create temporary table _ecole on commit drop as
  select e.id from public.ecoles e join public.entites_eglise d on d.id = e.district_id where d.nom = 'District de l''Estuaire';

insert into public.conditions_admission (ecole_id, libelle, ordre)
select (select id from _ecole), l, o from (values
  ('Membre actif d''une assemblée (durée à confirmer)', 0),
  ('Lettre de recommandation du pasteur de l''assemblée', 1),
  ('Date de nouvelle naissance renseignée (ancienneté minimale à fixer)', 2),
  ('Formations classiques suivies (nombre minimal à fixer)', 3),
  ('Entretien avec la direction de l''école', 4)) v(l, o);

insert into public.criteres_diction (ecole_id, libelle, bareme, ordre)
select (select id from _ecole), l, 5, o from (values
  ('Fidélité au texte biblique', 0), ('Structure et clarté du message', 1),
  ('Élocution et posture', 2), ('Application à la vie de l''assemblée', 3)) v(l, o);

insert into public.modules (ecole_id, code, nom, groupe, session_no, heures, coefficient, description)
select (select id from _ecole), c, n, g::public.groupe_module, s, h, k, d from (values
  ('PRE', 'Prérequis', 'prerequis', null::smallint, 12, 1, 'Module d''entrée : les bases à acquérir avant l''éthique et les sessions.'),
  ('ETH', 'Éthique et déontologie', 'principal', null, 18, 2, 'Conduite du prédicateur, responsabilité envers l''assemblée, confidentialité, rapport à l''autorité spirituelle.'),
  ('SB1', 'Les fondements', 'seminaire', 1, 9, 1, null), ('SB2', '', 'seminaire', 2, 9, 1, null),
  ('SB3', '', 'seminaire', 3, 9, 1, null), ('SB4', '', 'seminaire', 4, 9, 1, null),
  ('SB5', '', 'seminaire', 5, 9, 1, null), ('SB6', '', 'seminaire', 6, 9, 1, null)) v(c, n, g, s, h, k, d);

-- Chaque module exige le précédent : Prérequis > Éthique > Session 1 > … > Session 6
insert into public.module_prerequis (module_id, requis_id)
select m.id, r.id from public.modules m join public.modules r on r.ecole_id = m.ecole_id
join (values ('ETH','PRE'), ('SB1','ETH'), ('SB2','SB1'), ('SB3','SB2'), ('SB4','SB3'), ('SB5','SB4'), ('SB6','SB5')) v(mc, rc)
  on m.code = v.mc and r.code = v.rc
where m.ecole_id = (select id from _ecole);

-- Promotion en cours (dates de l'application, à corriger si besoin)
insert into public.promotions (ecole_id, nom, cours_debut, cours_fin, eval_debut, eval_fin, date_deliberation, date_remise, lieu, statut)
values ((select id from _ecole), 'Promotion 2026', '2026-08-29', '2026-11-14', '2026-11-17', '2026-12-12', '2026-12-15', '2026-12-20',
        'Temple du district de l''Estuaire, Libreville', 'en_cours');
insert into public.promotion_modules (promotion_id, module_id)
select p.id, m.id from public.promotions p join public.modules m on m.ecole_id = p.ecole_id where p.ecole_id = (select id from _ecole);

-- ---------- À compléter avec les vraies informations ----------
-- Assemblées du district (une ligne par assemblée) :
-- insert into public.assemblees (district_id, nom) select district_id, 'Assemblée de …' from public.ecoles;
-- Enseignants :
-- insert into public.enseignants (ecole_id, titre, prenom, nom) select id, 'Pasteur', 'Prénom', 'Nom' from public.ecoles;

commit;

-- ---------- Donner un rôle à une personne ----------
-- 1. Supabase > Authentication > Users > Invite user (son adresse e-mail).
-- 2. Puis, en remplaçant l'adresse :
-- insert into public.roles_utilisateurs (user_id, role, ecole_id)
--   select u.id, 'direction', (select id from public.ecoles limit 1) from auth.users u where u.email = 'adresse@exemple.com';
-- Rôles possibles : direction, secretariat, enseignant, etudiant.
-- Pour un enseignant ou un étudiant, relier aussi sa fiche à son compte :
-- update public.enseignants set user_id = (select id from auth.users where email = 'adresse@exemple.com') where nom = 'Nom';
