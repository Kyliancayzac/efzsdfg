--!strict
-- Types qui traversent la frontière client/serveur.

local ProfileSchema = require(script.Parent.Data.ProfileSchema)

export type PlayerProfile = ProfileSchema.PlayerProfile
export type DragonRecord = ProfileSchema.DragonRecord

export type DataMode = "DataStore" | "Memory"

-- Ce que le client a le droit de voir de son profil (jamais le profil brut).
export type ProfileView = {
	version: number,
	coins: number,
	visits: number,
	playTimeMinutes: number,
	dataMode: DataMode,
}

return {}
