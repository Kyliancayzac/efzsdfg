--!strict
-- Courbe fermée passant par des points (Catmull-Rom centripète), parcourue à vitesse constante.
-- Sert à la caméra du menu : le dragon suit cette boucle au-dessus de l'île.

export type Spline = {
	length: number,
	-- position et direction (unitaire) à une distance donnée le long de la boucle
	sample: (distance: number) -> (Vector3, Vector3),
}

local SAMPLES_PER_SEGMENT = 40

local Spline = {}

local function catmullRom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local t2, t3 = t * t, t * t * t
	return 0.5
		* ((p1 * 2) + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 + (p1 * 3 - p0 - p2 * 3 + p3) * t3)
end

function Spline.loop(points: { Vector3 }): Spline
	assert(#points >= 4, "Spline.loop : au moins 4 points")
	local count = #points
	local function point(i: number): Vector3
		return points[(i - 1) % count + 1]
	end

	-- table de longueur d'arc
	local positions: { Vector3 } = {}
	local distances: { number } = {}
	local total = 0
	for segment = 1, count do
		local p0, p1, p2, p3 = point(segment - 1), point(segment), point(segment + 1), point(segment + 2)
		for step = 0, SAMPLES_PER_SEGMENT - 1 do
			local position = catmullRom(p0, p1, p2, p3, step / SAMPLES_PER_SEGMENT)
			if #positions > 0 then
				total += (position - positions[#positions]).Magnitude
			end
			table.insert(positions, position)
			table.insert(distances, total)
		end
	end
	total += (positions[1] - positions[#positions]).Magnitude
	table.insert(positions, positions[1])
	table.insert(distances, total)

	local function locate(distance: number): Vector3
		local d = distance % total
		-- recherche dichotomique
		local low, high = 1, #distances
		while high - low > 1 do
			local mid = (low + high) // 2
			if distances[mid] <= d then
				low = mid
			else
				high = mid
			end
		end
		local span = distances[high] - distances[low]
		local alpha = if span > 0 then (d - distances[low]) / span else 0
		return positions[low]:Lerp(positions[high], alpha)
	end

	return {
		length = total,
		sample = function(distance: number): (Vector3, Vector3)
			local position = locate(distance)
			local ahead = locate(distance + 2)
			local direction = ahead - position
			if direction.Magnitude < 1e-6 then
				direction = Vector3.new(0, 0, -1)
			end
			return position, direction.Unit
		end,
	}
end

return Spline
