--!strict
-- PlayerData : la SEULE porte d'entrée vers les sauvegardes.
--
-- Garanties :
--   * Verrou de session : un profil n'est chargé que par UN serveur à la fois (anti-duplication).
--   * Toutes les écritures passent par UpdateAsync, avec nouvelles tentatives et délai croissant.
--   * Sauvegarde auto (étalée entre joueurs), à la sortie du joueur et à l'arrêt du serveur (BindToClose).
--   * Données versionnées (voir shared/Data/ProfileSchema).
--   * Si le chargement échoue en ligne : le joueur est expulsé avec un message, JAMAIS de profil vide
--     (sinon sa prochaine sauvegarde effacerait sa vraie progression).
--   * Dans Studio sans accès aux API : mode « Mémoire » (rien n'est sauvegardé), pour pouvoir tester.
--
-- Le reste du jeu ne touche JAMAIS au DataStore : il lit/modifie le profil en mémoire via PlayerData.get().

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local ProfileSchema = require(Shared.Data.ProfileSchema)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)

type PlayerProfile = Types.PlayerProfile
type DataMode = Types.DataMode

type StoredRecord = {
	data: any,
	lock: { session: string, time: number }?,
	savedAt: number,
}

type Session = {
	player: Player,
	key: string,
	profile: PlayerProfile,
	lastPlayTick: number,
	nextAutosave: number,
	saving: boolean,
	released: boolean,
}

local STORE_NAME = "PlayerData_v1"
local KEY_PREFIX = "u_"
local AUTOSAVE_INTERVAL = 60
local LOCK_STALE_SECONDS = AUTOSAVE_INTERVAL * 3 -- un serveur planté libère son verrou tout seul
local CALL_ATTEMPTS = 5
local LOCKED_RETRIES = 6 -- ~30 s d'attente si un autre serveur finit de sauvegarder
local LOCKED_RETRY_DELAY = 5
local SHUTDOWN_TIMEOUT = 25

local IS_STUDIO = RunService:IsStudio()
local SESSION_ID = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

local MSG_LOCKED = "Ta progression est encore en cours de sauvegarde sur un autre serveur. "
	.. "Reviens dans quelques secondes !\n(Your data is still saving on another server, please rejoin shortly.)"
local MSG_LOAD_FAILED = "Impossible de charger ta progression pour le moment (elle est en sécurité). "
	.. "Réessaie dans un instant.\n(Could not load your data right now. It is safe, please rejoin.)"
local MSG_SESSION_STOLEN =
	"Ta partie a été ouverte sur un autre serveur.\n(Your profile was opened on another server.)"

local PlayerData = {}

PlayerData.ProfileLoaded = Signal.new() :: Signal.Signal<Player, PlayerProfile>

local mode: DataMode = "DataStore"
local store: DataStore? = nil
local sessions: { [Player]: Session } = {}
local activeWrites = 0

-- Appelle fn avec pcall, en réessayant avec un délai croissant (1, 2, 4, 8 s).
local function withRetry(label: string, fn: () -> ()): boolean
	local delaySeconds = 1
	for attempt = 1, CALL_ATTEMPTS do
		local ok, err = pcall(fn)
		if ok then
			return true
		end
		warn(`[PlayerData] {label} : tentative {attempt}/{CALL_ATTEMPTS} échouée : {err}`)
		if attempt < CALL_ATTEMPTS then
			task.wait(delaySeconds)
			delaySeconds = math.min(delaySeconds * 2, 16)
		end
	end
	return false
end

local function buildView(profile: PlayerProfile): Types.ProfileView
	return {
		version = profile.version,
		coins = profile.coins,
		visits = profile.stats.visits,
		playTimeMinutes = math.floor(profile.stats.playTime / 60),
		dataMode = mode,
		settings = {
			music = profile.settings.music,
			sfx = profile.settings.sfx,
			graphics = profile.settings.graphics :: Types.GraphicsSetting,
		},
	}
end

local function sendView(session: Session)
	Net.fireClient(session.player, "ProfileView", buildView(session.profile))
end

local function accumulatePlayTime(session: Session)
	local now = os.clock()
	session.profile.stats.playTime += now - session.lastPlayTick
	session.lastPlayTick = now
end

type LoadResult = "ok" | "locked" | "failed"

-- Réclame le verrou et charge le profil en UNE opération atomique.
local function claimAndLoad(key: string): (LoadResult, PlayerProfile?)
	local dataStore = store
	if dataStore == nil then
		return "failed", nil
	end

	local result: LoadResult = "failed"
	local loaded: PlayerProfile? = nil

	local ok = withRetry(`chargement {key}`, function()
		dataStore:UpdateAsync(key, function(old: any): StoredRecord?
			-- Cette fonction peut être rappelée : on réinitialise à chaque passage, et on ne yield jamais.
			result = "failed"
			loaded = nil
			if old ~= nil and type(old) ~= "table" then
				error("enregistrement corrompu")
			end
			local record = old :: StoredRecord?
			local now = os.time()
			if record and record.lock and record.lock.session ~= SESSION_ID then
				if now - record.lock.time < LOCK_STALE_SECONDS then
					result = "locked"
					return nil -- annule l'écriture
				end
			end
			local profile = ProfileSchema.load(if record then record.data else nil, now)
			result = "ok"
			loaded = profile
			return {
				data = profile,
				lock = { session = SESSION_ID, time = now },
				savedAt = now,
			}
		end)
	end)

	if not ok then
		return "failed", nil
	end
	return result, loaded
end

