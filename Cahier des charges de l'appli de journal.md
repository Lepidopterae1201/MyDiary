# Cahier des charges de l’appli de journal

Dec 16, 2026 · @Alexandre

Une appli de journal personnelle, sur Android et PC, qui fonctionne hors ligne et garde les données sous mon contrôle.

## Principes

- Les entrées sont des fichiers Markdown, avec les pièces jointes à côté.
- Toute connexion à un service est désactivée par défaut et s’active séparément.
- L’appli reste utilisable sans réseau.

## Fonctionnalités

### Écriture

- Markdown et habillage du texte
- Humeur et note de la journée
- Étiquettes et personnes (avec qui j’ai passé la journée)
- Suivis personnalisés, chiffres ou texte
- Fichiers audio et autres pièces jointes
- Compteurs de mots et de caractères
- Insertion de l’horodatage, liens vers d’autres entrées
- Modèles, dont un par défaut
- Sauvegarde automatique du brouillon

### Retrouver et relire

- Recherche, filtres (personne, humeur, lieu, étiquette), favoris
- Vue calendrier et carte
- Souvenirs : entrées et images des années passées
- Gestion des pièces jointes et des mots-clés
- Statistiques du journal

### Personnalisation et confort

- Couleur d’accentuation, thème clair ou sombre, police et taille
- Rappels quotidiens réglables
- Widget, raccourci clavier, « partager vers le journal », dictée vocale
- Contraste suffisant et navigation au clavier

### Données et sécurité

- Verrouillage par code ou biométrie, chiffrement avant synchronisation
- Synchronisation entre appareils, gestion des conflits
- Sauvegarde, restauration, historique des versions, corbeille
- Import d’anciennes entrées, export et partage

## Connexions

| Source | Ce qu’on récupère | Comment |
| --- | --- | --- |
| Agenda (Proton ou Google) | Événements du jour | Lien ICS en lecture seule : partage Proton ([abonnement payant](https://proton.me/support/share-calendar), inclus dans mon offre Family à confirmer) ou adresse secrète iCal de Google Agenda |
| Galerie | Photos du jour | Accès aux médias Android |
| Météo et température | Conditions au lieu de l’entrée | Service météo, par exemple Open-Meteo |
| Phases lunaires | Phase du jour | Calcul dans l’appli |
| Temps sur Instagram et Discord | Durée d’utilisation | Statistiques d’utilisation d’Android, avec autorisation |
| GitHub | Activité du jour | API GitHub avec jeton personnel |
| MyLudo | Collection ou parties | Import d’un export, s’il existe (à vérifier) |

Le lien ICS de l’agenda donne accès à l’agenda : il se stocke comme un mot de passe, au même titre que le jeton GitHub.

## Choix techniques

Ces choix sont des propositions, à ajuster.

- **Framework :** Flutter, pour partager le code entre Android et Linux.
- **Stockage :** fichiers Markdown pour les entrées, base SQLite locale comme index de recherche, reconstructible.
- **Synchronisation :** Syncthing sur le dossier du journal au départ. C’est une synchro directe entre appareils, pas un cloud.
- **Cloud :** WebDAV en option plus tard, si les appareils sont rarement allumés en même temps.
- **Secrets :** jetons et clé de chiffrement dans le coffre du système, jamais dans le dépôt.

## Étapes

Chaque étape doit être utilisable et testée avant la suivante.

1. Écrire, lire et modifier des entrées Markdown, avec étiquettes, personnes, humeur et pièces jointes.
2. Recherche, export, sauvegarde et verrouillage.
3. Synchronisation entre le téléphone et le PC, avec chiffrement et conflits.
4. Modèles, personnalisation, rappels, statistiques et souvenirs.
5. Météo, carte et phases lunaires.
6. Galerie, agenda (Proton et Google), temps d’écran, GitHub, puis MyLudo.
