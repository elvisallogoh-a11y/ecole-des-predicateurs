-- École des Prédicateurs · INSTALLATION COMPLÈTE de la base (les migrations réunies).
-- Supabase > SQL Editor > New query : coller tout ce fichier, puis Run. À faire une seule fois, sur un projet vide.
-- Fichier généré à partir de supabase/migrations/ : modifier les migrations, pas ce fichier.

-- ===== 20261219060000_schema.sql =====
-- =====================================================================
-- École des Prédicateurs · Life World Mission
-- Migration 1/3 : tables, contraintes et index
-- Cible : PostgreSQL 15 ou plus (Supabase). Tout est en français.
-- =====================================================================

create extension if not exists pgcrypto;          -- gen_random_uuid()

-- ---------------------------------------------------------------------
-- Types énumérés
-- ---------------------------------------------------------------------
create type public.type_entite        as enum ('bureau', 'zone', 'pays', 'district');
create type public.role_app           as enum ('direction', 'secretariat', 'enseignant', 'etudiant', 'coordonnateur');
create type public.groupe_module      as enum ('prerequis', 'principal', 'seminaire', 'autre');
create type public.mode_enseignement  as enum ('presentiel', 'en_ligne');
create type public.statut_candidature as enum ('attente', 'admis', 'refuse');
create type public.statut_inscription as enum ('inscrit', 'abandon', 'admis', 'ajourne');
create type public.statut_presence    as enum ('P', 'E', 'A');   -- Présent, Excusé, Absent
create type public.statut_promotion   as enum ('preparation', 'en_cours', 'cloturee');
create type public.decision_jury      as enum ('admis', 'ajourne');

-- ---------------------------------------------------------------------
-- Organisation de l'Église : Bureau Afrique > Zone > Pays > District
-- ---------------------------------------------------------------------
create table public.entites_eglise (
  id         uuid primary key default gen_random_uuid(),
  parent_id  uuid references public.entites_eglise(id) on delete restrict,
  type       public.type_entite not null,
  nom        text not null check (length(trim(nom)) > 0),
  cree_le    timestamptz not null default now(),
  constraint entite_racine_bureau check ((type = 'bureau') = (parent_id is null)),
  constraint entite_nom_unique unique nulls not distinct (parent_id, nom)
);
create index on public.entites_eglise (parent_id);

create table public.assemblees (
  id          uuid primary key default gen_random_uuid(),
  district_id uuid not null references public.entites_eglise(id) on delete restrict,
  nom         text not null check (length(trim(nom)) > 0),
  unique (district_id, nom)
);

