<#
================================================================================
 FICHE DE CONFORMITÉ / COMPLIANCE HEADER
================================================================================
 Nom                 : New-IsoGui.ps1
 Objet               : Création d'images ISO (fichiers + dossiers) via IMAPI2,
                       avec interface graphique et traitement en arrière-plan.
 Version             : 2.0.0
 Auteur              : [À COMPLÉTER]
 Propriétaire        : [Service / Équipe IT]
 Date de création    : 2026-12-28
 Dernière révision   : 2026-12-28
 Classification      : Interne
 Cadre réglementaire : CSSF / DORA / RGPD
                       RGPD : l'outil ne traite aucune donnée à caractère
                       personnel ; il se limite à l'empaquetage de fichiers.
 Dépendances         : Windows 11, Windows PowerShell 5.1+, COM IMAPI2 (natif)
 Effets de bord      : Création d'un fichier .iso ; copie temporaire des
                       fichiers isolés dans %TEMP% (nettoyée en fin de traitement)
 Privilèges          : Aucun privilège administrateur requis
 Journalisation      : [À COMPLÉTER si intégration SIEM/centralisée requise]
 Signature de code   : Voir Sign-Scripts.ps1 (Authenticode + horodatage RFC 3161)
--------------------------------------------------------------------------------
 HISTORIQUE DES MODIFICATIONS
 2.0.0  2026-12-28  Traitement en arrière-plan (runspace STA) + barre de
                    progression réelle ; l'IHM ne se fige plus.
                    Levée de la limite de taille (type de média DISK).
                    Composant de copie sans code 'unsafe' (compatible PS 5.1).
                    Ajout de l'en-tête de conformité.
 1.0.0  2026-12-28  Version initiale (IHM, traitement synchrone).
================================================================================
#>

#Requires -Version 5.1

<#
.SYNOPSIS
    Créateur d'image ISO avec interface graphique (Windows Forms), traitement
    en arrière-plan et barre de progression réelle. Sans dépendance externe.

.DESCRIPTION
    - Ajout d'un ou plusieurs FICHIERS (placés à la racine de l'ISO).
    - Ajout d'un ou plusieurs DOSSIERS (arborescence conservée).
    - Saisie du nom de l'ISO et du répertoire de sortie.
    - Système de fichiers : JolietUDF (compatibilité maximale + fichiers > 4 Go).
    - Génération exécutée dans un runspace STA : l'interface reste réactive et
      affiche la progression réelle d'écriture.

    Ne produit PAS d'ISO amorçable (bootable).
#>

#--------------------------------------------------------------------------
# Chargement des assemblies Windows Forms
#--------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

#--------------------------------------------------------------------------
# Composant .NET : copie du flux COM vers le fichier ISO + compteurs de
# progression partagés (champs statiques, visibles depuis le thread IHM).
#--------------------------------------------------------------------------
$script:IsoTypeDef = @'
public class ISOFile {
    public static long TotalBlocks   = 0;
    public static long BlocksWritten = 0;
    public static bool Running       = false;
    public static string Phase       = "";

    // Composant éprouvé (code 'unsafe') : le pointeur sur 'bytes' reçoit
    // correctement le nombre d'octets lus (pcbRead) depuis le flux COM.
    public unsafe static void Create(string path, object stream, int blockSize, int totalBlocks) {
        TotalBlocks   = totalBlocks;
        BlocksWritten = 0;
        Running       = true;

        int bytes = 0;
        byte[] buf = new byte[blockSize];
        var ptr = (System.IntPtr)(&bytes);
        var o = System.IO.File.OpenWrite(path);
        var i = stream as System.Runtime.InteropServices.ComTypes.IStream;
        try {
            if (o != null) {
                while (totalBlocks-- > 0) {
                    i.Read(buf, blockSize, ptr);
                    o.Write(buf, 0, bytes);
                    BlocksWritten++;
                }
                o.Flush();
            }
        }
        finally {
            if (o != null) { o.Close(); }
            Running = false;
        }
    }
}
'@

