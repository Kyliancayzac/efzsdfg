--!nocheck
-- RobloxSim : un « faux Roblox » minimal pour exécuter le VRAI code du jeu (lu dans le fichier .rbxlx)
-- hors de Roblox Studio, avec Lune.
--
-- Ce qui est simulé :
--   * Instances (Parent/enfants, FindFirstChild, WaitForChild, IsA…) avec VÉRIFICATION des noms de classes,
--     des propriétés, de leurs types et de la lecture seule, d'après la base de réflexion officielle de Roblox.
--   * Un serveur et des clients séparés (chacun son cache de require, son RunService, son LocalPlayer).
--   * RemoteEvents (client -> serveur et serveur -> client), avec copie des arguments comme le vrai réseau.
--   * Players (arrivée, départ, Kick), DataStoreService partagé entre plusieurs serveurs, avec pannes injectables
--     et contrôle que les données sont bien encodables en JSON, BindToClose.
--   * Une horloge virtuelle accélérée : 60 s de jeu passent en ~0,6 s.
--
-- Ce qui N'EST PAS simulé : moteur physique, rendu, vrai réseau. Ça ne remplace pas un test dans Studio,
-- mais ça attrape les erreurs d'exécution, les fautes de propriétés et les bugs de logique.

local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local realTask = require("@lune/task")

local reflection = roblox.getReflectionDatabase()

local Sim = {}

---------------------------------------------------------------------------------------------------
-- Horloge virtuelle
---------------------------------------------------------------------------------------------------
local SCALE = 0.01 -- 1 seconde de jeu = 10 ms réelles
local BASE_TIME = 1_800_000_000
local realStart = os.clock()
local offset = 0

local function now(): number
	return (os.clock() - realStart) / SCALE + offset
end

function Sim.now(): number
	return now()
end

-- Fait « sauter » le temps (ex. pour rendre un verrou périmé).
function Sim.advance(seconds: number)
	offset += seconds
end

-- Attend un temps de JEU (virtuel).
function Sim.wait(seconds: number)
	realTask.wait(math.max(seconds, 0) * SCALE)
end

-- Attend jusqu'à ce que predicate() soit vrai (temps de jeu max), renvoie true si atteint.
function Sim.waitUntil(predicate: () -> boolean, timeout: number): boolean
	local deadline = now() + timeout
	while now() < deadline do
		if predicate() then
			return true
		end
		Sim.wait(0.05)
	end
	return predicate()
end

---------------------------------------------------------------------------------------------------
-- Journal : erreurs, avertissements, sorties
---------------------------------------------------------------------------------------------------
Sim.log = { errors = {}, warnings = {}, prints = {} }

function Sim.resetLog()
	Sim.log = { errors = {}, warnings = {}, prints = {} }
end

local function recordError(where: string, err: any)
	table.insert(Sim.log.errors, `{where}: {tostring(err)}`)
end

local function protectedCall(where: string, fn, ...)
	local ok, err = xpcall(fn, function(e)
		return tostring(e) .. "\n" .. debug.traceback()
	end, ...)
	if not ok then
		recordError(where, err)
	end
end

---------------------------------------------------------------------------------------------------
-- Réflexion (classes et propriétés réelles de Roblox)
---------------------------------------------------------------------------------------------------
local function getClass(name: string)
	local ok, class = pcall(function()
		return reflection:GetClass(name)
	end)
	return if ok then class else nil
end

local function findProperty(className: string, prop: string)
	local class = getClass(className)
	while class do
		local p = class.Properties[prop]
		if p then
			return p
		end
		class = class.Superclass and getClass(class.Superclass) or nil
	end
	return nil
end

local function isA(className: string, target: string): boolean
	local class = getClass(className)
	while class do
		if class.Name == target then
			return true
		end
		class = class.Superclass and getClass(class.Superclass) or nil
	end
	return false
end

local SIMPLE_TYPES = {
	String = "string",
	Bool = "boolean",
	Float32 = "number",
	Float64 = "number",
	Int32 = "number",
	Int64 = "number",
}

