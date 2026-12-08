--!strict
-- Textes du jeu en français et en anglais. La langue suit celle du compte Roblox du joueur
-- (français si elle commence par « fr », sinon anglais).

local LocalizationService = game:GetService("LocalizationService")

type Dictionary = { [string]: string }

local FR: Dictionary = {
	["menu.subtitle"] = "Les dragonniers de Halvik",
	["menu.play"] = "JOUER",
	["menu.dragons"] = "DRAGONS",
	["menu.shop"] = "BOUTIQUE",
	["menu.settings"] = "PARAMÈTRES",
	["menu.version"] = "Version de développement · Phase 1",
	["toast.dragons"] = "Tes dragons arrivent bientôt ! (Phase 3)",
	["toast.shop"] = "La boutique ouvrira plus tard. (Phase 7)",
	["toast.spawnFailed"] = "Le village n'a pas répondu. Réessaie !",
	["toast.worldLoading"] = "L'île est encore en construction…",
	["settings.title"] = "Paramètres",
	["settings.music"] = "Musique",
	["settings.sfx"] = "Effets sonores",
	["settings.graphics"] = "Graphismes",
	["settings.auto"] = "Auto",
	["settings.low"] = "Bas",
	["settings.medium"] = "Moyen",
	["settings.high"] = "Élevé",
	["settings.close"] = "Fermer",
	["settings.saveDataStore"] = "Sauvegarde : activée ✔",
	["settings.saveMemory"] = "Sauvegarde : désactivée dans Studio (jeu non publié)",
	["settings.visits"] = "Visites : %d · Temps de jeu : %d min",
	["intro.title"] = "HALVIK",
	["intro.subtitle"] = "Le village des dragonniers",
	["hud.settings"] = "Réglages",
	["hud.hint"] = "Explore Halvik, salue les moutons… Le vol à dos de dragon arrive bientôt !",
	["prompt.sheep.action"] = "Caresser",
	["prompt.sheep.object"] = "Mouton",
}

local EN: Dictionary = {
	["menu.subtitle"] = "The Dragon Riders of Halvik",
	["menu.play"] = "PLAY",
	["menu.dragons"] = "DRAGONS",
	["menu.shop"] = "SHOP",
	["menu.settings"] = "SETTINGS",
	["menu.version"] = "Development build · Phase 1",
	["toast.dragons"] = "Your dragons are coming soon! (Phase 3)",
	["toast.shop"] = "The shop will open later. (Phase 7)",
	["toast.spawnFailed"] = "The village did not answer. Try again!",
	["toast.worldLoading"] = "The island is still being built…",
	["settings.title"] = "Settings",
	["settings.music"] = "Music",
	["settings.sfx"] = "Sound effects",
	["settings.graphics"] = "Graphics",
	["settings.auto"] = "Auto",
	["settings.low"] = "Low",
	["settings.medium"] = "Medium",
	["settings.high"] = "High",
	["settings.close"] = "Close",
	["settings.saveDataStore"] = "Saving: enabled ✔",
	["settings.saveMemory"] = "Saving: disabled in Studio (game not published)",
	["settings.visits"] = "Visits: %d · Play time: %d min",
	["intro.title"] = "HALVIK",
	["intro.subtitle"] = "Village of the dragon riders",
	["hud.settings"] = "Settings",
	["hud.hint"] = "Explore Halvik, say hi to the sheep… Dragon flight is coming soon!",
	["prompt.sheep.action"] = "Pet",
	["prompt.sheep.object"] = "Sheep",
}

local Strings = {}

local function isFrench(): boolean
	local ok, locale = pcall(function()
		return LocalizationService.RobloxLocaleId
	end)
	return ok and type(locale) == "string" and string.sub(string.lower(locale), 1, 2) == "fr"
end

function Strings.get(key: string, ...: any): string
	local dictionary = if isFrench() then FR else EN
	local text = dictionary[key] or EN[key]
	if text == nil then
		return key
	end
	if select("#", ...) > 0 then
		return string.format(text, ...)
	end
	return text
end

-- Pour les tests : vérifier que les deux langues ont les mêmes clés.
Strings._dictionaries = { fr = FR, en = EN }

return Strings