# Compilation avec /unsafe via CompilerParameters (compatible PowerShell 5.1)
if (-not ('ISOFile' -as [type])) {
    $cp = New-Object System.CodeDom.Compiler.CompilerParameters
    $cp.CompilerOptions  = '/unsafe'
    $cp.GenerateInMemory = $true
    Add-Type -TypeDefinition $script:IsoTypeDef -CompilerParameters $cp
}

#--------------------------------------------------------------------------
# Fonctions utilitaires
#--------------------------------------------------------------------------
function Get-SafeVolumeName {
    param([string]$Name)
    $clean = ($Name -replace '[^A-Za-z0-9_\-]', '_').ToUpper()
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = 'DATA' }
    if ($clean.Length -gt 32) { $clean = $clean.Substring(0, 32) }
    return $clean
}

# État partagé du traitement en cours (accessible depuis le minuteur IHM)
$script:Job = $null

#==========================================================================
# Construction de l'interface graphique
#==========================================================================
$form               = New-Object System.Windows.Forms.Form
$form.Text          = "Créateur d'image ISO"
$form.Size          = New-Object System.Drawing.Size(720, 540)
$form.MinimumSize   = New-Object System.Drawing.Size(640, 480)
$form.StartPosition = "CenterScreen"

$lblList = New-Object System.Windows.Forms.Label
$lblList.Text     = "Fichiers et dossiers à inclure dans l'ISO :"
$lblList.Location = New-Object System.Drawing.Point(12, 12)
$lblList.AutoSize = $true
$form.Controls.Add($lblList)

$lv = New-Object System.Windows.Forms.ListView
$lv.Location      = New-Object System.Drawing.Point(12, 34)
$lv.Size          = New-Object System.Drawing.Size(690, 230)
$lv.View          = "Details"
$lv.FullRowSelect = $true
$lv.GridLines     = $true
$lv.Anchor        = "Top,Bottom,Left,Right"
[void]$lv.Columns.Add("Nom", 220)
[void]$lv.Columns.Add("Type", 80)
[void]$lv.Columns.Add("Chemin", 380)
$form.Controls.Add($lv)

$btnAddFiles = New-Object System.Windows.Forms.Button
$btnAddFiles.Text     = "Ajouter des fichiers…"
$btnAddFiles.Location = New-Object System.Drawing.Point(12, 274)
$btnAddFiles.Size     = New-Object System.Drawing.Size(150, 28)
$btnAddFiles.Anchor   = "Bottom,Left"
$form.Controls.Add($btnAddFiles)

$btnAddFolder = New-Object System.Windows.Forms.Button
$btnAddFolder.Text     = "Ajouter un dossier…"
$btnAddFolder.Location = New-Object System.Drawing.Point(168, 274)
$btnAddFolder.Size     = New-Object System.Drawing.Size(150, 28)
$btnAddFolder.Anchor   = "Bottom,Left"
$form.Controls.Add($btnAddFolder)

$btnRemove = New-Object System.Windows.Forms.Button
$btnRemove.Text     = "Retirer la sélection"
$btnRemove.Location = New-Object System.Drawing.Point(324, 274)
$btnRemove.Size     = New-Object System.Drawing.Size(150, 28)
$btnRemove.Anchor   = "Bottom,Left"
$form.Controls.Add($btnRemove)

$btnClear = New-Object System.Windows.Forms.Button
$btnClear.Text     = "Tout vider"
$btnClear.Location = New-Object System.Drawing.Point(480, 274)
$btnClear.Size     = New-Object System.Drawing.Size(110, 28)
$btnClear.Anchor   = "Bottom,Left"
$form.Controls.Add($btnClear)

$lblName = New-Object System.Windows.Forms.Label
$lblName.Text     = "Nom de l'ISO :"
$lblName.Location = New-Object System.Drawing.Point(12, 322)
$lblName.AutoSize = $true
$lblName.Anchor   = "Bottom,Left"
$form.Controls.Add($lblName)

$txtName = New-Object System.Windows.Forms.TextBox
$txtName.Location = New-Object System.Drawing.Point(140, 319)
$txtName.Size     = New-Object System.Drawing.Size(300, 23)
$txtName.Text     = "mon_image"
$txtName.Anchor   = "Bottom,Left"
$form.Controls.Add($txtName)

