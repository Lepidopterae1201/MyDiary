# MyDiary, étape 4c : souvenirs, « Ce jour-là »

Date : 2026-12-18. Références : conception 4b (index, écran des statistiques), cahier des charges. Les points marqués **(proposé)** n'ont pas été discutés.

## Intention

Comparer d'une année à l'autre ce qui s'est passé à la même date.

## Objectifs et limites

- Un écran « Ce jour-là » : les entrées de la même date (mois et jour) des années passées, jour exact seulement.
- Hors sujet : images (galerie, étape 6), notification quotidienne (rappels), fenêtre de jours voisins, souvenir aléatoire à l'ouverture, filtres **(proposé)**.
- À éviter : mélanger deux journées sous une même année ; écran lent sur un grand journal ; modifier un fichier du journal.

## Approches

- **A. Lire l'index existant** : `IndexedEntry.date` suffit, aucun changement de schéma. Rapide.
- **B. Colonne « mois-jour » dans l'index** : requête SQL directe, mais migration inutile pour quelques milliers de lignes.

**Choisi : A**, filtrage en Dart sur les lignes déjà chargées par `watchEntries()`.

## Comportement

- Le jour d'une entrée = les 10 premiers caractères de `date` (comme les statistiques, sans conversion de fuseau) ; date ignorée si elle ne revient pas identique après analyse (`2026-02-30`).
- Point d'entrée : un bouton « Ce jour-là » dans la barre de la liste, à côté de « Statistiques » **(proposé)**. L'écran part de la date du jour.
- Un sélecteur de date change la date regardée (anniversaire, etc.) ; seuls le mois et le jour comptent, l'année du sélecteur est ignorée.
- Un 29 février regarde aussi le 28 février des années non bissextiles ; le 28 février d'une année non bissextile n'inclut pas le 29 **(proposé)**.
- Les années vont de la plus récente à la plus ancienne, sans l'année en cours. Une année avec plusieurs entrées les montre toutes, la plus récente d'abord.
- Une ligne : année, humeur « n/5 » si présente, extrait, étiquettes (`#nom`) et personnes. Toucher une ligne ouvre l'entrée (lecture).
- Les années sans entrée entre la plus ancienne entrée du jour et l'année en cours : « Rien d'écrit ce jour-là » ; avant la plus ancienne, rien.
- Aucune entrée à cette date : « Aucun souvenir à cette date. » Avant la première émission de l'index : indicateur de chargement.
- Accessible : une ligne = un libellé lisible (« 2025, humeur 4 sur 5, extrait… »).

## À la charge du constructeur

La fonction pure de sélection (par date, année par année) avec ses tests (29 février, plusieurs entrées, date impossible, années sans entrée), l'écran, l'emplacement exact du bouton, l'ouverture d'une entrée comme le fait la liste, les tests d'écran, une ligne dans le README.
