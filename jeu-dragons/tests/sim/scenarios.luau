--!nocheck
-- Scénarios de jeu exécutés sur le VRAI fichier livré (livrables/Skyfjord.rbxlx) dans le simulateur.
--   lune run tests/sim/scenarios.luau [chemin/vers/Skyfjord.rbxlx] [filtre sur le nom]

local fs = require("@lune/fs")
local process = require("@lune/process")

local Sim = require("./RobloxSim")

local placePath = process.args[1] or "livrables/Skyfjord.rbxlx"
local placeFile = fs.readFile(placePath)

local STORE = "PlayerData_v1"
local function key(userId: number): string
	return `u_{userId}`
end

local results = {}

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

-- Lance un scénario. allowedWarnings : motifs d'avertissements attendus (les autres font échouer).
local filter = process.args[2] -- optionnel : ne lance que les scénarios dont le nom contient ce texte

local function scenario(name: string, allowedWarnings: { string }, fn: () -> ())
	if filter and not string.find(name, filter, 1, true) then
		return
	end
	Sim.resetLog()
	local ok, err = pcall(fn)
	Sim.wait(0.5)
	Sim.killAll()
	local problems = {}
	if not ok then
		table.insert(problems, tostring(err))
	end
	for _, e in Sim.log.errors do
		table.insert(problems, "ERREUR d'exécution : " .. e)
	end
	for _, w in Sim.log.warnings do
		local expected = false
		for _, pattern in allowedWarnings do
			if string.find(w, pattern, 1, true) then
				expected = true
				break
			end
		end
		if not expected then
			table.insert(problems, "avertissement inattendu : " .. w)
		end
	end
	table.insert(results, { name = name, problems = problems })
	if #problems == 0 then
		print(`  ✔ {name}`)
	else
		print(`  ✘ {name}`)
		for _, p in problems do
			print(`      - {p}`)
		end
	end
end

local function screenHas(player, text: string, timeout: number?): boolean
	return Sim.waitUntil(function()
		return string.find(Sim.readScreen(player), text, 1, true) ~= nil
	end, timeout or 15)
end

local function onlineServer(backend, jobId: string)
	local world = Sim.newServer({ placeFile = placeFile, backend = backend, studio = false, jobId = jobId })
	Sim.startServer(world)
	return world
end

local function hasPrint(text: string): boolean
	for _, line in Sim.log.prints do
		if string.find(line, text, 1, true) then
			return true
		end
	end
	return false
end

print(`Simulation de {placePath}\n`)
print("Démarrage et affichage")

scenario(
	"Studio, jeu jamais publié : démarre en mode Mémoire et affiche le panneau",
	{ "mode MÉMOIRE" },
	function()
		local backend = Sim.newBackend()
		backend.unpublished = true
		local world = Sim.newServer({ placeFile = placeFile, backend = backend, studio = true })
		Sim.startServer(world)
		local player = Sim.addPlayer(world, 101)
		check(
			screenHas(player, "Visites : 1"),
			"le panneau n'affiche pas « Visites : 1 » :\n" .. Sim.readScreen(player)
		)
		check(screenHas(player, "désactivée"), "le panneau n'indique pas le mode Mémoire")
		check(screenHas(player, "SKYFJORD"), "le titre n'apparaît pas")
		check(hasPrint("[serveur] [Server] démarré"), "le serveur n'a pas affiché « démarré »")
		check(hasPrint("[Client] démarré"), "le client n'a pas affiché « démarré »")
		check(backend.writes == 0, "rien ne doit être écrit en mode Mémoire")
		print("      Écran du joueur :\n        " .. string.gsub(Sim.readScreen(player), "\n", "\n        "))
	end
)

scenario(
	"Studio publié mais sans accès aux API : mode Mémoire, pas de plantage",
	{ "mode MÉMOIRE" },
	function()
		local backend = Sim.newBackend()
		backend.noApiAccess = true
		local world = Sim.newServer({ placeFile = placeFile, backend = backend, studio = true })
		Sim.startServer(world)
		local player = Sim.addPlayer(world, 102)
		check(screenHas(player, "désactivée"), "mode Mémoire attendu")
		Sim.shutdown(world)
	end
)

