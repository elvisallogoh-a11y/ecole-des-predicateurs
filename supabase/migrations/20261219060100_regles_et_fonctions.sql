-- =====================================================================
-- École des Prédicateurs · Migration 2/3 : règles automatiques et fonctions
-- - remplit et vérifie l'école de chaque ligne (impossible de mélanger deux écoles)
-- - recalcule la note de diction à partir de la grille
-- - verrouille notes et présences une fois les résultats publiés
-- - n'admet une candidature que si toutes les conditions sont remplies
-- - journalise les changements sensibles
-- - fonction etat_ecole() : toutes les données d'un écran en un seul appel
-- =====================================================================

create schema if not exists app;   -- fonctions internes, non exposées par l'API

-- ---------------------------------------------------------------------
-- Rôles de l'utilisateur connecté (utilisés par la sécurité, migration 3)
-- SECURITY DEFINER : lisent roles_utilisateurs sans dépendre de ses propres règles.
-- ---------------------------------------------------------------------
create or replace function app.mes_ecoles(p_roles public.role_app[])
returns setof uuid language sql stable security definer set search_path = '' as $$
  select r.ecole_id from public.roles_utilisateurs r
  where r.user_id = (select auth.uid()) and r.ecole_id is not null and r.role = any(p_roles)
$$;

create or replace function app.mes_ecoles_tous_roles()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select r.ecole_id from public.roles_utilisateurs r
  where r.user_id = (select auth.uid()) and r.ecole_id is not null
$$;

-- Modules (dans une promotion) que l'utilisateur enseigne.
create or replace function app.mes_promotion_modules()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select pm.id from public.promotion_modules pm
  join public.enseignants e on e.id = pm.enseignant_id
  join public.roles_utilisateurs r on r.user_id = e.user_id and r.ecole_id = e.ecole_id and r.role = 'enseignant'
  where e.user_id = (select auth.uid()) and e.actif
$$;

create or replace function app.mes_seances()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select s.id from public.seances s where s.promotion_module_id in (select app.mes_promotion_modules())
$$;

-- Inscriptions de l'étudiant connecté.
create or replace function app.mes_inscriptions()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select i.id from public.inscriptions i
  join public.etudiants et on et.id = i.etudiant_id
  where et.user_id = (select auth.uid())
$$;

-- Écoles du périmètre d'un coordonnateur (district, pays, zone ou bureau, et tout ce qui est dessous).
create or replace function app.ecoles_perimetre()
returns setof uuid language sql stable security definer set search_path = '' as $$
  with recursive sous_entites as (
    select r.entite_id as id from public.roles_utilisateurs r
    where r.user_id = (select auth.uid()) and r.role = 'coordonnateur'
    union
    select e.id from public.entites_eglise e join sous_entites s on e.parent_id = s.id
  )
  select ec.id from public.ecoles ec where ec.district_id in (select id from sous_entites)
$$;

grant usage on schema app to authenticated;
grant execute on all functions in schema app to authenticated;

-- ---------------------------------------------------------------------
-- Cohérence : l'école de chaque ligne vient de sa ligne parente.
-- ---------------------------------------------------------------------
create or replace function app.tg_ecole_promotion_module() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ecole uuid;
begin
  select ecole_id into v_ecole from public.promotions where id = new.promotion_id;
  if not exists (select 1 from public.modules where id = new.module_id and ecole_id = v_ecole) then
    raise exception 'Le module n''appartient pas à l''école de la promotion';
  end if;
  if new.enseignant_id is not null and not exists (select 1 from public.enseignants where id = new.enseignant_id and ecole_id = v_ecole) then
    raise exception 'L''enseignant n''appartient pas à l''école de la promotion';
  end if;
  new.ecole_id := v_ecole;
  return new;
end $$;
create trigger promotion_modules_ecole before insert or update on public.promotion_modules
  for each row execute function app.tg_ecole_promotion_module();

create or replace function app.tg_ecole_seance() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select ecole_id into new.ecole_id from public.promotion_modules where id = new.promotion_module_id;
  return new;
end $$;
create trigger seances_ecole before insert or update on public.seances
  for each row execute function app.tg_ecole_seance();

create or replace function app.tg_ecole_inscription() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ecole uuid;
begin
  select ecole_id into v_ecole from public.promotions where id = new.promotion_id;
  if not exists (select 1 from public.etudiants where id = new.etudiant_id and ecole_id = v_ecole) then
    raise exception 'L''étudiant n''appartient pas à l''école de la promotion';
  end if;
  new.ecole_id := v_ecole;
  return new;
