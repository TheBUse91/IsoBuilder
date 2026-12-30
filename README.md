# IsoBuilder

**Créateur d'images ISO pour Windows 11 — avec interface graphique, sans aucune dépendance externe.**

IsoBuilder permet de rassembler des **fichiers** et des **dossiers** dans une image **ISO** en quelques clics. Il s'appuie uniquement sur des composants déjà présents dans Windows (interface COM **IMAPI2**), donc **rien à installer** : ni outil tiers, ni droits administrateur.

> ⚠️ IsoBuilder crée des ISO de **données** (archivage, transport, montage comme lecteur virtuel). Il ne crée **pas** d'ISO amorçable (bootable) pour installer un système d'exploitation.

---

## Sommaire

- [Fonctionnalités](#fonctionnalités)
- [Aperçu de l'interface](#aperçu-de-linterface)
- [Démarrage rapide](#démarrage-rapide-utilisateur)
- [Prérequis](#prérequis)
- [Pour les développeurs](#pour-les-développeurs)
  - [Lancer depuis le script](#lancer-depuis-le-script-source)
  - [Compiler l'exécutable](#compiler-lexécutable)
  - [Signer le code](#signer-le-code)
- [Limitations et bon à savoir](#limitations-et-bon-à-savoir)
- [Structure du projet](#structure-du-projet)
- [Documentation complète](#documentation-complète)
- [Licence](#licence)

---

## Fonctionnalités

- 🖱️ **Interface graphique simple** : ajout de fichiers (multi-sélection) et de dossiers.
- 🗂️ **Arborescence conservée** : les fichiers isolés vont à la racine de l'ISO ; chaque dossier ajouté devient un sous-dossier.
- 📦 **Gros fichiers pris en charge** : bascule automatique en **UDF** lorsqu'un fichier dépasse la limite de taille d'ISO9660/Joliet (~4 Go).
- ⚙️ **Traitement en arrière-plan** : l'interface reste réactive et affiche une **barre de progression réelle** pendant l'écriture.
- 🧩 **Zéro dépendance** : utilise l'API COM IMAPI2 native de Windows. Aucun privilège administrateur requis.
- 🔒 **Prêt pour un déploiement maîtrisé** : en-tête de conformité dans les scripts, script de **signature Authenticode** fourni.

## Aperçu de l'interface

![Aperçu d'IsoBuilder après la création d'une image ISO](docs/images/apercu-creation.png)

L'application se présente en une seule fenêtre :

1. Une **liste** des fichiers et dossiers à inclure, alimentée par les boutons *Ajouter des fichiers…* et *Ajouter un dossier…*.
2. Un champ **Nom de l'ISO**.
3. Un champ **Répertoire de sortie** (avec bouton *Parcourir…*).
4. Une **barre de progression** et un bouton **Créer l'ISO**.

À la fin, une boîte de dialogue confirme le chemin, la taille et le système de fichiers utilisé.

---

## Démarrage rapide (utilisateur)

1. Rendez-vous dans la section [**Releases**](../../releases) du dépôt.
2. Téléchargez `New-IsoGui.exe` depuis la dernière version.
3. Double-cliquez sur le fichier pour lancer l'application.
4. Ajoutez vos fichiers/dossiers, saisissez un nom et un répertoire de sortie, puis cliquez sur **Créer l'ISO**.

Un guide pas à pas illustré se trouve dans [`docs/GUIDE-UTILISATEUR.md`](docs/GUIDE-UTILISATEUR.md).

> 💡 **Note antivirus** : les exécutables générés par PS2EXE (comme celui-ci) sont **fréquemment signalés à tort** par Windows Defender et d'autres antivirus. C'est un *faux positif* connu de cet outil d'empaquetage. Si cela pose problème dans votre environnement, lancez directement le script `New-IsoGui.ps1` (voir plus bas) ou signez l'exécutable avec un certificat de votre organisation.

## Prérequis

| Élément | Détail |
|---|---|
| Système | Windows 11 (fonctionne aussi sous Windows 10) |
| PowerShell | Windows PowerShell **5.1** (recommandé) ou PowerShell 7.x |
| Framework | .NET Framework (présent par défaut sous Windows) |
| Droits | **Aucun** privilège administrateur requis |

---

## Pour les développeurs

### Lancer depuis le script source

Sans passer par l'exécutable :

```powershell
# Autoriser l'exécution pour la session en cours, puis lancer l'IHM
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\New-IsoGui.ps1
```

Un **script en ligne de commande** (sans interface) est également fourni :

```powershell
.\New-IsoFile.ps1 -Source "C:\Donnees\Projet" -DestinationIso "C:\Temp\projet.iso" -VolumeName "PROJET" -FileSystem JolietUDF -Force
# Pour un fichier > 4 Go, utilisez -FileSystem UDF
```

### Compiler l'exécutable

L'exécutable est produit à partir de `New-IsoGui.ps1` via le module [PS2EXE](https://github.com/MScholtes/PS2EXE) :

```powershell
.\Build-Exe.ps1
```

Le script installe PS2EXE si nécessaire et génère `New-IsoGui.exe` (sans console).

### Signer le code

Pour un déploiement en entreprise, signez les livrables (Authenticode + horodatage) :

```powershell
# Lister les certificats de signature de code disponibles
Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Select Subject, Thumbprint, NotAfter

# Signer avec votre certificat
.\Sign-Scripts.ps1 -Thumbprint 'VOTRE_EMPREINTE' -TimeStampServer 'http://votre-serveur-horodatage'
```

> Ordre recommandé : signez le `.ps1`, **compilez** l'exe, puis **signez l'exe**.

---

## Limitations et bon à savoir

- **Pas d'ISO amorçable** : IsoBuilder crée des images de données, pas des médias d'installation. Pour une ISO bootable (déploiement, WinPE), utilisez `oscdimg.exe` du Windows ADK.
- **Fichiers > 4 Go** : l'ISO bascule automatiquement en **UDF seul**. Une image UDF se monte et se lit nativement sous Windows 10/11, macOS et Linux récents ; elle est en revanche moins compatible avec de très anciens systèmes.
- **Faux positifs antivirus** : voir la note dans le démarrage rapide.
- **`.msu` / `.cab`** : empaqueter un paquet de mise à jour dans une ISO sert à le transporter, pas à l'installer (un `.msu` s'applique via `wusa.exe` ou DISM).

## Structure du projet

```
IsoBuilder/
├── New-IsoGui.ps1       # Application avec interface graphique (source principale)
├── New-IsoFile.ps1      # Variante en ligne de commande
├── Build-Exe.ps1        # Génère New-IsoGui.exe via PS2EXE
├── Sign-Scripts.ps1     # Signature Authenticode des livrables
├── docs/
│   ├── GUIDE-UTILISATEUR.md   # Guide pas à pas (tout public)
│   └── ARCHITECTURE.md        # Fonctionnement interne et conception
├── LICENSE
└── README.md
```

## Documentation complète

- 📘 [**Guide utilisateur**](docs/GUIDE-UTILISATEUR.md) — comment installer et utiliser l'application, pas à pas, sans prérequis technique.
- 🛠️ [**Architecture & conception**](docs/ARCHITECTURE.md) — comment l'application a été construite, les choix techniques et les problèmes résolus.

## À propos

IsoBuilder est un utilitaire open-source né d'un besoin simple : rassembler des fichiers et des dossiers dans une image ISO sous Windows 11, **sans installer d'outil tiers** ni disposer de droits administrateur.

Il est entièrement écrit en **PowerShell** et s'appuie sur l'API COM **IMAPI2** native de Windows pour la construction de l'image, et sur **Windows Forms** pour l'interface graphique. L'exécutable est produit avec **PS2EXE**.

| | |
|---|---|
| **Auteur** | [TheBUse91](https://github.com/TheBUse91) |
| **Langage** | PowerShell (Windows PowerShell 5.1+) |
| **Plateforme** | Windows 10 / 11 |
| **Dépendances** | Aucune (composants natifs de Windows) |
| **Licence** | MIT |
| **Version** | 1.0.0 |

La genèse technique du projet — choix d'architecture et problèmes résolus — est détaillée dans [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Licence

Distribué sous licence **MIT**. Voir [`LICENSE`](LICENSE).