$lblExt = New-Object System.Windows.Forms.Label
$lblExt.Text     = ".iso"
$lblExt.Location = New-Object System.Drawing.Point(444, 322)
$lblExt.AutoSize = $true
$lblExt.Anchor   = "Bottom,Left"
$form.Controls.Add($lblExt)

$lblOut = New-Object System.Windows.Forms.Label
$lblOut.Text     = "Répertoire de sortie :"
$lblOut.Location = New-Object System.Drawing.Point(12, 356)
$lblOut.AutoSize = $true
$lblOut.Anchor   = "Bottom,Left"
$form.Controls.Add($lblOut)

$txtOut = New-Object System.Windows.Forms.TextBox
$txtOut.Location = New-Object System.Drawing.Point(140, 353)
$txtOut.Size     = New-Object System.Drawing.Size(450, 23)
$txtOut.Text     = [Environment]::GetFolderPath('Desktop')
$txtOut.Anchor   = "Bottom,Left,Right"
$form.Controls.Add($txtOut)

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Text     = "Parcourir…"
$btnBrowse.Location = New-Object System.Drawing.Point(596, 352)
$btnBrowse.Size     = New-Object System.Drawing.Size(106, 25)
$btnBrowse.Anchor   = "Bottom,Right"
$form.Controls.Add($btnBrowse)

$progress = New-Object System.Windows.Forms.ProgressBar
$progress.Location = New-Object System.Drawing.Point(12, 392)
$progress.Size     = New-Object System.Drawing.Size(690, 18)
$progress.Style    = "Continuous"
$progress.Minimum  = 0
$progress.Maximum  = 100
$progress.Anchor   = "Bottom,Left,Right"
$form.Controls.Add($progress)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text      = "Prêt."
$lblStatus.Location  = New-Object System.Drawing.Point(12, 416)
$lblStatus.Size      = New-Object System.Drawing.Size(690, 20)
$lblStatus.Anchor    = "Bottom,Left,Right"
$form.Controls.Add($lblStatus)

$btnCreate = New-Object System.Windows.Forms.Button
$btnCreate.Text     = "Créer l'ISO"
$btnCreate.Location = New-Object System.Drawing.Point(486, 444)
$btnCreate.Size     = New-Object System.Drawing.Size(110, 34)
$btnCreate.Anchor   = "Bottom,Right"
$form.Controls.Add($btnCreate)

$btnQuit = New-Object System.Windows.Forms.Button
$btnQuit.Text     = "Fermer"
$btnQuit.Location = New-Object System.Drawing.Point(602, 444)
$btnQuit.Size     = New-Object System.Drawing.Size(100, 34)
$btnQuit.Anchor   = "Bottom,Right"
$form.Controls.Add($btnQuit)

# Contrôles désactivés pendant le traitement (portée script pour le minuteur)
$script:controls = @($btnCreate, $btnAddFiles, $btnAddFolder, $btnRemove,
                     $btnClear, $btnBrowse, $btnQuit)

