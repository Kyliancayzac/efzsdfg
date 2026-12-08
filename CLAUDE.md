# Skyfjord — jeu Roblox de vikings et de dragons (nom provisoire)

Le jeu vit dans `jeu-dragons/`. Les fichiers HTML à la racine (site F1) n'ont rien à voir : ne pas y toucher.

## Le propriétaire et la méthode de travail
- Débutant complet. Il ne veut **rien installer et ne rien faire hors de Roblox Studio**.
- Livrable de chaque phase : **un seul fichier** `jeu-dragons/livrables/Skyfjord.rbxlx`, construit avec
  `rojo build default.project.json -o livrables/Skyfjord.rbxlx`, envoyé au propriétaire et poussé sur la branche.
- Il l'ouvre dans Studio (double-clic ou Fichier > Ouvrir) et teste. Instructions en **français simple, clics exacts**.
- Travail par phases jouables ; à la fin de chaque phase : ce qui est fait, quoi tester, puis **attendre son OK**.
- Comme il ne modifie pas le fichier, tout le monde (map, terrain, éclairage, UI) est produit par le code
  ou par `default.project.json`. Si un jour il modifie la map dans Studio, il faudra changer de méthode
  (sinon ses modifications seraient écrasées par le fichier suivant).

## Vision
Monde ouvert multijoueur de vikings et de dragons qui **évoque l'ambiance** des films de dragons vikings
(émerveillement du premier vol, lien avec son dragon, danger, humour viking, musique épique),
dans un **univers 100 % original** : aucun nom, personnage, lieu, design ou fichier des films
(marques DreamWorks ; risque DMCA et de suppression du jeu). Ne jamais écrire Berk, Krokmou, Harold, Furie Nocturne, etc.

Noms provisoires : jeu « Skyfjord », village-hub « Halvik », zone secrète « Le Sanctuaire Caché »
(lieu Roblox séparé, accessible par téléportation). Espèces : Écaillevent (départ), Cornebrûle, Fouette-Brume,
Givrecroc, Aile-Corail, Grondetonnerre, Luminaile (légendaire), boss Titan des Laves.

Piliers : 1) apprivoiser et élever, 2) vol libre (priorité absolue), 3) combats et raids coop, 4) histoire et quêtes.
Langue : anglais de base + traduction française complète (LocalizationTable) — à confirmer avec le propriétaire.
Map : environ ±20 000 studs autour de l'origine (au-delà, la précision physique de Roblox se dégrade).

## Architecture (Rojo + Luau `--!strict`)
```
jeu-dragons/src/
├── shared/  -> ReplicatedStorage.Shared   (lisible par les clients : rien de secret)
│   ├── Config.luau          réglages publics (nom du jeu, ids audio, trajet du dragon du menu)
│   ├── Settings.luau / Strings.luau   réglages joueur valides · textes FR/EN (Strings.get)
│   ├── Types.luau           types qui traversent client/serveur
│   ├── Net.luau             LISTE UNIQUE des RemoteEvents + limite de fréquence + validation
│   ├── Data/ProfileSchema   profil joueur : défauts, versions, migrations (module pur)
│   ├── Util/                Signal, RateLimiter (pur), Guard (validation des entrées client), Spline
│   └── World/               Halvik (plan du village), Heightmap + Noise (relief déterministe, partagé)
├── server/  -> ServerScriptService.Server
│   ├── init.server.luau     LE seul Script serveur : Net.setupServer(), puis init() de tous les systèmes, puis start()
│   ├── Systems/             un ModuleScript par système (PlayerData, WorldBuilder, SpawnService, SettingsService, VillageLife)
│   └── World/               TerrainWriter (WriteVoxels par morceaux), BuildingKit (bâtiments en Parts)
└── client/  -> StarterPlayerScripts.Client
    ├── init.client.luau     LE seul LocalScript : init() puis start() des controllers
    ├── Controllers/         un ModuleScript par sujet (MainMenu, SettingsPanel, GameHud, QualityManager, AudioController…)
    └── Lib/                 Ui (styles), MenuDragon, Intro
jeu-dragons/src/first/Loading.client.luau -> ReplicatedFirst : écran de chargement (SEULE exception au « un seul LocalScript »)
```
Règles :
- Pas de `_G`/`shared`. `require` explicites. Communication entre systèmes par `Signal`.
- Serveur autoritaire. Toute remote client->serveur se déclare dans `Net.luau` (capacité/recharge)
  et s'écoute avec `Net.onServer(name, validateur, handler)` ; les validateurs utilisent `Guard`.