-- Écrit le profil. release = true libère le verrou (sortie du joueur / arrêt).
local function writeSession(session: Session, release: boolean)
	local dataStore = store
	if mode ~= "DataStore" or dataStore == nil then
		return
	end

	-- Compté AVANT l'attente : l'arrêt du serveur (BindToClose) doit aussi attendre
	-- une sauvegarde finale qui patiente derrière une sauvegarde auto en cours.
	activeWrites += 1

	-- une seule écriture à la fois par joueur
	while session.saving do
		task.wait(0.1)
	end
	session.saving = true

	accumulatePlayTime(session)
	local snapshot = ProfileSchema.deepCopy(session.profile)
	local lockLost = false

	local ok = withRetry(`sauvegarde {session.key}`, function()
		dataStore:UpdateAsync(session.key, function(old: any): StoredRecord?
			lockLost = false
			local record = old :: StoredRecord?
			if record and record.lock and record.lock.session ~= SESSION_ID then
				-- un autre serveur a repris ce profil : on n'écrase surtout pas
				lockLost = true
				return nil
			end
			local now = os.time()
			return {
				data = snapshot,
				lock = if release then nil else { session = SESSION_ID, time = now },
				savedAt = now,
			}
		end)
	end)

	session.saving = false
	activeWrites -= 1

	if not ok then
		warn(`[PlayerData] la sauvegarde de {session.key} a échoué après {CALL_ATTEMPTS} tentatives`)
	elseif lockLost and not release then
		warn(`[PlayerData] verrou perdu pour {session.key}, expulsion pour éviter une duplication`)
		session.released = true
		sessions[session.player] = nil
		session.player:Kick(MSG_SESSION_STOLEN)
	end
end

local function releaseSession(session: Session)
	if session.released then
		return
	end
	session.released = true
	sessions[session.player] = nil
	writeSession(session, true)
end

local function onPlayerAdded(player: Player)
	local key = KEY_PREFIX .. tostring(player.UserId)
	local profile: PlayerProfile? = nil

	if mode == "Memory" then
		profile = ProfileSchema.new(os.time())
	else
		for attempt = 1, LOCKED_RETRIES do
			local result, loaded = claimAndLoad(key)
			if result == "ok" then
				profile = loaded
				break
			elseif result == "failed" then
				player:Kick(MSG_LOAD_FAILED)
				return
			end
			-- "locked" : un autre serveur termine sa sauvegarde, on patiente
			if attempt < LOCKED_RETRIES then
				task.wait(LOCKED_RETRY_DELAY)
			end
			if player.Parent == nil then
				return
			end
		end
		if profile == nil then
			player:Kick(MSG_LOCKED)
			return
		end
	end

	assert(profile, "profil attendu")
	local now = os.time()
	profile.stats.visits += 1
	profile.stats.lastJoin = now

	local session: Session = {
		player = player,
		key = key,
		profile = profile,
		lastPlayTick = os.clock(),
		-- autosaves étalées : chaque joueur a son propre décalage
		nextAutosave = os.clock() + AUTOSAVE_INTERVAL + (player.UserId % AUTOSAVE_INTERVAL),
		saving = false,
		released = false,
	}

	-- Le joueur est parti pendant le chargement : on libère tout de suite le verrou.
	if player.Parent == nil then
		session.released = true
		writeSession(session, true)
		return
	end

	sessions[player] = session
	sendView(session)
	PlayerData.ProfileLoaded:Fire(player, profile)
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if session then
		releaseSession(session)
	end
end

local function autosaveLoop()
	while true do
		task.wait(1)
		local now = os.clock()
		for _, session in sessions do
			if not session.saving and not session.released and now >= session.nextAutosave then
				session.nextAutosave = now + AUTOSAVE_INTERVAL
				task.spawn(writeSession, session, false)
			end
		end
	end
end

local function onShutdown()
	for _, session in sessions do
		task.spawn(releaseSession, session)
	end
	local deadline = os.clock() + (if IS_STUDIO then 5 else SHUTDOWN_TIMEOUT)
	while activeWrites > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end

-- Choisit DataStore ou Mémoire. En ligne : toujours DataStore.
local function resolveMode()
	local ok, result = pcall(function(): DataStore
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	end

	if not IS_STUDIO then
		assert(ok, `[PlayerData] DataStore indisponible : {result}`)
		return
	end

	-- Studio : on teste l'accès une fois. Sans « Enable Studio Access to API Services », on passe en mémoire.
	local probeOk = false
	if ok then
		probeOk = pcall(function()
			result:GetAsync("__studio_probe")
		end)
	end
	if not probeOk then
		mode = "Memory"
		warn(
			"[PlayerData] Studio sans accès aux DataStores : mode MÉMOIRE (rien n'est sauvegardé). "
				.. "Pour tester la sauvegarde : publie le jeu, puis Game Settings > Security > "
				.. "Enable Studio Access to API Services."
		)
	end
end

-- API publique ------------------------------------------------------------------

-- Profil en mémoire d'un joueur (nil tant qu'il n'est pas chargé).
-- Les systèmes serveur modifient CE tableau ; il est sauvegardé automatiquement.
function PlayerData.get(player: Player): PlayerProfile?
	local session = sessions[player]
	return if session then session.profile else nil
end

function PlayerData.getMode(): DataMode
	return mode
end

-- Renvoie au client la vue publique de son profil (à appeler après une modification visible).
function PlayerData.refresh(player: Player)
	local session = sessions[player]
	if session then
		sendView(session)
	end
end

-- Cycle de vie (appelé par init.server) ---------------------------------------

function PlayerData.init()
	Net.onServer("ClientReady", Net.noPayload, function(player: Player)
		PlayerData.refresh(player)
	end)
end

function PlayerData.start()
	resolveMode()
	print(`[PlayerData] mode = {mode}, session = {SESSION_ID}`)

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	game:BindToClose(onShutdown)
	task.spawn(autosaveLoop)
end

return PlayerData
