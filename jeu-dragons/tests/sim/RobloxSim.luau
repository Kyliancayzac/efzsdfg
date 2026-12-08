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
-- Temps « événementiel » : il n'avance que lorsque tous les fils d'exécution attendent.
-- Un calcul lourd (construction de l'île) prend donc 0 s de jeu, comme sur un serveur rapide,
-- et les tests de délais (sauvegardes, verrous, arrêt) ne dépendent pas de la vitesse de la machine.
local BASE_TIME = 1_800_000_000
local MIN_WAIT = 1 / 60 -- task.wait() sans argument = une image dans Roblox
local clock = 0
local heap = {} -- tas binaire de { time, seq, thread }
local sequence = 0
Sim.activity = 0 -- augmente à chaque reprise ou lancement de code

local function before(a, b): boolean
	return a.time < b.time or (a.time == b.time and a.seq < b.seq)
end

local function heapPush(item)
	table.insert(heap, item)
	local i = #heap
	while i > 1 do
		local parent = i // 2
		if before(heap[i], heap[parent]) then
			heap[i], heap[parent] = heap[parent], heap[i]
			i = parent
		else
			break
		end
	end
end

local function heapPop()
	local top = heap[1]
	local last = table.remove(heap)
	if #heap > 0 then
		heap[1] = last
		local i = 1
		while true do
			local l, r = i * 2, i * 2 + 1
			local smallest = i
			if heap[l] and before(heap[l], heap[smallest]) then
				smallest = l
			end
			if heap[r] and before(heap[r], heap[smallest]) then
				smallest = r
			end
			if smallest == i then
				break
			end
			heap[i], heap[smallest] = heap[smallest], heap[i]
			i = smallest
		end
	end
	return top
end

local function now(): number
	return clock
end

function Sim.now(): number
	return clock
end

-- Fait « sauter » le temps (ex. pour rendre un verrou périmé).
function Sim.advance(seconds: number)
	clock += seconds
end

-- Laisse tourner tout ce qui est prêt, jusqu'à ce que plus rien ne bouge.
local function settle()
	local driver = coroutine.running()
	local quiet = 0
	while quiet < 2 do
		local seen = Sim.activity
		realTask.defer(function()
			realTask.spawn(driver)
		end)
		coroutine.yield()
		quiet = if Sim.activity == seen then quiet + 1 else 0
	end
end

local driverStarted = false
local function startDriver()
	if driverStarted then
		return
	end
	driverStarted = true
	realTask.spawn(function()
		local steps = 0
		while true do
			settle()
			steps += 1
			if steps % 2000 == 0 then
				realTask.wait() -- laisse Lune terminer ses opérations asynchrones (fichiers, etc.)
			end
			local item = heapPop()
			if item == nil then
				realTask.wait(0.01)
			else
				clock = math.max(clock, item.time)
				if coroutine.status(item.thread) == "suspended" then
					Sim.activity += 1
					realTask.spawn(item.thread)
				end
			end
		end
	end)
end

-- Attend un temps de JEU (virtuel).
function Sim.wait(seconds: number)
	startDriver()
	sequence += 1
	Sim.activity += 1
	heapPush({ time = clock + math.max(seconds or 0, MIN_WAIT), seq = sequence, thread = coroutine.running() })
	coroutine.yield()
end

-- Lance fn(...) après un temps de jeu ; renvoie le fil (annulable avec task.cancel).
function Sim.delay(seconds: number, fn, ...)
	local args = table.pack(...)
	local thread = coroutine.create(function()
		Sim.wait(seconds)
		fn(table.unpack(args, 1, args.n))
	end)
	realTask.spawn(thread)
	return thread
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
Sim.vms = {}
Sim.worlds = {}

function Sim.resetLog()
	Sim.log = { errors = {}, warnings = {}, prints = {} }
end

local function recordError(where: string, err: any)
	table.insert(Sim.log.errors, `{where}: {tostring(err)}`)
end

local function protectedCall(where: string, fn, ...)
	Sim.activity += 1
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
	GetPropertyChangedSignal = function(core, vm, prop)
		assert(findProperty(core.ClassName, prop), `GetPropertyChangedSignal : propriété inconnue {prop}`)
		return signalView(getEvent(core, "Prop:" .. prop), vm)
	end,
	GetAttributeChangedSignal = function(core, vm, name)
		return signalView(getEvent(core, "Attr:" .. name), vm)
	end,
	FindFirstChildWhichIsA = function(core, vm, className)
		for _, c in core.children do
			if isA(c.ClassName, className) then
				return wrap(c, vm)
			end
		end
		return nil
	end,
	FindFirstAncestorOfClass = function(core, vm, className)
		local c = core.Parent
		while c do
			if c.ClassName == className then
				return wrap(c, vm)
			end
			c = c.Parent
		end
		return nil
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
		local changed = core.props["@" .. name] ~= value
		core.props["@" .. name] = value
		local event = core.events["Attr:" .. name]
		if changed and event then
			fireSignal(event, nil, false)
		end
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
	IsLoaded = function()
		return true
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

Methods.Workspace = {
	BulkMoveTo = function(_core, vm, parts, cframes)
		for i, part in parts do
			part.CFrame = cframes[i]
		end
		_ = vm
	end,
}

Methods.ReplicatedFirst = {
	RemoveDefaultLoadingScreen = function() end,
}

Methods.StarterGui = {
	SetCoreGuiEnabled = function(_core, vm, coreGuiType, enabled)
		assert(vm.side == "client", "SetCoreGuiEnabled : client uniquement")
		assert(
			typeof(coreGuiType) == "EnumItem" and type(enabled) == "boolean",
			"SetCoreGuiEnabled : arguments invalides"
		)
	end,
	SetCore = function() end,
}

Methods.TweenService = {
	Create = function(_core, vm, instance, info, goals)
		local target = viewToCore[instance]
		assert(target, "TweenService:Create : le 1er argument doit être une Instance")
		assert(type(info) == "table" and info.__tweenInfo, "TweenService:Create : TweenInfo attendu")
		for prop in goals do
			assert(
				findProperty(target.ClassName, prop),
				`TweenService:Create : {prop} n'est pas une propriété de {target.ClassName}`
			)
		end
		local tween = newCore("Tween")
		tween.tweenTarget = instance
		tween.tweenInfo = info
		tween.tweenGoals = goals
		return wrap(tween, vm)
	end,
}

Methods.Tween = {
	Play = function(core, vm)
		core.playing = true
		Sim.delay(core.tweenInfo.Time, function()
			if not core.playing then
				return
			end
			protectedCall(`tween ({vm.label})`, function()
				for prop, value in core.tweenGoals do
					core.tweenTarget[prop] = value
				end
			end)
			fireSignal(getEvent(core, "Completed"), nil, false, roblox.Enum.PlaybackState.Completed)
		end)
	end,
	Cancel = function(core)
		core.playing = false
	end,
	Pause = function(core)
		core.playing = false
	end,
}

Methods.Sound = {
	Play = function(core)
		core.props.Playing = true
	end,
	Stop = function(core)
		core.props.Playing = false
	end,
	Pause = function(core)
		core.props.Playing = false
	end,
}

local function checkRegion(region, resolution)
	assert(typeof(region) == "Region3", "Region3 attendu")
	assert(resolution == 4, "résolution 4 attendue")
	local size = region.Size
	for _, axis in { "X", "Y", "Z" } do
		assert(size[axis] % 4 == 0, `taille de région non multiple de 4 ({axis} = {size[axis]})`)
	end
	return size.X / 4, size.Y / 4, size.Z / 4
end

local materialNames = {} -- cache EnumItem -> nom (la vérification complète ne se fait qu'une fois)

Methods.Terrain = {
	WriteVoxels = function(_core, vm, region, resolution, materials, occupancy)
		assert(vm.side == "server", "WriteVoxels côté serveur attendu")
		local nx, ny, nz = checkRegion(region, resolution)
		assert(#materials == nx and #occupancy == nx, `WriteVoxels : {#materials} colonnes X au lieu de {nx}`)
		local stats = vm.world.terrain
		for i = 1, nx do
			assert(#materials[i] == ny and #occupancy[i] == ny, "WriteVoxels : mauvaise taille Y")
			for j = 1, ny do
				local mats, occ = materials[i][j], occupancy[i][j]
				assert(#mats == nz and #occ == nz, "WriteVoxels : mauvaise taille Z")
				for k = 1, nz do
					local m, o = mats[k], occ[k]
					local name = materialNames[m]
					if name == nil then
						if
							typeof(m) ~= "EnumItem" or not string.find(tostring(m), "Enum.Material.", 1, true)
						then
							error(`WriteVoxels : matériau invalide {tostring(m)}`)
						end
						name = string.match(tostring(m), "Enum%.Material%.(%w+)")
						materialNames[m] = name
					end
					if type(o) ~= "number" or o < 0 or o > 1 then
						error("WriteVoxels : occupation invalide")
					end
					stats.voxels[name] = (stats.voxels[name] or 0) + 1
				end
			end
		end
		stats.writes += 1
	end,
	FillBlock = function(_core, vm, cframe, size, material)
		assert(
			typeof(cframe) == "CFrame" and typeof(size) == "Vector3" and typeof(material) == "EnumItem",
			"FillBlock : arguments invalides"
		)
		vm.world.terrain.fills += 1
	end,
}

Methods.Player = {
	LoadCharacter = function(core, vm)
		assert(vm.side == "server", "LoadCharacter est réservé au serveur")
		Sim.wait(0.3)
		Sim.loadCharacter(vm.world, core)
	end,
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
	CharacterAdded = true,
	CharacterRemoving = true,
	Died = true,
	Triggered = true,
	PromptShown = true,
	Activated = true,
	MouseEnter = true,
	MouseLeave = true,
	RenderStepped = true,
	Heartbeat = true,
	Stepped = true,
	Completed = true,
	Loaded = true,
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
	if core.ClassName == "Workspace" and key == "CurrentCamera" then
		return wrap(vm.camera, vm)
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
	if key == "Position" and core.props.CFrame ~= nil and findProperty(core.ClassName, "Position") then
		return core.props.CFrame.Position -- comme Roblox : Position découle du CFrame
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
	if key == "Position" and findProperty(core.ClassName, "CFrame") then
		local old = core.props.CFrame or roblox.CFrame.new()
		key, value = "CFrame", old - old.Position + value
	end
	local stored = if viewToCore[value] then viewToCore[value] else value
	local changed = core.props[key] ~= stored
	core.props[key] = stored
	if changed then
		local event = core.events["Prop:" .. key]
		if event then
			fireSignal(event, nil, false)
		end
	end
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
			if vm.dead then
				coroutine.yield() -- machine arrêtée : ce fil ne reprend jamais
			end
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
			return Sim.delay(t or 0, protectedCall, `task.delay ({vm.label})`, fn, ...)
		end,
		cancel = function(thread)
			if coroutine.status(thread) == "suspended" then
				coroutine.close(thread)
			end
		end,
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
	env.TweenInfo = {
		new = function(time, style, direction, repeatCount, reverses, delayTime)
			return {
				__tweenInfo = true,
				Time = time or 1,
				EasingStyle = style,
				EasingDirection = direction,
				RepeatCount = repeatCount or 0,
				Reverses = reverses or false,
				DelayTime = delayTime or 0,
			}
		end,
	}
	for _, name in
		{
			"Enum",
			"UDim",
			"UDim2",
			"Vector2",
			"Vector3",
			"Color3",
			"CFrame",
			"NumberRange",
			"NumberSequence",
			"NumberSequenceKeypoint",
			"ColorSequence",
			"ColorSequenceKeypoint",
			"Region3",
			"Font",
			"BrickColor",
			"Rect",
		}
	do
		env[name] = roblox[name]
	end
	return env
end

local function newVm(world, side, label)
	local vm = { world = world, side = side, label = label, views = {}, cache = {}, loading = {} }
	vm.runService = wrap(newCore("RunService"), vm)
	vm.runServiceCore = viewToCore[vm.runService]
	local camera = newCore("Camera", "Camera")
	camera.props.CFrame = roblox.CFrame.new(0, 50, 0)
	camera.props.FieldOfView = 70
	camera.props.CameraType = roblox.Enum.CameraType.Custom
	camera.props.ViewportSize = roblox.Vector2.new(1280, 720)
	vm.camera = camera
	table.insert(Sim.vms, vm)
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
local placeCache = {}

function Sim.newServer(options)
	-- deserializePlace est asynchrone dans Lune : on ne le fait qu'une fois par fichier
	local place = placeCache[options.placeFile]
	if place == nil then
		place = roblox.deserializePlace(options.placeFile)
		placeCache[options.placeFile] = place
	end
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
			"ReplicatedFirst",
		}
	do
		local source = place:FindFirstChildOfClass(serviceName)
		local core = if source then importTree(source, dataModel) else newCore(serviceName)
		setParent(core, dataModel)
		dataModel.services[serviceName] = core
	end
	for _, serviceName in
		{
			"Players",
			"DataStoreService",
			"HttpService",
			"SoundService",
			"StarterGui",
			"LocalizationService",
			"UserInputService",
			"ProximityPromptService",
			"TweenService",
		}
	do
		local core = newCore(serviceName)
		setParent(core, dataModel)
		dataModel.services[serviceName] = core
	end
	local services = dataModel.services
	services.LocalizationService.props.RobloxLocaleId = options.locale or "fr-fr"
	services.UserInputService.props.TouchEnabled = options.mobile == true
	services.UserInputService.props.KeyboardEnabled = options.mobile ~= true
	services.UserInputService.props.MouseEnabled = options.mobile ~= true
	services.UserInputService.props.GamepadEnabled = false
	local workspaceCore = services.Workspace
	local terrain = findChild(workspaceCore, "Terrain")
	if terrain == nil then
		terrain = newCore("Terrain", "Terrain")
		setParent(terrain, workspaceCore)
	end
	workspaceCore.props.Terrain = terrain

	local world = {
		dataModel = dataModel,
		backend = options.backend,
		studio = options.studio == true,
		clients = {},
		closeHandlers = {},
		sent = {},
		terrain = { voxels = {}, writes = 0, fills = 0 },
	}
	world.serverVm = newVm(world, "server", "serveur")
	table.insert(Sim.worlds, world)
	Sim.startTicker()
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

	for _, core in world.dataModel.services.ReplicatedFirst.children do
		if core.ClassName == "LocalScript" then
			clientVm.runScript(core)
		end
	end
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

-- Images par seconde virtuelles : RenderStepped / Heartbeat / Stepped pour chaque machine qui écoute.
local tickerStarted = false
function Sim.startTicker()
	if tickerStarted then
		return
	end
	tickerStarted = true
	realTask.spawn(function()
		local last = now()
		while true do
			Sim.wait(0.2) -- 5 images/s virtuelles : suffisant pour la logique, léger pour la machine
			local t = now()
			local dt = t - last
			last = t
			for i = #Sim.vms, 1, -1 do
				local vm = Sim.vms[i]
				if vm.dead then
					table.remove(Sim.vms, i)
				else
					for _, name in { "RenderStepped", "Heartbeat", "Stepped" } do
						local event = vm.runServiceCore.events[name]
						if event and #event.connections > 0 then
							fireSignal(event, nil, false, dt)
						end
					end
				end
			end
		end
	end)
end

-- Arrête toutes les machines de tous les mondes (fin d'un scénario).
function Sim.killAll()
	for _, world in Sim.worlds do
		world.serverVm.dead = true
		for _, vm in world.clients do
			vm.dead = true
		end
	end
	table.clear(Sim.worlds)
end

local function findDescendant(root, predicate)
	for _, child in root.children do
		if predicate(child) then
			return child
		end
		local found = findDescendant(child, predicate)
		if found then
			return found
		end
	end
	return nil
end
Sim.findDescendant = findDescendant

local function findSpawnCFrame(world)
	local spawn = findDescendant(world.dataModel.services.Workspace, function(c)
		return c.ClassName == "SpawnLocation"
	end)
	return if spawn and spawn.props.CFrame then spawn.props.CFrame else roblox.CFrame.new(0, 50, 0)
end

-- Crée le personnage d'un joueur (ce que fait Player:LoadCharacter).
function Sim.loadCharacter(world, player)
	local old = player.props.Character
	if old then
		setParent(old, nil)
	end
	local character = newCore("Model", player.Name)
	local humanoid = newCore("Humanoid", "Humanoid")
	humanoid.props.WalkSpeed = 16
	humanoid.props.JumpHeight = 7.2
	humanoid.props.Health = 100
	local root = newCore("Part", "HumanoidRootPart")
	root.props.CFrame = findSpawnCFrame(world) * roblox.CFrame.new(0, 3, 0)
	local head = newCore("Part", "Head")
	setParent(humanoid, character)
	setParent(root, character)
	setParent(head, character)
	character.props.PrimaryPart = root
	setParent(character, world.dataModel.services.Workspace)
	player.props.Character = character
	world.characterLoads = (world.characterLoads or 0) + 1
	local clientVm = world.clients[player]
	fireSignal(getEvent(player, "CharacterAdded"), function(vm)
		return vm == world.serverVm or vm == clientVm
	end, false, character)
	return character
end

-- Tue le personnage (Humanoid.Died côté serveur et client).
function Sim.killCharacter(player)
	local character = player.props.Character
	assert(character, "pas de personnage")
	local humanoid = findChild(character, "Humanoid")
	humanoid.props.Health = 0
	fireSignal(getEvent(humanoid, "Died"), nil, false)
end

-- Un élément d'interface est-il visible pour le joueur ?
function Sim.isVisible(core): boolean
	local c = core
	while c and c.ClassName ~= "PlayerGui" do
		if c.props.Visible == false or c.props.Enabled == false then
			return false
		end
		if c.ClassName == "CanvasGroup" and (c.props.GroupTransparency or 0) > 0.5 then
			return false
		end
		c = c.Parent
	end
	return c ~= nil
end

function Sim.findGui(player, name: string)
	return findDescendant(findChild(player, "PlayerGui"), function(c)
		return c.Name == name
	end)
end

-- Clique sur un bouton (par son nom) dans l'écran du joueur. Échoue si le bouton est invisible.
function Sim.click(world, player, buttonName: string)
	local button = findDescendant(findChild(player, "PlayerGui"), function(c)
		return c.Name == buttonName and (c.ClassName == "TextButton" or c.ClassName == "ImageButton")
	end)
	assert(button, `bouton introuvable : {buttonName}`)
	assert(Sim.isVisible(button), `bouton invisible : {buttonName}`)
	local clientVm = world.clients[player]
	fireSignal(getEvent(button, "Activated"), function(vm)
		return vm == clientVm
	end, false)
end

-- Déclenche un ProximityPrompt comme si le joueur appuyait sur la touche.
function Sim.triggerPrompt(world, player, prompt)
	fireSignal(getEvent(prompt, "Triggered"), function(vm)
		return vm == world.serverVm
	end, false, player)
end

-- Charge un ModuleScript du fichier (ex. "ReplicatedStorage.Shared.World.Heightmap") côté serveur,
-- sans démarrer le jeu : pour tester des modules isolément.
function Sim.requireFromPlace(world, path: string)
	local parts = string.split(path, ".")
	local core = world.dataModel.services[parts[1]]
	assert(core, `service introuvable : {parts[1]}`)
	for i = 2, #parts do
		core = findChild(core, parts[i])
		assert(core, `introuvable : {path}`)
	end
	return world.serverVm.require(core)
end

return Sim