end $$;
create trigger inscriptions_ecole before insert or update on public.inscriptions
  for each row execute function app.tg_ecole_inscription();

-- Une présence ou une note doit relier un étudiant et une séance (ou un module) de la même promotion.
create or replace function app.tg_ecole_presence() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ecole uuid; v_promo uuid;
begin
  select s.ecole_id, pm.promotion_id into v_ecole, v_promo
  from public.seances s join public.promotion_modules pm on pm.id = s.promotion_module_id where s.id = new.seance_id;
  if not exists (select 1 from public.inscriptions where id = new.inscription_id and promotion_id = v_promo) then
    raise exception 'L''étudiant n''est pas inscrit dans la promotion de cette séance';
  end if;
  new.ecole_id := v_ecole;
  new.saisi_par := (select auth.uid());
  new.saisi_le := now();
  return new;
end $$;
create trigger presences_ecole before insert or update on public.presences
  for each row execute function app.tg_ecole_presence();

create or replace function app.tg_ecole_note() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ecole uuid; v_promo uuid;
begin
  select ecole_id, promotion_id into v_ecole, v_promo from public.promotion_modules where id = new.promotion_module_id;
  if not exists (select 1 from public.inscriptions where id = new.inscription_id and promotion_id = v_promo) then
    raise exception 'L''étudiant n''est pas inscrit dans la promotion de ce module';
  end if;
  new.ecole_id := v_ecole;
  new.saisi_par := (select auth.uid());
  new.modifie_le := now();
  return new;
end $$;
create trigger notes_ecole before insert or update on public.notes
  for each row execute function app.tg_ecole_note();

create or replace function app.tg_ecole_note_diction() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ecole uuid; v_bareme numeric;
begin
  select ecole_id into v_ecole from public.notes where id = new.note_id;
  select bareme into v_bareme from public.criteres_diction where id = new.critere_id and ecole_id = v_ecole;
  if v_bareme is null then raise exception 'Critère de diction inconnu pour cette école'; end if;
  if new.valeur > v_bareme then raise exception 'La note dépasse le barème du critère (% points)', v_bareme; end if;
  new.ecole_id := v_ecole;
  return new;
end $$;
create trigger notes_diction_ecole before insert or update on public.notes_diction
  for each row execute function app.tg_ecole_note_diction();

create or replace function app.tg_ecole_candidature_condition() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ecole uuid;
begin
  select ecole_id into v_ecole from public.candidatures where id = new.candidature_id;
  if not exists (select 1 from public.conditions_admission where id = new.condition_id and ecole_id = v_ecole) then
    raise exception 'Condition inconnue pour cette école';
  end if;
  new.ecole_id := v_ecole;
  new.verifie_par := (select auth.uid());
  new.verifie_le := now();
  return new;
end $$;
create trigger candidature_conditions_ecole before insert or update on public.candidature_conditions
  for each row execute function app.tg_ecole_candidature_condition();

create or replace function app.tg_ecole_depuis_inscription() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select ecole_id into new.ecole_id from public.inscriptions where id = new.inscription_id;
  return new;
end $$;
create trigger resultats_ecole before insert or update on public.resultats
  for each row execute function app.tg_ecole_depuis_inscription();
create trigger certificats_ecole before insert or update on public.certificats
  for each row execute function app.tg_ecole_depuis_inscription();

create or replace function app.tg_prerequis_meme_ecole() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select ecole_id from public.modules where id = new.module_id) is distinct from
     (select ecole_id from public.modules where id = new.requis_id) then
    raise exception 'Un module ne peut exiger qu''un module de la même école';
  end if;
  return new;
end $$;
create trigger module_prerequis_ecole before insert or update on public.module_prerequis
  for each row execute function app.tg_prerequis_meme_ecole();

-- ---------------------------------------------------------------------
-- Note de diction = somme de la grille ramenée sur 20
-- ---------------------------------------------------------------------
create or replace function app.tg_recalcul_diction() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_note uuid := coalesce(new.note_id, old.note_id);
begin
  update public.notes n set diction = (
    select case when sum(c.bareme) > 0 then round(sum(d.valeur) / sum(c.bareme) * 20, 2) end
    from public.notes_diction d join public.criteres_diction c on c.id = d.critere_id
    where d.note_id = v_note)
  where n.id = v_note;
  return null;
end $$;
create trigger notes_diction_recalcul after insert or update or delete on public.notes_diction
  for each row execute function app.tg_recalcul_diction();

