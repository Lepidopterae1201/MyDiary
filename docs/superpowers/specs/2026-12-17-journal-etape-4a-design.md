# MyDiary, étape 4a : modèles et suivis personnalisés

Date : 2026-12-17. Références : cahier des charges, conceptions des étapes 1 à 3. Les points marqués **(proposé)** n'ont pas été discutés.

## Intention

Ne pas partir d'une page vide (un début de journal ou des idées à écrire), et suivre d'un jour à l'autre des choses comme les dépenses, les repas et le temps de sport, pour les voir ensuite dans des statistiques.

## Objectifs et limites

- Quatre modèles fournis, modifiables ; un modèle par défaut.
- Des suivis définis par l'auteur, saisis dans l'entrée, identiques sur tous les appareils.
- Hors sujet : les statistiques (étape suivante), les rappels, la personnalisation, les souvenirs, les filtres sur les suivis, des variables dans les modèles, renommer un suivi **(proposé)**.
- À éviter : écraser un texte déjà tapé, rendre illisible une entrée existante, perdre des valeurs.

## Approches

- **A. Fichiers cachés dans le dossier du journal** : synchronisés et sauvegardés ; conflits possibles.
- **B. Réglages de l'appli** : plus simple, mais à recréer sur chaque appareil.
- **C. Champs libres sans liste** : rien à configurer, mais saisie répétée et noms incohérents.

**Choisi : A.**

## Fichiers

Dans `.mydiary/`, à la racine du journal (dossier caché : jamais listé comme entrée ; synchronisé et sauvegardé) :

- `journal.yaml` : la liste des suivis (nom, type `nombre` ou `texte`, unité facultative) et le modèle par défaut.
- `modeles/<nom>.md` : un modèle par fichier, texte Markdown seul. Le nom doit être valide sur Android, Linux et Windows.

Tant qu'aucun modèle n'a été modifié, les quatre modèles fournis viennent de l'appli et rien n'est écrit, pour que deux appareils ne créent pas les mêmes fichiers chacun de leur côté **(proposé)**. À la première modification, les quatre sont écrits, pour qu'en modifier un ne fasse pas disparaître les autres.

Dans l'en-tête d'une entrée :

```yaml
suivis: {"Dépenses": 12.5, "Sport": 45, "Repas": "salade, riz au poulet"}
```

Un champ vide n'est pas écrit. Une valeur dont le suivi a été supprimé reste dans le fichier, s'affiche et est conservée à l'enregistrement. Un `suivis` qui n'est pas une liste nom → nombre ou texte rend l'entrée « brute » (jamais réécrite), comme les autres en-têtes inexploitables.

## Modèles fournis

**Le soir** (par défaut)

```
## Aujourd'hui
Qu'est-ce qui s'est passé ?

## Ce qui m'a fait du bien

## Ce qui m'a pesé

## Demain
```

**Trois bonnes choses**

```
Trois choses, même petites, qui se sont bien passées :
1.
2.
3.

Pourquoi la première ?
```

**Idées**

```
- Un moment que je veux garder
- Quelqu'un à qui j'ai pensé
- Une chose que j'ai apprise
- Ce que je n'ai dit à personne
```

**La semaine**

```
## Le meilleur moment

## Ce qui a avancé

## Ce que je veux changer
```

## Écrans

- **Nouvelle entrée :** le texte du modèle par défaut est déjà là. Un bouton « Modèle » permet d'en choisir un autre ou « Aucun » : il remplace le texte s'il est resté tel quel, sinon il s'ajoute à la fin **(proposé)**.
- Une entrée qui ne contient que le modèle intact, sans rien d'autre, n'est ni enregistrée ni gardée en brouillon **(proposé)**.
- **Suivis :** un champ par suivi sous les étiquettes et personnes. Les nombres acceptent la virgule ; une saisie qui n'est pas un nombre bloque l'enregistrement avec un message.
- **Lecture et conflits :** les valeurs sont affichées. L'écran des conflits doit les montrer : aucune différence cachée.
- **Brouillon :** il garde les valeurs des suivis.
- **Réglages :** créer et supprimer des suivis ; créer, modifier, supprimer un modèle et choisir celui par défaut (ou aucun). Un modèle supprimé va dans `.corbeille/`.
- Aucun suivi n'est créé d'avance **(proposé)**.

## Conflits de synchronisation sur ces fichiers **(proposé)**

- `journal.yaml` : les suivis des deux versions sont réunis, le modèle par défaut est celui du fichier principal. Au prochain enregistrement, la copie va dans `.corbeille/`. Un suivi supprimé d'un seul côté peut donc réapparaître.
- Un modèle : la version en conflit apparaît comme un modèle de plus, à garder ou supprimer.
- Un `journal.yaml` illisible n'est jamais réécrit : un message le signale, les entrées restent utilisables.

## Tests

Lecture et écriture de l'en-tête `suivis` (virgule, accents, valeur sans définition, en-tête invalide) ; réunion de deux `journal.yaml` ; modèle qui n'écrase pas un texte tapé ; brouillon ; écran des conflits ; sauvegarde et restauration incluant `.mydiary/`.

## Laissé à la réalisation

Disposition des écrans de réglages, découpage du code.