scenario("Studio avec accès aux API : vraie sauvegarde", {}, function()
	local backend = Sim.newBackend()
	local world = Sim.newServer({ placeFile = placeFile, backend = backend, studio = true })
	Sim.startServer(world)
	local player = Sim.addPlayer(world, 103)
	check(screenHas(player, "activée ✔"), "mode DataStore attendu")
	Sim.shutdown(world)
	local record = Sim.readStore(backend, STORE, key(103))
	check(record and record.lock == nil, "le verrou doit être libéré à l'arrêt")
end)

print("\nSauvegarde en ligne")

scenario("Première visite, départ, retour sur un autre serveur : Visites 1 puis 2", {}, function()
	local backend = Sim.newBackend()
	local a = onlineServer(backend, "serveurA")
	local player = Sim.addPlayer(a, 1)
	check(screenHas(player, "Visites : 1"), "Visites : 1 attendu")
	check(screenHas(player, "activée ✔"), "mode DataStore attendu")
	Sim.removePlayer(a, player)
	check(
		Sim.waitUntil(function()
			local r = Sim.readStore(backend, STORE, key(1))
			return r ~= nil and r.lock == nil and r.data.stats.visits == 1
		end, 20),
		"après le départ : profil sauvegardé et verrou libéré attendus"
	)
	local b = onlineServer(backend, "serveurB")
	local again = Sim.addPlayer(b, 1)
	check(screenHas(again, "Visites : 2"), "Visites : 2 attendu au retour :\n" .. Sim.readScreen(again))
end)

scenario("Pannes temporaires du DataStore : le jeu réessaie et charge", { "tentative" }, function()
	local backend = Sim.newBackend()
	backend.failNext = 3
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 2)
	check(screenHas(player, "Visites : 1", 40), "le profil aurait dû se charger après les pannes")
	check(player.kickMessage == nil, "le joueur n'aurait pas dû être expulsé")
end)

scenario("Panne totale du DataStore : expulsion propre, rien n'est écrasé", { "tentative" }, function()
	local backend = Sim.newBackend()
	Sim.writeStore(backend, STORE, key(3), { data = { version = 1, coins = 500 }, savedAt = 0 })
	backend.failAlways = true
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 3)
	check(
		Sim.waitUntil(function()
			return player.kickMessage ~= nil
		end, 60),
		"le joueur aurait dû être expulsé"
	)
	check(
		string.find(player.kickMessage, "Impossible de charger", 1, true),
		"mauvais message : " .. player.kickMessage
	)
	check(backend.writes == 0, "aucune écriture attendue")
	check(
		Sim.readStore(backend, STORE, key(3)).data.coins == 500,
		"les pièces du joueur ont été touchées !"
	)
end)

scenario(
	"Donnée corrompue : expulsion, jamais de profil vide qui écraserait la sauvegarde",
	{ "tentative" },
	function()
		local backend = Sim.newBackend()
		Sim.writeStore(backend, STORE, key(4), "n'importe quoi")
		local world = onlineServer(backend, "A")
		local player = Sim.addPlayer(world, 4)
		check(
			Sim.waitUntil(function()
				return player.kickMessage ~= nil
			end, 60),
			"le joueur aurait dû être expulsé"
		)
		check(Sim.readStore(backend, STORE, key(4)) == "n'importe quoi", "la donnée a été écrasée")
	end
)

scenario("Profil ancien et incomplet : complété automatiquement, valeurs conservées", {}, function()
	local backend = Sim.newBackend()
	Sim.writeStore(
		backend,
		STORE,
		key(5),
		{ data = { version = 1, coins = 77, stats = { visits = 9 } }, savedAt = 0 }
	)
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 5)
	check(screenHas(player, "Visites : 10"), "Visites : 10 attendu :\n" .. Sim.readScreen(player))
	Sim.removePlayer(world, player)
	check(
		Sim.waitUntil(function()
			local r = Sim.readStore(backend, STORE, key(5))
			return r.lock == nil and r.data.coins == 77 and r.data.settings ~= nil
		end, 20),
		"profil complété + pièces conservées attendus"
	)