---------------------------------------------------------------------------------------------------
-- Instances : un « cœur » partagé + une « vue » par machine (serveur ou client)
---------------------------------------------------------------------------------------------------
local Core = {} -- core -> données
local viewToCore = setmetatable({}, { __mode = "k" })

local function newCore(className: string, name: string?)
	local core = {
		ClassName = className,
		Name = name or className,
		Parent = nil,
		children = {},
		props = {},
		events = {},
		source = nil,
	}
	Core[core] = true
	return core
end

local function setParent(core, parent)
	if core.Parent == parent then
		return
	end
	if core.Parent then
		local list = core.Parent.children
		local i = table.find(list, core)
		if i then
			table.remove(list, i)
		end
	end
	core.Parent = parent
	if parent then
		table.insert(parent.children, core)
	end
end

local function findChild(core, name: string)
	for _, child in core.children do
		if child.Name == name then
			return child
		end
	end
	return nil
end

-- Signaux : chaque connexion appartient à une machine (vm)
local function newSignal()
	return { connections = {}, queue = {} }
end

local function getEvent(core, name: string)
	local event = core.events[name]
	if not event then
		event = newSignal()
		core.events[name] = event
	end
	return event
end

-- vm : { side = "server"|"client", server = vm serveur, player = core joueur (client), cache, views, dead }
local wrap -- déclaré plus bas
local unwrap

-- Copie les arguments comme le réseau Roblox (tables copiées, fonctions refusées).
local function marshal(value, toVm, depth)
	depth = depth or 0
	assert(depth < 50, "tables trop profondes / cycliques envoyées sur le réseau")
	local t = type(value)
	if t == "function" or t == "thread" then
		return nil
	elseif t == "table" then
		if Core[value] then
			return wrap(value, toVm)
		end
		local core = viewToCore[value]
		if core then
			return wrap(core, toVm)
		end
		local copy = {}
		for k, v in value do
			copy[marshal(k, toVm, depth + 1)] = marshal(v, toVm, depth + 1)
		end
		return copy
	end
	return value
end

local function fireSignal(signal, filter, toVmArgs, ...)
	local args = table.pack(...)
	local delivered = false
	for _, conn in table.clone(signal.connections) do
		if conn.connected and not conn.vm.dead and (filter == nil or filter(conn.vm)) then
			delivered = true
			local converted = {}
			for i = 1, args.n do
				converted[i] = if toVmArgs then marshal(args[i], conn.vm) else wrap(args[i], conn.vm)
			end
			realTask.spawn(
				protectedCall,
				`signal handler ({conn.vm.label})`,
				conn.fn,
				table.unpack(converted, 1, args.n)
			)
		end
	end
	return delivered
end

local function connect(signal, vm, fn)
	local conn = { connected = true, vm = vm, fn = fn }
	table.insert(signal.connections, conn)
	-- comme Roblox : les messages reçus sans écouteur sont mis en file puis livrés au premier Connect
	if signal.queue[vm] then
		local pending = signal.queue[vm]
		signal.queue[vm] = nil
		for _, args in pending do
			realTask.spawn(protectedCall, `queued handler ({vm.label})`, fn, table.unpack(args, 1, args.n))
		end
	end
	return {
		Connected = true,
		Disconnect = function(self)
			conn.connected = false
			self.Connected = false
		end,
	}
end

local function signalView(signal, vm)
	return {
		Connect = function(_, fn)
			return connect(signal, vm, fn)
		end,
		Once = function(_, fn)
			local c
			c = connect(signal, vm, function(...)
				c:Disconnect()
				fn(...)
			end)
			return c
		end,
		Wait = function()
			local thread = coroutine.running()
			local c
			c = connect(signal, vm, function(...)
				c:Disconnect()
				realTask.spawn(thread, ...)
			end)
			return coroutine.yield()
		end,
	}
end

-- Méthodes par classe. Chaque méthode reçoit (core, vm, ...).
local Methods = {}

