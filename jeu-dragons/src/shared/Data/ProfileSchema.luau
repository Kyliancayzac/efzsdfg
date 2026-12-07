--!strict
-- Schéma du profil joueur : valeurs par défaut, migrations, réconciliation.
-- Module PUR (aucun require, aucune API Roblox) : testable hors de Roblox avec Lune.
--
-- RÈGLE : toute modification de la forme des données = CURRENT_VERSION + 1
-- et une migration dans MIGRATIONS. Ne jamais supprimer un champ sans migration.

export type DragonRecord = {
	id: string,
	species: string,
	name: string,
	level: number,
	xp: number,
	bond: number,
}

export type PlayerProfile = {
	version: number,
	coins: number,
	stats: {
		visits: number,
		firstJoin: number,
		lastJoin: number,
		playTime: number,
	},
	dragons: { [string]: DragonRecord },
	activeDragon: string?,
	settings: {
		music: number,
		sfx: number,
		graphics: string,
		language: string,
	},
	story: {
		chapter: number,
		flags: { [string]: boolean },
	},
}

local ProfileSchema = {}

ProfileSchema.CURRENT_VERSION = 1

-- Migration de la version N vers N+1. Exemple pour plus tard :
-- [1] = function(data) data.newField = 0 return data end,
local MIGRATIONS: { [number]: (any) -> any } = {}

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, child in value do
		copy[key] = deepCopy(child)
	end
	return copy
end

-- Ajoute les champs manquants (ou de mauvais type) à partir du modèle, sans écraser le reste.
local function reconcile(target: { [any]: any }, template: { [any]: any })
	for key, templateValue in template do
		local current = target[key]
		if current == nil then
			target[key] = deepCopy(templateValue)
		elseif type(templateValue) == "table" then
			if type(current) ~= "table" then
				target[key] = deepCopy(templateValue)
			else
				reconcile(current, templateValue)
			end
		elseif type(current) ~= type(templateValue) then
			target[key] = templateValue
		end
	end
end

function ProfileSchema.new(now: number): PlayerProfile
	return {
		version = ProfileSchema.CURRENT_VERSION,
		coins = 0,
		stats = {
			visits = 0,
			firstJoin = now,
			lastJoin = now,
			playTime = 0,
		},
		dragons = {},
		activeDragon = nil,
		settings = {
			music = 0.8,
			sfx = 1,
			graphics = "auto",
			language = "auto",
		},
		story = {
			chapter = 0,
			flags = {},
		},
	}
end

-- Transforme une valeur brute lue dans le DataStore en profil valide et à jour.
-- Lève une erreur si la donnée est inexploitable : l'appelant ne doit ALORS PAS
-- jouer avec un profil vide (il écraserait la vraie sauvegarde).
function ProfileSchema.load(raw: any, now: number): PlayerProfile
	if raw == nil then
		return ProfileSchema.new(now)
	end
	if type(raw) ~= "table" then
		error(`ProfileSchema: donnée corrompue (type {type(raw)})`)
	end
	local data = deepCopy(raw)
	if type(data.version) ~= "number" then
		data.version = 1
	end
	if data.version > ProfileSchema.CURRENT_VERSION then
		error(
			`ProfileSchema: profil v{data.version} plus récent que ce serveur (v{ProfileSchema.CURRENT_VERSION})`
		)
	end
	while data.version < ProfileSchema.CURRENT_VERSION do
		local step = MIGRATIONS[data.version]
		if step == nil then
			error(`ProfileSchema: migration manquante depuis v{data.version}`)
		end
		data = step(data)
		data.version += 1
	end
	reconcile(data, ProfileSchema.new(now) :: any)
	return data :: PlayerProfile
end

ProfileSchema.deepCopy = deepCopy

return ProfileSchema
