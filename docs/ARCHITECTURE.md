# Architecture & conception — IsoBuilder

Ce document explique **comment l'application a été construite** : les briques techniques, les choix de conception et les problèmes rencontrés puis résolus. Il s'adresse aux personnes qui veulent comprendre, auditer ou faire évoluer le code.

---

## 1. Principe général

Windows ne propose pas de commande PowerShell native pour créer une image ISO. En revanche, le système embarque l'interface COM **IMAPI2** (*Image Mastering API v2*), via le composant `IMAPI2FS.MsftFileSystemImage`, qui sait construire un système de fichiers ISO en mémoire et en produire un flux binaire.

IsoBuilder s'appuie entièrement sur cette API. Il n'y a donc **aucune dépendance externe** et **aucun droit administrateur** requis.

Le traitement se résume à :

1. Créer un objet `MsftFileSystemImage`.
2. Y ajouter des fichiers et dossiers (`Root.AddTree`).
3. Générer le résultat (`CreateResultImage`) — un flux COM + un nombre de blocs.
4. Écrire ce flux dans un fichier `.iso`.

L'étape 4 nécessite un petit composant .NET, car PowerShell ne lit pas directement un flux COM `IStream` bloc par bloc.

---

## 2. Composants du projet

| Fichier | Rôle |
|---|---|
| `New-IsoGui.ps1` | Application complète : interface Windows Forms + moteur de création ISO en arrière-plan. |
| `New-IsoFile.ps1` | Variante en ligne de commande (paramètres, journalisation, codes de sortie) pour l'automatisation. |
| `Build-Exe.ps1` | Compilation du script IHM en exécutable via PS2EXE. |
| `Sign-Scripts.ps1` | Signature Authenticode (avec horodatage) des livrables. |

---

## 3. Le moteur de création ISO

### 3.1 Le composant de copie (code C# « unsafe »)

`CreateResultImage()` renvoie un `IStream` COM et un nombre de blocs. Pour écrire ce flux sur le disque, l'application compile à la volée (via `Add-Type`) une petite classe C# `ISOFile` qui lit le flux bloc par bloc et écrit chaque bloc dans le fichier.

La lecture d'un `IStream` renvoie le nombre d'octets lus via un paramètre `pcbRead` de type pointeur. Le moyen fiable et éprouvé de le gérer est un bloc de code **`unsafe`** utilisant un pointeur natif :

```csharp
public unsafe static void Create(string path, object stream, int blockSize, int totalBlocks) {
    int bytes = 0;
    byte[] buf = new byte[blockSize];
    var ptr = (System.IntPtr)(&bytes);
    ...
    i.Read(buf, blockSize, ptr);   // 'bytes' reçoit le nombre d'octets lus
    o.Write(buf, 0, bytes);
}
```

Le composant expose aussi des **compteurs statiques** (`TotalBlocks`, `BlocksWritten`, `Running`, `Phase`) lus par l'interface pour afficher la progression.

> **Point clé** : sous **Windows PowerShell 5.1**, la compilation `/unsafe` ne se fait **pas** via le paramètre `-CompilerOptions` d'`Add-Type` (qui n'existe qu'à partir de PowerShell 7), mais via un objet `CompilerParameters` :
>
> ```powershell
> $cp = New-Object System.CodeDom.Compiler.CompilerParameters
> $cp.CompilerOptions  = '/unsafe'
> $cp.GenerateInMemory = $true
> Add-Type -TypeDefinition $def -CompilerParameters $cp
> ```

### 3.2 Lever la limite de taille optique

Par défaut, l'image applique une limite correspondant à un média optique (CD ≈ 700 Mo). On la lève en configurant le type de média **DISK** :

```powershell
$image.ChooseImageDefaultsForMediaType(12)   # IMAPI_MEDIA_TYPE_DISK
```

La taille n'est alors bornée que par l'espace disque disponible.

### 3.3 Ajout direct, sans copie temporaire

Les fichiers et dossiers sont ajoutés **directement** à l'image par leur chemin :

```powershell
$image.Root.AddTree($cheminComplet, $true)
```

- Un **fichier** est ajouté à la racine de l'ISO.
- Un **dossier** devient un sous-dossier nommé (arborescence conservée).

Aucune copie intermédiaire dans `%TEMP%` : c'est plus rapide et cela évite de dépendre de l'espace libre du lecteur système.

### 3.4 Repli automatique ISO9660/Joliet → UDF

Les systèmes de fichiers ISO9660 et Joliet imposent une **limite de ~4 Go par fichier**. L'application tente d'abord le mode le plus compatible, puis bascule seule en **UDF** si un fichier est trop volumineux :