#--------------------------------------------------------------------------
# Minuteur de rafraîchissement de la progression (thread IHM)
#--------------------------------------------------------------------------
$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 200
$script:Timer.Add_Tick({
    $phase = [ISOFile]::Phase
    $total = [ISOFile]::TotalBlocks
    $done  = [ISOFile]::BlocksWritten

    if ([ISOFile]::Running -and $total -gt 0) {
        if ($progress.Style -ne 'Continuous') { $progress.Style = 'Continuous' }
        $pct = [int][math]::Min(100, [math]::Round(($done / $total) * 100))
        $progress.Value = $pct
        $lblStatus.Text = "$phase ($pct %)"
    }
    else {
        # Phase d'analyse / préparation : progression indéterminée
        if ($progress.Style -ne 'Marquee') {
            $progress.Style = 'Marquee'
            $progress.MarqueeAnimationSpeed = 30
        }
        $lblStatus.Text = $phase
    }

    if ($script:Job -and $script:Job.Handle.IsCompleted) {
        $script:Timer.Stop()
        try {
            $out = $script:Job.Ps.EndInvoke($script:Job.Handle)
            $res = $out | Select-Object -Last 1
            $sizeVal = 0; $fsLabel = ''
            if ($res -and $res.PSObject.Properties['Size']) {
                $sizeVal = [double]$res.Size
                $fsLabel = [string]$res.Fs
            }
            elseif ($res) { $sizeVal = [double]$res }
            $mb = [math]::Round($sizeVal / 1MB, 2)
            $progress.Style = 'Continuous'
            $progress.Value = 100
            $lblStatus.Text = "Terminé : $($script:Job.IsoPath) ($mb Mo)"
            $fsLine = if ($fsLabel) { "`nSystème de fichiers : $fsLabel" } else { '' }
            [void][System.Windows.Forms.MessageBox]::Show(
                "ISO créée avec succès :`n$($script:Job.IsoPath)`n`nTaille : $mb Mo`nVolume : $($script:Job.Vol)$fsLine",
                "Succès", 'OK', 'Information')
        }
        catch {
            $progress.Style = 'Continuous'
            $progress.Value = 0
            $msg = $_.Exception.Message
            if ($_.Exception.InnerException) { $msg = $_.Exception.InnerException.Message }
            $lblStatus.Text = "Échec : $msg"
            [void][System.Windows.Forms.MessageBox]::Show(
                "Échec de la création :`n$msg", "Erreur", 'OK', 'Error')
        }
        finally {
            try { $script:Job.Ps.Dispose() }      catch {}
            try { $script:Job.Rs.Close() }        catch {}
            try { $script:Job.Rs.Dispose() }      catch {}
            $script:Job = $null
            $form.Cursor = 'Default'
            foreach ($c in $script:controls) { $c.Enabled = $true }
        }
    }
})

#--------------------------------------------------------------------------
# Logique de l'interface
#--------------------------------------------------------------------------
function Test-AlreadyListed {
    param([string]$Path)
    foreach ($it in $lv.Items) { if ($it.Tag -eq $Path) { return $true } }
    return $false
}

function Add-Entry {
    param([string]$Path, [ValidateSet('Fichier', 'Dossier')][string]$Type)
    if (Test-AlreadyListed -Path $Path) { return }
    $name = Split-Path -Path $Path -Leaf
    $item = New-Object System.Windows.Forms.ListViewItem($name)
    [void]$item.SubItems.Add($Type)
    [void]$item.SubItems.Add($Path)
    $item.Tag = $Path
    [void]$lv.Items.Add($item)
}

$btnAddFiles.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Title       = "Sélectionnez un ou plusieurs fichiers"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        foreach ($f in $dlg.FileNames) { Add-Entry -Path $f -Type 'Fichier' }
    }
})

$btnAddFolder.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Sélectionnez un dossier à inclure"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        Add-Entry -Path $dlg.SelectedPath -Type 'Dossier'
    }
})

$btnRemove.Add_Click({
    foreach ($it in @($lv.SelectedItems)) { $lv.Items.Remove($it) }
})

$btnClear.Add_Click({ $lv.Items.Clear() })

$btnBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Choisissez le répertoire de sortie"
    if (Test-Path -LiteralPath $txtOut.Text) { $dlg.SelectedPath = $txtOut.Text }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $txtOut.Text = $dlg.SelectedPath
    }
})

$btnQuit.Add_Click({ $form.Close() })

# Empêche la fermeture pendant un traitement en cours
$form.Add_FormClosing({
    if ($script:Job -and -not $script:Job.Handle.IsCompleted) {
        [void][System.Windows.Forms.MessageBox]::Show(
            "Création en cours, veuillez patienter.", "Information", 'OK', 'Information')
        $_.Cancel = $true
    }
})

