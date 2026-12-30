# Guide utilisateur — IsoBuilder

Ce guide explique, **pas à pas et sans prérequis technique**, comment créer une image ISO avec IsoBuilder. Une image ISO est un fichier unique (`.iso`) qui contient un ensemble de fichiers et de dossiers, pratique pour **archiver**, **transporter** ou **monter comme un lecteur** sous Windows.

---

## 1. Qu'est-ce qu'IsoBuilder ?

IsoBuilder est une petite application Windows avec une fenêtre simple. Vous y glissez les fichiers et dossiers de votre choix, vous donnez un nom à votre ISO, et l'application fabrique le fichier `.iso` pour vous.

Aucune installation n'est nécessaire, et l'application ne demande **pas** de droits administrateur.

> **À savoir** : IsoBuilder crée des ISO de **données**. Il ne sert pas à créer une clé ou un disque d'installation de Windows.

---

## 2. Installation

1. Ouvrez la page **Releases** du projet sur GitHub.
2. Téléchargez le fichier **`New-IsoGui.exe`**.
3. Placez-le où vous voulez (par exemple sur le Bureau).
4. Double-cliquez dessus pour lancer l'application.

### Si l'antivirus bloque le fichier

Les applications de ce type (créées avec l'outil « PS2EXE ») déclenchent parfois une **fausse alerte** de Windows Defender ou d'un antivirus. C'est un faux positif connu, pas un virus.

Deux options :
- Autoriser le fichier dans votre antivirus (si votre politique le permet).
- Ou utiliser la version « script » : voir la section *Lancer sans l'exécutable* en fin de guide.

---

## 3. Créer une ISO, étape par étape

### Étape 1 — Ajouter des fichiers

Cliquez sur **« Ajouter des fichiers… »**. Une fenêtre s'ouvre : sélectionnez un ou plusieurs fichiers (maintenez `Ctrl` pour en choisir plusieurs), puis validez.

Les fichiers ajoutés apparaissent dans la liste, avec le type **Fichier**.

### Étape 2 — Ajouter des dossiers (facultatif)

Cliquez sur **« Ajouter un dossier… »** pour inclure un dossier entier. Son contenu sera conservé tel quel à l'intérieur de l'ISO (sous-dossier portant le même nom).

> Vous pouvez mélanger fichiers et dossiers. Pour retirer un élément, sélectionnez-le et cliquez sur **« Retirer la sélection »**. Le bouton **« Tout vider »** efface toute la liste.

### Étape 3 — Nommer l'ISO

Dans le champ **« Nom de l'ISO »**, saisissez le nom souhaité (par exemple `sauvegarde_projet`). L'extension `.iso` est ajoutée automatiquement.

### Étape 4 — Choisir le répertoire de sortie

Dans **« Répertoire de sortie »**, indiquez où enregistrer le fichier. Utilisez **« Parcourir… »** pour choisir un dossier. Par défaut, le Bureau est proposé.

### Étape 5 — Lancer la création

Cliquez sur **« Créer l'ISO »**.

- La **barre de progression** avance pendant la fabrication.
- L'interface reste utilisable (vous pouvez suivre l'avancement).
- À la fin, une fenêtre **« Succès »** affiche le chemin du fichier, sa **taille** et le **système de fichiers** utilisé.

Votre fichier `.iso` est prêt dans le répertoire de sortie. 🎉

---

## 4. Utiliser votre fichier ISO

- **Monter l'ISO** : dans l'Explorateur Windows, faites un clic droit sur le `.iso` → **Monter**. Un lecteur virtuel apparaît, comme si vous aviez inséré un disque.
- **Démonter** : clic droit sur le lecteur virtuel → **Éjecter**.
- **Graver** : clic droit sur le `.iso` → **Graver l'image disque** (si vous avez un graveur).

---

## 5. Questions fréquentes

**L'ISO affiche « UDF seul », est-ce normal ?**
Oui. Si l'un de vos fichiers dépasse ~4 Go, IsoBuilder utilise automatiquement le format **UDF**, qui n'a pas de limite de taille. L'ISO reste lisible sous Windows 10/11, macOS et Linux récents.

**Puis-je créer une clé USB d'installation de Windows avec ?**
Non. IsoBuilder crée des ISO de données, pas des supports d'installation amorçables.

**Combien de temps cela prend-il ?**
Cela dépend de la taille totale et de la vitesse de votre disque. Un gros fichier de plusieurs Go prend naturellement plus de temps.

---

## 6. Lancer sans l'exécutable

Si vous préférez ne pas utiliser le `.exe`, vous pouvez lancer le script directement :

1. Téléchargez le fichier `New-IsoGui.ps1` depuis le dépôt.
2. Ouvrez **PowerShell** dans le dossier où il se trouve.
3. Exécutez :

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   .\New-IsoGui.ps1
   ```

La même fenêtre s'ouvre, avec un fonctionnement identique.
