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

