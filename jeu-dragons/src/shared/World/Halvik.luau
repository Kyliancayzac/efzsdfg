--!strict
-- Plan de l'île de Halvik (le village-hub). Données seulement : le relief est calculé par Heightmap,
-- les bâtiments sont construits par le serveur (WorldBuilder).
-- Repère : X = est (+) / ouest (-), Z = sud (+) / nord (-), Y = hauteur. Niveau de la mer : Y = 0.

export type Circle = { x: number, z: number, radius: number }
export type Placement = { kind: string, x: number, z: number, rot: number, variant: number? }

local Halvik = {
	SEED = 20261207,
	SEA_LEVEL = 0,

	-- Zones de terrain détaillé (relief) puis d'océan simple autour.
	TERRAIN_HALF = 1024,
	OCEAN_HALF = 2048,
	OCEAN_DEPTH = 28,

	-- Forme générale
	ISLAND = { x = 0, z = 0, radius = 600 },
	COAST_WOBBLE = 120,

	-- Le plateau du village
	PLATEAU = { x = 0, z = -20, radius = 175, blend = 80, height = 38 },
	SQUARE = { x = 0, z = 10, radius = 30 },

	-- Falaises et collines au nord (derrière la grande halle)
	RIDGE_START_Z = -170,
	RIDGE_FULL_Z = -360,
	RIDGE_HEIGHT = 85,

	-- La baie et le port au sud
	BAY = { x = 110, z = 470, radius = 230 },
	RAMP = { fromX = 40, fromZ = 150, toX = 95, toZ = 300, width = 24, topHeight = 38, bottomHeight = 3 },
	DOCK = { x = 100, z = 312, length = 90, rot = 0 },

	-- L'arène d'entraînement à l'ouest
	ARENA = { x = -330, z = 40, radius = 64, height = 30, blend = 50 },

	-- La tour de guet sur la falaise nord-ouest
	WATCHTOWER = { x = -205, z = -300 },

	-- La forêt à l'est
	FOREST = { x = 320, z = -60, radius = 230 },

	-- Spawn : face à la grande halle
	SPAWN = { x = 0, z = 40, facingX = 0, facingZ = -1 },

	-- Chemins de terre (segments)
	PATHS = {
		{ ax = 0, az = 10, bx = 0, bz = -110, width = 14 }, -- place -> grande halle
		{ ax = 0, az = 10, bx = 120, bz = -10, width = 12 }, -- place -> forge
		{ ax = 0, az = 10, bx = 40, bz = 150, width = 14 }, -- place -> haut de la rampe
		{ ax = 40, az = 150, bx = 95, bz = 300, width = 16 }, -- rampe -> port
		{ ax = 0, az = 10, bx = -170, bz = 30, width = 12 }, -- place -> sortie ouest
		{ ax = -170, az = 30, bx = -270, bz = 40, width = 12 }, -- -> arène
		{ ax = -120, az = -60, bx = -205, bz = -290, width = 9 }, -- -> tour de guet
		{ ax = 0, az = 10, bx = -120, bz = -60, width = 10 },
	},

	BUILDINGS = {
		{ kind = "GreatHall", x = 0, z = -128, rot = 0 },
		{ kind = "Forge", x = 128, z = -12, rot = -90 },
		{ kind = "Roost", x = 75, z = -120, rot = -35 },
		{ kind = "House", x = -95, z = -78, rot = 55, variant = 1 },
		{ kind = "House", x = -132, z = 0, rot = 90, variant = 2 },
		{ kind = "House", x = -105, z = 78, rot = 125, variant = 3 },
		{ kind = "House", x = -45, z = 120, rot = 160, variant = 1 },
		{ kind = "House", x = 98, z = -78, rot = -55, variant = 2 },
		{ kind = "House", x = 118, z = 72, rot = -120, variant = 3 },
		{ kind = "House", x = -60, z = -150, rot = 20, variant = 2 },
		{ kind = "Stall", x = -34, z = 26, rot = 90, variant = 1 },
		{ kind = "Stall", x = 34, z = 26, rot = -90, variant = 2 },
		{ kind = "Stall", x = -30, z = -22, rot = 60, variant = 3 },
		{ kind = "Brazier", x = 0, z = 10, rot = 0 },
		{ kind = "Watchtower", x = -205, z = -300, rot = 30 },
		{ kind = "Arena", x = -330, z = 40, rot = 90 },
		{ kind = "Dock", x = 100, z = 312, rot = 0 },
		{ kind = "Longship", x = 128, z = 360, rot = 0 },
		{ kind = "Longship", x = 72, z = 382, rot = 8 },
		{ kind = "Sheep", x = 60, z = 60, rot = 20 },
		{ kind = "Sheep", x = 70, z = 52, rot = 140 },
		{ kind = "Sheep", x = 52, z = 48, rot = 260 },
		{ kind = "Sheep", x = -70, z = 40, rot = 90 },
	} :: { Placement },

	-- Les endroits où on ne pose pas d'arbres ni de rochers
	CLEAR_ZONES = {
		{ x = 0, z = -20, radius = 200 },
		{ x = -330, z = 40, radius = 95 },
		{ x = 100, z = 330, radius = 90 },
		{ x = -205, z = -300, radius = 30 },
	} :: { Circle },
}

return Halvik