Methods.Instance = {
	GetChildren = function(core, vm)
		local list = {}
		for _, c in core.children do
			table.insert(list, wrap(c, vm))
		end
		return list
	end,
	GetDescendants = function(core, vm)
		local list = {}
		local function walk(c)
			for _, child in c.children do
				table.insert(list, wrap(child, vm))
				walk(child)
			end
		end
		walk(core)
		return list
	end,
	FindFirstChild = function(core, vm, name)
		local c = findChild(core, name)
		return c and wrap(c, vm)
	end,
	FindFirstChildOfClass = function(core, vm, className)
		for _, c in core.children do
			if c.ClassName == className then
				return wrap(c, vm)
			end
		end
		return nil
	end,
	WaitForChild = function(core, vm, name, timeout)
		local start = now()
		local warned = false
		while true do
			local c = findChild(core, name)
			if c then
				return wrap(c, vm)
			end
			if timeout and now() - start >= timeout then
				return nil
			end
			if not warned and not timeout and now() - start > 5 then
				warned = true
				table.insert(
					Sim.log.warnings,
					`Infinite yield possible on '{core.Name}:WaitForChild("{name}")' ({vm.label})`
				)
			end
			Sim.wait(0.03)
		end
	end,
	IsA = function(core, _vm, className)
		return isA(core.ClassName, className)
	end,
	Destroy = function(core)
		setParent(core, nil)
		core.destroyed = true
	end,
	GetAttribute = function(core, _vm, name)
		return core.props["@" .. name]
	end,
	SetAttribute = function(core, _vm, name, value)
		core.props["@" .. name] = value
	end,
	GetFullName = function(core)
		local parts = {}
		local c = core
		while c and c.ClassName ~= "DataModel" do
			table.insert(parts, 1, c.Name)
			c = c.Parent
		end
		return table.concat(parts, ".")
	end,
}

Methods.DataModel = {
	GetService = function(core, vm, name)
		if vm.side == "client" and name == "Players" then
			return vm.playersView
		end
		if name == "RunService" then
			return vm.runService
		end
		local service = core.services[name]
		assert(service, `GetService : service non simulé "{name}"`)
		return wrap(service, vm)
	end,
	BindToClose = function(_core, vm, fn)
		assert(vm.side == "server", "BindToClose est réservé au serveur")
		table.insert(vm.world.closeHandlers, fn)
	end,
}

Methods.Players = {
	GetPlayers = function(core, vm)
		local list = {}
		for _, c in core.children do
			if c.ClassName == "Player" then
				table.insert(list, wrap(c, vm))
			end
		end
		return list
	end,
}

Methods.Player = {
	Kick = function(core, vm, message)
		assert(vm.side == "server", "Kick côté client non simulé")
		core.kickMessage = tostring(message or "")
		Sim.removePlayer(vm.world, core)
	end,
}

Methods.RemoteEvent = {
	FireServer = function(core, vm, ...)
		assert(vm.side == "client", "FireServer est réservé au client")
		local server = vm.world.serverVm
		local signal = getEvent(core, "OnServerEvent")
		local playerCore = vm.player
		local delivered = fireSignal(signal, function(target)
			return target == server
		end, true, playerCore, ...)
		if not delivered then
			local args = table.pack(playerCore, ...)
			local converted = { n = args.n }
			for i = 1, args.n do
				converted[i] = marshal(args[i], server)
			end
			signal.queue[server] = signal.queue[server] or {}
			table.insert(signal.queue[server], converted)
		end
	end,
	FireClient = function(core, vm, player, ...)
		assert(vm.side == "server", "FireClient est réservé au serveur")
		local playerCore = unwrap(player)
		assert(
			playerCore and playerCore.ClassName == "Player",
			"FireClient : le 1er argument doit être un Player"
		)
		vm.world.sent[core.Name] = (vm.world.sent[core.Name] or 0) + 1
		local target = vm.world.clients[playerCore]
		if not target then
			return
		end
		local signal = getEvent(core, "OnClientEvent")
		local delivered = fireSignal(signal, function(conn)
			return conn == target
		end, true, ...)
		if not delivered then
			signal.queue[target] = signal.queue[target] or {}
			local args = table.pack(...)
			local converted = { n = args.n }
			for i = 1, args.n do
				converted[i] = marshal(args[i], target)
			end
			table.insert(signal.queue[target], converted)
		end
	end,
	FireAllClients = function(core, vm, ...)
		assert(vm.side == "server", "FireAllClients est réservé au serveur")
		for playerCore in vm.world.clients do
			Methods.RemoteEvent.FireClient(core, vm, wrap(playerCore, vm), ...)
		end
	end,
}

