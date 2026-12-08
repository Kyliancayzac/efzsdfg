--!strict
-- Valeurs de réglage du jeu. ATTENTION : ce fichier est lisible par les clients.
-- Rien de secret ici, et le serveur ne fait jamais confiance à une valeur envoyée par un client.

return table.freeze({
	GAME_NAME = "Skyfjord",
	VILLAGE_NAME = "Halvik",
	SANCTUARY_NAME = "Le Sanctuaire Caché",
	BUILD_PHASE = 1,

	-- Sons : identifiants d'assets Roblox (« rbxassetid://123 »). Vides = silence.
	-- Le propriétaire choisira des musiques dans la Boîte à outils de Studio (Creator Store).
	AUDIO = table.freeze({
		MENU_MUSIC = "",
		VILLAGE_MUSIC = "",
		WIND_AMBIENCE = "",
	}),

	-- Trajet du dragon et de la caméra dans le menu (boucle au-dessus de Halvik)
	MENU_PATH = table.freeze({
		Vector3.new(0, 120, 620),
		Vector3.new(270, 100, 430),
		Vector3.new(540, 140, 90),
		Vector3.new(400, 195, -300),
		Vector3.new(60, 235, -500),
		Vector3.new(-330, 175, -430),
		Vector3.new(-570, 120, -60),
		Vector3.new(-380, 95, 170),
		Vector3.new(-170, 110, 40),
		Vector3.new(30, 100, -10),
		Vector3.new(120, 85, 160),
		Vector3.new(120, 60, 360),
	}),
	MENU_DRAGON_SPEED = 70,
})
