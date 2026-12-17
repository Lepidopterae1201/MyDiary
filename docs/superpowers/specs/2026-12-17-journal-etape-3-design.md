# MyDiary, étape 3 : synchroniser le téléphone et le PC

Date : 2026-12-17. Références : cahier des charges, conceptions des étapes 1 et 2.

Les points marqués **(proposé)** n'ont pas été discutés : à confirmer à la relecture.

## Intention

Retrouver le même journal sur les deux appareils, sans cloud, sans perdre de texte quand une entrée est modifiée des deux côtés.

Les appareils sont souvent allumés en même temps à la maison : une synchro directe suffit.

## Approches

- **A. Syncthing transporte, l'appli gère les conflits.** Peu de code, transport éprouvé ; une seconde appli à installer.
- **B. Synchro intégrée à l'appli.** Une seule appli, mais association, chiffrement et reprises à écrire, et l'accès réseau à autoriser.
- **C. Syncthing seul.** Rien à développer ; les conflits apparaissent en double.

**Choisi : A.**

## Hors de l'étape 3

Serveur ou WebDAV, synchro hors de la maison, chiffrement en plus de celui de Syncthing (aucun tiers ne garde de copie), fusion ligne à ligne, historique des versions dans l'appli, synchro des réglages, du brouillon et du verrou.

## Ce que fait l'appli

L'appli ne parle jamais à Syncthing et n'a toujours aucun accès au réseau. Elle ne voit que des fichiers.

### Reconnaître un conflit

Syncthing renomme la version perdante `nom.sync-conflict-AAAAMMJJ-HHMMSS-APPAREIL.md`, à côté de `nom.md`.

- Ces fichiers ne sont plus des entrées : absents de la liste, de la recherche et des filtres.
- La liste affiche un bandeau « N entrées ont deux versions », avec « Voir ».

### Résoudre

Un écran par conflit montre les deux versions en entier (date de modification, humeur, étiquettes, personnes, texte), côte à côte sur PC, l'une sous l'autre sur téléphone.

- « Garder celle-ci » sur l'une des deux : l'autre va dans la corbeille.
- « Garder les deux » : la seconde devient une entrée ordinaire.
- Rien n'est jamais effacé. Les pièces jointes ne sont pas déplacées avec la version écartée.
- Supprimer ensuite l'une des deux entrées ne doit pas casser les photos de l'autre.
- Si `nom.md` n'existe plus, la version restante est proposée seule : la garder ou la mettre à la corbeille. **(proposé)**
- Plusieurs conflits sur la même entrée se traitent l'un après l'autre.
- Si un fichier change pendant la résolution, rien n'est modifié et l'écran se recharge.

### Rafraîchir

Appli au premier plan, la liste et l'entrée ouverte suivent les fichiers arrivés en 10 secondes au plus. **(proposé)** L'éditeur ouvert n'est pas modifié : l'enregistrement crée déjà une copie si le fichier a changé.

### Fichiers de service

- L'appli crée `.stignore` dans le journal s'il manque, pour que ses fichiers temporaires ne soient pas synchronisés. Elle ne modifie jamais un `.stignore` existant.
- La sauvegarde exclut `.stversions` et `.stignore`, comme `.stfolder`.

## Ce que fait l'auteur (guide dans le README)

1. Faire une sauvegarde sur chaque appareil avant la première association.
2. PC (NixOS) : activer le service Syncthing. Téléphone : installer Syncthing-Fork (l'appli officielle est abandonnée), autoriser l'arrière-plan.
3. Associer les appareils et partager le dossier du journal.
4. Activer la « corbeille » des versions de Syncthing sur les deux : une suppression ou un déplacement accidentel du dossier se propage sinon.
5. Désactiver la découverte globale et les relais : la synchro reste sur le réseau de la maison. **(proposé)**

L'appli ne modifie pas la configuration du système.

## Limites

- Deux pièces jointes différentes de même nom, ajoutées des deux côtés : Syncthing en renomme une, et la version B peut montrer la mauvaise. Les deux fichiers restent dans le dossier.
- La copie créée par l'appli quand un fichier change pendant l'édition reste une entrée ordinaire, hors du bandeau.

## Tests

- Unitaires : noms de conflit, chaque choix de résolution, fichier changé entre-temps, photos après suppression, sauvegarde sans fichiers Syncthing.
- Écran : bandeau, résolution au clavier, rafraîchissement.
- À la main, sur les deux appareils : modifier la même entrée hors ligne des deux côtés, puis résoudre.
