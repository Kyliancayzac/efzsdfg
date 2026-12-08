--!strict
-- Écrit le relief de l'île dans le Terrain Roblox (voxels de 4 studs), par morceaux de 256 studs,
-- puis entoure l'île d'océan. Appelé une seule fois au démarrage du serveur.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Halvik = require(Shared.World.Halvik)
local HeightmapModule = require(Shared.World.Heightmap)

type Heightmap = HeightmapModule.Heightmap

local RES = 4
local CHUNK = 256
local COLUMNS = CHUNK // RES
local Y_MIN = -40
local DEEP_ROCK = 6 -- sous la surface, les falaises montrent de la roche

local MATERIALS: { [string]: Enum.Material } = {
	Air = Enum.Material.Air,
	Water = Enum.Material.Water,
	Grass = Enum.Material.Grass,
	LeafyGrass = Enum.Material.LeafyGrass,
	Rock = Enum.Material.Rock,
	Slate = Enum.Material.Slate,
	Sand = Enum.Material.Sand,
	Mud = Enum.Material.Mud,
	Ground = Enum.Material.Ground,
	Cobblestone = Enum.Material.Cobblestone,
}

local TerrainWriter = {}

local function writeChunk(terrain: Terrain, map: Heightmap, x0: number, z0: number)
	-- hauteurs aux centres des colonnes (+1 rangée pour calculer la pente)
	local heights: { { number } } = table.create(COLUMNS + 1)
	local maxHeight = -math.huge
	for i = 1, COLUMNS + 1 do
		local row: { number } = table.create(COLUMNS + 1)
		local x = x0 + (i - 1) * RES + RES / 2
		for k = 1, COLUMNS + 1 do
			local h = map.height(x, z0 + (k - 1) * RES + RES / 2)
			row[k] = h
			if h > maxHeight then
				maxHeight = h
			end
		end
		heights[i] = row
	end

	local yTop = math.ceil((math.max(maxHeight, Halvik.SEA_LEVEL) + RES) / RES) * RES
	local layers = (yTop - Y_MIN) // RES

	local materials: { { { Enum.Material } } } = table.create(COLUMNS)
	local occupancy: { { { number } } } = table.create(COLUMNS)
	for i = 1, COLUMNS do
		local matX: { { Enum.Material } } = table.create(layers)
		local occX: { { number } } = table.create(layers)
		for j = 1, layers do
			matX[j] = table.create(COLUMNS)
			occX[j] = table.create(COLUMNS)
		end
		materials[i] = matX
		occupancy[i] = occX

		local x = x0 + (i - 1) * RES + RES / 2
		for k = 1, COLUMNS do
			local z = z0 + (k - 1) * RES + RES / 2
			local h = heights[i][k]
			local slope = math.max(math.abs(heights[i + 1][k] - h), math.abs(heights[i][k + 1] - h)) / RES
			local surface = MATERIALS[map.material(x, z, h, slope)] or Enum.Material.Grass
			local deep = if h > Halvik.SEA_LEVEL then Enum.Material.Rock else surface

			for j = 1, layers do
				local bottom = Y_MIN + (j - 1) * RES
				local top = bottom + RES
				local material: Enum.Material
				local fill: number
				if top <= h then
					material = if h - top > DEEP_ROCK then deep else surface
					fill = 1
				elseif bottom < h then
					material = surface
					-- sous l'eau, on remplit entièrement (pas de trou entre le sol et l'eau)
					fill = if top <= Halvik.SEA_LEVEL then 1 else math.max((h - bottom) / RES, 0.08)
				elseif top <= Halvik.SEA_LEVEL then
					material = Enum.Material.Water
					fill = 1
				else
					material = Enum.Material.Air
					fill = 0
				end
				matX[j][k] = material
				occX[j][k] = fill
			end
		end
	end

	local region = Region3.new(Vector3.new(x0, Y_MIN, z0), Vector3.new(x0 + CHUNK, yTop, z0 + CHUNK))
	terrain:WriteVoxels(region, RES, materials, occupancy)
end

-- Océan simple (eau + fond de sable) entre la zone détaillée et OCEAN_HALF.
local function fillOcean(terrain: Terrain)
	local inner, outer = Halvik.TERRAIN_HALF, Halvik.OCEAN_HALF
	local depth = 12
	local block = 512
	for x = -outer, outer - block, block do
		for z = -outer, outer - block, block do
			local insideDetailed = x >= -inner and x + block <= inner and z >= -inner and z + block <= inner
			if not insideDetailed then
				local center = Vector3.new(x + block / 2, 0, z + block / 2)
				terrain:FillBlock(
					CFrame.new(center - Vector3.new(0, depth / 2, 0)),
					Vector3.new(block, depth, block),
					Enum.Material.Water
				)
				terrain:FillBlock(
					CFrame.new(center - Vector3.new(0, depth + 4, 0)),
					Vector3.new(block, 8, block),
					Enum.Material.Sand
				)
			end
		end
		task.wait()
	end
end

function TerrainWriter.build(terrain: Terrain, map: Heightmap)
	local half = Halvik.TERRAIN_HALF
	for x0 = -half, half - CHUNK, CHUNK do
		for z0 = -half, half - CHUNK, CHUNK do
			writeChunk(terrain, map, x0, z0)
			task.wait() -- laisse respirer le serveur entre deux morceaux
		end
	end
	fillOcean(terrain)
end

return TerrainWriter