-- Une école par district.
create table public.ecoles (
  id               uuid primary key default gen_random_uuid(),
  district_id      uuid not null unique references public.entites_eglise(id) on delete restrict,
  nom              text not null,
  seuil_validation numeric(4,2) not null default 10 check (seuil_validation between 0 and 20),
  cree_le          timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Comptes et rôles (les comptes eux-mêmes sont dans auth.users, géré par Supabase)
-- ---------------------------------------------------------------------
create table public.profils (
  id         uuid primary key references auth.users(id) on delete cascade,
  prenom     text not null default '',
  nom        text not null default '',
  telephone  text,
  cree_le    timestamptz not null default now()
);

-- Un utilisateur peut avoir plusieurs rôles (ex. enseignant dans une école, coordonnateur d'un pays).
create table public.roles_utilisateurs (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profils(id) on delete cascade,
  role       public.role_app not null,
  ecole_id   uuid references public.ecoles(id) on delete cascade,          -- rôles d'école
  entite_id  uuid references public.entites_eglise(id) on delete cascade,  -- coordonnateurs
  cree_le    timestamptz not null default now(),
  constraint role_perimetre check (
    (role = 'coordonnateur' and entite_id is not null and ecole_id is null) or
    (role <> 'coordonnateur' and ecole_id is not null and entite_id is null)
  ),
  constraint role_unique unique nulls not distinct (user_id, role, ecole_id, entite_id)
);
create index on public.roles_utilisateurs (user_id);
create index on public.roles_utilisateurs (ecole_id);

-- ---------------------------------------------------------------------
-- Personnes de l'école
-- ---------------------------------------------------------------------
create table public.enseignants (
  id           uuid primary key default gen_random_uuid(),
  ecole_id     uuid not null references public.ecoles(id) on delete restrict,
  user_id      uuid unique references public.profils(id) on delete set null,
  titre        text not null default '',          -- Pasteur, Ancien, Frère…
  prenom       text not null check (length(trim(prenom)) > 0),
  nom          text not null check (length(trim(nom)) > 0),
  assemblee_id uuid references public.assemblees(id) on delete set null,
  actif        boolean not null default true,
  cree_le      timestamptz not null default now()
);
create index on public.enseignants (ecole_id);

create table public.conditions_admission (
  id        uuid primary key default gen_random_uuid(),
  ecole_id  uuid not null references public.ecoles(id) on delete cascade,
  libelle   text not null check (length(trim(libelle)) > 0),
  ordre     smallint not null default 0,
  actif     boolean not null default true,
  cree_le   timestamptz not null default now()
);
create index on public.conditions_admission (ecole_id);

-- ---------------------------------------------------------------------
-- Promotions et programme
-- ---------------------------------------------------------------------
create table public.promotions (
  id                uuid primary key default gen_random_uuid(),
  ecole_id          uuid not null references public.ecoles(id) on delete restrict,
  nom               text not null,
  cours_debut       date,
  cours_fin         date,
  eval_debut        date,
  eval_fin          date,
  date_deliberation date,
  date_remise       date,
  lieu              text,
  statut            public.statut_promotion not null default 'preparation',
  cree_le           timestamptz not null default now(),
  unique (ecole_id, nom),
  -- Les dates, quand elles sont renseignées, se suivent dans l'ordre.
  constraint promotion_dates_ordonnees check (
    (cours_debut       is null or cours_fin         is null or cours_debut       <= cours_fin) and
    (cours_fin         is null or eval_debut        is null or cours_fin         <= eval_debut) and
    (eval_debut        is null or eval_fin          is null or eval_debut        <= eval_fin) and
    (eval_fin          is null or date_deliberation is null or eval_fin          <= date_deliberation) and
    (date_deliberation is null or date_remise       is null or date_deliberation <= date_remise)
  )
);
create index on public.promotions (ecole_id);

-- Catalogue des modules de l'école (le programme).
create table public.modules (
  id           uuid primary key default gen_random_uuid(),
  ecole_id     uuid not null references public.ecoles(id) on delete restrict,
  code         text not null,                         -- PRE, ETH, SB1…
  nom          text not null default '',              -- vide = « intitulé à définir »
  groupe       public.groupe_module not null,
  session_no   smallint check (session_no between 1 and 50),
  heures       smallint not null check (heures > 0),
  coefficient  numeric(4,2) not null default 1 check (coefficient > 0),
  mode         public.mode_enseignement not null default 'presentiel',
  description  text,
  actif        boolean not null default true,
  cree_le      timestamptz not null default now(),
  unique (ecole_id, code),
  unique (ecole_id, session_no),
  constraint module_session check ((groupe = 'seminaire') = (session_no is not null))
);
create index on public.modules (ecole_id);

create table public.module_prerequis (
  module_id uuid not null references public.modules(id) on delete cascade,
  requis_id uuid not null references public.modules(id) on delete cascade,
  primary key (module_id, requis_id),
  check (module_id <> requis_id)
);
create index on public.module_prerequis (requis_id);

-- Un module dans une promotion : enseignant et date d'examen.
create table public.promotion_modules (
  id            uuid primary key default gen_random_uuid(),
  ecole_id      uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  promotion_id  uuid not null references public.promotions(id) on delete cascade,
  module_id     uuid not null references public.modules(id) on delete restrict,
  enseignant_id uuid references public.enseignants(id) on delete set null,
  date_examen   date,
  unique (promotion_id, module_id)
);
create index on public.promotion_modules (ecole_id);
create index on public.promotion_modules (module_id);
create index on public.promotion_modules (enseignant_id);

create table public.seances (
  id                  uuid primary key default gen_random_uuid(),
  ecole_id            uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  promotion_module_id uuid not null references public.promotion_modules(id) on delete cascade,
  ordre               smallint not null check (ordre >= 0),       -- 0, 1, 2… dans le module
  date_seance         date not null,
  creneau             text not null,                              -- « Matin · 9 h »
  mode                public.mode_enseignement not null default 'presentiel',
  unique (promotion_module_id, ordre)
);
create index on public.seances (ecole_id);
create index on public.seances (date_seance);

-- ---------------------------------------------------------------------
-- Admissions
-- ---------------------------------------------------------------------
create table public.candidatures (
  id                      uuid primary key default gen_random_uuid(),
  ecole_id                uuid not null references public.ecoles(id) on delete restrict,
  promotion_id            uuid references public.promotions(id) on delete set null,   -- promotion visée
  prenom                  text not null check (length(trim(prenom)) > 0),
  nom                     text not null check (length(trim(nom)) > 0),
  assemblee_id            uuid references public.assemblees(id) on delete set null,
  date_depot              date not null default current_date,
  recommande_par          text,
  date_nouvelle_naissance date,
  formations_suivies      smallint not null default 0 check (formations_suivies >= 0),
  statut                  public.statut_candidature not null default 'attente',
  decide_par              uuid references public.profils(id) on delete set null,
  decide_le               timestamptz,
  cree_le                 timestamptz not null default now(),
  constraint candidature_nn_passee check (date_nouvelle_naissance is null or date_nouvelle_naissance <= date_depot)
);
create index on public.candidatures (ecole_id, statut);

create table public.candidature_conditions (
  candidature_id uuid not null references public.candidatures(id) on delete cascade,
  condition_id   uuid not null references public.conditions_admission(id) on delete cascade,
  ecole_id       uuid not null references public.ecoles(id) on delete cascade,   -- rempli automatiquement
  remplie        boolean not null default false,
  verifie_par    uuid references public.profils(id) on delete set null,
  verifie_le     timestamptz not null default now(),
  primary key (candidature_id, condition_id)
);
create index on public.candidature_conditions (condition_id);
create index on public.candidature_conditions (ecole_id);

create table public.etudiants (
  id             uuid primary key default gen_random_uuid(),
  ecole_id       uuid not null references public.ecoles(id) on delete restrict,
  user_id        uuid unique references public.profils(id) on delete set null,
  candidature_id uuid unique references public.candidatures(id) on delete set null,
  prenom         text not null check (length(trim(prenom)) > 0),
  nom            text not null check (length(trim(nom)) > 0),
  assemblee_id   uuid references public.assemblees(id) on delete set null,
  cree_le        timestamptz not null default now()
);
create index on public.etudiants (ecole_id);

create table public.inscriptions (
  id           uuid primary key default gen_random_uuid(),
  ecole_id     uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  promotion_id uuid not null references public.promotions(id) on delete restrict,
  etudiant_id  uuid not null references public.etudiants(id) on delete restrict,
  statut       public.statut_inscription not null default 'inscrit',
  inscrit_le   timestamptz not null default now(),
  unique (promotion_id, etudiant_id)
);
create index on public.inscriptions (ecole_id);
create index on public.inscriptions (etudiant_id);

-- ---------------------------------------------------------------------
-- Suivi : présences et notes
-- ---------------------------------------------------------------------
create table public.presences (
  seance_id      uuid not null references public.seances(id) on delete cascade,
  inscription_id uuid not null references public.inscriptions(id) on delete cascade,
  ecole_id       uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  statut         public.statut_presence not null,
  saisi_par      uuid references public.profils(id) on delete set null,
  saisi_le       timestamptz not null default now(),
  primary key (seance_id, inscription_id)
);
create index on public.presences (inscription_id);
create index on public.presences (ecole_id);

create table public.criteres_diction (
  id        uuid primary key default gen_random_uuid(),
  ecole_id  uuid not null references public.ecoles(id) on delete cascade,
  libelle   text not null,
  bareme    numeric(4,2) not null default 5 check (bareme > 0),
  ordre     smallint not null default 0,
  actif     boolean not null default true
);
create index on public.criteres_diction (ecole_id);

-- Moyenne d'un module = (écrit + diction) ÷ 2
create table public.notes (
  id                  uuid primary key default gen_random_uuid(),
  ecole_id            uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  promotion_module_id uuid not null references public.promotion_modules(id) on delete cascade,
  inscription_id      uuid not null references public.inscriptions(id) on delete cascade,
  ecrit               numeric(4,2) check (ecrit between 0 and 20),
  diction             numeric(4,2) check (diction between 0 and 20),
  moyenne             numeric(5,3) generated always as ((ecrit + diction) / 2) stored,
  saisi_par           uuid references public.profils(id) on delete set null,
  modifie_le          timestamptz not null default now(),
  unique (promotion_module_id, inscription_id)
);
create index on public.notes (inscription_id);
create index on public.notes (ecole_id);

-- Détail de la grille de diction (la note de diction est recalculée automatiquement).
create table public.notes_diction (
  note_id    uuid not null references public.notes(id) on delete cascade,
  critere_id uuid not null references public.criteres_diction(id) on delete restrict,
  ecole_id   uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  valeur     numeric(4,2) not null check (valeur >= 0),
  primary key (note_id, critere_id)
);
create index on public.notes_diction (critere_id);

-- ---------------------------------------------------------------------
-- Délibération et certificats
-- ---------------------------------------------------------------------
create table public.resultats (
  id             uuid primary key default gen_random_uuid(),
  ecole_id       uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  inscription_id uuid not null unique references public.inscriptions(id) on delete cascade,
  moyenne        numeric(5,2) not null check (moyenne between 0 and 20),
  decision       public.decision_jury not null,
  mention        text,
  delibere_le    timestamptz not null default now(),
  delibere_par   uuid references public.profils(id) on delete set null,
  publie_le      timestamptz            -- null = pas encore visible par l'étudiant
);
create index on public.resultats (ecole_id);

create table public.certificats (
  id             uuid primary key default gen_random_uuid(),
  ecole_id       uuid not null references public.ecoles(id) on delete restrict,   -- rempli automatiquement
  inscription_id uuid not null unique references public.inscriptions(id) on delete restrict,
  numero         text not null unique,
  emis_le        date not null default current_date,
  emis_par       uuid references public.profils(id) on delete set null
);

-- ---------------------------------------------------------------------
-- Journal des modifications (qui a changé quoi, et quand)
-- ---------------------------------------------------------------------
create table public.journal_audit (
  id          bigint generated always as identity primary key,
  ecole_id    uuid,                   -- école concernée (pour que la direction lise son journal)
  table_nom   text not null,
  operation   text not null,
  ligne       jsonb,                  -- clé de la ligne
  ancien      jsonb,
  nouveau     jsonb,
  user_id     uuid,
  le          timestamptz not null default now()
);
create index on public.journal_audit (ecole_id, le desc);
create index on public.journal_audit (table_nom, le desc);

-- ===== 20261219060100_regles_et_fonctions.sql =====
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

-- ===== 20261219060200_securite.sql =====
-- =====================================================================
-- École des Prédicateurs · Migration 3/3 : sécurité des accès par rôle
-- Chaque table est fermée par défaut (Row Level Security), puis ouverte
-- seulement à qui en a besoin :
--   Direction    : tout son école
--   Secrétariat  : admissions, étudiants, planning, présences (pas les notes)
--   Enseignant   : ses modules (présences et notes de ses étudiants)
--   Étudiant     : son parcours, ses notes, ses résultats une fois publiés
--   Coordonnateur: uniquement des totaux, par la fonction statistiques_perimetre()
-- Les visiteurs non connectés (rôle anon) ne voient rien.
-- =====================================================================

do $$
declare t text;
begin
  foreach t in array array['entites_eglise','assemblees','ecoles','profils','roles_utilisateurs','enseignants',
    'conditions_admission','promotions','modules','module_prerequis','promotion_modules','seances','candidatures',
    'candidature_conditions','etudiants','inscriptions','presences','criteres_diction','notes','notes_diction',
    'resultats','certificats','journal_audit']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;

-- Raccourcis lisibles pour les listes de rôles
-- D = direction, S = secrétariat, E = enseignant, T = étudiant
-- (les politiques appellent app.mes_ecoles() une seule fois par requête grâce au « select »)

-- ---------- Organisation ----------
create policy lecture on public.entites_eglise for select to authenticated using (true);

create policy lecture on public.assemblees for select to authenticated using (true);
create policy ecriture_direction on public.assemblees for all to authenticated
  using (district_id in (select district_id from public.ecoles where id in (select app.mes_ecoles('{direction}'))))
  with check (district_id in (select district_id from public.ecoles where id in (select app.mes_ecoles('{direction}'))));

create policy lecture on public.ecoles for select to authenticated
  using (id in (select app.mes_ecoles_tous_roles()));
create policy modification_direction on public.ecoles for update to authenticated
  using (id in (select app.mes_ecoles('{direction}')))
  with check (id in (select app.mes_ecoles('{direction}')));

-- ---------- Comptes ----------
create policy mon_profil on public.profils for select to authenticated using (id = (select auth.uid()));
create policy modifier_mon_profil on public.profils for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy mes_roles on public.roles_utilisateurs for select to authenticated
  using (user_id = (select auth.uid()) or ecole_id in (select app.mes_ecoles('{direction}')));
-- La direction donne les rôles secrétariat, enseignant et étudiant dans son école.
-- Les rôles direction et coordonnateur se donnent par l'administrateur (tableau de bord Supabase).
create policy direction_attribue on public.roles_utilisateurs for insert to authenticated
  with check (ecole_id in (select app.mes_ecoles('{direction}')) and role in ('secretariat','enseignant','etudiant'));
create policy direction_retire on public.roles_utilisateurs for delete to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')) and role in ('secretariat','enseignant','etudiant'));

-- ---------- Tables de l'école lisibles par tous ses membres ----------
create policy lecture on public.enseignants for select to authenticated
  using (ecole_id in (select app.mes_ecoles_tous_roles()));
create policy ecriture_direction on public.enseignants for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check (ecole_id in (select app.mes_ecoles('{direction}')));

create policy lecture on public.promotions for select to authenticated
  using (ecole_id in (select app.mes_ecoles_tous_roles()));
create policy ecriture_direction on public.promotions for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check (ecole_id in (select app.mes_ecoles('{direction}')));

create policy lecture on public.modules for select to authenticated
  using (ecole_id in (select app.mes_ecoles_tous_roles()));
create policy ecriture_direction on public.modules for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check (ecole_id in (select app.mes_ecoles('{direction}')));

create policy lecture on public.module_prerequis for select to authenticated
  using (exists (select 1 from public.modules m where m.id = module_id));
create policy ecriture_direction on public.module_prerequis for all to authenticated
  using (exists (select 1 from public.modules m where m.id = module_id and m.ecole_id in (select app.mes_ecoles('{direction}'))))
  with check (exists (select 1 from public.modules m where m.id = module_id and m.ecole_id in (select app.mes_ecoles('{direction}'))));

create policy lecture on public.promotion_modules for select to authenticated
  using (ecole_id in (select app.mes_ecoles_tous_roles()));
create policy ajout_direction on public.promotion_modules for insert to authenticated
  with check ((select ecole_id from public.promotions p where p.id = promotion_id) in (select app.mes_ecoles('{direction}')));
create policy modification_personnel on public.promotion_modules for update to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')))
  with check ((select ecole_id from public.promotions p where p.id = promotion_id) in (select app.mes_ecoles('{direction,secretariat}')));
create policy suppression_direction on public.promotion_modules for delete to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')));

create policy lecture on public.seances for select to authenticated
  using (ecole_id in (select app.mes_ecoles_tous_roles()));
create policy ecriture_personnel on public.seances for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')))
  with check ((select ecole_id from public.promotion_modules pm where pm.id = promotion_module_id) in (select app.mes_ecoles('{direction,secretariat}')));

create policy lecture on public.criteres_diction for select to authenticated
  using (ecole_id in (select app.mes_ecoles_tous_roles()));
create policy ecriture_direction on public.criteres_diction for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check (ecole_id in (select app.mes_ecoles('{direction}')));

-- ---------- Admissions : direction et secrétariat ----------
create policy lecture_personnel on public.conditions_admission for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')));
create policy ecriture_direction on public.conditions_admission for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check (ecole_id in (select app.mes_ecoles('{direction}')));

create policy personnel on public.candidatures for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')));
create policy ajout_personnel on public.candidatures for insert to authenticated
  with check (ecole_id in (select app.mes_ecoles('{direction,secretariat}')) and statut = 'attente');
-- Le secrétariat met à jour un dossier ; seule la direction décide (admis / refusé).
create policy modification_personnel on public.candidatures for update to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')))
  with check (ecole_id in (select app.mes_ecoles('{direction}'))
              or (ecole_id in (select app.mes_ecoles('{secretariat}')) and statut = 'attente'));
create policy suppression_direction on public.candidatures for delete to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')));

create policy personnel on public.candidature_conditions for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')));
create policy ecriture_personnel on public.candidature_conditions for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')))
  with check ((select ecole_id from public.candidatures c where c.id = candidature_id) in (select app.mes_ecoles('{direction,secretariat}')));

-- ---------- Étudiants et inscriptions ----------
create policy lecture_equipe on public.etudiants for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat,enseignant}')) or user_id = (select auth.uid()));
create policy ecriture_personnel on public.etudiants for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')))
  with check (ecole_id in (select app.mes_ecoles('{direction,secretariat}')));

create policy lecture_equipe on public.inscriptions for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat,enseignant}')) or id in (select app.mes_inscriptions()));
create policy ecriture_personnel on public.inscriptions for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')))
  with check ((select ecole_id from public.promotions p where p.id = promotion_id) in (select app.mes_ecoles('{direction,secretariat}')));

