# MyDiary, étape 4d : personnalisation de l'apparence

Date : 2026-12-18. Références : cahier des charges (« Couleur d'accentuation, thème clair ou sombre, police et taille »), `lib/theme.dart`. Les points marqués **(proposé)** n'ont pas été discutés.

## Intention

Adapter l'apparence à chaque appareil (la taille confortable d'un écran de PC n'est pas celle d'un téléphone).

## Objectifs et limites

- Quatre réglages : thème (Système, Clair, Sombre), couleur d'accentuation, police du texte du journal (huit au choix, dont quatre manuscrites), taille du texte du journal.
- **Propres à chaque appareil**, enregistrés dans l'appli (`SharedPreferencesAsync`), jamais dans le dossier du journal : ni synchronisés ni sauvegardés.
- Valeurs par défaut = l'apparence actuelle : Système, accent vert-bleu, Literata, taille 18.
- Hors sujet : couleur libre (code hexadécimal), des polices au-delà des huit, polices téléchargées ou importées,  interligne, largeur du texte, synchronisation des réglages, thèmes de papier différents **(proposé)**.
- À éviter : un contraste insuffisant (accent illisible sur le papier ou le fond sombre) ; perdre le réglage au redémarrage ; changer l'apparence du journal d'un autre appareil.

## Approches

- **A. Réglages de l'appareil dans `SharedPreferencesAsync`** : simple, déjà utilisé pour le dossier et le verrouillage.
- **B. Fichier dans `.mydiary/`** : partagé entre appareils, ce qui est contraire au choix.

**Choisi : A.**

## Réglages et valeurs

- **Thème :** Système (défaut), Clair, Sombre.
- **Accent :** une palette de 6 couleurs, chacune avec une valeur pour le papier clair et une pour le fond sombre, toutes lisibles sur ces fonds : Vert-bleu (défaut, les valeurs actuelles), Bleu, Violet, Rose, Orange, Vert **(proposé : noms et teintes à régler par le constructeur, contraste d'au moins 4,5:1 avec le papier)**.
- **Police du texte :** huit polices incluses dans l'appli (l'appli reste hors ligne), toutes sous licence OFL avec les accents français, fichiers de licence joints dans `assets/fonts/` comme pour Literata et Source Sans 3 :
  - Literata (défaut, serif) et Source Sans 3 (sans empattement), déjà présentes ;
  - lisibles : Atkinson Hyperlegible, Lora ;
  - manuscrites : Caveat, Kalam, Patrick Hand, Shantell Sans.
  Les fichiers viennent du dépôt officiel `google/fonts` (dossier `ofl/`) : environ 2,8 Mo de plus (dont Shantell Sans 1,3 Mo). Une police sans italique (Kalam, Patrick Hand) l'obtient synthétisée par Flutter pour l'italique du Markdown. L'interface reste en Source Sans 3.
  Dans l'écran « Apparence », chaque nom est écrit dans sa propre police, et l'aperçu montre un texte avec accents et chiffres. Les manuscrites sont signalées comme moins confortables sur un long texte **(proposé)**.
- **Taille du texte :** de 14 à 26, par pas de 1, défaut 18. S'applique à la lecture, à l'éditeur et à la vue d'un conflit (tout ce qui passe par `proseStyle`). La taille du système (accessibilité) s'applique en plus, comme aujourd'hui.

## Comportement

- Réglages, « Apparence » ouvre un écran avec les quatre réglages et un aperçu (un court texte rendu avec la police, la taille et l'accent choisis). Le changement s'applique tout de suite à toute l'appli et est enregistré à chaque modification.
- Un bouton « Rétablir » remet les valeurs par défaut.
- Au lancement, les réglages sont lus avant d'afficher la première page (pas de flash de l'ancien thème). Une valeur enregistrée inconnue (accent supprimé, taille hors bornes) retombe sur le défaut.
- Accessible : les choix ont des libellés ; le curseur annonce sa valeur.

## Mise en œuvre (esquisse)

- `AppearanceSettings` (valeurs) + `AppearanceController` (`ChangeNotifier`, lit/écrit les préférences) créé dans `main()` et passé à `MyDiaryApp`, qui reconstruit `MaterialApp` à chaque changement.
- `carnetTheme(Brightness, {accent})` prend l'accent ; une `ThemeExtension` (police, taille) lue par `proseStyle(context)`.
- Le détail du câblage est à la charge du constructeur.

## À la charge du constructeur

La palette exacte, les tests (valeurs par défaut, valeur inconnue, enregistrement et relecture, thème appliqué, accent différent clair/sombre, taille appliquée au texte du journal, aperçu, « Rétablir »), l'écran, la ligne dans Réglages, une section dans le README.