end)

print("\nAnti-duplication (verrou de session)")

scenario("Même joueur sur 2 serveurs : le 2e attend que le 1er ait fini de sauvegarder", {}, function()
	local backend = Sim.newBackend()
	local a = onlineServer(backend, "A")
	local b = onlineServer(backend, "B")
	local onA = Sim.addPlayer(a, 6)
	check(screenHas(onA, "Visites : 1"), "chargement sur A attendu")
	local onB = Sim.addPlayer(b, 6)
	Sim.wait(8)
	check(
		not string.find(Sim.readScreen(onB), "Visites", 1, true),
		"B ne doit PAS charger tant que A tient le verrou"
	)
	Sim.removePlayer(a, onA)
	check(
		screenHas(onB, "Visites : 2", 40),
		"B aurait dû charger après la sauvegarde de A :\n" .. Sim.readScreen(onB)
	)
	check(onB.kickMessage == nil, "le joueur n'aurait pas dû être expulsé")
end)

scenario(
	"Verrou récent d'un serveur qui ne répond plus : expulsion avec message, rien d'écrasé",
	{},
	function()
		local backend = Sim.newBackend()
		Sim.writeStore(backend, STORE, key(8), {
			data = { version = 1, coins = 1234 },
			lock = { session = "serveurFantome", time = math.floor(1_800_000_000 + Sim.now()) },
			savedAt = 0,
		})
		local world = onlineServer(backend, "A")
		local player = Sim.addPlayer(world, 8)
		check(
			Sim.waitUntil(function()
				return player.kickMessage ~= nil
			end, 60),
			"le joueur aurait dû être expulsé"
		)
		check(
			string.find(player.kickMessage, "en cours de sauvegarde", 1, true),
			"mauvais message : " .. player.kickMessage
		)
		local record = Sim.readStore(backend, STORE, key(8))
		check(
			record.lock.session == "serveurFantome" and record.data.coins == 1234,
			"la sauvegarde a été touchée"
		)
	end
)

scenario("Verrou périmé (serveur planté il y a longtemps) : repris automatiquement", {}, function()
	local backend = Sim.newBackend()
	Sim.writeStore(backend, STORE, key(9), {
		data = { version = 1, coins = 50, stats = { visits = 3 } },
		lock = { session = "serveurPlante", time = math.floor(1_800_000_000 + Sim.now() - 3600) },
		savedAt = 0,
	})
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 9)
	check(screenHas(player, "Visites : 4"), "le profil aurait dû être repris :\n" .. Sim.readScreen(player))
end)

scenario(
	"Verrou volé pendant la partie : expulsion, l'autre serveur n'est pas écrasé",
	{ "verrou perdu" },
	function()
		local backend = Sim.newBackend()
		local world = onlineServer(backend, "A")
		local player = Sim.addPlayer(world, 10)
		check(screenHas(player, "Visites : 1"), "chargement attendu")
		local record = Sim.readStore(backend, STORE, key(10))
		record.lock = { session = "autreServeur", time = math.floor(1_800_000_000 + Sim.now()) }
		record.data.coins = 999
		check(
			Sim.waitUntil(function()
				return player.kickMessage ~= nil
			end, 200),
			"le joueur aurait dû être expulsé à la sauvegarde auto suivante"
		)
		local after = Sim.readStore(backend, STORE, key(10))
		check(
			after.lock.session == "autreServeur" and after.data.coins == 999,
			"les données de l'autre serveur ont été écrasées"
		)
	end
)

print("\nSauvegardes automatiques et arrêt du serveur")

