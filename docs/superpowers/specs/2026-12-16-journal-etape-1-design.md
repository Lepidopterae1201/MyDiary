# MyDiary, étape 1 : écrire, lire et modifier

Date : 2026-12-16. Référence : `Cahier des charges de l'appli de journal.md`.

Les points marqués **(proposé)** n'ont pas été discutés : à confirmer à la relecture.

## Intention

Un journal personnel sur Android et Linux, hors ligne, dont les données restent sous le contrôle de son auteur : des fichiers Markdown lisibles sans l'appli.

## Objectifs

- Créer, lire, modifier et supprimer des entrées Markdown, sur les deux plateformes.
- Ajouter à chaque entrée une humeur, des étiquettes, des personnes et des pièces jointes.
- Lister les entrées de la plus récente à la plus ancienne.

Terminé quand : on peut tenir son journal pendant une semaine sur le téléphone et sur le PC, et ouvrir chaque fichier dans un autre éditeur.

## Hors de l'étape 1

Recherche, filtres, export, sauvegarde, verrouillage, synchronisation, écran de corbeille (consulter, restaurer, vider), modèles, personnalisation, statistiques, connexions. Aucune permission réseau.

À éviter : un format que seule l'appli sait lire, ou des données qui n'existent que dans l'index.

## Contraintes et menace

- Protection voulue : perte ou vol d'un appareil. Les fichiers restent en clair ; le chiffrement du téléphone et du disque du PC les protège, puis le verrouillage de l'appli (étape 2). Le disque du PC doit donc être chiffré : au 2026-12-16, `/home` ne l'est pas (ext4 direct, d'après `lsblk`).
- Conséquence pour l'étape 3 : Syncthing chiffre déjà les transferts entre appareils. Pas de chiffrement supplémentaire tant qu'aucun tiers ne stocke de copie.
- Flutter 3.41.9 et SDK Android déjà installés (voir `Retro Music/retro-flutter`).

## Approches

| Approche | Pour | Contre |
|---|---|---|
| A. Fichiers seuls, liste en mémoire | Moins de code | Ralentit avec des milliers d'entrées |
| **B. Fichiers et index SQLite (`drift`)** | Recherche et statistiques rapides ensuite | Index à tenir à jour |

**B choisie** par l'auteur, conformément au cahier des charges. J'avais recommandé A.

## Stockage

```
<dossier du journal>/
  2026/12/
    2026-12-16-213045.md
    2026-12-16-213045/      pièces jointes de cette entrée
      photo.jpg
```

```markdown
---
date: 2026-12-16T21:30:45+01:00
humeur: 4
etiquettes: [travail]
personnes: [Sam]
---
Texte en Markdown, avec ![photo](2026-12-16-213045/photo.jpg)
```

- **(proposé)** Humeur de 1 à 5, facultative. La « note de la journée » viendra avec les suivis.
- Plusieurs entrées par jour sont possibles. Si un nom existe déjà, ajouter un suffixe, sans jamais écraser.
- Les champs d'en-tête inconnus sont conservés à la réécriture.
- Un fichier illisible (en-tête cassé) apparaît dans la liste en lecture brute et n'est jamais réécrit.
- Une pièce jointe est **copiée** dans le dossier ; l'original n'est pas touché. La retirer d'une entrée ne supprime pas le fichier.
- Dossier du journal choisi au premier lancement. Sur Android, il faut un dossier partagé (pour Syncthing plus tard), donc l'autorisation « accès à tous les fichiers ».

## Suppression

- Depuis l'écran de lecture, après confirmation.
- **(proposé)** Le fichier et son dossier de pièces jointes sont déplacés dans `<journal>/.corbeille/`, jamais effacés. La restauration se fait à la main jusqu'à l'écran de corbeille. L'index ignore ce dossier.

## Index

- Base SQLite dans le dossier privé de l'appli, jamais dans le journal (elle ne doit pas être synchronisée).
- Contenu : chemin, date de modification et taille du fichier, date de l'entrée, humeur, étiquettes, personnes, extrait.
- Mise à jour au démarrage et au retour au premier plan : relire les fichiers nouveaux ou modifiés, retirer les disparus.
- Jetable : la supprimer puis relancer l'appli la reconstruit entièrement.

## Écrans

```
Liste                    Lecture                 Édition
┌────────────────┐       ┌────────────────┐      ┌────────────────┐
│ 16 déc. · 4/5  │       │ ← 16 déc.   ✎  │      │ ← 16 déc.    ✓ │
│ Texte début…   │  →    │ rendu Markdown │  →   │ humeur ○○○●○   │
│ 15 déc. · 2/5  │       │ #travail · Sam │      │ étiquettes, qui│
│             (+)│       │ pièces jointes │      │ texte        📎│
└────────────────┘       └────────────────┘      └────────────────┘
```

**(proposé)** Interface en français, thème du système, navigation au clavier sur PC.

## Ne rien perdre

- **(proposé)** Brouillon sauvegardé automatiquement, dans le dossier privé de l'appli, et proposé à la reprise.
- Écriture atomique : fichier temporaire, puis renommage.
- Si le fichier a changé sur le disque pendant l'édition, enregistrer dans une nouvelle entrée et le signaler.
- Dossier inaccessible : message clair, brouillon conservé, index intact.

## Tests

- Lecture et écriture du format : aller-retour, champs inconnus, en-tête cassé, accents.
- Index : ajout, modification et suppression hors de l'appli, reconstruction.
- Suppression : entrée et pièces jointes déplacées, homonyme déjà dans la corbeille non écrasé.
- Enregistrement : collision de nom, modification concurrente.
- Essai manuel sur Linux et sur le téléphone.

## Laissé à la réalisation

Choix des paquets (rendu Markdown, sélection de fichiers, autorisations), organisation du code, environnement Nix du projet, apparence détaillée.
