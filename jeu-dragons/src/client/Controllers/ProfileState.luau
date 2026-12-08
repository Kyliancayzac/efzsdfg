--!strict
-- Ce que le client sait de son profil (vue envoyée par le serveur). Les autres controllers
-- lisent ProfileState.get() et écoutent ProfileState.Changed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)

local ProfileState = {}

ProfileState.Changed = Signal.new() :: Signal.Signal<Types.ProfileView>

local current: Types.ProfileView? = nil

function ProfileState.get(): Types.ProfileView?
	return current
end

-- Mise à jour immédiate côté client (le serveur valide et enregistre de son côté).
function ProfileState.setLocalSetting(key: string, value: any)
	local view = current
	if view then
		(view.settings :: any)[key] = value
		ProfileState.Changed:Fire(view)
	end
end

function ProfileState.start()
	Net.onClient("ProfileView", function(view: Types.ProfileView)
		current = view
		ProfileState.Changed:Fire(view)
	end)
	Net.send("ClientReady")
end

return ProfileState
