<#
.SYNOPSIS
    Compile New-IsoGui.ps1 en un exécutable Windows (.exe) via le module PS2EXE.

.DESCRIPTION
    À exécuter SUR UN POSTE WINDOWS (Windows PowerShell 5.1 recommandé).
    - Installe le module PS2EXE s'il est absent (depuis la PowerShell Gallery).
    - Génère New-IsoGui.exe, double-cliquable, sans fenêtre console.

    Si l'accès à la PowerShell Gallery est bloqué (environnement restreint),
    installez PS2EXE hors-ligne : récupérez le module sur un poste connecté
    (Save-Module -Name ps2exe -Path C:\Temp), copiez-le dans un dossier de
    $env:PSModulePath, puis relancez ce script.

.PARAMETER Source
    Chemin du script source. Défaut : New-IsoGui.ps1 à côté de ce fichier.

.PARAMETER Output
    Chemin de l'exécutable à produire. Défaut : New-IsoGui.exe à côté.

.EXAMPLE
    .\Build-Exe.ps1

.NOTES
    IMAPI2 ne nécessite pas de droits administrateur : l'exe n'exige pas
    d'élévation. Ajoutez -requireAdmin à Invoke-ps2exe seulement si besoin.
#>

[CmdletBinding()]
param(
    [string]$Source = (Join-Path $PSScriptRoot 'New-IsoGui.ps1'),
    [string]$Output = (Join-Path $PSScriptRoot 'New-IsoGui.exe')
)

$ErrorActionPreference = 'Stop'

Write-Host "=== Compilation de l'exécutable ISO ===" -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $Source)) {
    throw "Script source introuvable : $Source"
}

# --- Installation du module PS2EXE si nécessaire -------------------------
if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    Write-Host "Module PS2EXE absent. Installation (CurrentUser)…" -ForegroundColor Yellow
    try {
        Install-Module -Name ps2exe -Scope CurrentUser -Force -AllowClobber
    }
    catch {
        throw "Échec de l'installation de PS2EXE. En environnement restreint, " +
              "installez-le hors-ligne (voir l'aide de ce script). Détail : $($_.Exception.Message)"
    }
}

Import-Module ps2exe -Force

# --- Compilation ---------------------------------------------------------
Write-Host "Génération de : $Output" -ForegroundColor Cyan

Invoke-ps2exe `
    -inputFile  $Source `
    -outputFile $Output `
    -noConsole `
    -title   "Createur ISO" `
    -product "New-IsoGui" `
    -description "Creation ISO - fichiers et dossiers - via IMAPI2" `
    -version "1.0.0.0" `
    -company "" `
    -copyright ""

if (Test-Path -LiteralPath $Output) {
    Write-Host "OK : exécutable généré -> $Output" -ForegroundColor Green
} else {
    throw "L'exécutable n'a pas été généré."
}
