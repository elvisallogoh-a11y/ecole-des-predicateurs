-- Tests automatiques des règles et des accès par rôle (base de test chargée avec seed.sql).
-- Lancement : psql -v ON_ERROR_STOP=1 -f supabase/tests/10_tests_acces.sql
-- Chaque test lève une erreur s'il échoue ; « TOUS LES TESTS SONT PASSÉS » s'affiche à la fin.
\set QUIET on
create or replace function pg_temp.en_tant_que(p_email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce((select id::text from auth.users where email = p_email), ''), true);
  execute 'set local role ' || case when p_email is null then 'anon' else 'authenticated' end;
end $$;
create or replace function pg_temp.verifier(p_ok boolean, p_test text) returns void language plpgsql as $$
begin
  if not coalesce(p_ok, false) then raise exception 'ÉCHEC : %', p_test; end if;
  raise notice 'ok  %', p_test;
end $$;
-- Nombre de lignes touchées par une modification.
create or replace function pg_temp.nb(p_sql text) returns bigint language plpgsql as $$
declare n bigint; begin execute p_sql; get diagnostics n = row_count; return n; end $$;
-- Vrai si la requête est refusée (erreur), faux si elle passe.
create or replace function pg_temp.refuse(p_sql text) returns boolean language plpgsql as $$
begin execute p_sql; return false; exception when others then return true; end $$;

-- ---------- Visiteur non connecté ----------
begin;
select pg_temp.en_tant_que(null);
select pg_temp.verifier(pg_temp.refuse('select * from public.etudiants'), 'anonyme : aucune lecture des étudiants');
select pg_temp.verifier(pg_temp.refuse('select public.etat_ecole()'), 'anonyme : etat_ecole refusé');
rollback;

