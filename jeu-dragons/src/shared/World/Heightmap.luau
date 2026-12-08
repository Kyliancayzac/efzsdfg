--!strict
-- Relief de l'île : hauteur et matériau du sol en tout point (x, z).
-- Module sans service Roblox : déterministe, testable, et utilisable aussi par le client
-- (ex. pour garder la caméra du menu au-dessus du sol).

local Halvik = require(script.Parent.Halvik)
local Noise = require(script.Parent.Noise)

export type Heightmap = {
	height: (x: number, z: number) -> number,
	-- nom d'un Enum.Material (le serveur le convertit), d'après la hauteur et la pente (studs par stud)
	material: (x: number, z: number, height: number, slope: number) -> string,
	isClear: (x: number, z: number) -> boolean,
	isForest: (x: number, z: number) -> boolean,
	pathDistance: (x: number, z: number) -> number,
	maxRadius: number,
}

local function clamp01(t: number): number
	return if t < 0 then 0 elseif t > 1 then 1 else t
end

local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = clamp01((x - edge0) / (edge1 - edge0))
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- distance d'un point à un segment, et position le long du segment (0..1)
local function segment(
	px: number,
	pz: number,
	ax: number,
	az: number,
	bx: number,
	bz: number
): (number, number)
	local abx, abz = bx - ax, bz - az
	local lengthSq = abx * abx + abz * abz
	local u = if lengthSq > 0 then clamp01(((px - ax) * abx + (pz - az) * abz) / lengthSq) else 0
	local cx, cz = ax + abx * u, az + abz * u
	local dx, dz = px - cx, pz - cz
	return math.sqrt(dx * dx + dz * dz), u
end

local Heightmap = {}

function Heightmap.new(): Heightmap
	local noise = Noise.new(Halvik.SEED)
	local detail = Noise.new(Halvik.SEED + 17)
	local island = Halvik.ISLAND
	local plateau = Halvik.PLATEAU
	local ramp = Halvik.RAMP
	local bay = Halvik.BAY
	local arena = Halvik.ARENA
	local maxRadius = island.radius + Halvik.COAST_WOBBLE + 80

	local function pathDistance(x: number, z: number): number
		local best = math.huge
		for _, path in Halvik.PATHS do
			local d = segment(x, z, path.ax, path.az, path.bx, path.bz) - path.width * 0.5
			if d < best then
				best = d
			end
		end
		return best
	end

	local function height(x: number, z: number): number
		local dx, dz = x - island.x, z - island.z
		local dist = math.sqrt(dx * dx + dz * dz)

		-- loin de l'île : fond marin simple (rapide)
		if dist > maxRadius then
			return -Halvik.OCEAN_DEPTH
		end

		local angle = math.atan2(dz, dx)
		local coast = island.radius
			+ noise.fbm(math.cos(angle) * 1.6 + 7.3, math.sin(angle) * 1.6 - 3.1, 3) * Halvik.COAST_WOBBLE
		local t = 1 - dist / coast -- > 0 sur l'île, 0 sur la côte

		local h: number
		if t > 0 then
			h = 4 + smoothstep(0, 0.32, t) * 30 + noise.fbm(x / 260, z / 260, 4) * 30 * smoothstep(0, 0.4, t)
		else
			h = math.max(4 + t * 160, -Halvik.OCEAN_DEPTH)
		end

		-- collines et falaises au nord
		local north = smoothstep(Halvik.RIDGE_START_Z, Halvik.RIDGE_FULL_Z, z)
		if north > 0 then
			local cliff = smoothstep(0.0, 0.07, t) -- montée très raide près de la côte = falaise
			local hills = Halvik.RIDGE_HEIGHT + noise.fbm(x / 140 + 40, z / 140, 4) * 55
			h += north * cliff * hills
		end

		-- petits reliefs partout sur la terre ferme
		if t > 0 then
			h += detail.fbm(x / 45, z / 45, 3) * 2.5 * smoothstep(0, 0.2, t)
		end

		-- l'arène : un replat
		do
			local adx, adz = x - arena.x, z - arena.z
			local ad = math.sqrt(adx * adx + adz * adz)
			local w = 1 - smoothstep(arena.radius, arena.radius + arena.blend, ad)
			if w > 0 then
				h = lerp(h, arena.height, w)
			end
		end

		-- la baie du port : creusée
		do
			local bdx, bdz = x - bay.x, z - bay.z
			local bd = math.sqrt(bdx * bdx + bdz * bdz)
			local w = 1 - smoothstep(bay.radius * 0.45, bay.radius, bd)
			if w > 0 then
				h = lerp(h, math.min(h, -16), w)
			end
		end

		-- le plateau du village : presque plat
		do
			local pdx, pdz = x - plateau.x, z - plateau.z
			local pd = math.sqrt(pdx * pdx + pdz * pdz)
			local w = 1 - smoothstep(plateau.radius, plateau.radius + plateau.blend, pd)
			if w > 0 then
				h = lerp(h, plateau.height + detail.fbm(x / 60, z / 60, 2) * 1.2, w)
			end
		end

		-- la rampe qui descend au port
		do
			local d, u = segment(x, z, ramp.fromX, ramp.fromZ, ramp.toX, ramp.toZ)
			local w = 1 - smoothstep(ramp.width * 0.5, ramp.width * 0.5 + 26, d)
			if w > 0 then
				local target = lerp(ramp.topHeight, ramp.bottomHeight, smoothstep(0, 1, u))
				h = lerp(h, target, w)
			end
		end

		return h
	end

	local forest = Halvik.FOREST
	local function isForest(x: number, z: number): boolean
		local fx, fz = x - forest.x, z - forest.z
		local radius = forest.radius * (0.8 + detail.fbm(x / 90, z / 90, 2) * 0.5)
		return fx * fx + fz * fz < radius * radius
	end

	local function isClear(x: number, z: number): boolean
		for _, zone in Halvik.CLEAR_ZONES do
			local dx, dz = x - zone.x, z - zone.z
			if dx * dx + dz * dz < zone.radius * zone.radius then
				return true
			end
		end
		return pathDistance(x, z) < 6
	end

	local function material(x: number, z: number, h: number, slope: number): string
		if h < -2 then
			return if h < -14 then "Mud" else "Sand"
		end
		local sx, sz = x - Halvik.SQUARE.x, z - Halvik.SQUARE.z
		if sx * sx + sz * sz < Halvik.SQUARE.radius * Halvik.SQUARE.radius then
			return "Cobblestone"
		end
		if slope > 1.1 then
			return "Rock"
		end
		if slope > 0.65 then
			return "Slate"
		end
		if h < 5 then
			return "Sand"
		end
		if pathDistance(x, z) < 0 then
			return "Ground"
		end
		if h > 125 then
			return "Rock"
		end
		if isForest(x, z) then
			return "LeafyGrass"
		end
		return "Grass"
	end

	return {
		height = height,
		material = material,
		isClear = isClear,
		isForest = isForest,
		pathDistance = pathDistance,
		maxRadius = maxRadius,
	}
end

return Heightmap
