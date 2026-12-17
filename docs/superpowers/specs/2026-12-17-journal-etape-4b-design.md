# MyDiary, étape 4b : statistiques des suivis

Date : 2026-12-17. Références : conception 4a (suivis), cahier des charges. Les points marqués **(proposé)** n'ont pas été discutés.

## Intention

Répondre d'un coup d'œil à « combien ai-je dépensé ce mois-ci ? » et « est-ce que je fais du sport régulièrement ? », à partir des suivis saisis dans les entrées.

## Objectifs et limites

- Un écran « Statistiques » : une carte par suivi de type **nombre** défini dans `journal.yaml`.
- Hors sujet : suivis de type texte (repas), statistiques générales (mots, humeur, nombre d'entrées), seuil minimum, export, rappels **(proposé)**.
- À éviter : des chiffres faux parce que l'index est périmé ; un écran lent sur un grand journal ; modifier un fichier du journal.

## Approches

- **A. Suivis dans l'index SQLite** : l'écran interroge l'index. Rapide ; changement de schéma, que l'index sait rattraper en se reconstruisant.
- **B. Relire tous les fichiers à l'ouverture** : simple, mais lent sur un grand journal.
- **C. Fichier de totaux synchronisé** : risque de conflits entre appareils.

**Choisi : A.**

## Données

- `IndexedEntries` gagne une colonne `trackers` (JSON, nom → nombre ou texte, `{}` si aucun ; entrée illisible ou brute : `{}`). `schemaVersion` passe à 3 ; la migration existante (table recréée, donc relue depuis les fichiers) suffit.
- Le jour d'une entrée est les 10 premiers caractères de sa `date` : le jour tel qu'écrit, sans conversion de fuseau.
- Par jour et par suivi, les valeurs des entrées du jour s'additionnent.
- Un jour compte pour la régularité si la somme du jour est **supérieure à 0** (« pas de minimum » : une valeur notée suffit ; 0 revient à ne rien avoir fait) **(proposé)**.
- Les suivis texte, et une valeur texte dans un suivi nombre, sont ignorés pour les calculs.

## Écran

Sélecteur de période : **Mois** (mois civil en cours, jusqu'à aujourd'hui), **3 mois**, **Année** (les 3 ou 12 derniers mois **(proposé)**). La comparaison porte sur la période précédente de même nature.

Par suivi nombre :

```
Dépenses (€)
  412 €   · période précédente : 380 €
  total par semaine : ▂▅▃▇▂▄▅▃
Sport (min)
  270 min · précédente : 310 min
  jours avec séance par semaine : 3 2 3 0 2 3 4 1 3 2 3 3
```

- Semaines du lundi au dimanche ; la semaine en cours est comptée jusqu'à aujourd'hui.
- Sans aucune valeur sur la période : « Rien noté sur cette période ».
- Sans suivi nombre défini : un message qui renvoie vers Réglages, Suivis.
- Seuls les suivis encore définis ont une carte **(proposé)**.
- Le nombre est affiché comme ailleurs (`formatNumber`), avec l'unité du suivi.
- Accessible : chaque barre ou chiffre a un texte lisible par TalkBack, pas seulement un dessin.
- Point d'entrée : un bouton « Statistiques » dans la liste des entrées **(proposé)**.

## À la charge du constructeur

Les requêtes drift, le dessin des barres (widgets simples, sans nouveau paquet), l'emplacement exact du bouton, les tests (somme par jour, semaines, comparaison, migration, entrée brute ou illisible).
