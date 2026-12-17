# École des Prédicateurs · Life World Mission

Application web installable (PWA) de gestion de l'École des Prédicateurs du district de l'Estuaire :
admissions, programme, promotion et calendrier, présences, évaluations, délibération et certificats.

> **Maquette.** Les données affichées sont fictives et restent dans la mémoire du navigateur :
> elles reviennent à leur état de départ à chaque réouverture de l'application.

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `index.html` | L'application (une seule page, sans serveur) |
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

## Mettre à jour l'application

1. Remplacer les fichiers modifiés dans le dépôt.
2. Dans `sw.js`, changer la ligne `const VERSION = 'v1';` (par exemple en `'v2'`).
3. Les téléphones récupèrent la nouvelle version à la prochaine ouverture avec connexion
   (parfois après une deuxième ouverture).
