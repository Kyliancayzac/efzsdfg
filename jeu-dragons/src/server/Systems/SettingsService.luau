--!strict
-- Enregistre les réglages envoyés par le client (après validation stricte).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Settings = require(Shared.Settings)

local PlayerData =
	require(ServerScriptService:WaitForChild("Server"):WaitForChild("Systems"):WaitForChild("PlayerData"))

local SettingsService = {}

local function validate(_player: Player, ...: any): boolean
	if select("#", ...) ~= 2 then
		return false
	end
	local key, value = ...
	return Settings.isValid(key, value)
end

function SettingsService.init()
	Net.onServer("UpdateSetting", validate, function(player: Player, key: string, value: any)
		local profile = PlayerData.get(player)
		if profile == nil then
			return
		end
		local settings = profile.settings :: any
		settings[key] = Settings.normalize(key, value)
	end)
end

return SettingsService