-- ---------- Présences ----------
create policy lecture on public.presences for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}'))
         or seance_id in (select app.mes_seances())
         or inscription_id in (select app.mes_inscriptions()));
create policy ajout on public.presences for insert to authenticated
  with check ((select ecole_id from public.seances s where s.id = seance_id) in (select app.mes_ecoles('{direction,secretariat}'))
              or seance_id in (select app.mes_seances()));
create policy modification on public.presences for update to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')) or seance_id in (select app.mes_seances()))
  with check (ecole_id in (select app.mes_ecoles('{direction,secretariat}')) or seance_id in (select app.mes_seances()));
create policy suppression on public.presences for delete to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction,secretariat}')));

-- ---------- Notes ----------
create policy lecture on public.notes for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}'))
         or promotion_module_id in (select app.mes_promotion_modules())
         or inscription_id in (select app.mes_inscriptions()));
create policy ajout on public.notes for insert to authenticated
  with check ((select ecole_id from public.promotion_modules pm where pm.id = promotion_module_id) in (select app.mes_ecoles('{direction}'))
              or promotion_module_id in (select app.mes_promotion_modules()));
create policy modification on public.notes for update to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')) or promotion_module_id in (select app.mes_promotion_modules()))
  with check (ecole_id in (select app.mes_ecoles('{direction}')) or promotion_module_id in (select app.mes_promotion_modules()));
