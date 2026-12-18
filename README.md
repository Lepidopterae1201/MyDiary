# MyDiary

Journal personnel hors ligne pour Android, Linux et Windows. Chaque entrée est un fichier
Markdown, lisible sans l'appli.

## Ce que fait l'étape 1

- Créer, lire, modifier et supprimer des entrées.
- Humeur (1 à 5), étiquettes, personnes et pièces jointes.
- Liste de la plus récente à la plus ancienne.
- Brouillon enregistré automatiquement, proposé à la reprise.
- Une entrée supprimée est déplacée dans `.corbeille/`, dans le dossier du
  journal ; la restauration se fait à la main.
- Aucune permission réseau dans la version de release.

Depuis l'étape 2 : recherche, filtres, favoris, export, sauvegarde et
verrouillage. Depuis l'étape 3 : résolution des conflits de synchronisation ;
le transport est confié à [Syncthing](#synchroniser-le-téléphone-et-le-pc).
Les fichiers sont en clair : le chiffrement du téléphone et du disque du PC les
protège.

## Lancer sur Linux

```sh
nix-shell --run 'flutter run -d linux'
```

Au premier lancement, choisir le dossier du journal.

## Installer sur le téléphone

Activer le débogage USB, brancher le téléphone, puis :

```sh
nix-shell --run 'flutter build apk --release && flutter install'
```

L'appli demande l'accès à tous les fichiers, pour utiliser un dossier partagé.

## Windows

### Obtenir l'appli

Sur GitHub, onglet **Actions**, flux « Windows », ouvrir la dernière exécution
réussie de `main` et télécharger `MyDiary-windows` (section *Artifacts*). Il
faut être connecté à un compte GitHub, et l'archive expire (au plus tard après
90 jours) : la télécharger soi-même et la transmettre à la personne qui
l'utilisera. Si elle a expiré, relancer le flux (*Run workflow*).

### Installer

1. Clic droit sur l'archive, « Extraire tout », dans un dossier à part. Garder
   tous les fichiers ensemble ; ne pas lancer l'appli depuis l'archive.
2. Lancer `my_diary.exe`. L'appli n'est pas signée : si SmartScreen la bloque,
   cliquer sur « Informations complémentaires », puis « Exécuter quand même ».
3. Choisir le dossier du journal, hors du dossier de l'appli, par exemple
   `C:\Users\<nom>\MyDiary`.

**Pas dans OneDrive**, ni le journal ni le dossier des sauvegardes. Windows 11
y redirige souvent Documents, Bureau et Images : le journal serait alors envoyé
en clair en ligne, synchronisé par deux outils à la fois, et MyDiary ne
reconnaît pas les copies de conflit de OneDrive.

**Code oublié** : quitter l'appli et supprimer
`%APPDATA%\dev.lepidopterae\my_diary\verrou.json`.

**Restauration** : une sauvegarde qui contient un nom interdit par Windows
(par exemple `10:30`, possible sur Android ou Linux) est refusée en entier.
Renommer le fichier sur l'appareil d'origine, puis refaire une sauvegarde.

### Synchroniser avec le téléphone

