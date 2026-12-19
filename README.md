# École des Prédicateurs · Life World Mission

Application web installable (PWA) de gestion de l'École des Prédicateurs du district de l'Estuaire :
admissions, programme, promotion et calendrier, présences, évaluations, délibération et certificats.

> **Deux modes.** Tant que `js/config.js` est vide, l'application reste une **démonstration** :
> données fictives, qui reviennent à leur état de départ à chaque réouverture.
> Une fois `js/config.js` rempli avec l'adresse du projet Supabase, elle demande de **se connecter**
> et enregistre tout dans la base de données (voir « Base de données » plus bas).

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `index.html` | L'application (une seule page, sans serveur) |
| `js/config.js` | Adresse et clé publique de la base (vide = démonstration) |
| `js/db.js` | Connexion, chargement et enregistrement des données dans la base |
| `js/vendor/` | Bibliothèque officielle Supabase (licence MIT), copiée ici pour marcher hors ligne |
| `supabase/migrations/` | Création de la base : tables, règles, droits d'accès (3 fichiers à exécuter dans l'ordre) |
| `supabase/seed.sql` | Données fictives de démonstration, pour une base de **test** uniquement |
| `supabase/tests/` | Tests automatiques des règles et des accès, données de charge |
| `tests/charge-5000.js` | Test de charge à 5 000 utilisateurs simultanés sur la vraie base (outil k6) |
| `manifest.webmanifest` | Nom, icônes et couleurs pour l'installation sur smartphone |
| `sw.js` | Service worker : fonctionnement hors ligne |
| `logo.png`, `favicon.png` | Logo de Life World Mission |
| `icons/` | Icônes de l'application (192 et 512 px, versions adaptatives Android) |

## Publication sur GitHub Pages

1. Créer un dépôt sur GitHub (par exemple `ecole-des-predicateurs`) et y déposer tous ces fichiers à la racine.
2. Dans le dépôt : **Settings** › **Pages** › *Build and deployment* › *Source* : **Deploy from a branch**,
   branche **main**, dossier **/ (root)**, puis **Save**.
3. Après une ou deux minutes, l'adresse apparaît en haut de la même page, sous la forme
   `https://<compte>.github.io/ecole-des-predicateurs/`.

Avec un compte GitHub gratuit, le dépôt doit être **public** pour utiliser GitHub Pages : tout le monde peut voir le code et le site.

## Installation sur Android

1. Ouvrir l'adresse GitHub Pages dans **Chrome**.
2. Attendre le chargement complet, puis toucher le menu **⋮** en haut à droite.
3. Choisir **Installer l'application** (ou **Ajouter à l'écran d'accueil**), puis confirmer.
4. L'icône « Prédicateurs » apparaît sur l'écran d'accueil. L'application s'ouvre en plein écran,
   comme une application classique, et fonctionne aussi sans connexion après la première ouverture.

Sur iPhone : ouvrir l'adresse dans **Safari**, toucher **Partager**, puis **Sur l'écran d'accueil**.

## Base de données

La base est un PostgreSQL hébergé chez **Supabase** (offre Pro). Elle contient l'organisation de l'Église
(bureau, zone, pays, district), les écoles, assemblées, enseignants, promotions, modules, séances, candidatures,
étudiants, présences, notes (avec la grille de diction), résultats, certificats et un journal des modifications.

**Sécurité.** Chaque table est fermée par défaut et ne s'ouvre qu'au bon rôle : la direction voit son école,
l'enseignant ses modules, l'étudiant ses propres notes (et ses résultats une fois publiés), les coordonnateurs
seulement des totaux. Une école ne voit jamais les données d'une autre. Les notes se verrouillent après publication.

**Mise en service (une seule fois).**
1. Créer le projet sur supabase.com (région Europe). L'offre gratuite suffit pour démarrer (voir plus bas).
2. *SQL Editor* : coller et exécuter `supabase/installation.sql` (les 3 migrations réunies).
3. *SQL Editor* : coller et exécuter `supabase/initialisation_ecole.sql` (district de l'Estuaire, école, programme,
   conditions d'admission, grille de diction, Promotion 2026), puis ajouter assemblées et enseignants.
4. *Authentication > Providers > Email* : désactiver « Allow new users to sign up » (les comptes sont créés par l'administrateur).
5. *Authentication > Users > Invite user* pour chaque personne, puis une ligne dans `roles_utilisateurs`
   (rôle `direction`, `secretariat`, `enseignant` ou `etudiant`, et l'école). Pour un enseignant ou un étudiant,
   renseigner aussi `user_id` sur sa fiche dans `enseignants` ou `etudiants`.
6. *Project Settings > API* : copier l'adresse et la clé publique (anon / publishable) dans `js/config.js`.
   **Jamais** la clé `service_role` / `secret`.
7. Changer `VERSION` dans `sw.js` pour que les téléphones prennent la nouvelle version.

**Tenue à 5 000 connexions.** L'application charge tout un écran en **un seul appel** (fonction `etat_ecole`),
et Supabase fait passer toutes les requêtes par un *pool* de connexions : 5 000 personnes connectées n'occupent
que quelques dizaines de connexions réelles à la base. Avant une journée où tout le monde se connecte en même
temps, lancer `tests/charge-5000.js` et, si besoin, passer la taille de calcul de *Small* à *Medium* dans Supabase.

**Offre gratuite (pour démarrer).** Elle fait tourner la même base, sans rien changer au code. Limites :
500 Mo de données (largement assez pour l'école), le projet se met en pause après une semaine sans activité
(on le réactive d'un clic dans le tableau de bord Supabase), et **aucune sauvegarde automatique** : lancer
`outils/sauvegarde.ps1` chaque semaine. Elle sert à tester avec quelques utilisateurs ; pour ouvrir aux 5 000,
passer à une offre payante (Supabase Pro, ou l'hébergeur choisi), la base restant la même.

**Sauvegardes.** L'offre Pro garde une sauvegarde par jour pendant 7 jours. Pour une copie hors de Supabase,
exporter la base une fois par semaine (*Database > Backups* ou `pg_dump`) et la ranger sur un autre support.

**Tests en local.** Sur un PostgreSQL 15 ou plus : `supabase/tests/00_stub_supabase.sql`, les 3 migrations,
`supabase/seed.sql`, puis `supabase/tests/10_tests_acces.sql` (40 vérifications des règles et des droits).

## Mettre à jour l'application

1. Remplacer les fichiers modifiés dans le dépôt.
2. Dans `sw.js`, changer la ligne `const VERSION = 'v1';` (par exemple en `'v2'`).
3. Les téléphones récupèrent la nouvelle version à la prochaine ouverture avec connexion
   (parfois après une deuxième ouverture).
