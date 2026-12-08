--!strict
-- Réglages modifiables par le joueur : liste fermée + validation (utilisée par le serveur).

local Guard = require(script.Parent.Util.Guard)

local Settings = {}

Settings.GRAPHICS_OPTIONS = { "auto", "low", "medium", "high" }

-- Renvoie true si (clé, valeur) est un réglage valide.
function Settings.isValid(key: any, value: any): boolean
	if key == "music" or key == "sfx" then
		return Guard.isNumberInRange(value, 0, 1)
	elseif key == "graphics" then
		return Guard.isOneOf(value, Settings.GRAPHICS_OPTIONS)
	end
	return false
end

-- Arrondit les volumes au pas de 5 %.
function Settings.normalize(key: string, value: any): any
	if key == "music" or key == "sfx" then
		return math.floor(value * 20 + 0.5) / 20
	end
	return value
end

return Settings