create policy suppression on public.notes for delete to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')));

-- La grille suit les droits de la note à laquelle elle appartient.
create policy lecture on public.notes_diction for select to authenticated
  using (exists (select 1 from public.notes n where n.id = note_id));
create policy ecriture on public.notes_diction for all to authenticated
  using (exists (select 1 from public.notes n where n.id = note_id
                 and (n.ecole_id in (select app.mes_ecoles('{direction}')) or n.promotion_module_id in (select app.mes_promotion_modules()))))
  with check (exists (select 1 from public.notes n where n.id = note_id
                 and (n.ecole_id in (select app.mes_ecoles('{direction}')) or n.promotion_module_id in (select app.mes_promotion_modules()))));

-- ---------- Délibération et certificats : direction ; l'étudiant voit les siens une fois publiés ----------
create policy lecture on public.resultats for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}'))
         or (publie_le is not null and inscription_id in (select app.mes_inscriptions())));
create policy ecriture_direction on public.resultats for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check ((select ecole_id from public.inscriptions i where i.id = inscription_id) in (select app.mes_ecoles('{direction}')));

create policy lecture on public.certificats for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')) or inscription_id in (select app.mes_inscriptions()));
create policy ecriture_direction on public.certificats for all to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')))
  with check ((select ecole_id from public.inscriptions i where i.id = inscription_id) in (select app.mes_ecoles('{direction}')));

