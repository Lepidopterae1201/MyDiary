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

Pas encore : recherche, export, sauvegarde, verrouillage, synchronisation.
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

`Ctrl+S` enregistre, `Échap` revient en arrière.

## Tests

```sh
nix-shell --run 'flutter test && flutter analyze'
```
