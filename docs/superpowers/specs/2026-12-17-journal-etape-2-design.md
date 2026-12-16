# MyDiary, étape 2 : retrouver, sauvegarder, verrouiller

Date : 2026-12-17. Références : cahier des charges, conception de l'étape 1.

Les points marqués **(proposé)** n'ont pas été discutés : à confirmer à la relecture.

## Intention

Retrouver une entrée, sortir le journal de l'appli, ne pas le perdre avec un appareil, et empêcher qu'on l'ouvre sur un appareil déverrouillé.

## Trois lots, chacun utilisable seul

1. Recherche, filtres et favoris.
2. Sauvegarde, restauration et export.
3. Verrouillage.

## Hors de l'étape 2

Filtre par lieu (les entrées n'ont pas de lieu avant l'étape 5), sauvegarde automatique, archive protégée par mot de passe, chiffrement des fichiers, synchronisation, partage d'une entrée, import d'anciennes entrées, écran de corbeille.

## Recherche

- Sans accents ni majuscules (`ete` trouve `été`), par morceau de mot.
- Plusieurs mots : tous doivent être présents. **(proposé)**
- Porte sur le texte, les étiquettes et les personnes.
- Filtres combinables avec la saisie : une personne, une étiquette, une humeur, favoris seulement. **(proposé)** : une seule valeur par filtre.
- Résultats dans la liste habituelle, de la plus récente à la plus ancienne. `Ctrl+F` ouvre la recherche.
- L'index gagne le texte complet normalisé et le favori. Son schéma change : il est effacé et reconstruit depuis les fichiers.

## Favoris

Champ d'en-tête `favori: true`, activé par une étoile sur l'écran de lecture. Il est écrit dans le fichier, avec les mêmes protections qu'une modification. Une entrée illisible ne peut pas être mise en favori.

## Sauvegarde

- Une archive `journal-AAAA-MM-JJ-HHmmss.zip` de tout le dossier, corbeille comprise, fichiers temporaires exclus.
- Dans un dossier choisi par l'auteur et mémorisé. Refusé s'il est dans le journal.
- Écrite sous un nom temporaire, relue pour vérification, puis renommée. Une archive existante n'est jamais remplacée ni effacée.
- Sans figer l'interface.
- **(proposé)** Rappel dans la liste si la dernière sauvegarde a plus de 7 jours.
- L'archive n'est pas chiffrée.

## Restauration

**(proposé)** Le cahier des charges la prévoit, et une sauvegarde jamais restaurable ne sert à rien.

- Choisir une archive et un dossier **vide** : rien n'est jamais écrasé.
- Une archive dont un chemin sort du dossier est refusée en entier.
- L'appli propose ensuite d'ouvrir ce dossier comme journal.

## Export

**(proposé)** « Exporter les résultats » : une archive `.zip` des entrées affichées par la recherche, avec leurs pièces jointes, au même format que le journal.

## Verrouillage

- **(proposé)** Désactivé par défaut.
- Android : empreinte, visage ou code du téléphone, demandé par le système (`local_auth`). Impossible à activer si le téléphone n'a aucun verrouillage.
- Linux : un code propre à l'appli, d'au moins 4 caractères, conservé sous forme d'empreinte salée et lente à calculer, dans le dossier privé de l'appli.
- **(proposé)** Demandé à l'ouverture ; sur Android après 1 minute en arrière-plan ; sur PC après 5 minutes sans activité ou avec `Ctrl+L`.
- L'écran de verrouillage recouvre l'appli sans la fermer : une saisie en cours est conservée.
- **(proposé)** Sur Android, le contenu est masqué dans les applis récentes et les captures d'écran sont bloquées quand le verrouillage est actif.
- Code oublié sur PC : supprimer le fichier du verrou. Les fichiers du journal sont de toute façon en clair.

**Limite :** le verrouillage protège l'appli, pas les fichiers. Au 2026-12-16, `/home` n'était pas chiffré.

## Réglages

**(proposé)** Un écran « Réglages » : sauvegarder, restaurer, verrouillage, changer le dossier du journal.

## Tests

- Recherche : accents, plusieurs mots, chaque filtre et leur combinaison, index reconstruit.
- Favori : aller-retour, champs inconnus conservés, modification concurrente.
- Sauvegarde puis restauration : contenu identique ; dossier non vide refusé ; chemin malveillant refusé ; échec d'écriture sans archive partielle.
- Verrou : bon et mauvais code, délai, saisie conservée.
- Essai manuel sur le téléphone et sur Linux.

## Laissé à la réalisation

Choix des paquets (zip, empreinte du code), disposition détaillée des écrans dans le style « Carnet ».
