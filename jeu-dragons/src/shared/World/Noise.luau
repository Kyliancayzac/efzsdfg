--!strict
-- Bruit de Perlin 2D déterministe (même graine = même monde, sur le serveur comme dans les tests).
-- On n'utilise pas math.noise pour pouvoir tester le relief hors de Roblox.

export type Noise2D = {
	sample: (x: number, y: number) -> number, -- environ [-1, 1]
	fbm: (x: number, y: number, octaves: number) -> number, -- environ [-1, 1]
}

local GRADIENTS = {
	{ 1, 1 },
	{ -1, 1 },
	{ 1, -1 },
	{ -1, -1 },
	{ 1, 0 },
	{ -1, 0 },
	{ 0, 1 },
	{ 0, -1 },
}

local Noise = {}

function Noise.new(seed: number): Noise2D
	-- permutation mélangée par un générateur congruentiel (Park-Miller)
	local state = math.floor(seed) % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	local function nextRandom(): number
		state = (state * 16807) % 2147483647
		return state
	end

	local p: { number } = table.create(256)
	for i = 1, 256 do
		p[i] = i - 1
	end
	for i = 256, 2, -1 do
		local j = nextRandom() % i + 1
		p[i], p[j] = p[j], p[i]
	end
	local perm: { number } = table.create(512)
	for i = 1, 512 do
		perm[i] = p[(i - 1) % 256 + 1]
	end

	local function fade(t: number): number
		return t * t * t * (t * (t * 6 - 15) + 10)
	end

	local function dotGrad(hash: number, x: number, y: number): number
		local g = GRADIENTS[hash % 8 + 1]
		return g[1] * x + g[2] * y
	end

	local function sample(x: number, y: number): number
		local xf, yf = math.floor(x), math.floor(y)
		local xi, yi = xf % 256, yf % 256
		local dx, dy = x - xf, y - yf
		local u, v = fade(dx), fade(dy)
		local a = perm[xi + 1] + yi
		local b = perm[xi + 2] + yi
		local n00 = dotGrad(perm[a + 1], dx, dy)
		local n01 = dotGrad(perm[a + 2], dx, dy - 1)
		local n10 = dotGrad(perm[b + 1], dx - 1, dy)
		local n11 = dotGrad(perm[b + 2], dx - 1, dy - 1)
		local nx0 = n00 + u * (n10 - n00)
		local nx1 = n01 + u * (n11 - n01)
		return (nx0 + v * (nx1 - nx0)) * 1.2
	end

	local function fbm(x: number, y: number, octaves: number): number
		local total, amplitude, frequency, norm = 0, 1, 1, 0
		for _ = 1, octaves do
			total += sample(x * frequency, y * frequency) * amplitude
			norm += amplitude
			amplitude *= 0.5
			frequency *= 2.03
		end
		return total / norm
	end

	return { sample = sample, fbm = fbm }
end

return Noise
