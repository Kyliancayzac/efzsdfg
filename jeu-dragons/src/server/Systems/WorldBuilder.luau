--!strict
-- WorldBuilder : construit le monde au démarrage du serveur (terrain, mer, nuages, village, nature).
-- Le fichier livré ne contient pas la map : tout vient du code, donc chaque livraison reste propre.
-- Quand c'est fini : workspace:GetAttribute("WorldReady") == true et le signal Ready est émis.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Halvik = require(Shared.World.Halvik)
local HeightmapModule = require(Shared.World.Heightmap)
local Signal = require(Shared.Util.Signal)

local WorldFolder = ServerScriptService:WaitForChild("Server"):WaitForChild("World")
local BuildingKit = require(WorldFolder.BuildingKit)
local TerrainWriter = require(WorldFolder.TerrainWriter)

type Heightmap = HeightmapModule.Heightmap
type Ctx = BuildingKit.Ctx

local WorldBuilder = {}

WorldBuilder.Ready = Signal.new() :: Signal.Signal<>

local ready = false
local root: Folder? = nil
local streamFocus: BasePart? = nil
local sheepBodies: { BasePart } = {}

local function makeRandom(seed: number): () -> number
	local state = seed % 2147483647
	return function(): number
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
end

local function folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function setupSkyAndWater(terrain: Terrain)
	terrain.WaterColor = Color3.fromRGB(30, 88, 106)
	terrain.WaterReflectance = 0.8
	terrain.WaterTransparency = 0.55
	terrain.WaterWaveSize = 0.18
	terrain.WaterWaveSpeed = 9

	local clouds = Instance.new("Clouds")
	clouds.Cover = 0.62
	clouds.Density = 0.55
	clouds.Color = Color3.fromRGB(255, 226, 206)
	clouds.Parent = terrain
end

-- La mer lointaine (au-delà du terrain) : de grandes plaques simples, cachées par la brume.
local function buildFarSea(parent: Instance)
	local seaFolder = folder(parent, "FarSea")
	local tile = 2048
	local inner = Halvik.OCEAN_HALF
	for i = -3, 2 do
		for j = -3, 2 do
			local x0, z0 = i * tile, j * tile
			local inside = x0 >= -inner and x0 + tile <= inner and z0 >= -inner and z0 + tile <= inner
			if not inside then
				local part = Instance.new("Part")
				part.Name = "Sea"
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Size = Vector3.new(tile, 1, tile)
				part.CFrame = CFrame.new(x0 + tile / 2, -0.6, z0 + tile / 2)
				part.Color = Color3.fromRGB(34, 80, 98)
				part.Material = Enum.Material.SmoothPlastic
				part.Reflectance = 0.2
				part.Parent = seaFolder
			end
		end
	end
end

local function groundHeight(map: Heightmap, x: number, z: number): number
	local lowest = map.height(x, z)
	for _, offset in { { 8, 8 }, { -8, 8 }, { 8, -8 }, { -8, -8 } } do
		lowest = math.min(lowest, map.height(x + offset[1], z + offset[2]))
	end
	return lowest
end

local ON_WATER: { [string]: boolean } = { Dock = true, Longship = true }

local function buildVillage(parent: Instance, map: Heightmap)
	local village = folder(parent, "Halvik")
	for index, placement in Halvik.BUILDINGS do
		local y = if ON_WATER[placement.kind]
			then Halvik.SEA_LEVEL
			else groundHeight(map, placement.x, placement.z)
		local origin = CFrame.new(placement.x, y, placement.z) * CFrame.Angles(0, math.rad(placement.rot), 0)
		local ctx: Ctx = BuildingKit.newCtx(village, `{placement.kind}{index}`, origin)
		local variant = placement.variant or 1
		local kind = placement.kind
		if kind == "House" then
			BuildingKit.House(ctx, variant)
		elseif kind == "GreatHall" then
			BuildingKit.GreatHall(ctx)
		elseif kind == "Forge" then
			BuildingKit.Forge(ctx)
		elseif kind == "Roost" then
			BuildingKit.Roost(ctx)
		elseif kind == "Stall" then
			BuildingKit.Stall(ctx, variant)
		elseif kind == "Brazier" then
			BuildingKit.Brazier(ctx)
		elseif kind == "Watchtower" then
			BuildingKit.Watchtower(ctx)
		elseif kind == "Arena" then
			BuildingKit.Arena(ctx)
		elseif kind == "Dock" then
			BuildingKit.Dock(ctx)
		elseif kind == "Longship" then
			BuildingKit.Longship(ctx)
		elseif kind == "Sheep" then
			table.insert(sheepBodies, BuildingKit.Sheep(ctx))
		else
			warn(`[WorldBuilder] type de bâtiment inconnu : {kind}`)
		end
	end