Suivre le guide [Synchroniser le téléphone et le PC](#synchroniser-le-téléphone-et-le-pc),
avec ces différences pour le PC.

**Installer** (étape 2) : prendre
[Syncthing Windows Setup](https://github.com/Bill-Stewart/SyncthingWindowsSetup),
listé sur la [page de téléchargement de Syncthing](https://syncthing.net/downloads/).
Garder le démarrage à l'ouverture de session (proposé par défaut) et accepter la
règle de pare-feu (droits administrateur). L'interface s'ouvre par le raccourci
« Syncthing Configuration Page » du menu Démarrer ; lui donner un mot de passe.

**Avant d'associer** (étape 5) : « Actions », « Configuration », onglet
« Connexions » : décocher « Découverte globale », « Relayage possible » et
« Activer la translation d'adresses (NAT) » ; laisser « Découverte locale ».
Régler aussi le téléphone (étape 5) avant de les associer.

**Corbeille** (étape 4) : dans la fenêtre du partage, onglet « Préservation des
fichiers », choisir « Style poubelle ».

## Modèles et suivis

Une nouvelle entrée commence par le texte du modèle par défaut (« Le soir » au
départ). Le bouton « Modèle » de l'éditeur en propose un autre, ou « Aucun ».
Dans **Réglages**, « Modèles » permet d'en créer, modifier ou supprimer, et de
choisir le modèle par défaut (ou aucun).

« Suivis » crée des champs à remplir dans chaque entrée : un nombre (avec une
unité facultative, par exemple « min ») ou un texte. Supprimer un suivi ne
change pas les entrées : les valeurs déjà saisies restent.

## Ce jour-là

Le bouton « Ce jour-là » de la liste montre ce que vous avez écrit à la même
date les années précédentes : extrait, humeur et étiquettes, une ligne par
année (« Rien d'écrit ce jour-là » si l'année est vide). Le bouton calendrier
change de date ; le 29 février regarde aussi le 28 des années non bissextiles.

## Statistiques

Le bouton « Statistiques » de la liste montre, pour chaque suivi de type
nombre, le total du mois (ou des 3 ou 12 derniers mois), celui de la période
précédente, et la régularité : le nombre de jours par semaine où une valeur
supérieure à zéro a été notée. Les suivis texte n'y figurent pas.

Ces réglages sont dans le dossier caché `.mydiary/` du journal
(`journal.yaml`, et un fichier par modèle dans `modeles/`) : ils sont
synchronisés et sauvegardés avec les entrées. Un modèle supprimé va dans
`.corbeille/`.

## Apparence

Réglages > Apparence : thème (système, clair, sombre), couleur, taille du texte
(14 à 26) et huit polices, dont quatre manuscrites (lisibilité d'abord).
Ces réglages sont propres à chaque appareil : ils ne sont ni synchronisés ni
sauvegardés. « Rétablir » revient aux valeurs d'origine.

## Rappel du soir

Réglages > Rappel du soir : une notification chaque soir à l'heure choisie
(21:00 par défaut), qui se tait si une entrée est déjà datée du jour. Disponible
sur le téléphone seulement. L'activation demande l'autorisation d'afficher des
notifications puis celle des alarmes exactes ; sans cette dernière, l'heure
peut varier de quelques minutes. Le rappel est recalculé à chaque
synchronisation de la liste : une entrée arrivée par Syncthing ne le fait taire
qu'à la prochaine ouverture ou au prochain retour dans l'appli.

La notification se répète chaque jour : un soir ignoré n'arrête pas les
suivants. Ouvrir l'appli après avoir écrit fait taire le jour même. L'heure est
programmée en UTC : après un changement d'heure, elle peut avoir une heure de
décalage jusqu'à la prochaine ouverture de l'appli.

## Raccourcis

`Ctrl+S` enregistre, `Échap` revient en arrière, `Ctrl+L` verrouille (si le
verrou est actif).

## Sauvegarde et restauration

Dans **Réglages**, « Sauvegarder maintenant » crée une archive `.zip` de tout
le journal dans le dossier des sauvegardes (choisi la première fois,
modifiable, jamais à l'intérieur du journal). Un rappel apparaît après 8 jours
sans sauvegarde.

« Restaurer une sauvegarde » demande l'archive puis un dossier **vide** : rien
n'est écrasé. L'appli propose ensuite d'ouvrir ce dossier comme journal. Sur
Android, choisir l'archive en parcourant le stockage, pas dans « Récents ».

## Verrouillage

Désactivé par défaut ; à activer dans **Réglages**, « Verrouiller l'appli ».
L'activer, le désactiver ou changer le code demande de s'identifier.

- **Android** : empreinte, visage ou code du téléphone. Demandé à l'ouverture
  et après 1 minute en arrière-plan. Impossible à activer si le téléphone n'a
  aucun verrouillage d'écran. Si ce verrouillage est retiré plus tard, l'écran
  de verrouillage l'explique et propose de désactiver le verrou. Quand il est
  actif, l'appli est masquée dans les applis récentes et les captures sont
  bloquées.
- **PC** : un code propre à l'appli (au moins 4 caractères, tapé deux fois).
  Demandé à l'ouverture, après 5 minutes sans activité, ou avec `Ctrl+L`.

L'écran de verrouillage recouvre l'appli sans la fermer : un texte en cours est
conservé, et fermer la fenêtre enregistre le brouillon.

**Code oublié (PC)** : quitter l'appli et supprimer le fichier du code. Sous
Windows, voir le chemin dans la section [Windows](#windows). Sous Linux :

```sh
rm ~/.local/share/dev.lepidopterae.my_diary/verrou.json
```

(ou `~/.local/share/my_diary/verrou.json` si ce dossier existait déjà ;
`$XDG_DATA_HOME` remplace `~/.local/share` s'il est défini). L'appli s'ouvre
alors sans verrou ; en choisir un nouveau dans les réglages.

**Limite** : le verrou protège l'appli, pas les fichiers. Les entrées restent
en clair dans le dossier du journal ; seul le chiffrement du disque ou du
téléphone les protège.

## Synchroniser le téléphone et le PC

L'appli n'a aucun accès au réseau : Syncthing copie les fichiers du journal
entre les deux appareils, quand ils sont allumés sur le réseau de la maison.
Rien de ce qui suit n'est fait par l'appli.

### 1. Sauvegarder

Avant la première association, faire une sauvegarde **sur chaque appareil**
(Réglages, « Sauvegarder maintenant »).

### 2. Installer Syncthing

**PC (NixOS)**, dans `configuration.nix`, en remplaçant `<votre-nom>` :

```nix
services.syncthing = {
  enable = true;
  user = "<votre-nom>";
  group = "users";
  dataDir = "/home/<votre-nom>";
  openDefaultPorts = true;
  # Sans ces deux lignes, les appareils et dossiers ajoutés dans
  # l'interface peuvent être supprimés au redémarrage du service.
  overrideDevices = false;
  overrideFolders = false;
  settings.options = {
    globalAnnounceEnabled = false;
    relaysEnabled = false;
    natEnabled = false;
    localAnnounceEnabled = true;
  };
};
```

Si Syncthing tourne déjà comme service utilisateur, ne pas activer ce service
système : garder celui qui est en place.

Puis `sudo nixos-rebuild switch`. L'interface est à
<http://127.0.0.1:8384> ; lui donner un mot de passe quand elle le propose.

**Téléphone** : installer
[Syncthing-Fork](https://f-droid.org/packages/com.github.catfriend1.syncthingfork)
depuis F-Droid (l'appli officielle est abandonnée). Lui donner les
autorisations demandées, désactiver pour elle l'optimisation de la batterie et
vérifier ses « Conditions d'exécution » (Wi-Fi de la maison).

### 3. Associer et partager

1. Ajouter chaque appareil sur l'autre, avec son identifiant ou son code QR.
2. Sur le PC, ajouter le dossier du journal et le partager avec le téléphone.
3. Sur le téléphone, accepter le partage et choisir le dossier du journal,
   en mode « Envoyer et recevoir » des deux côtés.

   **Activer la gestion des versions (étape 4) au moment même d'ajouter le
   dossier sur le PC et de l'accepter sur le téléphone**, avant la première
   synchronisation.
4. Ouvrir ce même dossier dans MyDiary sur les deux appareils.

À l'ouverture du journal, MyDiary crée le fichier `.stignore` s'il manque, pour
que ses fichiers temporaires ne soient pas synchronisés. Ce fichier reste
propre à chaque appareil. S'il existait déjà, l'appli n'y touche pas : y
ajouter soi-même la ligne `(?d)*.tmp`.

### 4. Activer la corbeille de Syncthing

Sur **les deux** appareils, dès l'ajout du dossier, dans ses réglages :

- **PC** : onglet « Préservation des fichiers » (*File Versioning*), choisir
  « Style poubelle » (*Trash Can File Versioning*).
- **Téléphone** : « Gestion des versions », choisir « Corbeille ».

Un fichier supprimé ou remplacé par l'autre appareil est alors gardé dans
`.stversions/`. Sans cela, une suppression ou un déplacement accidentel du
dossier se propage sans retour possible. Ce n'est pas une sauvegarde : continuer à en faire.
La sauvegarde de MyDiary n'inclut pas `.stversions/`.

### 5. Rester sur le réseau de la maison

Sur le PC, la configuration ci-dessus désactive la découverte globale, les
relais et la traversée NAT. Sur le téléphone, dans les paramètres de
Syncthing-Fork, « Options Syncthing » : désactiver « Recherche globale »,
« Activer le relayage » et « Activer transfert d'adresses (NAT) » ; laisser
« Recherche locale ».

Modifier ensuite la même entrée des deux côtés avant la synchronisation donne
un conflit : la liste de MyDiary affiche un bandeau pour choisir.

## Tests

```sh
nix-shell --run 'flutter test && flutter analyze'
```
