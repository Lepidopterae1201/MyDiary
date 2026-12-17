# MyDiary

Journal personnel hors ligne pour Android et Linux. Chaque entrée est un fichier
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
verrouillage. Pas encore : synchronisation.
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

**Code oublié (PC)** : quitter l'appli et supprimer le fichier du code,

```sh
rm ~/.local/share/dev.lepidopterae.my_diary/verrou.json
```

(ou `~/.local/share/my_diary/verrou.json` si ce dossier existait déjà ;
`$XDG_DATA_HOME` remplace `~/.local/share` s'il est défini). L'appli s'ouvre
alors sans verrou ; en choisir un nouveau dans les réglages.

**Limite** : le verrou protège l'appli, pas les fichiers. Les entrées restent
en clair dans le dossier du journal ; seul le chiffrement du disque ou du
téléphone les protège.

## Tests

```sh
nix-shell --run 'flutter test && flutter analyze'
```