-- ---------------------------------------------------------------------
-- Verrou : une fois les résultats publiés, notes et présences ne bougent plus
-- (la direction retire la publication si une correction est nécessaire).
-- ---------------------------------------------------------------------
create or replace function app.tg_verrou_publication() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_inscription uuid;
begin
  if tg_table_name = 'notes_diction' then
    select inscription_id into v_inscription from public.notes where id = coalesce(new.note_id, old.note_id);
  else
    v_inscription := coalesce(new.inscription_id, old.inscription_id);
  end if;
  if exists (select 1 from public.resultats where inscription_id = v_inscription and publie_le is not null) then
    raise exception 'Résultats déjà publiés pour cet étudiant : modification impossible';
  end if;
  return coalesce(new, old);
end $$;
create trigger notes_verrou before insert or update or delete on public.notes
  for each row execute function app.tg_verrou_publication();
create trigger notes_diction_verrou before insert or update or delete on public.notes_diction
  for each row execute function app.tg_verrou_publication();
create trigger presences_verrou before insert or update or delete on public.presences
  for each row execute function app.tg_verrou_publication();

-- ---------------------------------------------------------------------
-- Admission : toutes les conditions actives doivent être cochées
-- ---------------------------------------------------------------------
create or replace function app.tg_regle_admission() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.statut is distinct from old.statut then
    if new.statut = 'admis' and exists (
      select 1 from public.conditions_admission c
      where c.ecole_id = new.ecole_id and c.actif
        and not exists (select 1 from public.candidature_conditions cc
                        where cc.candidature_id = new.id and cc.condition_id = c.id and cc.remplie)
    ) then
      raise exception 'Toutes les conditions d''admission doivent être remplies avant d''admettre';
    end if;
    new.decide_par := case when new.statut = 'attente' then null else (select auth.uid()) end;
    new.decide_le  := case when new.statut = 'attente' then null else now() end;
  end if;
  return new;
end $$;
create trigger candidatures_admission before update on public.candidatures
  for each row execute function app.tg_regle_admission();

-- ---------------------------------------------------------------------
-- Journal des modifications
-- ---------------------------------------------------------------------
create or replace function app.tg_journal() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_ancien jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
        v_nouveau jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
        v_ligne jsonb := coalesce(v_nouveau, v_ancien);
begin
  insert into public.journal_audit (ecole_id, table_nom, operation, ligne, ancien, nouveau, user_id)
  values ((v_ligne->>'ecole_id')::uuid, tg_table_name, tg_op,
          coalesce(jsonb_build_object('id', v_ligne->'id'),
                   jsonb_build_object('note_id', v_ligne->'note_id', 'seance_id', v_ligne->'seance_id',
                                      'inscription_id', v_ligne->'inscription_id', 'critere_id', v_ligne->'critere_id')),
          v_ancien, v_nouveau, (select auth.uid()));
  return null;
end $$;
create trigger journal after insert or update or delete on public.notes              for each row execute function app.tg_journal();
create trigger journal after insert or update or delete on public.notes_diction      for each row execute function app.tg_journal();
create trigger journal after insert or update or delete on public.presences          for each row execute function app.tg_journal();
create trigger journal after insert or update or delete on public.candidatures       for each row execute function app.tg_journal();
create trigger journal after insert or update or delete on public.resultats          for each row execute function app.tg_journal();
create trigger journal after insert or update or delete on public.certificats        for each row execute function app.tg_journal();
create trigger journal after insert or update or delete on public.roles_utilisateurs for each row execute function app.tg_journal();

-- ---------------------------------------------------------------------
-- Profil créé automatiquement à l'inscription d'un compte (Supabase Auth)
-- ---------------------------------------------------------------------
create or replace function app.tg_nouveau_compte() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profils (id, prenom, nom)
  values (new.id, coalesce(new.raw_user_meta_data->>'prenom', ''), coalesce(new.raw_user_meta_data->>'nom', ''))
  on conflict (id) do nothing;
  return new;
end $$;
create trigger nouveau_compte after insert on auth.users
  for each row execute function app.tg_nouveau_compte();