scenario(
	"Sauvegarde automatique : écrite toutes les ~60 s, verrou rafraîchi, temps de jeu compté",
	{},
	function()
		local backend = Sim.newBackend()
		local world = onlineServer(backend, "A")
		local player = Sim.addPlayer(world, 30) -- 1re sauvegarde auto vers 60 + 30 s
		check(screenHas(player, "Visites : 1"), "chargement attendu")
		local writesAfterLoad = backend.writes
		Sim.wait(100)
		check(
			backend.writes == writesAfterLoad + 1,
			`1 sauvegarde auto attendue, obtenu {backend.writes - writesAfterLoad}`
		)
		local record = Sim.readStore(backend, STORE, key(30))
		check(record.lock and record.lock.session == "A", "le verrou doit rester tenu pendant la partie")
		check(
			record.data.stats.playTime >= 80,
			`temps de jeu attendu >= 80 s, obtenu {record.data.stats.playTime}`
		)
		Sim.wait(65)
		check(backend.writes == writesAfterLoad + 2, "2e sauvegarde auto attendue")
	end
)

scenario(
	"Arrêt du serveur avec 3 joueurs : tout est sauvegardé et libéré en moins de 25 s",
	{},
	function()
		local backend = Sim.newBackend()
		local world = onlineServer(backend, "A")
		local players = {}
		for id = 11, 13 do
			players[id] = Sim.addPlayer(world, id)
		end
		for id = 11, 13 do
			check(screenHas(players[id], "Visites : 1"), "chargement attendu")
		end
		local duration = Sim.shutdown(world)
		check(duration < 25, `arrêt trop long : {duration} s`)
		for id = 11, 13 do
			local record = Sim.readStore(backend, STORE, key(id))
			check(record.lock == nil, `verrou non libéré pour {id}`)
		end
	end
)

scenario("Arrêt PENDANT une sauvegarde auto lente : la sauvegarde finale est bien faite", {}, function()
	local backend = Sim.newBackend()
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 0) -- 1re sauvegarde auto vers 60 s
	check(screenHas(player, "Visites : 1"), "chargement attendu")
	backend.latency = 6
	local callsBefore = backend.calls
	check(
		Sim.waitUntil(function()
			return backend.calls > callsBefore
		end, 90),
		"la sauvegarde auto aurait dû démarrer"
	)
	Sim.shutdown(world)
	local record = Sim.readStore(backend, STORE, key(0))
	check(record.lock == nil, "le verrou n'a pas été libéré : la sauvegarde finale a été perdue")
end)

scenario("Joueur qui part pendant le chargement : verrou libéré quand même", {}, function()
	local backend = Sim.newBackend()
	backend.latency = 4
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 14)
	Sim.wait(1)
	Sim.removePlayer(world, player)
	check(
		Sim.waitUntil(function()
			local r = Sim.readStore(backend, STORE, key(14))
			return r ~= nil and r.lock == nil
		end, 30),
		"le verrou aurait dû être libéré"
	)
end)

print("\nSécurité réseau (client tricheur)")

scenario("Spam de 50 messages : le serveur n'en traite que quelques-uns", {}, function()
	local backend = Sim.newBackend()
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 20)
	check(screenHas(player, "Visites : 1"), "chargement attendu")
	Sim.wait(20) -- recharge complète du limiteur
	local before = world.sent.ProfileView or 0
	for _ = 1, 50 do
		Sim.clientFire(world, player, "ClientReady")
	end
	Sim.wait(2)
	local handled = (world.sent.ProfileView or 0) - before
	check(handled >= 1 and handled <= 3, `entre 1 et 3 réponses attendues, obtenu {handled}`)
	print(`      50 messages envoyés -> {handled} traités`)
end)

scenario(
	"Messages piégés (NaN, chaînes géantes, tables, contenu inattendu) : ignorés sans erreur",
	{},
	function()
		local backend = Sim.newBackend()
		local world = onlineServer(backend, "A")
		local player = Sim.addPlayer(world, 21)
		check(screenHas(player, "Visites : 1"), "chargement attendu")
		local payloads = {
			{ 0 / 0 },
			{ string.rep("x", 100000) },
			{ { a = { b = { c = {} } } } },
			{ "hack", 1, true },
			{ math.huge },
		}
		local before = world.sent.ProfileView or 0
		for _, payload in payloads do
			Sim.wait(6)
			Sim.clientFire(world, player, "ClientReady", table.unpack(payload))
		end
		Sim.wait(2)
		check((world.sent.ProfileView or 0) == before, "un message piégé a été traité")
		check(player.kickMessage == nil, "le joueur n'aurait pas dû être expulsé")
	end
)