```
1. Essai  : FileSystemsToCreate = 7  (ISO9660 + Joliet + UDF)
2. Si « data file is too large » → FileSystemsToCreate = 4  (UDF seul)
```

UDF n'a pas de limite pratique de taille. Le système de fichiers réellement utilisé est indiqué à l'utilisateur en fin de traitement.

Des **contrôles de cohérence** vérifient ensuite que le contenu a bien été intégré (taille attendue vs taille des fichiers source) et que l'écriture est complète (taille du fichier produit), afin de ne jamais présenter un « faux succès ».

---

## 4. Interface et traitement en arrière-plan

L'interface est construite en **Windows Forms** (`System.Windows.Forms`), sans dépendance.

Pour que la fenêtre **ne se fige pas** pendant l'écriture (qui peut durer sur plusieurs Go), la création est exécutée dans un **runspace séparé** configuré en **STA** — indispensable, car les objets COM IMAPI2 exigent un appartement mono-thread (Single-Threaded Apartment) :

```powershell
$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'
$rs.ThreadOptions  = 'ReuseThread'
$rs.Open()
$psCmd = [powershell]::Create()
$psCmd.Runspace = $rs
$handle = $psCmd.BeginInvoke()
```

Un **minuteur** (`Windows.Forms.Timer`) sur le thread de l'interface interroge les compteurs statiques du composant `ISOFile` toutes les 200 ms :

- Pendant l'analyse : barre **indéterminée** (défilante).
- Pendant l'écriture : **pourcentage réel** (`BlocksWritten / TotalBlocks`).

Quand la tâche d'arrière-plan est terminée (`IAsyncResult.IsCompleted`), le minuteur récupère le résultat via `EndInvoke`, affiche le succès ou l'erreur, puis libère le runspace.

---

## 5. Compilation en exécutable (PS2EXE)

`Build-Exe.ps1` utilise le module [PS2EXE](https://github.com/MScholtes/PS2EXE) pour produire un `.exe` sans console à partir du script IHM :

```powershell
Invoke-ps2exe -inputFile New-IsoGui.ps1 -outputFile New-IsoGui.exe -noConsole ...
```

> **Attention aux apostrophes** : PS2EXE reconstruit la ligne de commande en interne et encadre les valeurs par des guillemets simples sans échapper les apostrophes. On évite donc toute apostrophe dans les valeurs de paramètres (`-title`, `-description`).

Les exécutables PS2EXE sont par ailleurs **souvent signalés à tort** par les antivirus (faux positifs). Pour un déploiement maîtrisé, on signe le binaire (section suivante).

---

## 6. Signature de code

`Sign-Scripts.ps1` applique une signature **Authenticode** (SHA256) avec **horodatage RFC 3161** via `Set-AuthenticodeSignature`. L'horodatage permet à la signature de rester valide **après expiration** du certificat.

Ordre recommandé : signer le `.ps1` → compiler l'exe → signer l'exe. En entreprise, on privilégie un certificat issu de la **PKI interne** et un serveur d'horodatage interne.

---

## 7. Historique de conception (problèmes résolus)

L'application a été mise au point de façon itérative. Les principaux obstacles rencontrés et leurs solutions :

| # | Problème | Solution |
|---|---|---|
| 1 | Apostrophe dans les paramètres PS2EXE → erreur de compilation | Suppression des apostrophes dans `-title` / `-description`. |
| 2 | `Add-Type -CompilerOptions` inconnu sous PowerShell 5.1 | Compilation `/unsafe` via `CompilerParameters`. |
| 3 | « size larger than the current configured limit » | Type de média **DISK** (`ChooseImageDefaultsForMediaType(12)`). |
| 4 | ISO créée **vide** (copie temporaire silencieusement en échec) | **Ajout direct** à l'image + contrôles de cohérence de taille. |
| 5 | « Data file is too large for ISO9660/Joliet » (fichier > 4 Go) | **Repli automatique en UDF**. |

Ce parcours illustre les deux contraintes centrales du sujet : les spécificités de l'API COM **IMAPI2** d'une part, et les différences entre **Windows PowerShell 5.1** et PowerShell 7 d'autre part.

---

## 8. Pistes d'évolution

- Journalisation centralisée (fichier horodaté exploitable par un SIEM).
- Option d'ISO **amorçable** via `oscdimg.exe` (Windows ADK).
- Choix manuel du système de fichiers dans l'IHM.
- Barre de progression détaillée par phase (analyse / écriture).