-- ---------------------------------------------------------------------
-- Moyennes (vues soumises aux mêmes règles d'accès que les tables)
-- ---------------------------------------------------------------------
create view public.v_moyennes_generales with (security_invoker = true) as
select i.id as inscription_id, i.promotion_id, i.etudiant_id, i.ecole_id,
       round(sum(n.moyenne * m.coefficient) / nullif(sum(m.coefficient) filter (where n.moyenne is not null), 0), 2) as moyenne,
       count(n.moyenne) as modules_notes,
       count(pm.id) as modules_total,
       count(n.moyenne) = count(pm.id) as complete
from public.inscriptions i
join public.promotion_modules pm on pm.promotion_id = i.promotion_id
join public.modules m on m.id = pm.module_id
left join public.notes n on n.promotion_module_id = pm.id and n.inscription_id = i.id
group by i.id;

create view public.v_taux_presence with (security_invoker = true) as
select p.inscription_id, p.ecole_id,
       round(avg((p.statut = 'P')::int), 4) as taux, count(*) as seances_appelees
from public.presences p group by p.inscription_id, p.ecole_id;

-- ---------------------------------------------------------------------
-- Admettre une candidature : crée l'étudiant et l'inscrit dans la promotion (si donnée)
-- ---------------------------------------------------------------------
create or replace function public.admettre_candidature(p_candidature uuid, p_promotion uuid default null)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare c public.candidatures; v_etudiant uuid;
begin
  update public.candidatures set statut = 'admis' where id = p_candidature returning * into c;
  if c.id is null then raise exception 'Candidature introuvable ou accès refusé'; end if;
  insert into public.etudiants (ecole_id, candidature_id, prenom, nom, assemblee_id)
  values (c.ecole_id, c.id, c.prenom, c.nom, c.assemblee_id)
  on conflict (candidature_id) do update set prenom = excluded.prenom
  returning id into v_etudiant;
  if coalesce(p_promotion, c.promotion_id) is not null then
    insert into public.inscriptions (promotion_id, etudiant_id) values (coalesce(p_promotion, c.promotion_id), v_etudiant)
    on conflict do nothing;
  end if;
  return v_etudiant;
end $$;

-- ---------------------------------------------------------------------
-- etat_ecole : tout ce dont l'application a besoin, en UN seul appel.
-- C'est ce qui permet de tenir beaucoup de connexions : 1 requête à l'ouverture
-- au lieu d'une dizaine. Les règles d'accès s'appliquent (SECURITY INVOKER) :
-- un étudiant ne reçoit que ses propres notes, un enseignant que ses modules, etc.
-- ---------------------------------------------------------------------
create or replace function public.etat_ecole(p_promotion uuid default null)
returns jsonb language plpgsql stable security invoker set search_path = '' as $$
declare v_promo public.promotions; v_ecole public.ecoles;
begin
  if p_promotion is not null then
    select * into v_promo from public.promotions where id = p_promotion;
  else
    select p.* into v_promo from public.promotions p
    where p.ecole_id in (select app.mes_ecoles_tous_roles())
    order by (p.statut = 'en_cours') desc, p.cours_debut desc nulls last limit 1;
  end if;
  if v_promo.id is null then return null; end if;
  select * into v_ecole from public.ecoles where id = v_promo.ecole_id;

  return jsonb_build_object(
    'ecole', to_jsonb(v_ecole),
    'promotion', to_jsonb(v_promo),
    'mes_roles', (select coalesce(jsonb_agg(r.role), '[]') from public.roles_utilisateurs r
                  where r.user_id = (select auth.uid()) and r.ecole_id = v_ecole.id),
    'moi', jsonb_build_object(
      'enseignant_id', (select id from public.enseignants where user_id = (select auth.uid()) and ecole_id = v_ecole.id),
      'etudiant_id',   (select id from public.etudiants   where user_id = (select auth.uid()) and ecole_id = v_ecole.id)),
    'conditions', (select coalesce(jsonb_agg(c order by c.ordre, c.cree_le), '[]')
                   from public.conditions_admission c where c.ecole_id = v_ecole.id and c.actif),
    'criteres', (select coalesce(jsonb_agg(c order by c.ordre), '[]')
                 from public.criteres_diction c where c.ecole_id = v_ecole.id and c.actif),
    'enseignants', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'titre', e.titre, 'prenom', e.prenom, 'nom', e.nom,
                      'assemblee', a.nom) order by e.nom), '[]')
                    from public.enseignants e left join public.assemblees a on a.id = e.assemblee_id
                    where e.ecole_id = v_ecole.id and e.actif),
    'assemblees', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'nom', a.nom) order by a.nom), '[]')
                   from public.assemblees a where a.district_id = v_ecole.district_id),
    'modules', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', pm.id, 'module_id', m.id, 'code', m.code, 'nom', m.nom, 'groupe', m.groupe, 'session', m.session_no,
                    'heures', m.heures, 'coef', m.coefficient, 'mode', m.mode, 'desc', m.description,
                    'prof', pm.enseignant_id, 'exam', pm.date_examen,
                    'prereq', (select coalesce(jsonb_agg(pm2.id), '[]') from public.module_prerequis mp
                               join public.promotion_modules pm2 on pm2.module_id = mp.requis_id and pm2.promotion_id = v_promo.id
                               where mp.module_id = m.id),
                    'seances', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'date', s.date_seance, 'slot', s.creneau, 'mode', s.mode)
                                 order by s.ordre), '[]') from public.seances s where s.promotion_module_id = pm.id)
                  ) order by m.groupe, m.session_no nulls first, m.cree_le), '[]')
                from public.promotion_modules pm join public.modules m on m.id = pm.module_id
                where pm.promotion_id = v_promo.id and m.actif),
    'etudiants', (select coalesce(jsonb_agg(jsonb_build_object('id', et.id, 'inscription_id', i.id, 'prenom', et.prenom,
                     'nom', et.nom, 'assemblee', a.nom, 'statut', i.statut) order by et.nom), '[]')
                  from public.inscriptions i join public.etudiants et on et.id = i.etudiant_id
                  left join public.assemblees a on a.id = et.assemblee_id
                  where i.promotion_id = v_promo.id),
    'candidatures', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'prenom', c.prenom, 'nom', c.nom,
                        'assemblee', a.nom, 'depot', c.date_depot, 'recommandePar', coalesce(c.recommande_par, '—'),
                        'nn', c.date_nouvelle_naissance, 'formations', c.formations_suivies, 'statut', c.statut,
                        'checks', (select coalesce(jsonb_object_agg(cc.condition_id, cc.remplie), '{}')
                                   from public.candidature_conditions cc where cc.candidature_id = c.id)
                      ) order by c.date_depot), '[]')
                     from public.candidatures c left join public.assemblees a on a.id = c.assemblee_id
                     where c.ecole_id = v_ecole.id),
    'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'pm', n.promotion_module_id, 'inscription', n.inscription_id,
                 'ecrit', n.ecrit, 'diction', n.diction,
                 'grille', (select coalesce(jsonb_object_agg(d.critere_id, d.valeur), '{}') from public.notes_diction d where d.note_id = n.id))), '[]')
              from public.notes n join public.promotion_modules pm on pm.id = n.promotion_module_id
              where pm.promotion_id = v_promo.id),
    'presences', (select coalesce(jsonb_agg(jsonb_build_object('seance', p.seance_id, 'inscription', p.inscription_id, 'statut', p.statut)), '[]')
                  from public.presences p join public.seances s on s.id = p.seance_id
                  join public.promotion_modules pm on pm.id = s.promotion_module_id
                  where pm.promotion_id = v_promo.id),
    'resultats', (select coalesce(jsonb_agg(to_jsonb(r)), '[]') from public.resultats r
                  join public.inscriptions i on i.id = r.inscription_id where i.promotion_id = v_promo.id)
  );
