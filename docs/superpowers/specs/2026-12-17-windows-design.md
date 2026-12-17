# MyDiary : version Windows

Date : 2026-12-17. Les points marqués **(proposé)** n'ont pas été discutés.

## Intention

Une amie tient son journal sur Windows et Android, synchronisé par Syncthing. L'auteur l'aide à l'installer.

## Approches

- **A. GitHub Actions** : une machine Windows lance les tests et produit un zip. Rien à installer chez elle ; chaque essai prend quelques minutes.
- **B. PC ou machine virtuelle Windows** : retour plus direct, mais Flutter et Visual Studio à installer, et une construction à la main par version.

**Choisi : A.**

## À faire

- Cible `windows/` de Flutter.
- Chemins relatifs du journal toujours écrits avec `/`, sur toutes les plateformes.
- Tests qui passent sous Windows ; ceux qui reposent sur `chmod` ou sur la création de liens sont sautés là-bas si la machine ne le permet pas. **(proposé)**
- Flux `.github/workflows/windows.yml` : tests, construction, zip en artefact. Version de Flutter fixée à celle du projet (3.50.1). Lancement à chaque pousse sur `main` et à la demande. **(proposé)**
- README : décompresser le zip, avertissement de Windows (appli non signée), installer et associer Syncthing sous Windows, réglages identiques à ceux du guide actuel.

## Hors sujet

Installateur, signature, mises à jour automatiques, Windows Hello (verrouillage par code, comme sur Linux), iOS et macOS.

## Vérification

Le flux passe au vert. Puis, à la main sur un PC Windows : choisir un dossier, créer une entrée avec photo, la synchroniser avec le téléphone, résoudre un conflit. Ce dernier point ne peut pas être fait depuis le PC de l'auteur.