- Le reste du jeu ne touche jamais au DataStore : `PlayerData.get(player)` donne le profil en mémoire.
  Changer la forme du profil = `CURRENT_VERSION + 1` + migration dans `ProfileSchema`.
- Les modules purs (sans `require` ni API Roblox) sont testés avec Lune : `lune run tests/run.luau`.
- La map n'est PAS dans le fichier : WorldBuilder la construit au démarrage (graine fixe), puis
  `workspace:GetAttribute("WorldReady")`. `CharacterAutoLoads = false` : le personnage apparaît sur JOUER (RequestSpawn).
- Vol (Phase 2) : le client simule (network ownership), le serveur valide vitesse/téléportation et ramène
  à la dernière position valide. Toutes les récompenses sont décidées côté serveur.

## Vérifications avant chaque livraison (depuis `jeu-dragons/`)
- `stylua src tests` (formatage) · `selene src` (lint ; `roblox.yml` est généré localement, non versionné)
- `lune run tests/run.luau` (tests de la logique pure)
- `rojo build default.project.json -o livrables/Skyfjord.rbxlx`
- `lune run tests/sim/scenarios.luau` : **simulateur** (`tests/sim/RobloxSim.luau`) qui exécute le VRAI code du
  `.rbxlx` dans un faux Roblox (serveurs, clients, remotes, DataStore partagé avec pannes, horloge accélérée,
  vérification des classes/propriétés/types via la base de réflexion Roblox). Horloge ÉVÉNEMENTIELLE : le temps de jeu
  n'avance que quand tous les fils attendent (un calcul lourd = 0 s de jeu ; `task.wait()` = 1/60 s). Un 2e argument
  filtre les scénarios par nom. ~5 min (chaque monde se construit). Studio ne tourne pas sur Linux :
  c'est notre façon de « tester le jeu ». Chaque nouveau système = de nouveaux scénarios. Ne simule pas la
  physique ni le rendu : le vol (Phase 2) aura besoin de modules de logique pure testables + test Studio du propriétaire.
- Pas de luau-lsp dans le conteneur cloud (GitHub releases bloquées) : relire attentivement les types stricts.
- Outils installés via `cargo install` (rojo, stylua, selene, lune). Selene ne peut pas télécharger l'API dump
  tout seul ici : récupérer `API-Dump.json` depuis raw.githubusercontent.com (MaximumADHD/Roblox-Client-Tracker)
  et générer `roblox.yml` avec une version de selene qui le lit en local.

## Avancement
- [x] Phase 0 — architecture, réseau sécurisé, sauvegarde (verrou de session, retries, autosave,
      BindToClose, versions), panneau de diagnostic, tests, simulateur. **Testée par le propriétaire dans Studio : OK**
      (panneau affiché, mode Mémoire, Visites : 1).
- [ ] Phase 1 — menu cinématique, ambiance (ciel, nuages, post-effets, qualité auto), village de Halvik jouable.
      **Livrée, 30/30 scénarios : en attente du test du propriétaire dans Studio.** Bâtiments en Parts (provisoires),
      musique muette tant que le propriétaire n'a pas choisi d'ids audio (Config.AUDIO).
- [ ] Phase 2 — vol complet (PC/manette/mobile, caméra, effets, validation serveur)
- [ ] Phase 3 — dragons : obtention, dressage, sauvegarde
- [ ] Phase 4 — grande map (nid, archipel, Sanctuaire, streaming)
- [ ] Phase 5 — combats et raids
- [ ] Phase 6 — histoire, quêtes, cinématiques
- [ ] Phase 7 — monétisation et finition de l'interface
- [ ] Phase 8 — optimisation, tests, sécurité, publication

## Décisions en attente du propriétaire
- Musiques : ids audio de la Boîte à outils de Studio (menu épique, village, vent) à mettre dans Config.AUDIO
- Nom final du jeu et du village · langue (EN + FR recommandé)
- Modèles 3D Meshy : il ne veut rien faire hors Studio → il faudra soit sa clé API Meshy (formulaire sécurisé),
  soit rester sur des modèles construits en code. L'import des meshes dans Roblox demande aussi une publication
  sur son compte (API Open Cloud avec sa clé, ou import dans Studio).