end

local function scatterNature(parent: Instance, map: Heightmap)
	local nature = folder(parent, "Nature")
	local random = makeRandom(Halvik.SEED + 99)
	local reach = map.maxRadius
	local treeCount, rockCount = 0, 0

	local function slopeAt(x: number, z: number, h: number): number
		return math.max(math.abs(map.height(x + 3, z) - h), math.abs(map.height(x, z + 3) - h)) / 3
	end

	local cell = 26
	for x = -reach, reach, cell do
		for z = -reach, reach, cell do
			local px, pz = x + (random() - 0.5) * cell * 0.8, z + (random() - 0.5) * cell * 0.8
			local h = map.height(px, pz)
			local roll = random()
			if h > 6 and h < 122 and not map.isClear(px, pz) then
				local forest = map.isForest(px, pz)
				local chance = if forest then 0.72 else 0.05
				if roll < chance and slopeAt(px, pz, h) < 0.6 then
					local origin = CFrame.new(px, h - 0.6, pz) * CFrame.Angles(0, random() * math.pi * 2, 0)
					local ctx = BuildingKit.newCtx(nature, "Tree", origin)
					local scale = 0.8 + random() * 0.6
					if random() < (if forest then 0.7 else 0.45) then
						BuildingKit.Pine(ctx, scale, random())
					else
						BuildingKit.Broadleaf(ctx, scale, random() < 0.25)
					end
					treeCount += 1
				end
			end
		end
		task.wait()
	end

	cell = 48
	for x = -reach, reach, cell do
		for z = -reach, reach, cell do
			local px, pz = x + (random() - 0.5) * cell, z + (random() - 0.5) * cell
			local h = map.height(px, pz)
			local roll = random()
			if h > 1 and not map.isClear(px, pz) then
				local rocky = slopeAt(px, pz, h) > 0.35 or h < 9
				if roll < (if rocky then 0.35 else 0.04) then
					local ctx = BuildingKit.newCtx(nature, "Rock", CFrame.new(px, h, pz))
					BuildingKit.Rock(ctx, 3 + random() * 8, random() * 360)
					rockCount += 1
				end
			end
		end
	end
	return treeCount, rockCount
end

local function buildSpawn(parent: Instance, map: Heightmap)
	local s = Halvik.SPAWN
	local position = Vector3.new(s.x, map.height(s.x, s.z) + 0.5, s.z)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "VillageSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.lookAt(position, position + Vector3.new(s.facingX, 0, s.facingZ))
	spawn.Material = Enum.Material.Slate
	spawn.Color = Color3.fromRGB(96, 94, 90)
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = parent

	local focus = Instance.new("Part")
	focus.Name = "StreamFocus"
	focus.Anchored = true
	focus.CanCollide = false
	focus.CanQuery = false
	focus.CanTouch = false
	focus.Transparency = 1
	focus.Size = Vector3.new(1, 1, 1)
	focus.CFrame = CFrame.new(0, 40, 40)
	focus.Parent = parent
	streamFocus = focus
end

-- API ----------------------------------------------------------------------------

function WorldBuilder.isReady(): boolean
	return ready
end

-- Point autour duquel le serveur envoie la map aux joueurs qui sont encore dans le menu.
function WorldBuilder.getStreamFocus(): BasePart?
	return streamFocus
end

function WorldBuilder.getSheep(): { BasePart }
	return sheepBodies
end

function WorldBuilder.init()
	workspace:SetAttribute("WorldReady", false)
	root = folder(workspace, "World")
end

function WorldBuilder.start()
	local started = os.clock()
	local parent = root :: Folder
	local terrain = workspace.Terrain

	setupSkyAndWater(terrain)
	local map = HeightmapModule.new()
	TerrainWriter.build(terrain, map)
	buildFarSea(parent)
	buildSpawn(parent, map)
	buildVillage(parent, map)
	local trees, rocks = scatterNature(parent, map)

	ready = true
	workspace:SetAttribute("WorldReady", true)
	WorldBuilder.Ready:Fire()
	print(
		`[WorldBuilder] Halvik prête en {string.format("%.1f", os.clock() - started)} s `
			.. `({#parent:GetDescendants()} objets, {trees} arbres, {rocks} rochers)`
	)
end

return WorldBuilder