Methods.DataStoreService = {
	GetDataStore = function(_core, vm, name)
		local backend = vm.world.backend
		if backend.unpublished then
			error("You must publish this place to the web to access DataStore.")
		end
		local ds = newCore("DataStore", name)
		ds.storeName = name
		return wrap(ds, vm)
	end,
	GetRequestBudgetForRequestType = function()
		return 100
	end,
}

local function dsCall(vm, label)
	local backend = vm.world.backend
	backend.calls += 1
	Sim.wait(backend.latency)
	if backend.noApiAccess then
		error("502: API Services rejected request with error. HTTP 403 (Forbidden)")
	end
	if backend.failAlways then
		error(`{label}: 503 DataStore indisponible (panne simulée)`)
	end
	if backend.failNext > 0 then
		backend.failNext -= 1
		error(`{label}: 503 erreur temporaire simulée`)
	end
end

local function deepCopy(v)
	if type(v) ~= "table" then
		return v
	end
	local c = {}
	for k, x in v do
		c[k] = deepCopy(x)
	end
	return c
end

Methods.DataStore = {
	GetAsync = function(core, vm, key)
		dsCall(vm, "GetAsync")
		local data = vm.world.backend.stores[core.storeName]
		return data and deepCopy(data[key])
	end,
	UpdateAsync = function(core, vm, key, transform)
		dsCall(vm, "UpdateAsync")
		local backend = vm.world.backend
		backend.stores[core.storeName] = backend.stores[core.storeName] or {}
		local store = backend.stores[core.storeName]
		local old = deepCopy(store[key])
		-- la fonction de transformation ne doit JAMAIS attendre (yield)
		local co = coroutine.create(transform)
		local ok, result = coroutine.resume(co, old, nil)
		if not ok then
			error(result, 0)
		end
		if coroutine.status(co) ~= "dead" then
			error("UpdateAsync : la fonction de transformation a fait un yield (interdit)")
		end
		if result == nil then
			return nil
		end
		-- les DataStores stockent du JSON : on vérifie que c'est encodable et on fait l'aller-retour
		local encoded = serde.encode("json", result)
		backend.writes += 1
		backend.writesPerKey[key] = (backend.writesPerKey[key] or 0) + 1
		store[key] = serde.decode("json", encoded)
		return deepCopy(store[key])
	end,
}

Methods.HttpService = {
	GenerateGUID = function(_core, _vm, wrapInBraces)
		local hex = string.format("%08x%08x", math.random(0, 0x7fffffff), math.random(0, 0x7fffffff))
		return if wrapInBraces == false then hex else `\{{hex}\}`
	end,
}

Methods.RunService = {
	IsServer = function(_c, v)
		return v.side == "server"
	end,
	IsClient = function(_c, v)
		return v.side == "client"
	end,
	IsStudio = function(_c, v)
		return v.world.studio
	end,
}

local function findMethod(className: string, name: string)
	local class = getClass(className)
	local cn = className
	while cn do
		local m = Methods[cn] and Methods[cn][name]
		if m then
			return m
		end
		class = getClass(cn)
		cn = class and class.Superclass or nil
	end
	return nil
end

local EVENT_NAMES = {
	OnServerEvent = true,
	OnClientEvent = true,
	PlayerAdded = true,
	PlayerRemoving = true,
	ChildAdded = true,
	ChildRemoved = true,
	AncestryChanged = true,
	Changed = true,
	Destroying = true,
}

local ViewMeta = {}

ViewMeta.__index = function(view, key)
	local core = viewToCore[view]
	local vm = rawget(view, "\0vm")
	if key == "ClassName" or key == "Name" then
		return core[key]
	elseif key == "Parent" then
		return core.Parent and wrap(core.Parent, vm)
	end
	local method = findMethod(core.ClassName, key)
	if method then
		return function(self, ...)
			assert(viewToCore[self] == core, `{key} doit être appelé avec « : » et non « . »`)
			return method(core, vm, ...)
		end
	end
	if EVENT_NAMES[key] then
		return signalView(getEvent(core, key), vm)
	end
	local stored = core.props[key]
	if stored ~= nil then
		return marshal(stored, vm)
	end
	if findProperty(core.ClassName, key) then
		return nil
	end
	local child = findChild(core, key)
	if child then
		return wrap(child, vm)
	end
	error(`{key} is not a valid member of {core.ClassName} "{core.Name}"`, 2)