end $$;

-- ---------------------------------------------------------------------
-- Chiffres pour les coordonnateurs (district, pays, zone, bureau Afrique) :
-- uniquement des totaux, jamais de nom ni de note individuelle.
-- ---------------------------------------------------------------------
create or replace function public.statistiques_perimetre()
returns table (ecole_id uuid, ecole text, etudiants bigint, enseignants bigint, taux_presence numeric, moyenne numeric)
language sql stable security definer set search_path = '' as $$
  select ec.id, ec.nom,
         (select count(*) from public.inscriptions i join public.promotions p on p.id = i.promotion_id
          where i.ecole_id = ec.id and p.statut <> 'cloturee'),
         (select count(*) from public.enseignants e where e.ecole_id = ec.id and e.actif),
         (select round(avg((pr.statut = 'P')::int), 4) from public.presences pr where pr.ecole_id = ec.id),
         (select round(avg(n.moyenne), 2) from public.notes n where n.ecole_id = ec.id)
  from public.ecoles ec
  where ec.id in (select app.ecoles_perimetre()) or ec.id in (select app.mes_ecoles(array['direction']::public.role_app[]))
$$;

grant execute on function public.etat_ecole(uuid), public.admettre_candidature(uuid, uuid), public.statistiques_perimetre() to authenticated;
revoke execute on function public.etat_ecole(uuid), public.admettre_candidature(uuid, uuid), public.statistiques_perimetre() from anon, public;
