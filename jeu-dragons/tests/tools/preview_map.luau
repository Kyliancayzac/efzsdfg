--!nocheck
-- Aperçu vue de dessus du relief : lune run tests/tools/preview_map.luau <place.rbxlx> <sortie.ppm>
local fs = require("@lune/fs")
local process = require("@lune/process")
local Sim = require("../sim/RobloxSim")

local world = Sim.newServer({ placeFile = fs.readFile(process.args[1]), backend = Sim.newBackend() })
local Heightmap = Sim.requireFromPlace(world, "ReplicatedStorage.Shared.World.Heightmap")
local Halvik = Sim.requireFromPlace(world, "ReplicatedStorage.Shared.World.Halvik")
local map = Heightmap.new()

local SIZE, HALF = 512, 900
local STEP = HALF * 2 / SIZE
local COLORS = {
	Grass = { 96, 140, 70 },
	LeafyGrass = { 70, 115, 55 },
	Rock = { 120, 115, 110 },
	Slate = { 90, 92, 95 },
	Sand = { 205, 190, 140 },
	Mud = { 80, 70, 55 },
	Ground = { 140, 110, 75 },
	Cobblestone = { 150, 145, 135 },
}
local heights = {}
local minH, maxH = math.huge, -math.huge
local t0 = os.clock()
for j = 0, SIZE - 1 do
	heights[j] = {}
	for i = 0, SIZE - 1 do
		local h = map.height(-HALF + i * STEP, -HALF + j * STEP)
		heights[j][i] = h
		minH, maxH = math.min(minH, h), math.max(maxH, h)
	end
end
local elapsed = os.clock() - t0
local out = { `P6\n{SIZE} {SIZE}\n255\n` }
for j = 0, SIZE - 1 do
	local row = {}
	for i = 0, SIZE - 1 do
		local h = heights[j][i]
		local hx = heights[j][math.min(i + 1, SIZE - 1)] - h
		local hz = heights[math.min(j + 1, SIZE - 1)][i] - h
		local slope = math.sqrt(hx * hx + hz * hz) / STEP
		local r, g, b
		if h < 0 then
			local d = math.clamp(-h / 28, 0, 1)
			r, g, b = 40 - d * 20, 110 - d * 50, 150 - d * 40
		else
			local c = COLORS[map.material(-HALF + i * STEP, -HALF + j * STEP, h, slope)] or { 255, 0, 255 }
			local shade = math.clamp(0.75 + (hx - hz) * 0.08 + h / 400, 0.4, 1.3)
			r, g, b = c[1] * shade, c[2] * shade, c[3] * shade
		end
		table.insert(
			row,
			string.char(
				math.clamp(math.floor(r), 0, 255),
				math.clamp(math.floor(g), 0, 255),
				math.clamp(math.floor(b), 0, 255)
			)
		)
	end
	table.insert(out, table.concat(row))
end
-- bâtiments en rouge
local img = table.concat(out)
fs.writeFile(process.args[2], img)
print(
	`hauteur min {math.floor(minH)} max {math.floor(maxH)} ; {SIZE * SIZE} points en {string.format(
		"%.2f",
		elapsed
	)} s`
)
for _, b in Halvik.BUILDINGS do
	print(b.kind, b.x, b.z, string.format("h=%.1f", map.height(b.x, b.z)))
end