-- ---------- Étudiant ----------
begin;
select pg_temp.en_tant_que('test.etudiant@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.etudiants) = 1, 'étudiant : ne voit que sa propre fiche');
select pg_temp.verifier((select count(distinct inscription_id) from public.notes) = 1, 'étudiant : ne voit que ses notes');
select pg_temp.verifier((select count(*) from public.candidatures) = 0, 'étudiant : ne voit pas les candidatures');
select pg_temp.verifier((select count(*) from public.journal_audit) = 0, 'étudiant : ne voit pas le journal');
select pg_temp.verifier(pg_temp.nb($q$update public.notes set ecrit = 20$q$) = 0, 'étudiant : la mise à jour de notes ne touche aucune ligne');
select pg_temp.verifier((public.etat_ecole()->'etudiants'->0->>'prenom') = 'Paul' and jsonb_array_length(public.etat_ecole()->'etudiants') = 1, 'étudiant : etat_ecole ne renvoie que lui');
select pg_temp.verifier(jsonb_array_length(public.etat_ecole()->'candidatures') = 0, 'étudiant : etat_ecole sans candidatures');
rollback;

-- ---------- Enseignant (Ancien Gaspard Nziengui : Sessions 1 et 6) ----------
begin;
select pg_temp.en_tant_que('test.enseignant@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.etudiants) = 10, 'enseignant : voit la liste des étudiants de son école');
select pg_temp.verifier((select count(distinct n.promotion_module_id) from public.notes n) = 1, 'enseignant : ne voit les notes que de ses modules (S1 notée, S6 pas encore)');
select pg_temp.verifier((select count(*) from public.candidatures) = 0, 'enseignant : ne voit pas les candidatures');
select pg_temp.verifier(pg_temp.nb($q$update public.notes set ecrit = 15 where promotion_module_id in (select id from public.promotion_modules pm where pm.module_id in (select id from public.modules where code = 'SB1'))$q$) = 10, 'enseignant : peut corriger les notes de son module');
select pg_temp.verifier(pg_temp.nb($q$update public.notes set ecrit = 15 where promotion_module_id in (select id from public.promotion_modules pm where pm.module_id in (select id from public.modules where code = 'ETH'))$q$) = 0, 'enseignant : ne peut pas toucher les notes d''un autre module');
select pg_temp.verifier(pg_temp.refuse($q$insert into public.notes (promotion_module_id, inscription_id, ecrit)
  select pm.id, i.id, 12 from public.promotion_modules pm, public.inscriptions i, public.modules m where m.id = pm.module_id and m.code = 'ETH' limit 1$q$), 'enseignant : ne peut pas créer de note hors de ses modules');
select pg_temp.verifier(pg_temp.nb($q$insert into public.notes (promotion_module_id, inscription_id, ecrit)
  select pm.id, i.id, 13.5 from public.promotion_modules pm join public.modules m on m.id = pm.module_id, public.inscriptions i where m.code = 'SB6'$q$) = 10, 'enseignant : saisit les notes écrites de la Session 6');
select pg_temp.verifier(pg_temp.nb($q$update public.presences set statut = 'A' where seance_id in (select app.mes_seances())$q$) > 0, 'enseignant : fait l''appel de ses séances');
select pg_temp.verifier(pg_temp.nb($q$update public.presences set statut = 'A' where seance_id not in (select app.mes_seances())$q$) = 0, 'enseignant : ne fait pas l''appel des autres séances');
select pg_temp.verifier((select count(*) from public.journal_audit) = 0, 'enseignant : ne lit pas le journal');
rollback;

-- ---------- Secrétariat ----------
begin;
select pg_temp.en_tant_que('test.secretariat@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.candidatures where statut = 'attente') = 4, 'secrétariat : voit les candidatures en attente');
select pg_temp.verifier((select count(*) from public.notes) = 0, 'secrétariat : ne voit pas les notes');
select pg_temp.verifier(pg_temp.refuse($q$update public.candidatures set statut = 'admis' where prenom = 'Stéphane'$q$), 'secrétariat : ne peut pas admettre (décision de la direction)');
select pg_temp.verifier(pg_temp.nb($q$insert into public.candidatures (ecole_id, prenom, nom) select id, 'Marc', 'Ndong' from public.ecoles$q$) = 1, 'secrétariat : enregistre une nouvelle candidature');
rollback;

-- ---------- Coordonnateur national ----------
begin;
select pg_temp.en_tant_que('test.coordonnateur@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.etudiants) = 0, 'coordonnateur : aucun nom d''étudiant');
select pg_temp.verifier((select count(*) from public.notes) = 0, 'coordonnateur : aucune note individuelle');
select pg_temp.verifier((select etudiants from public.statistiques_perimetre()) = 10, 'coordonnateur : voit les totaux de son pays');
rollback;

-- ---------- Direction : règles de gestion ----------
begin;
select pg_temp.en_tant_que('test.direction@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.notes) = 70, 'direction : voit toutes les notes de l''école');
select pg_temp.verifier(pg_temp.refuse($q$select public.admettre_candidature((select id from public.candidatures where prenom = 'Hervé'))$q$), 'admission refusée si une condition manque (Hervé : entretien non fait)');
select pg_temp.verifier(public.admettre_candidature((select id from public.candidatures where prenom = 'Stéphane'), (select id from public.promotions limit 1)) is not null, 'admission acceptée quand tout est coché (Stéphane)');
select pg_temp.verifier((select count(*) from public.etudiants where prenom = 'Stéphane') = 1 and (select count(*) from public.inscriptions) = 11, 'admission : fiche étudiant et inscription créées');
select pg_temp.verifier(pg_temp.refuse($q$update public.notes set ecrit = 21 where true$q$), 'note supérieure à 20 refusée');
select pg_temp.verifier(pg_temp.refuse($q$update public.promotions set cours_fin = '2026-08-01'$q$), 'dates de promotion dans le désordre refusées');
-- Grille de diction : 4 critères sur 5 -> note sur 20 recalculée seule
insert into public.notes_diction (note_id, critere_id, valeur)
  select n.id, c.id, 4 from public.notes n cross join public.criteres_diction c
  where n.id = (select id from public.notes order by id limit 1);
select pg_temp.verifier((select diction from public.notes order by id limit 1) = 16, 'grille de diction 4+4+4+4 -> diction 16/20');
select pg_temp.verifier((select moyenne from public.notes order by id limit 1) = ((select ecrit from public.notes order by id limit 1) + 16) / 2, 'moyenne du module = (écrit + diction) ÷ 2');
select pg_temp.verifier(pg_temp.refuse($q$update public.notes_diction set valeur = 6 where true$q$), 'critère au-dessus de son barème refusé');
-- Publication : les notes se verrouillent
insert into public.resultats (inscription_id, moyenne, decision, mention, publie_le)
  select inscription_id, 14, 'admis', 'Bien', now() from public.notes order by id limit 1;
select pg_temp.verifier(pg_temp.refuse($q$update public.notes set ecrit = 10 where inscription_id = (select inscription_id from public.resultats limit 1)$q$), 'notes verrouillées après publication des résultats');
select pg_temp.verifier((select count(*) from public.journal_audit where table_nom = 'notes_diction') = 4, 'journal : chaque changement de grille est tracé');
rollback;

-- ---------- Deux écoles : aucune fuite entre districts ----------
begin;
insert into public.entites_eglise (id, parent_id, type, nom) select gen_random_uuid(), id, 'district', 'District du Woleu-Ntem' from public.entites_eglise where nom = 'Gabon';
insert into public.ecoles (district_id, nom) select id, 'École du Woleu-Ntem' from public.entites_eglise where nom = 'District du Woleu-Ntem';
insert into public.promotions (ecole_id, nom) select id, 'Promotion 2026' from public.ecoles where nom = 'École du Woleu-Ntem';
insert into public.etudiants (ecole_id, prenom, nom) select id, 'Jean', 'Obiang' from public.ecoles where nom = 'École du Woleu-Ntem';
insert into public.inscriptions (promotion_id, etudiant_id) select p.id, e.id from public.promotions p join public.ecoles ec on ec.id = p.ecole_id, public.etudiants e where ec.nom = 'École du Woleu-Ntem' and e.prenom = 'Jean';
select pg_temp.verifier(pg_temp.refuse($q$insert into public.notes (promotion_module_id, inscription_id, ecrit)
  select pm.id, i.id, 12 from public.promotion_modules pm, public.inscriptions i join public.etudiants e on e.id = i.etudiant_id where e.prenom = 'Jean' limit 1$q$), 'impossible de noter un étudiant d''une autre école');
select pg_temp.en_tant_que('test.direction@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.etudiants where prenom = 'Jean') = 0, 'direction de l''Estuaire : ne voit pas les étudiants du Woleu-Ntem');
reset role;
select pg_temp.en_tant_que('test.coordonnateur@ecole-predicateurs.invalid');
select pg_temp.verifier((select count(*) from public.statistiques_perimetre()) = 2, 'coordonnateur national : voit les deux écoles du Gabon');
rollback;

\echo 'TOUS LES TESTS SONT PASSÉS'
