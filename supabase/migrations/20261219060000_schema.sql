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