end

ViewMeta.__newindex = function(view, key, value)
	local core = viewToCore[view]
	if key == "Parent" then
		local parentCore = value and viewToCore[value]
		assert(value == nil or parentCore, "Parent doit être une Instance")
		setParent(core, parentCore)
		return
	elseif key == "Name" then
		assert(type(value) == "string", "Name doit être une chaîne")
		core.Name = value
		return
	end
	local prop = findProperty(core.ClassName, key)
	if not prop then
		error(`{key} is not a valid member of {core.ClassName} "{core.Name}"`, 2)
	end
	if prop.Scriptability == "Read" or prop.Scriptability == "None" then
		error(`Unable to assign property {key}. Property is read only`, 2)
	end
	local expected = SIMPLE_TYPES[prop.Datatype]
	local actualType = if viewToCore[value] then "Instance" else typeof(value)
	if expected and type(value) ~= expected then
		error(`Unable to assign property {key}. {prop.Datatype} expected, got {actualType}`, 2)
	elseif string.sub(prop.Datatype, 1, 5) == "Enum." then
		if typeof(value) ~= "EnumItem" or not string.find(tostring(value), prop.Datatype .. ".", 1, true) then
			error(`Unable to assign property {key}. {prop.Datatype} expected, got {tostring(value)}`, 2)
		end
	elseif
		table.find(
			{ "UDim", "UDim2", "Vector2", "Vector3", "Color3", "CFrame", "NumberRange" },
			prop.Datatype
		) and actualType ~= prop.Datatype
	then
		error(`Unable to assign property {key}. {prop.Datatype} expected, got {actualType}`, 2)
	end
	core.props[key] = if viewToCore[value] then viewToCore[value] else value
end

ViewMeta.__tostring = function(view)
	return viewToCore[view].Name
end

function wrap(value, vm)
	if type(value) ~= "table" or not Core[value] then
		return value
	end
	local existing = vm.views[value]
	if existing then
		return existing
	end
	local view = setmetatable({ ["\0vm"] = vm }, ViewMeta)
	viewToCore[view] = value
	vm.views[value] = view
	return view
end

function unwrap(value)
	return viewToCore[value]
end

