# Sauvegarde de la base de l'École des Prédicateurs (Windows, PowerShell).
# L'offre gratuite de Supabase ne fait AUCUNE sauvegarde : lancez ce script au moins une fois par semaine.
#
# Avant la première fois :
#   1. Installer les outils PostgreSQL (version 17) : https://www.postgresql.org/download/windows/
#      (cocher seulement « Command Line Tools » suffit).
#   2. Supabase > bouton « Connect » > « Session pooler » : copier l'adresse de connexion (URI)
#      et remplacer [YOUR-PASSWORD] par le mot de passe de la base.
#
# Utilisation :
#   .\outils\sauvegarde.ps1 -Adresse "postgresql://postgres.xxxx:MOTDEPASSE@aws-0-eu-west-3.pooler.supabase.com:5432/postgres"
#
# Le fichier contient des données personnelles : le garder sur votre ordinateur ou un disque externe,
# JAMAIS dans le dépôt GitHub (il est public).
param(
  [Parameter(Mandatory = $true)][string]$Adresse,
  [string]$Dossier = "$env:USERPROFILE\Documents\Sauvegardes École des Prédicateurs"
)
$pgdump = Get-Command pg_dump -ErrorAction SilentlyContinue
if (-not $pgdump) {
  $pgdump = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin\pg_dump.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
}
if (-not $pgdump) { Write-Error "pg_dump introuvable : installez d'abord les outils PostgreSQL (voir en haut du script)."; exit 1 }
New-Item -ItemType Directory -Force -Path $Dossier | Out-Null
$fichier = Join-Path $Dossier ("ecole-predicateurs_" + (Get-Date -Format 'yyyy-MM-dd_HHmm') + ".dump")
& $pgdump.Source --dbname=$Adresse --format=custom --no-owner --no-privileges --schema=public --schema=app --file=$fichier
if ($LASTEXITCODE -ne 0) { Write-Error "La sauvegarde a échoué."; exit 1 }
Write-Host "Sauvegarde enregistrée : $fichier"
# Garder les 12 dernières sauvegardes (environ 3 mois à raison d'une par semaine)
Get-ChildItem $Dossier -Filter 'ecole-predicateurs_*.dump' | Sort-Object Name -Descending | Select-Object -Skip 12 | Remove-Item
