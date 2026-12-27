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
