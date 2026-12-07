--!nocheck
-- Scénarios de jeu exécutés sur le VRAI fichier livré (livrables/Skyfjord.rbxlx) dans le simulateur.
--   lune run tests/sim/scenarios.luau [chemin/vers/Skyfjord.rbxlx]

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
local function scenario(name: string, allowedWarnings: { string }, fn: () -> ())
	Sim.resetLog()
	local ok, err = pcall(fn)
	Sim.wait(0.5)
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
		check(screenHas(player, "Mémoire"), "le panneau n'indique pas le mode Mémoire")
		check(screenHas(player, "Skyfjord"), "le titre n'apparaît pas")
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
		check(screenHas(player, "Mémoire"), "mode Mémoire attendu")
		Sim.shutdown(world)
	end
)

scenario("Studio avec accès aux API : vraie sauvegarde", {}, function()
	local backend = Sim.newBackend()
	local world = Sim.newServer({ placeFile = placeFile, backend = backend, studio = true })
	Sim.startServer(world)
	local player = Sim.addPlayer(world, 103)
	check(screenHas(player, "DataStore ✔"), "mode DataStore attendu")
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
	check(screenHas(player, "DataStore ✔"), "mode DataStore attendu")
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

local failed = 0
for _, r in results do
	if #r.problems > 0 then
		failed += 1
	end
end
print(`\n{#results - failed}/{#results} scénarios réussis`)
-- les serveurs simulés ont encore des boucles actives : on quitte explicitement
process.exit(if failed > 0 then 1 else 0)
