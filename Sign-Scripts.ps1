<#
================================================================================
 FICHE DE CONFORMITÉ / COMPLIANCE HEADER
================================================================================
 Nom                 : Sign-Scripts.ps1
 Objet               : Signature Authenticode (avec horodatage RFC 3161) des
                       livrables PowerShell et de l'exécutable généré.
 Version             : 1.0.0
 Auteur              : [À COMPLÉTER]
 Classification      : Interne
 Cadre réglementaire : CSSF / DORA — intégrité et traçabilité du code exécuté
 Dépendances         : Certificat de signature de code (PKI interne), présent
                       dans le magasin Cert:\CurrentUser\My (ou \LocalMachine\My)
================================================================================

.SYNOPSIS
    Signe les scripts .ps1 (et l'exe optionnel) avec un certificat de
    signature de code, en y apposant un horodatage.

.DESCRIPTION
    - Sélectionne le certificat par empreinte (-Thumbprint) ou prend le premier
      certificat de signature de code disponible.
    - Applique Set-AuthenticodeSignature avec SHA256 et horodatage.
    - L'horodatage permet à la signature de rester valide après expiration du
      certificat.

    En environnement bancaire, utilisez de préférence le serveur d'horodatage
    (TSA) interne de votre PKI plutôt qu'un service public.

.PARAMETER Path
    Fichiers à signer. Défaut : les livrables du projet présents dans le dossier.

.PARAMETER Thumbprint
    Empreinte du certificat de signature de code à utiliser. Si omis, le premier
    certificat de signature de code du magasin personnel est utilisé.

.PARAMETER TimeStampServer
    URL du serveur d'horodatage RFC 3161. Remplacez par votre TSA interne.

.EXAMPLE
    # Lister les certificats de signature de code disponibles
    Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
        Select-Object Subject, Thumbprint, NotAfter

.EXAMPLE
    .\Sign-Scripts.ps1 -Thumbprint 'A1B2C3...' `
        -TimeStampServer 'http://tsa.interne.banque.lu'

.NOTES
    Pour exiger l'exécution de scripts signés uniquement :
        Set-ExecutionPolicy -Scope LocalMachine -ExecutionPolicy AllSigned
    (à piloter idéalement par GPO / Intune au niveau de l'établissement).
#>

[CmdletBinding()]
param(
    [string[]]$Path = @(
        'New-IsoGui.ps1',
        'New-IsoFile.ps1',
        'Build-Exe.ps1',
        'New-IsoGui.exe'
    ),
    [string]$Thumbprint,
    [string]$TimeStampServer = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'

Write-Host "=== Signature des livrables ===" -ForegroundColor Cyan

# --- Sélection du certificat ---------------------------------------------
if ($Thumbprint) {
    $cert = Get-ChildItem -Path "Cert:\CurrentUser\My\$Thumbprint" -ErrorAction SilentlyContinue
    if (-not $cert) {
        $cert = Get-ChildItem -Path "Cert:\LocalMachine\My\$Thumbprint" -ErrorAction SilentlyContinue
    }
    if (-not $cert) { throw "Certificat introuvable pour l'empreinte : $Thumbprint" }
}
else {
    $cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert |
        Sort-Object NotAfter -Descending | Select-Object -First 1
    if (-not $cert) {
        throw "Aucun certificat de signature de code dans Cert:\CurrentUser\My. " +
              "Précisez -Thumbprint ou importez un certificat de votre PKI."
    }
}

Write-Host ("Certificat : {0}" -f $cert.Subject) -ForegroundColor Gray
Write-Host ("Empreinte  : {0}" -f $cert.Thumbprint) -ForegroundColor Gray
Write-Host ("Expiration : {0:yyyy-MM-dd}" -f $cert.NotAfter) -ForegroundColor Gray
Write-Host ""

# --- Signature -----------------------------------------------------------
$base = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

foreach ($p in $Path) {
    $full = if ([System.IO.Path]::IsPathRooted($p)) { $p } else { Join-Path $base $p }

    if (-not (Test-Path -LiteralPath $full)) {
        Write-Warning "Ignoré (absent) : $p"
        continue
    }

    try {
        $res = Set-AuthenticodeSignature -FilePath $full -Certificate $cert `
            -HashAlgorithm SHA256 -TimestampServer $TimeStampServer

        $color = if ($res.Status -eq 'Valid') { 'Green' } else { 'Yellow' }
        Write-Host ("{0,-20} : {1}" -f $p, $res.Status) -ForegroundColor $color
        if ($res.Status -ne 'Valid') {
            Write-Host ("   -> {0}" -f $res.StatusMessage) -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host ("{0,-20} : ERREUR - {1}" -f $p, $_.Exception.Message) -ForegroundColor Red
    }
}

Write-Host ""
Write-Host "Terminé. Vérifiez avec : Get-AuthenticodeSignature <fichier>" -ForegroundColor Cyan
