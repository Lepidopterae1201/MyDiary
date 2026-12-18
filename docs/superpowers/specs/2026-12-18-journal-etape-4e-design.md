# MyDiary, étape 4e : rappel du soir

Date : 2026-12-18. Références : cahier des charges (« Rappels quotidiens réglables »), conception 4d (réglages propres à l'appareil). Les points marqués **(proposé)** n'ont pas été discutés.

## Intention

Être rappelé d'écrire le soir, à heure fixe, sans l'être quand l'entrée du jour est déjà écrite.

## Objectifs et limites

- Un seul rappel par jour, à une heure que l'auteur règle lui-même (21 h 00 par défaut), désactivé tant qu'il n'est pas activé **(proposé)**.
- Il se tait si une entrée existe déjà pour le jour même.
- **Téléphone seulement** : sur PC (Linux, Windows) une notification n'apparaît que si l'appli tourne ; la tuile l'indique et reste inactive **(proposé)**.
- Réglage propre à l'appareil (`SharedPreferencesAsync`), comme l'apparence, jamais dans le dossier du journal.
- Hors sujet : plusieurs rappels, jours de la semaine, texte personnalisé, actions dans la notification, rappels qui lisent le journal en arrière-plan, rappels sur PC **(proposé)**.
- À éviter : un rappel alors que l'entrée du jour existe ; un rappel perdu au redémarrage du téléphone ; une permission réseau (aucune) ; demander la permission de notifier avant que l'auteur n'active le rappel.

## Approches

- **A. Notifications locales programmées par Android** (`flutter_local_notifications`) : arrivent appli fermée ; l'appli reprogramme à chaque ouverture, reprise, enregistrement et synchronisation.
- **B. Tâche de fond (WorkManager)** qui lit l'index puis notifie : saurait qu'une entrée est arrivée par Syncthing sans ouvrir l'appli, mais lourd (moteur Flutter en arrière-plan, fiabilité variable selon le fabricant).
- **C. Notification périodique quotidienne fixe** : simple, mais ne peut pas se taire quand l'entrée existe.

**Choisi : A.** Limite assumée : si l'entrée du jour est ajoutée par Syncthing (écrite sur le PC) sans que l'appli du téléphone soit ouverte, le rappel sonne quand même ce soir-là.

## Comportement

- Une notification est programmée et se répète chaque jour à la même heure ; chaque enregistrement, reprise ou synchro la remplace (identifiant fixe), par la première occurrence de demain si une entrée est déjà datée du jour : « MyDiary » / « Et si vous écriviez quelques lignes ce soir ? » **(proposé)**. Toucher la notification ouvre l'appli.
- Date du prochain rappel, calculée par une fonction pure à partir de l'heure choisie, de l'instant présent et de « une entrée existe pour aujourd'hui » : s'il y a déjà une entrée aujourd'hui, ou si l'heure d'aujourd'hui est passée → demain à l'heure choisie ; sinon aujourd'hui à l'heure choisie.
- « Une entrée existe aujourd'hui » : une ligne de l'index dont le jour (10 premiers caractères de `date`, comme les statistiques) est la date locale d'aujourd'hui.
- Reprogrammé à : l'ouverture de l'appli, le retour au premier plan, l'enregistrement d'une entrée, la fin d'une synchronisation de l'index, le changement de réglage. Désactiver le rappel annule la notification programmée.
- Redémarrage du téléphone : le récepteur de démarrage du plugin reprogramme la notification (permission `RECEIVE_BOOT_COMPLETED`).

## Réglages

Réglages, tuile « Rappel du soir » avec un interrupteur et l'heure (sélecteur d'heure, 24 h). Activer demande, au moment de l'activation seulement : la permission de notifications (Android 13 et suivants) et celle des alarmes exactes pour sonner à l'heure. Refusée : l'interrupteur reste éteint avec un message qui dit quoi autoriser dans les réglages d'Android. Sans alarmes exactes, la notification peut être décalée de quelques minutes : l'appli le dit et programme quand même **(proposé)**.

## Dépendances

`flutter_local_notifications` et `timezone` (utilisée par ce plugin pour programmer à une date précise). Permissions Android : `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM` (ou `USE_EXACT_ALARM` si elle convient à un journal personnel : à choisir par le constructeur après vérification de la documentation), `RECEIVE_BOOT_COMPLETED`. Aucune permission réseau.

## À la charge du constructeur

La fonction pure du prochain rappel (avec ses tests : heure passée, entrée aujourd'hui, minuit, changement d'heure), l'abstraction de planification derrière `Device` (une fausse en test), le câblage dans l'appli et dans l'enregistrement, la tuile et ses tests, le manifeste Android, le README, la vérification que l'APK se construit.
