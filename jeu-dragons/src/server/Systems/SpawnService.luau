--!strict
-- SpawnService : les personnages n'apparaissent PAS automatiquement.
-- Le joueur arrive dans le menu ; son personnage apparaît quand il clique sur « Jouer »
-- (et que le monde est prêt). Pendant le menu, le serveur lui envoie la map autour de l'île.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)

local Systems = ServerScriptService:WaitForChild("Server"):WaitForChild("Systems")
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local WorldBuilder = require(Systems:WaitForChild("WorldBuilder"))

local RESPAWN_DELAY = 4

local SpawnService = {}

local spawning: { [Player]: boolean } = {}

local function focusMenu(player: Player)
	if player.Character == nil then
		player.ReplicationFocus = WorldBuilder.getStreamFocus()
	end
end

local function spawnCharacter(player: Player)
	if spawning[player] or player.Parent == nil then
		return
	end
	spawning[player] = true
	local ok, err = pcall(function()
		player:LoadCharacter()
	end)
	spawning[player] = nil
	if not ok then
		warn(`[SpawnService] LoadCharacter a échoué pour {player.Name} : {err}`)
	end
end

local function onCharacterAdded(player: Player, character: Model)
	player.ReplicationFocus = nil
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and humanoid:IsA("Humanoid") then
		humanoid.Died:Connect(function()
			task.delay(RESPAWN_DELAY, function()
				if player.Parent ~= nil and player.Character == character then
					spawnCharacter(player)
				end
			end)
		end)
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character)
	end)
	if WorldBuilder.isReady() then
		focusMenu(player)
	end
end

function SpawnService.init()
	Players.CharacterAutoLoads = false

	Net.onServer("RequestSpawn", Net.noPayload, function(player: Player)
		-- un seul personnage à la fois, monde prêt, profil chargé
		if player.Character ~= nil or not WorldBuilder.isReady() or PlayerData.get(player) == nil then
			return
		end
		spawnCharacter(player)
	end)
end

function SpawnService.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		spawning[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	WorldBuilder.Ready:Connect(function()
		for _, player in Players:GetPlayers() do
			focusMenu(player)
		end
	end)
end

return SpawnService