-- ---------- Journal : lecture seule pour la direction, personne ne peut le modifier ----------
create policy lecture_direction on public.journal_audit for select to authenticated
  using (ecole_id in (select app.mes_ecoles('{direction}')));
revoke insert, update, delete on public.journal_audit from authenticated;


-- ===== 20261227150000_districts_et_comptes_prevus.sql =====
-- =====================================================================
-- École des Prédicateurs · Migration 4 : passer d'un district à l'autre, comptes prévus
-- - mes_ecoles() : écoles accessibles à l'utilisateur connecté (sélecteur de district)
-- - comptes_prevus : l'administrateur inscrit une adresse, son rôle et sa fiche ; à la création
--   du compte (Authentication > Users), le rôle est donné et la fiche reliée automatiquement.
-- =====================================================================
create or replace function public.mes_ecoles()
returns jsonb language sql stable security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'ecole_id', ec.id, 'ecole', ec.nom, 'district', d.nom, 'pays', p.nom,
           'promotion_id', (select pr.id from public.promotions pr where pr.ecole_id = ec.id
                            order by (pr.statut = 'en_cours') desc, pr.cours_debut desc nulls last, pr.cree_le desc limit 1))
         order by (d.nom = 'District de l''Estuaire') desc, d.nom), '[]')
  from public.ecoles ec
  join public.entites_eglise d on d.id = ec.district_id
  left join public.entites_eglise p on p.id = d.parent_id
  where ec.id in (select app.mes_ecoles_tous_roles())