scenario("Charge : 35 joueurs sur un serveur", {}, function()
	local backend = Sim.newBackend()
	local world = onlineServer(backend, "A")
	local list = {}
	for id = 100, 134 do
		table.insert(list, (Sim.addPlayer(world, id)))
	end
	for _, p in list do
		check(screenHas(p, "Visites : 1", 30), `chargement attendu pour {p.Name}`)
	end
	Sim.wait(130)
	local maxWrites = 0
	for _, count in backend.writesPerKey do
		maxWrites = math.max(maxWrites, count)
	end
	check(maxWrites <= 4, `trop d'écritures sur une même clé : {maxWrites}`)
	local duration = Sim.shutdown(world)
	check(duration < 25, `arrêt trop long avec 35 joueurs : {duration} s`)
end)

-- Phase 1 : le monde, le menu, le village ---------------------------------------------------------

local WORLD_TIMEOUT = 5000 -- temps de jeu virtuel (la construction est lente dans le simulateur)

local function studioWorld(options: { locale: string? }?)
	local world = Sim.newServer({
		placeFile = placeFile,
		backend = Sim.newBackend(),
		studio = true,
		locale = options and options.locale,
	})
	world.backend.unpublished = true
	Sim.startServer(world)
	return world
end

local function waitWorld(world): boolean
	return Sim.waitUntil(function()
		return world.dataModel.services.Workspace.props["@WorldReady"] == true
	end, WORLD_TIMEOUT)
end

local function buttonVisible(player, name: string): boolean
	local button = Sim.findGui(player, name)
	return button ~= nil and Sim.isVisible(button)
end

local function waitButton(player, name: string, timeout: number?): boolean
	return Sim.waitUntil(function()
		return buttonVisible(player, name)
	end, timeout or 30)
end

local function cameraType(world, player): string
	return tostring(world.clients[player].camera.props.CameraType)
end

local function inGame(player): boolean
	return player.props["@InGame"] == true
end

-- Joue jusqu'au village : attend le menu, clique JOUER, attend la fin de l'intro.
local function playToVillage(world, player)
	check(waitWorld(world), "le monde ne s'est jamais construit")
	check(waitButton(player, "Play"), "bouton JOUER jamais visible :\n" .. Sim.readScreen(player))
	Sim.click(world, player, "Play")
	check(
		Sim.waitUntil(function()
			return inGame(player)
		end, 60),
		"le joueur n'est jamais arrivé dans le village"
	)
end

local MEMORY_WARN = { "mode MÉMOIRE" }

print("\nPhase 1 : monde, menu et village")

scenario("Le monde se construit : terrain, eau, village, nature, point d'apparition", MEMORY_WARN, function()
	local world = studioWorld()
	check(waitWorld(world), "WorldReady jamais atteint")
	local voxels = world.terrain.voxels
	check((voxels.Grass or 0) > 1000, "pas assez d'herbe dans le terrain")
	check((voxels.Water or 0) > 1000, "pas d'eau autour de l'île")
	check((voxels.Rock or 0) > 0 and (voxels.Sand or 0) > 0, "roche et sable attendus")
	check(world.terrain.fills > 0, "l'océan (FillBlock) n'a pas été rempli")
	local root = Sim.findDescendant(world.dataModel.services.Workspace, function(c)
		return c.Name == "World"
	end)
	check(root, "dossier World absent")
	local counts = {}
	local function countKinds(core)
		for _, child in core.children do
			local kind = string.match(child.Name, "^(%a+)%d+$")
			if kind then
				counts[kind] = (counts[kind] or 0) + 1
			end
		end
	end
	countKinds(Sim.findDescendant(root, function(c)
		return c.Name == "Halvik"
	end))
	for kind, expected in { GreatHall = 1, Forge = 1, Roost = 1, House = 7, Arena = 1, Dock = 1, Sheep = 4 } do
		check(counts[kind] == expected, `{kind} : {counts[kind] or 0} au lieu de {expected}`)
	end
	check(
		Sim.findDescendant(root, function(c)
			return c.ClassName == "SpawnLocation"
		end),
		"pas de SpawnLocation"
	)
	check(hasPrint("Halvik prête"), "le serveur n'a pas annoncé la fin de la construction")
end)