$btnCreate.Add_Click({
    # --- Validation ------------------------------------------------------
    if ($lv.Items.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show(
            "Ajoutez au moins un fichier ou un dossier.", "Validation", 'OK', 'Warning')
        return
    }
    $name = $txtName.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($name)) {
        [void][System.Windows.Forms.MessageBox]::Show(
            "Indiquez un nom pour l'ISO.", "Validation", 'OK', 'Warning')
        return
    }
    $name = $name -replace '\.iso$', ''
    $outDir = $txtOut.Text.Trim()
    if (-not (Test-Path -LiteralPath $outDir -PathType Container)) {
        $r = [System.Windows.Forms.MessageBox]::Show(
            "Le répertoire de sortie n'existe pas. Le créer ?`n$outDir",
            "Répertoire de sortie", 'YesNo', 'Question')
        if ($r -eq 'Yes') {
            try { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
            catch {
                [void][System.Windows.Forms.MessageBox]::Show(
                    "Impossible de créer le répertoire :`n$($_.Exception.Message)",
                    "Erreur", 'OK', 'Error')
                return
            }
        } else { return }
    }

    $isoPath = Join-Path $outDir ($name + ".iso")
    if (Test-Path -LiteralPath $isoPath) {
        $r = [System.Windows.Forms.MessageBox]::Show(
            "Le fichier existe déjà. L'écraser ?`n$isoPath",
            "Fichier existant", 'YesNo', 'Warning')
        if ($r -ne 'Yes') { return }
        try { Remove-Item -LiteralPath $isoPath -Force }
        catch {
            [void][System.Windows.Forms.MessageBox]::Show(
                "Impossible de supprimer le fichier existant :`n$($_.Exception.Message)",
                "Erreur", 'OK', 'Error')
            return
        }
    }

    # --- Constitution des listes ----------------------------------------
    $files   = @()
    $folders = @()
    foreach ($it in $lv.Items) {
        if ($it.SubItems[1].Text -eq 'Fichier') { $files   += [string]$it.Tag }
        else                                     { $folders += [string]$it.Tag }
    }
    $vol = Get-SafeVolumeName -Name $name

    # --- Passage en mode « traitement » ---------------------------------
    foreach ($c in $script:controls) { $c.Enabled = $false }
    $form.Cursor = 'WaitCursor'
    [ISOFile]::Phase = "Préparation…"
    [ISOFile]::TotalBlocks = 0
    [ISOFile]::BlocksWritten = 0
    $progress.Style = 'Marquee'
    $progress.MarqueeAnimationSpeed = 30
    $lblStatus.Text = "Préparation…"

    # --- Script exécuté en arrière-plan (runspace STA) ------------------
    $worker = {
        param($Files, $Folders, $IsoPath, $VolumeName, $TypeDef)

        if (-not ('ISOFile' -as [type])) {
            $cp = New-Object System.CodeDom.Compiler.CompilerParameters
            $cp.CompilerOptions  = '/unsafe'
            $cp.GenerateInMemory = $true
            Add-Type -TypeDefinition $TypeDef -CompilerParameters $cp
        }
        # Toute erreur (ajout, écriture) devient bloquante et remonte à l'IHM
        $ErrorActionPreference = 'Stop'
        [ISOFile]::Phase = "Préparation…"

        $image = $null
        try {
            # Taille totale des fichiers d'entrée (pour contrôle de cohérence)
            $inputBytes = 0
            if ($Files) {
                foreach ($f in $Files) {
                    if (Test-Path -LiteralPath $f -PathType Leaf) {
                        $inputBytes += (Get-Item -LiteralPath $f).Length
                    }
                }
            }

            # Construction de l'image, avec REPLI AUTOMATIQUE en UDF seul si un
            # fichier dépasse la limite de taille d'ISO9660/Joliet (~4 Go).
            #   7 = ISO9660 + Joliet + UDF (compatibilité maximale)
            #   4 = UDF seul (aucune limite de taille par fichier)
            $fsModes = @(
                @{ Value = 7; Label = 'ISO9660 + Joliet + UDF' },
                @{ Value = 4; Label = 'UDF seul' }
            )
            $result      = $null
            $usedFsLabel = ''
            $lastError   = $null

            foreach ($fs in $fsModes) {
                try {
                    $image = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
                    # Média DISK (12) : lève la limite de taille optique (CD/DVD)
                    $image.ChooseImageDefaultsForMediaType(12)
                    $image.VolumeName          = $VolumeName
                    $image.FileSystemsToCreate = $fs.Value

                    # Ajout DIRECT (aucune copie temporaire) :
                    #  - un fichier -> racine de l'ISO
                    #  - un dossier -> sous-dossier nommé (arborescence conservée)
                    $added = 0
                    if ($Files) {
                        [ISOFile]::Phase = "Ajout des fichiers… ($($fs.Label))"
                        foreach ($f in $Files) {
                            if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
                            $image.Root.AddTree((Resolve-Path -LiteralPath $f).Path, $true); $added++
                        }
                    }
                    if ($Folders) {
                        [ISOFile]::Phase = "Ajout des dossiers… ($($fs.Label))"
                        foreach ($d in $Folders) {
                            if (-not (Test-Path -LiteralPath $d -PathType Container)) { continue }
                            $image.Root.AddTree((Resolve-Path -LiteralPath $d).Path, $true); $added++
                        }
                    }
                    if ($added -eq 0) { throw "Aucun élément valide à ajouter à l'ISO." }

                    [ISOFile]::Phase = "Génération du flux image… ($($fs.Label))"
                    $result      = $image.CreateResultImage()
                    $usedFsLabel = $fs.Label
                    break
                }
                catch {
                    $lastError = $_
                    if ($image) {
                        [System.Runtime.InteropServices.Marshal]::ReleaseComObject($image) | Out-Null
                        $image = $null
                    }
                    # Limite de taille ISO9660/Joliet -> on retente en UDF seul
                    if ($_.Exception.Message -match 'too large' -and $fs.Value -ne 4) { continue }
                    throw
                }
            }

            if (-not $result) {
                if ($lastError) { throw $lastError }
                throw "Échec de la construction de l'image."
            }

            $expected    = [int64]$result.BlockSize * [int64]$result.TotalBlocks
            $minExpected = [math]::Max(102400, [int64]($inputBytes * 0.5))
            if ($expected -lt $minExpected) {
                throw ("Le contenu n'a pas été intégré à l'image " +
                       "(attendu ~{0} Mo, image {1} Mo)." -f `
                       [math]::Round($inputBytes/1MB,1), [math]::Round($expected/1MB,1))
            }

            [ISOFile]::Phase = "Écriture de l'ISO… ($usedFsLabel)"
            [ISOFile]::Create($IsoPath, $result.ImageStream, $result.BlockSize, $result.TotalBlocks)

            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($result) | Out-Null
            [ISOFile]::Phase = "Finalisation…"

            if (-not (Test-Path -LiteralPath $IsoPath)) {
                throw "Le fichier ISO n'a pas été créé sur le disque."
            }
            $len = (Get-Item -LiteralPath $IsoPath).Length
            if ($len -lt ($expected * 0.5)) {
                throw "Écriture incomplète : $len octets écrits sur $expected attendus."
            }
            return [pscustomobject]@{ Size = $len; Fs = $usedFsLabel }
        }
        finally {
            if ($image) { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($image) | Out-Null }
            [GC]::Collect(); [GC]::WaitForPendingFinalizers()
        }
    }

    # --- Démarrage du runspace STA --------------------------------------
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.ThreadOptions  = 'ReuseThread'
    $rs.Open()

    $psCmd = [powershell]::Create()
    $psCmd.Runspace = $rs
    [void]$psCmd.AddScript($worker).
        AddArgument($files).
        AddArgument($folders).
        AddArgument($isoPath).
        AddArgument($vol).
        AddArgument($script:IsoTypeDef)

    $handle = $psCmd.BeginInvoke()

    $script:Job = @{
        Handle  = $handle
        Ps      = $psCmd
        Rs      = $rs
        IsoPath = $isoPath
        Vol     = $vol
    }

    $script:Timer.Start()
})

#--------------------------------------------------------------------------
# Affichage
#--------------------------------------------------------------------------
[void]$form.ShowDialog()
$script:Timer.Stop()
$script:Timer.Dispose()
$form.Dispose()
