--!strict
-- Toutes les RemoteEvents du jeu, définies à UN seul endroit.
--   * Le SERVEUR les crée (Net.setupServer, appelé une fois au démarrage).
--   * Le client ne fait que les attendre.
--   * Chaque message client -> serveur passe par : limite de fréquence, puis validation,
--     puis seulement le handler. Un message invalide est ignoré en silence.
--
-- Ajouter une remote = 1 ligne dans DEFINITIONS + 1 nom dans RemoteName.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RateLimiter = require(script.Parent.Util.RateLimiter)

type Direction = "ToClient" | "ToServer"
type Definition = {
	direction: Direction,
	capacity: number?, -- rafale max (ToServer)
	refillPerSecond: number?, -- messages/s en continu (ToServer)
}

export type RemoteName = "ProfileView" | "ClientReady" | "RequestSpawn" | "UpdateSetting"

local DEFINITIONS: { [RemoteName]: Definition } = {
	-- serveur -> client : la partie visible du profil (après chargement ou sur demande)
	ProfileView = { direction = "ToClient" },
	-- client -> serveur : « mon interface est prête, envoie-moi mon profil »
	ClientReady = { direction = "ToServer", capacity = 3, refillPerSecond = 0.2 },
	-- client -> serveur : clic sur Jouer, faire apparaître mon personnage
	RequestSpawn = { direction = "ToServer", capacity = 2, refillPerSecond = 0.25 },
	-- client -> serveur : (clé, valeur) d'un réglage (musique, effets, graphismes)
	UpdateSetting = { direction = "ToServer", capacity = 8, refillPerSecond = 4 },
}

export type Validator = (player: Player, ...any) -> boolean

local FOLDER_NAME = "Remotes"
local DEFAULT_CAPACITY = 10
local DEFAULT_REFILL = 5

local remotes: { [string]: RemoteEvent } = {}

local Net = {}

-- Validateur pour les remotes sans contenu.
function Net.noPayload(_player: Player, ...: any): boolean
	return select("#", ...) == 0
end

function Net.setupServer()
	assert(RunService:IsServer(), "Net.setupServer est réservé au serveur")
	assert(ReplicatedStorage:FindFirstChild(FOLDER_NAME) == nil, "Net.setupServer appelé deux fois")
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for name in DEFINITIONS do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		remotes[name] = remote
	end
	folder.Parent = ReplicatedStorage
end

local function getDefinition(name: RemoteName): Definition
	local definition = DEFINITIONS[name]
	assert(definition ~= nil, `Net : remote inconnue "{name}"`)
	return definition
end

local function getRemote(name: RemoteName): RemoteEvent
	local cached = remotes[name]
	if cached then
		return cached
	end
	getDefinition(name)
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	local instance = folder:WaitForChild(name)
	assert(instance:IsA("RemoteEvent"), `Net : {name} n'est pas une RemoteEvent`)
	remotes[name] = instance
	return instance
end

-- SERVEUR : écoute une remote client -> serveur, avec limite + validation.
function Net.onServer(
	name: RemoteName,
	validate: Validator,
	handler: (Player, ...any) -> ()
): RBXScriptConnection
	assert(RunService:IsServer(), "Net.onServer est réservé au serveur")
	local definition = getDefinition(name)
	assert(definition.direction == "ToServer", `Net : {name} n'est pas une remote ToServer`)

	local limiter =
		RateLimiter.new(definition.capacity or DEFAULT_CAPACITY, definition.refillPerSecond or DEFAULT_REFILL)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player)
	end)

	return getRemote(name).OnServerEvent:Connect(function(player: Player, ...: any)
		if not limiter:allow(player, os.clock()) then
			return
		end
		local ran, valid = pcall(validate, player, ...)
		if not ran or valid ~= true then
			return
		end
		handler(player, ...)
	end)
end

-- SERVEUR -> un client
function Net.fireClient(player: Player, name: RemoteName, ...: any)
	assert(getDefinition(name).direction == "ToClient", `Net : {name} n'est pas une remote ToClient`)
	getRemote(name):FireClient(player, ...)
end

-- SERVEUR -> tous les clients
function Net.fireAllClients(name: RemoteName, ...: any)
	assert(getDefinition(name).direction == "ToClient", `Net : {name} n'est pas une remote ToClient`)
	getRemote(name):FireAllClients(...)
end

-- CLIENT : écoute une remote serveur -> client
function Net.onClient(name: RemoteName, handler: (...any) -> ()): RBXScriptConnection
	assert(RunService:IsClient(), "Net.onClient est réservé au client")
	assert(getDefinition(name).direction == "ToClient", `Net : {name} n'est pas une remote ToClient`)
	return getRemote(name).OnClientEvent:Connect(handler)
end

-- CLIENT -> serveur
function Net.send(name: RemoteName, ...: any)
	assert(RunService:IsClient(), "Net.send est réservé au client")
	assert(getDefinition(name).direction == "ToServer", `Net : {name} n'est pas une remote ToServer`)
	getRemote(name):FireServer(...)
end

return Net
