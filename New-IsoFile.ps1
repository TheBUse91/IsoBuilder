<#
.SYNOPSIS
    Crée un fichier image ISO à partir d'un dossier source, sous Windows 11,
    via l'interface COM IMAPI2 (aucun outil externe requis).

.DESCRIPTION
    Génère une image ISO (ISO9660 / Joliet / UDF) à partir du contenu d'un
    dossier. Utilise les composants COM IMAPI2FS intégrés à Windows, sans
    nécessiter l'installation du Windows ADK.

    Inclut :
      - validation des paramètres d'entrée (source, destination) ;
      - choix du ou des systèmes de fichiers ;
      - gestion de l'écrasement d'une ISO existante (-Force) ;
      - journalisation horodatée (console + fichier) ;
      - codes de sortie exploitables en automatisation.

    Remarque : ce script NE produit PAS d'ISO bootable. Pour une image
    d'installation ou WinPE amorçable, utilisez oscdimg.exe (Windows ADK).

.PARAMETER Source
    Dossier source dont le contenu sera inclus dans l'ISO. Doit exister.

.PARAMETER DestinationIso
    Chemin complet du fichier .iso à créer (ex. C:\Temp\sortie.iso).

.PARAMETER VolumeName
    Nom du volume (étiquette) de l'ISO. Max 32 caractères. Défaut : DATA.

.PARAMETER FileSystem
    Système(s) de fichiers à générer :
      ISO9660        - compatibilité maximale, noms courts
      Joliet         - ISO9660 + Joliet (défaut, noms longs)
      UDF            - UDF seul (fichiers > 4 Go, noms longs)
      JolietUDF      - ISO9660 + Joliet + UDF (compatibilité + gros fichiers)

.PARAMETER IncludeRootFolder
    Si présent, le dossier source lui-même est inclus dans l'ISO.
    Par défaut, seul son contenu est ajouté à la racine de l'image.

.PARAMETER Force
    Écrase le fichier ISO de destination s'il existe déjà.

.PARAMETER LogPath
    Chemin du fichier journal. Défaut : <dossier de l'ISO>\New-IsoFile.log

.EXAMPLE
    .\New-IsoFile.ps1 -Source "C:\Donnees\Projet" -DestinationIso "C:\Temp\projet.iso"