$$;
grant execute on function public.mes_ecoles() to authenticated;
revoke execute on function public.mes_ecoles() from anon, public;

create table public.comptes_prevus (
  email         text primary key check (email = lower(email)),
  role          public.role_app not null,
  ecole_id      uuid references public.ecoles(id) on delete cascade,
  entite_id     uuid references public.entites_eglise(id) on delete cascade,
  enseignant_id uuid references public.enseignants(id) on delete cascade,
  etudiant_id   uuid references public.etudiants(id) on delete cascade,
  prenom        text not null default '',
  nom           text not null default '',
  note          text,
  cree_le       timestamptz not null default now()
);
alter table public.comptes_prevus enable row level security;
revoke all on public.comptes_prevus from anon, authenticated;

create or replace function app.appliquer_compte_prevu(p_user uuid, p_email text)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.comptes_prevus;
begin
  select * into c from public.comptes_prevus where email = lower(p_email);
  if c.email is null then return; end if;
  update public.profils set prenom = case when prenom = '' then c.prenom else prenom end,
                            nom = case when nom = '' then c.nom else nom end where id = p_user;
  insert into public.roles_utilisateurs (user_id, role, ecole_id, entite_id)
  values (p_user, c.role, case when c.role = 'coordonnateur' then null else c.ecole_id end,
          case when c.role = 'coordonnateur' then c.entite_id end)
  on conflict do nothing;
  if c.enseignant_id is not null then update public.enseignants set user_id = p_user where id = c.enseignant_id; end if;
  if c.etudiant_id is not null then update public.etudiants set user_id = p_user where id = c.etudiant_id; end if;
end $$;

create or replace function app.tg_nouveau_compte() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profils (id, prenom, nom)
  values (new.id, coalesce(new.raw_user_meta_data->>'prenom', ''), coalesce(new.raw_user_meta_data->>'nom', ''))
  on conflict (id) do nothing;
  perform app.appliquer_compte_prevu(new.id, new.email);
  return new;
end $$;
revoke execute on function app.appliquer_compte_prevu(uuid, text) from authenticated, public;