---------------------------------------------------------------------------------------------------
-- Exécution des scripts (une machine = son environnement et son cache de require)
---------------------------------------------------------------------------------------------------
local function makeEnv(vm, scriptCore)
	local env = {}
	env.script = wrap(scriptCore, vm)
	env.game = wrap(vm.world.dataModel, vm)
	env.workspace = wrap(vm.world.dataModel.services.Workspace, vm)
	env.require = function(target)
		local core = viewToCore[target]
		assert(core and core.ClassName == "ModuleScript", "require attend un ModuleScript")
		return vm.require(core)
	end
	env.print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[i] = tostring((select(i, ...)))
		end
		table.insert(Sim.log.prints, `[{vm.label}] {table.concat(parts, " ")}`)
	end
	env.warn = function(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[i] = tostring((select(i, ...)))
		end
		table.insert(Sim.log.warnings, `[{vm.label}] {table.concat(parts, " ")}`)
	end
	env.typeof = function(v)
		if viewToCore[v] then
			return "Instance"
		end
		return typeof(v)
	end
	env.task = {
		wait = function(t)
			t = t or 0
			Sim.wait(t)
			return t
		end,
		spawn = function(fn, ...)
			if type(fn) == "thread" then
				return realTask.spawn(fn, ...)
			end
			return realTask.spawn(protectedCall, `task.spawn ({vm.label})`, fn, ...)
		end,
		defer = function(fn, ...)
			return realTask.defer(protectedCall, `task.defer ({vm.label})`, fn, ...)
		end,
		delay = function(t, fn, ...)
			return realTask.delay((t or 0) * SCALE, protectedCall, `task.delay ({vm.label})`, fn, ...)
		end,
		cancel = realTask.cancel,
	}
	local fakeOs = table.clone(os)
	fakeOs.clock = now
	fakeOs.time = function()
		return math.floor(BASE_TIME + now())
	end
	env.os = fakeOs
	env.Instance = {
		new = function(className, parent)
			local class = getClass(className)
			assert(class, `Instance.new : classe inconnue "{className}"`)
			for _, tag in class.Tags do
				assert(
					tag ~= "NotCreatable" and tag ~= "Service",
					`Instance.new : "{className}" n'est pas créable`
				)
			end
			local core = newCore(className)
			local view = wrap(core, vm)
			if parent then
				view.Parent = parent
			end
			return view
		end,
	}
	for _, name in { "Enum", "UDim", "UDim2", "Vector2", "Vector3", "Color3", "CFrame", "NumberRange" } do
		env[name] = roblox[name]
	end
	return env
end

local function newVm(world, side, label)
	local vm = { world = world, side = side, label = label, views = {}, cache = {}, loading = {} }
	vm.runService = wrap(newCore("RunService"), vm)
	function vm.require(core)
		if vm.cache[core] ~= nil then
			return vm.cache[core]
		end
		assert(not vm.loading[core], `require circulaire détecté sur {core.Name}`)
		vm.loading[core] = true
		local chunk = luau.load(core.source, { debugName = core.Name, environment = makeEnv(vm, core) })
		local results = table.pack(chunk())
		vm.loading[core] = nil
		assert(
			results.n == 1,
			`le module {core.Name} doit renvoyer exactement une valeur (a renvoyé {results.n})`
		)
		assert(results[1] ~= nil, `le module {core.Name} a renvoyé nil`)
		vm.cache[core] = results[1]
		return results[1]
	end
	function vm.runScript(core)
		local chunk = luau.load(core.source, { debugName = core.Name, environment = makeEnv(vm, core) })
		realTask.spawn(protectedCall, `script {core.Name} ({label})`, chunk)
	end
	return vm
end

---------------------------------------------------------------------------------------------------
-- Mondes : un DataModel (= un serveur) construit depuis le fichier .rbxlx
---------------------------------------------------------------------------------------------------
local SCRIPT_CLASSES = { Script = true, LocalScript = true, ModuleScript = true, Folder = true }

local function importTree(instance, parentCore)
	local core = newCore(instance.ClassName, instance.Name)
	if instance.ClassName ~= "Folder" and SCRIPT_CLASSES[instance.ClassName] then
		core.source = instance.Source
	end
	setParent(core, parentCore)
	for _, child in instance:GetChildren() do
		importTree(child, core)
	end
	return core
end

-- Base de données partagée entre serveurs (comme le vrai DataStore).
function Sim.newBackend()
	return {
		stores = {},
		unpublished = false,
		noApiAccess = false,
		failAlways = false,
		failNext = 0,
		latency = 0.2,
		calls = 0,
		writes = 0,
		writesPerKey = {},
	}
end

-- options : { placeFile, backend, studio = bool, jobId = string }
function Sim.newServer(options)
	local place = roblox.deserializePlace(options.placeFile)
	local dataModel = newCore("DataModel", "Game")
	dataModel.services = {}
	dataModel.props.JobId = options.jobId or ""
	for _, serviceName in
		{
			"ReplicatedStorage",
			"ServerScriptService",
			"StarterPlayer",
			"Workspace",
			"Lighting",
			"ServerStorage",
		}
	do
		local source = place:FindFirstChildOfClass(serviceName)
		local core = if source then importTree(source, dataModel) else newCore(serviceName)
		setParent(core, dataModel)
		dataModel.services[serviceName] = core
	end
	for _, serviceName in { "Players", "DataStoreService", "HttpService" } do
		local core = newCore(serviceName)
		setParent(core, dataModel)
		dataModel.services[serviceName] = core
	end

	local world = {
		dataModel = dataModel,
		backend = options.backend,
		studio = options.studio == true,
		clients = {},
		closeHandlers = {},
		sent = {},
	}
	world.serverVm = newVm(world, "server", "serveur")
	return world
end

-- Lance tous les Scripts serveur.
function Sim.startServer(world)
	for _, core in world.dataModel.services.ServerScriptService.children do
		if core.ClassName == "Script" then
			world.serverVm.runScript(core)
		end
	end
end

-- Fait rejoindre un joueur : côté serveur PlayerAdded, côté client lancement des LocalScripts.
function Sim.addPlayer(world, userId: number, name: string?)
	local players = world.dataModel.services.Players
	local player = newCore("Player", name or `Joueur{userId}`)
	player.props.UserId = userId
	local playerGui = newCore("PlayerGui")
	setParent(playerGui, player)
	setParent(player, players)

	local clientVm = newVm(world, "client", `client {player.Name}`)
	clientVm.player = player
	local playersView = newCore("Players")
	playersView.props.LocalPlayer = player
	clientVm.playersView = wrap(playersView, clientVm)
	world.clients[player] = clientVm

	fireSignal(getEvent(players, "PlayerAdded"), function(vm)
		return vm == world.serverVm
	end, false, player)

	local starterScripts = findChild(world.dataModel.services.StarterPlayer, "StarterPlayerScripts")
	if starterScripts then
		for _, core in starterScripts.children do
			if core.ClassName == "LocalScript" then
				clientVm.runScript(core)
			end
		end
	end
	return player, clientVm
end

function Sim.removePlayer(world, player)
	if player.Parent == nil then
		return
	end
	local clientVm = world.clients[player]
	if clientVm then
		clientVm.dead = true
		world.clients[player] = nil
	end
	fireSignal(getEvent(world.dataModel.services.Players, "PlayerRemoving"), function(vm)
		return vm == world.serverVm
	end, false, player)
	setParent(player, nil)
end

-- Arrêt du serveur : appelle les fonctions BindToClose et mesure leur durée (temps de jeu).
function Sim.shutdown(world): number
	local start = now()
	local pending = #world.closeHandlers
	for _, fn in world.closeHandlers do
		realTask.spawn(function()
			protectedCall("BindToClose", fn)
			pending -= 1
		end)
	end
	Sim.waitUntil(function()
		return pending == 0
	end, 60)
	world.serverVm.dead = true
	for _, vm in world.clients do
		vm.dead = true
	end
	return now() - start
end

-- Envoie un message réseau « comme un client » (y compris un client tricheur).
function Sim.clientFire(world, player, remoteName: string, ...)
	local clientVm = world.clients[player]
	assert(clientVm, "joueur non connecté")
	local folder = findChild(world.dataModel.services.ReplicatedStorage, "Remotes")
	local remote = folder and findChild(folder, remoteName)
	assert(remote, `remote introuvable : {remoteName}`)
	Methods.RemoteEvent.FireServer(remote, clientVm, ...)
end

-- Compte les messages reçus par le serveur sur une remote (en espionnant OnServerEvent).
function Sim.spyServer(world, remoteName: string)
	local folder = findChild(world.dataModel.services.ReplicatedStorage, "Remotes")
	local remote = folder and findChild(folder, remoteName)
	assert(remote, `remote introuvable : {remoteName}`)
	local spy = { count = 0 }
	connect(getEvent(remote, "OnServerEvent"), world.serverVm, function()
		spy.count += 1
	end)
	return spy
end

-- Lit le texte de toutes les TextLabel de l'écran d'un joueur.
function Sim.readScreen(player): string
	local texts = {}
	local function walk(core)
		for _, child in core.children do
			if child.ClassName == "TextLabel" or child.ClassName == "TextButton" then
				table.insert(texts, tostring(child.props.Text or ""))
			end
			walk(child)
		end
	end
	walk(findChild(player, "PlayerGui"))
	return table.concat(texts, "\n")
end

-- Accès direct au stockage (pour vérifier ce qui a été sauvegardé).
function Sim.readStore(backend, storeName: string, key: string)
	local store = backend.stores[storeName]
	return store and store[key]
end

function Sim.writeStore(backend, storeName: string, key: string, value)
	backend.stores[storeName] = backend.stores[storeName] or {}
	backend.stores[storeName][key] = value
end

return Sim