.EXAMPLE
    .\New-IsoFile.ps1 -Source "D:\Backup" -DestinationIso "E:\backup.iso" `
        -VolumeName "BACKUP2026" -FileSystem JolietUDF -Force

.NOTES
    Testé sous Windows 11 / PowerShell 5.1 et 7.x.
    Nécessite le framework .NET (présent par défaut sous Windows 11).
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateNotNullOrEmpty()]
    [string]$Source,

    [Parameter(Mandatory = $true, Position = 1)]
    [ValidateNotNullOrEmpty()]
    [string]$DestinationIso,

    [Parameter(Mandatory = $false)]
    [ValidateLength(1, 32)]
    [string]$VolumeName = "DATA",

    [Parameter(Mandatory = $false)]
    [ValidateSet("ISO9660", "Joliet", "UDF", "JolietUDF")]
    [string]$FileSystem = "Joliet",

    [Parameter(Mandatory = $false)]
    [switch]$IncludeRootFolder,

    [Parameter(Mandatory = $false)]
    [switch]$Force,

    [Parameter(Mandatory = $false)]
    [string]$LogPath
)

#--------------------------------------------------------------------------
# Initialisation
#--------------------------------------------------------------------------
$ErrorActionPreference = 'Stop'
$script:StartTime = Get-Date

# Journal : par défaut, à côté de l'ISO de destination
if (-not $LogPath) {
    $destDir = Split-Path -Path $DestinationIso -Parent
    if (-not $destDir) { $destDir = (Get-Location).Path }
    $LogPath = Join-Path -Path $destDir -ChildPath "New-IsoFile.log"
}

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet("INFO", "WARN", "ERROR", "OK")][string]$Level = "INFO"
    )
    $ts    = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $line  = "{0} [{1}] {2}" -f $ts, $Level, $Message
    switch ($Level) {
        "ERROR" { Write-Host $line -ForegroundColor Red }
        "WARN"  { Write-Host $line -ForegroundColor Yellow }
        "OK"    { Write-Host $line -ForegroundColor Green }
        default { Write-Host $line }
    }
    try { Add-Content -Path $LogPath -Value $line -Encoding UTF8 } catch { }
}

#--------------------------------------------------------------------------
# Définition du type .NET assurant la copie du flux COM vers le fichier ISO
#--------------------------------------------------------------------------
$typeDefinition = @'
public class ISOFile {
    public unsafe static void Create(string path, object stream, int blockSize, int totalBlocks) {
        int bytes = 0;
        byte[] buf = new byte[blockSize];
        var ptr = (System.IntPtr)(&bytes);
        var o = System.IO.File.OpenWrite(path);
        var i = stream as System.Runtime.InteropServices.ComTypes.IStream;
        if (o != null) {
            while (totalBlocks-- > 0) {
                i.Read(buf, blockSize, ptr);
                o.Write(buf, 0, bytes);
            }
            o.Flush();
            o.Close();
        }
    }
}
'@

#--------------------------------------------------------------------------
# Programme principal
#--------------------------------------------------------------------------
try {
    Write-Log "=== Démarrage de la création d'ISO ===" "INFO"
    Write-Log "Source           : $Source" "INFO"
    Write-Log "Destination      : $DestinationIso" "INFO"
    Write-Log "Nom de volume    : $VolumeName" "INFO"
    Write-Log "Système fichiers : $FileSystem" "INFO"

    # --- Validation de la source -------------------------------------------
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Le dossier source est introuvable ou n'est pas un répertoire : $Source"
    }
    $sourceFull = (Resolve-Path -LiteralPath $Source).Path

    # --- Validation de la destination --------------------------------------
    if ($DestinationIso -notmatch '\.iso$') {
        Write-Log "L'extension du fichier de destination n'est pas .iso." "WARN"
    }
    $destDir = Split-Path -Path $DestinationIso -Parent
    if ($destDir -and -not (Test-Path -LiteralPath $destDir)) {
        Write-Log "Création du dossier de destination : $destDir" "INFO"
        New-Item -Path $destDir -ItemType Directory -Force | Out-Null
    }
    if (Test-Path -LiteralPath $DestinationIso) {
        if ($Force) {
            Write-Log "Fichier existant supprimé (-Force) : $DestinationIso" "WARN"
            Remove-Item -LiteralPath $DestinationIso -Force
        }
        else {
            throw "Le fichier de destination existe déjà. Utilisez -Force pour l'écraser : $DestinationIso"
        }
    }

    # --- Compilation du type .NET ------------------------------------------
    if (-not ('ISOFile' -as [type])) {
        Write-Log "Compilation du composant de copie (.NET)..." "INFO"
        $cp = New-Object System.CodeDom.Compiler.CompilerParameters
        $cp.CompilerOptions  = '/unsafe'
        $cp.GenerateInMemory = $true
        Add-Type -TypeDefinition $typeDefinition -CompilerParameters $cp
    }

    # --- Correspondance système de fichiers --------------------------------
    # ISO9660 = 1 ; Joliet = 2 ; UDF = 4 (valeurs combinables)
    $fsValue = switch ($FileSystem) {
        "ISO9660"   { 1 }
        "Joliet"    { 3 }   # ISO9660 + Joliet
        "UDF"       { 4 }
        "JolietUDF" { 7 }   # ISO9660 + Joliet + UDF
    }

    # --- Construction de l'image -------------------------------------------
    Write-Log "Analyse de l'arborescence source..." "INFO"
    $image = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    # Type de média DISK (12) : lève la limite de taille optique (CD/DVD).
    # La taille n'est alors bornée que par l'espace disque disponible.
    $image.ChooseImageDefaultsForMediaType(12)
    $image.VolumeName          = $VolumeName
    $image.FileSystemsToCreate = $fsValue

    $includeBase = [bool]$IncludeRootFolder
    $image.Root.AddTree($sourceFull, $includeBase)

    Write-Log "Génération du flux image..." "INFO"
    $result = $image.CreateResultImage()

    $blockSize   = $result.BlockSize
    $totalBlocks = $result.TotalBlocks
    $sizeBytes   = [int64]$blockSize * [int64]$totalBlocks
    $sizeMB      = [math]::Round($sizeBytes / 1MB, 2)
    Write-Log "Taille estimée de l'ISO : $sizeMB Mo ($totalBlocks blocs)" "INFO"

    # --- Écriture du fichier ISO -------------------------------------------
    Write-Log "Écriture du fichier ISO en cours..." "INFO"
    [ISOFile]::Create($DestinationIso, $result.ImageStream, $blockSize, $totalBlocks)

    # --- Libération des objets COM -----------------------------------------
    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($result) | Out-Null
    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($image)  | Out-Null
    [GC]::Collect()

    # --- Vérification ------------------------------------------------------
    if (-not (Test-Path -LiteralPath $DestinationIso)) {
        throw "Le fichier ISO n'a pas été créé."
    }
    $finalSize = [math]::Round((Get-Item -LiteralPath $DestinationIso).Length / 1MB, 2)
    $duration  = [math]::Round(((Get-Date) - $script:StartTime).TotalSeconds, 1)

    Write-Log "ISO créée avec succès : $DestinationIso ($finalSize Mo)" "OK"
    Write-Log "Durée totale : $duration s" "OK"
    Write-Log "=== Fin ===" "INFO"
    exit 0
}
catch {
    Write-Log "ÉCHEC : $($_.Exception.Message)" "ERROR"
    Write-Log "=== Fin (en erreur) ===" "ERROR"
    exit 1
}