scenario("Le vol du menu passe au-dessus du relief et de tous les bâtiments", MEMORY_WARN, function()
	local world = studioWorld()
	check(waitWorld(world), "WorldReady jamais atteint")
	local Config = Sim.requireFromPlace(world, "ReplicatedStorage.Shared.Config")
	local Spline = Sim.requireFromPlace(world, "ReplicatedStorage.Shared.Util.Spline")
	local Heightmap = Sim.requireFromPlace(world, "ReplicatedStorage.Shared.World.Heightmap")
	local map = Heightmap.new()
	local path = Spline.loop(Config.MENU_PATH)
	-- boîtes englobantes (larges) de toutes les pièces du village et de la nature
	local boxes = {}
	local function collect(core)
		for _, child in core.children do
			local cf, size = child.props.CFrame, child.props.Size
			if cf and size and child.Name ~= "Sea" and child.Name ~= "StreamFocus" then
				-- demi-hauteur et rayon horizontal réels de la pièce orientée
				local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
				local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
				local up = math.abs(r.Y) * hx + math.abs(u.Y) * hy + math.abs(l.Y) * hz
				local ex = math.abs(r.X) * hx + math.abs(u.X) * hy + math.abs(l.X) * hz
				local ez = math.abs(r.Z) * hx + math.abs(u.Z) * hy + math.abs(l.Z) * hz
				local radius = math.sqrt(ex * ex + ez * ez)
				table.insert(
					boxes,
					{ x = cf.Position.X, z = cf.Position.Z, top = cf.Position.Y + up, r = radius }
				)
			end
			collect(child)
		end
	end
	collect(world.dataModel.services.Workspace)
	check(#boxes > 1000, "trop peu de pièces trouvées")
	local worst = math.huge
	local d = 0
	while d < path.length do
		local p = path.sample(d)
		check(p.Y - math.max(map.height(p.X, p.Z), 0) > 30, `le dragon frôle le sol vers {p}`)
		for _, b in boxes do
			local dx, dz = p.X - b.x, p.Z - b.z
			if dx * dx + dz * dz < (b.r + 18) ^ 2 then
				worst = math.min(worst, p.Y - b.top)
			end
		end
		d += 8
	end
	check(worst > 15, `le dragon passe trop près d'un bâtiment (marge {worst})`)
end)

scenario("Écran de chargement, puis menu ; personne n'apparaît avant JOUER", MEMORY_WARN, function()
	local world = studioWorld()
	local player = Sim.addPlayer(world, 201)
	Sim.wait(3)
	check(
		Sim.findGui(player, "LoadingScreen") ~= nil,
		"l'écran de chargement devrait être affiché pendant la construction"
	)
	check(
		not buttonVisible(player, "Play"),
		"le menu ne doit pas être cliquable avant que le monde soit prêt"
	)
	check(waitWorld(world), "WorldReady jamais atteint")
	check(waitButton(player, "Play"), "menu jamais visible")
	check(screenHas(player, "JOUER") and screenHas(player, "SKYFJORD"), "textes du menu manquants")
	check(
		Sim.waitUntil(function()
			return Sim.findGui(player, "LoadingScreen") == nil
		end, 30),
		"l'écran de chargement ne disparaît pas"
	)
	check(player.props.Character == nil, "le personnage ne doit pas apparaître pendant le menu")
	check(cameraType(world, player) == "Enum.CameraType.Scriptable", "caméra du menu attendue")
end)

scenario("JOUER : apparition, intro, caméra normale, interface du jeu", MEMORY_WARN, function()
	local world = studioWorld()
	local player = Sim.addPlayer(world, 202)
	playToVillage(world, player)
	check(player.props.Character ~= nil, "pas de personnage")
	check(world.characterLoads == 1, `apparitions : {world.characterLoads}`)
	check(
		cameraType(world, player) == "Enum.CameraType.Custom",
		"la caméra doit suivre le joueur après l'intro"
	)
	check(Sim.findGui(player, "MainMenu") == nil, "le menu aurait dû disparaître")
	check(waitButton(player, "HudSettings", 5), "le bouton Réglages du jeu n'est pas visible")
	Sim.click(world, player, "HudSettings")
	check(waitButton(player, "CloseSettings", 5), "la fenêtre des réglages ne s'ouvre pas")
	Sim.click(world, player, "CloseSettings")
	check(
		Sim.waitUntil(function()
			return not buttonVisible(player, "CloseSettings")
		end, 5),
		"la fenêtre des réglages ne se ferme pas"
	)
end)

scenario("Version anglaise : menu en anglais", MEMORY_WARN, function()
	local world = studioWorld({ locale = "en-us" })
	local player = Sim.addPlayer(world, 203)
	check(waitWorld(world) and waitButton(player, "Play"), "menu jamais visible")
	check(screenHas(player, "PLAY"), "menu anglais attendu :\n" .. Sim.readScreen(player))
	check(not string.find(Sim.readScreen(player), "JOUER", 1, true), "du français dans la version anglaise")
end)

scenario("Triche : apparaître avant la fin de la construction, ou plusieurs fois", MEMORY_WARN, function()
	local world = studioWorld()
	local player = Sim.addPlayer(world, 204)
	Sim.wait(2)
	Sim.clientFire(world, player, "RequestSpawn")
	Sim.wait(2)
	check((world.characterLoads or 0) == 0, "apparition acceptée alors que le monde n'est pas prêt")
	check(waitWorld(world), "WorldReady jamais atteint")
	Sim.wait(5)
	for _ = 1, 30 do
		Sim.clientFire(world, player, "RequestSpawn")
	end
	Sim.wait(5)
	check(world.characterLoads == 1, `une seule apparition attendue, obtenu {world.characterLoads}`)
	Sim.wait(10)
	Sim.clientFire(world, player, "RequestSpawn", "x", 1, 2)
	Sim.wait(2)
	check(world.characterLoads == 1, "une demande avec des arguments piégés a été acceptée")
end)

scenario("Mort : le joueur réapparaît au village", MEMORY_WARN, function()
	local world = studioWorld()
	local player = Sim.addPlayer(world, 205)
	playToVillage(world, player)
	local first = player.props.Character
	Sim.killCharacter(player)
	check(
		Sim.waitUntil(function()
			return player.props.Character ~= first and player.props.Character ~= nil
		end, 15),
		"pas de réapparition après la mort"
	)
	check(world.characterLoads == 2, `2 apparitions attendues, obtenu {world.characterLoads}`)
end)

scenario("Moutons : on peut les caresser (Bêêê !), avec un temps de repos", MEMORY_WARN, function()
	local world = studioWorld()
	local player = Sim.addPlayer(world, 206)
	playToVillage(world, player)
	local prompts = {}
	local function walk(core)
		for _, child in core.children do
			if child.ClassName == "ProximityPrompt" then
				table.insert(prompts, child)
			end
			walk(child)
		end
	end
	walk(world.dataModel.services.Workspace)
	check(#prompts == 4, `4 moutons attendus, {#prompts} trouvés`)
	local prompt = prompts[1]
	local body = prompt.Parent
	local function bleats(): number
		local n = 0
		for _, child in body.children do
			if child.ClassName == "BillboardGui" then
				n += 1
			end
		end
		return n
	end
	Sim.triggerPrompt(world, player, prompt)
	check(
		Sim.waitUntil(function()
			return bleats() > 0
		end, 3),
		"le mouton ne bêle pas"
	)
	check(prompt.props.Enabled == false, "l'invite doit être désactivée pendant le temps de repos")
	check(
		Sim.waitUntil(function()
			return prompt.props.Enabled ~= false and bleats() == 0
		end, 15),
		"le mouton ne redevient pas caressable"
	)
end)

scenario("Réglages : changés dans le menu, sauvegardés et retrouvés au retour", {}, function()
	local backend = Sim.newBackend()
	local a = onlineServer(backend, "A")
	local player = Sim.addPlayer(a, 207)
	check(waitWorld(a) and waitButton(player, "SettingsButton"), "menu jamais visible")
	Sim.click(a, player, "SettingsButton")
	check(waitButton(player, "MusicMinus", 5), "la fenêtre des réglages ne s'ouvre pas")
	for _ = 1, 3 do
		Sim.click(a, player, "MusicMinus")
		Sim.wait(0.05)
	end
	Sim.click(a, player, "Graphics_low")
	check(screenHas(player, "50 %", 3), "la musique devrait afficher 50 % :\n" .. Sim.readScreen(player))
	Sim.wait(3)
	Sim.removePlayer(a, player)
	check(
		Sim.waitUntil(function()
			local r = Sim.readStore(backend, STORE, key(207))
			return r ~= nil and r.lock == nil
		end, 20),
		"profil non sauvegardé"
	)
	local saved = Sim.readStore(backend, STORE, key(207)).data.settings
	check(math.abs(saved.music - 0.5) < 1e-6, `musique sauvegardée : {saved.music}`)
	check(saved.graphics == "low", `graphismes sauvegardés : {saved.graphics}`)
	local b = onlineServer(backend, "B")
	local again = Sim.addPlayer(b, 207)
	check(screenHas(again, "50 %"), "réglage non retrouvé au retour")
end)

scenario("Triche : réglages invalides ignorés", {}, function()
	local backend = Sim.newBackend()
	local world = onlineServer(backend, "A")
	local player = Sim.addPlayer(world, 208)
	check(screenHas(player, "Visites : 1"), "profil non chargé")
	local payloads = {
		{ "music", 5 },
		{ "music", -1 },
		{ "music", 0 / 0 },
		{ "music", math.huge },
		{ "music", "fort" },
		{ "graphics", "ultra" },
		{ "coins", 999999 },
		{ "settings", {} },
		{ "music" },
		{ "music", 0.5, "en trop" },
	}
	for _, payload in payloads do
		Sim.wait(0.5)
		Sim.clientFire(world, player, "UpdateSetting", table.unpack(payload))
	end
	Sim.wait(2)
	Sim.removePlayer(world, player)
	check(
		Sim.waitUntil(function()
			local r = Sim.readStore(backend, STORE, key(208))
			return r ~= nil and r.lock == nil
		end, 20),
		"profil non sauvegardé"
	)
	local data = Sim.readStore(backend, STORE, key(208)).data
	check(
		data.settings.music == 0.8 and data.settings.graphics == "auto",
		"un réglage invalide a été accepté"
	)
	check(data.coins == 0, "les pièces ont été modifiées")
	check(player.kickMessage == nil, "pas d'expulsion attendue")
end)

scenario("Textes : chaque clé existe en français ET en anglais", {}, function()
	local world = Sim.newServer({ placeFile = placeFile, backend = Sim.newBackend(), studio = true })
	local Strings = Sim.requireFromPlace(world, "ReplicatedStorage.Shared.Strings")
	local fr, en = Strings._dictionaries.fr, Strings._dictionaries.en
	for k in fr do
		check(en[k] ~= nil, `clé sans anglais : {k}`)
	end
	for k in en do
		check(fr[k] ~= nil, `clé sans français : {k}`)
	end
end)

local failed = 0
for _, r in results do
	if #r.problems > 0 then
		failed += 1
	end
end
print(`\n{#results - failed}/{#results} scénarios réussis`)
-- les serveurs simulés ont encore des boucles actives : on quitte explicitement
process.exit(if failed > 0 then 1 else 0)
