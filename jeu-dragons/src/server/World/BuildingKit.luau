--!strict
-- Kit de construction du village viking, en pièces Roblox simples (en attendant les modèles 3D).
-- Chaque fonction construit un bâtiment dans un Model, à partir d'une origine (CFrame au sol, face avant = +Z local).

export type Ctx = { model: Model, origin: CFrame }

local C = Color3.fromRGB
local rad = math.rad

local PAL = {
	woodDark = C(70, 50, 36),
	wood = C(112, 80, 52),
	plank = C(146, 108, 70),
	stone = C(122, 120, 114),
	stoneDark = C(86, 84, 80),
	turf = C(90, 112, 58),
	shingle = C(74, 54, 42),
	straw = C(196, 164, 92),
	iron = C(60, 60, 66),
	red = C(158, 50, 38),
	blue = C(50, 80, 126),
	ochre = C(200, 152, 58),
	green = C(62, 104, 70),
	cloth = C(228, 216, 190),
	black = C(32, 30, 30),
	fireGlow = C(255, 150, 60),
	pineDark = C(46, 84, 52),
	pine = C(58, 102, 60),
	leaf = C(92, 132, 64),
	autumn = C(196, 112, 44),
	bark = C(84, 64, 48),
	rock = C(116, 114, 108),
}

local SHIELD_COLORS = { PAL.red, PAL.blue, PAL.ochre, PAL.green }

local Kit = {}
Kit.PALETTE = PAL

function Kit.newCtx(parent: Instance, name: string, origin: CFrame): Ctx
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent
	return { model = model, origin = origin }
end

local function finish(
	part: BasePart,
	ctx: Ctx,
	size: Vector3,
	localCf: CFrame,
	color: Color3,
	material: Enum.Material
)
	part.Anchored = true
	part.Size = size
	part.CFrame = ctx.origin * localCf
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = ctx.model
end

local function block(ctx: Ctx, size: Vector3, localCf: CFrame, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	finish(part, ctx, size, localCf, color, material)
	return part
end

local function wedge(
	ctx: Ctx,
	size: Vector3,
	localCf: CFrame,
	color: Color3,
	material: Enum.Material
): WedgePart
	local part = Instance.new("WedgePart")
	finish(part, ctx, size, localCf, color, material)
	return part
end

-- Cylindre : l'axe est le X local. upright = vertical.
local function cylinder(
	ctx: Ctx,
	length: number,
	diameter: number,
	localCf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Cylinder
	finish(part, ctx, Vector3.new(length, diameter, diameter), localCf, color, material)
	return part
end

local function upright(position: Vector3): CFrame
	return CFrame.new(position) * CFrame.Angles(0, 0, rad(90))
end

local function ball(ctx: Ctx, diameter: number, localCf: CFrame, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	finish(part, ctx, Vector3.new(diameter, diameter, diameter), localCf, color, material)
	return part
end

-- Ellipsoïde (bloc + maillage sphère) : feuillages, laine, paille. Sans collision.
local function ellipsoid(
	ctx: Ctx,
	size: Vector3,
	localCf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = block(ctx, size, localCf, color, material)
	part.CanCollide = false
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

local function addLight(part: BasePart, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Color = PAL.fireGlow
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = part
end

local function addFire(part: BasePart, size: number)
	local fire = Instance.new("Fire")
	fire.Size = size
	fire.Heat = size * 1.2
	fire.Color = C(255, 140, 50)
	fire.SecondaryColor = C(255, 60, 20)
	fire.Parent = part
end

local function addEmbers(part: BasePart, rate: number)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = rate
	emitter.Lifetime = NumberRange.new(1.2, 2.6)
	emitter.Speed = NumberRange.new(3, 7)
	emitter.SpreadAngle = Vector2.new(25, 25)
	emitter.Acceleration = Vector3.new(0, 3, 0)
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Color = ColorSequence.new(C(255, 190, 90), C(255, 80, 30))
	emitter.Parent = part
end

local function addSmoke(part: BasePart)
	local smoke = Instance.new("Smoke")
	smoke.Color = C(150, 140, 135)
	smoke.Opacity = 0.08
	smoke.RiseVelocity = 3
	smoke.Size = 2
	smoke.Parent = part
end

-- Pièce invisible qui porte une flamme (+ lumière)
local function flame(ctx: Ctx, position: Vector3, size: number, lightRange: number)
	local holder =
		block(ctx, Vector3.new(1, 1, 1), CFrame.new(position), PAL.black, Enum.Material.SmoothPlastic)
	holder.Transparency = 1
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CastShadow = false
	addFire(holder, size)
	addLight(holder, lightRange, 2)
	return holder
end

-- Toit à deux pans + pignons + faîtage + planches croisées (signature viking).
-- base : centre du haut des murs.
local function gableRoof(
	ctx: Ctx,
	base: CFrame,
	width: number,
	length: number,
	rise: number,
	overhang: number,
	color: Color3,
	material: Enum.Material,
	gableColor: Color3
)
	local half = width / 2
	local angle = math.atan2(rise, half)
	local thickness = 1.2
	local slopeLength = math.sqrt(half * half + rise * rise) + overhang
	for _, side in { -1, 1 } do
		local downX, downY = side * math.cos(angle), -math.sin(angle)
		local cx = side * half / 2 + downX * overhang / 2 + side * math.sin(angle) * thickness / 2
		local cy = rise / 2 + downY * overhang / 2 + math.cos(angle) * thickness / 2
		block(
			ctx,
			Vector3.new(slopeLength, thickness, length + overhang * 2),
			base * CFrame.new(cx, cy, 0) * CFrame.Angles(0, 0, -side * angle),
			color,
			material
		)
	end
	for _, endSide in { -1, 1 } do
		local z = endSide * length / 2
		wedge(
			ctx,
			Vector3.new(0.8, rise, half),
			base * CFrame.new(half / 2, rise / 2, z) * CFrame.Angles(0, rad(-90), 0),
			gableColor,
			Enum.Material.WoodPlanks
		)
		wedge(
			ctx,
			Vector3.new(0.8, rise, half),
			base * CFrame.new(-half / 2, rise / 2, z) * CFrame.Angles(0, rad(90), 0),
			gableColor,
			Enum.Material.WoodPlanks
		)
		-- planches croisées au sommet du pignon
		local zEnd = endSide * (length / 2 + overhang)
		for _, s in { -1, 1 } do
			block(
				ctx,
				Vector3.new(math.max(6, width * 0.28), 0.8, 0.8),
				base * CFrame.new(0, rise + 1.2, zEnd) * CFrame.Angles(0, 0, s * angle),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	block(
		ctx,
		Vector3.new(1.3, 1.3, length + overhang * 2 + 1),
		base * CFrame.new(0, rise + 0.6, 0),
		PAL.woodDark,
		Enum.Material.Wood
	)
end

local function shield(ctx: Ctx, localCf: CFrame, diameter: number, index: number)
	cylinder(
		ctx,
		0.5,
		diameter,
		localCf,
		SHIELD_COLORS[(index - 1) % #SHIELD_COLORS + 1],
		Enum.Material.WoodPlanks
	)
	ball(ctx, diameter * 0.22, localCf * CFrame.new(0.3, 0, 0), PAL.iron, Enum.Material.Metal)
end

local function barrel(ctx: Ctx, position: Vector3)
	cylinder(ctx, 3, 2.4, upright(position + Vector3.new(0, 1.5, 0)), PAL.wood, Enum.Material.WoodPlanks)
	cylinder(ctx, 0.3, 2.55, upright(position + Vector3.new(0, 2.3, 0)), PAL.iron, Enum.Material.Metal)
end

local function crate(ctx: Ctx, position: Vector3, size: number, yaw: number)
	block(
		ctx,
		Vector3.new(size, size, size),
		CFrame.new(position + Vector3.new(0, size / 2, 0)) * CFrame.Angles(0, rad(yaw), 0),
		PAL.plank,
		Enum.Material.WoodPlanks
	)
end

---------------------------------------------------------------------------------------------------
-- Bâtiments
---------------------------------------------------------------------------------------------------

function Kit.House(ctx: Ctx, variant: number)
	local w, len, wallH, rise = 20, 30, 9, 9
	local floor = 1
	block(
		ctx,
		Vector3.new(w + 2, 6, len + 2),
		CFrame.new(0, floor - 3, 0),
		PAL.stone,
		Enum.Material.Cobblestone
	)
	block(
		ctx,
		Vector3.new(w, wallH, len),
		CFrame.new(0, floor + wallH / 2, 0),
		PAL.plank,
		Enum.Material.WoodPlanks
	)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(
				ctx,
				Vector3.new(1.6, wallH + 0.4, 1.6),
				CFrame.new(sx * w / 2, floor + wallH / 2, sz * len / 2),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
		-- volets
		for _, z in { -6, 6 } do
			block(
				ctx,
				Vector3.new(0.5, 3, 4),
				CFrame.new(sx * (w / 2 + 0.25), floor + 5.5, z),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	block(
		ctx,
		Vector3.new(w + 1, 1, len + 1),
		CFrame.new(0, floor + wallH, 0),
		PAL.woodDark,
		Enum.Material.Wood
	)
	block(
		ctx,
		Vector3.new(5, 7, 0.6),
		CFrame.new(0, floor + 3.5, len / 2 + 0.3),
		PAL.woodDark,
		Enum.Material.Wood
	)
	block(ctx, Vector3.new(7, 1, 1), CFrame.new(0, floor + 7.4, len / 2 + 0.5), PAL.wood, Enum.Material.Wood)

	local roofColor, roofMaterial = PAL.shingle, Enum.Material.Wood
	if variant == 2 then
		roofColor, roofMaterial = PAL.turf, Enum.Material.Grass
	elseif variant == 3 then
		roofColor, roofMaterial = PAL.straw, Enum.Material.Fabric
	end
	gableRoof(
		ctx,
		CFrame.new(0, floor + wallH + 0.5, 0),
		w,
		len,
		rise,
		2.5,
		roofColor,
		roofMaterial,
		PAL.plank
	)

	local chimney = block(
		ctx,
		Vector3.new(2.4, 6, 2.4),
		CFrame.new(w / 4, floor + wallH + rise * 0.55, -len / 4),
		PAL.stoneDark,
		Enum.Material.Cobblestone
	)
	addSmoke(chimney)

	local lantern = block(
		ctx,
		Vector3.new(0.9, 1.3, 0.9),
		CFrame.new(3.6, floor + 6.2, len / 2 + 0.9),
		PAL.fireGlow,
		Enum.Material.Neon
	)
	addLight(lantern, 14, 1.5)

	if variant == 2 then
		-- tas de bûches
		for i = 0, 2 do
			cylinder(
				ctx,
				6,
				1.4,
				CFrame.new(-w / 2 - 1.6, 0.8 + i * 1.2, -4 + i * 0.3) * CFrame.Angles(0, rad(90), 0),
				PAL.bark,
				Enum.Material.Wood
			)
		end
	elseif variant == 3 then
		barrel(ctx, Vector3.new(w / 2 + 2, 0, len / 2 - 4))
		barrel(ctx, Vector3.new(w / 2 + 2.4, 0, len / 2 - 7))
	else
		crate(ctx, Vector3.new(-w / 2 - 2, 0, len / 2 - 3), 2.6, 15)
	end
end

function Kit.GreatHall(ctx: Ctx)
	local w, len, wallH, rise = 46, 76, 16, 20
	local floor = 1.5
	block(
		ctx,
		Vector3.new(w + 4, 7, len + 4),
		CFrame.new(0, floor - 3.5, 0),
		PAL.stone,
		Enum.Material.Cobblestone
	)
	-- marches
	block(ctx, Vector3.new(22, 2, 3), CFrame.new(0, 0, len / 2 + 3.5), PAL.stoneDark, Enum.Material.Slate)
	block(
		ctx,
		Vector3.new(22, 1.5, 3),
		CFrame.new(0, -0.25, len / 2 + 6.5),
		PAL.stoneDark,
		Enum.Material.Slate
	)

	block(
		ctx,
		Vector3.new(w, wallH, len),
		CFrame.new(0, floor + wallH / 2, 0),
		PAL.plank,
		Enum.Material.WoodPlanks
	)
	for i = 0, 5 do
		local z = -len / 2 + i * len / 5
		for _, sx in { -1, 1 } do
			block(
				ctx,
				Vector3.new(2.2, wallH + 0.5, 2.2),
				CFrame.new(sx * (w / 2 + 0.3), floor + wallH / 2, z),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	block(
		ctx,
		Vector3.new(w + 1.5, 1.4, len + 1.5),
		CFrame.new(0, floor + wallH, 0),
		PAL.woodDark,
		Enum.Material.Wood
	)

	-- boucliers sur les côtés
	local index = 1
	for i = 1, 5 do
		local z = -len / 2 + i * len / 6
		for _, sx in { -1, 1 } do
			shield(
				ctx,
				CFrame.new(sx * (w / 2 + 0.6), floor + wallH * 0.62, z)
					* CFrame.Angles(0, if sx > 0 then 0 else rad(180), 0),
				5,
				index
			)
			index += 1
		end
	end

	-- grandes portes et encadrement
	for _, sx in { -1, 1 } do
		block(
			ctx,
			Vector3.new(6, 11, 0.8),
			CFrame.new(sx * 3.1, floor + 5.5, len / 2 + 0.4),
			PAL.woodDark,
			Enum.Material.Wood
		)
		block(
			ctx,
			Vector3.new(2, 13, 2),
			CFrame.new(sx * 7.2, floor + 6.5, len / 2 + 0.6),
			PAL.wood,
			Enum.Material.Wood
		)
		-- bannières
		block(
			ctx,
			Vector3.new(5, 11, 0.3),
			CFrame.new(sx * 15, floor + wallH - 6.5, len / 2 + 0.3),
			PAL.red,
			Enum.Material.Fabric
		)
		-- piliers du porche
		cylinder(
			ctx,
			15,
			2.6,
			upright(Vector3.new(sx * 10, floor + 7.5, len / 2 + 9)),
			PAL.wood,
			Enum.Material.Wood
		)
	end
	block(
		ctx,
		Vector3.new(16.4, 2, 2),
		CFrame.new(0, floor + 13, len / 2 + 0.6),
		PAL.wood,
		Enum.Material.Wood
	)
	gableRoof(
		ctx,
		CFrame.new(0, floor + 15, len / 2 + 6),
		26,
		10,
		6,
		1.5,
		PAL.shingle,
		Enum.Material.Wood,
		PAL.plank
	)

	gableRoof(
		ctx,
		CFrame.new(0, floor + wallH + 0.7, 0),
		w,
		len,
		rise,
		3,
		PAL.shingle,
		Enum.Material.Wood,
		PAL.plank
	)
	local smokeHole = block(
		ctx,
		Vector3.new(3, 2, 3),
		CFrame.new(0, floor + wallH + rise + 1.8, -len / 4),
		PAL.woodDark,
		Enum.Material.Wood
	)
	addSmoke(smokeHole)

	-- braseros de part et d'autre de l'entrée
	for _, sx in { -1, 1 } do
		local x = sx * 15
		local z = len / 2 + 13
		cylinder(ctx, 4, 2, upright(Vector3.new(x, 2, z)), PAL.stoneDark, Enum.Material.Slate)
		cylinder(ctx, 1.2, 3.6, upright(Vector3.new(x, 4.4, z)), PAL.iron, Enum.Material.Metal)
		flame(ctx, Vector3.new(x, 5.6, z), 4, 24)
	end
end

function Kit.Forge(ctx: Ctx)
	block(ctx, Vector3.new(26, 2, 22), CFrame.new(0, -0.5, 0), PAL.stoneDark, Enum.Material.Slate)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(
				ctx,
				Vector3.new(1.6, 12, 1.6),
				CFrame.new(sx * 11, 6.5, sz * 9),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	block(ctx, Vector3.new(24, 1, 20), CFrame.new(0, 12.6, 0), PAL.woodDark, Enum.Material.Wood)
	gableRoof(ctx, CFrame.new(0, 13, 0), 24, 20, 6, 2, PAL.shingle, Enum.Material.Wood, PAL.plank)
	block(ctx, Vector3.new(24, 5, 1.6), CFrame.new(0, 3, -9.6), PAL.stone, Enum.Material.Cobblestone)

	-- fourneau et cheminée
	block(ctx, Vector3.new(9, 7, 8), CFrame.new(-6, 4, -5), PAL.stone, Enum.Material.Cobblestone)
	local chimney = block(
		ctx,
		Vector3.new(3.5, 17, 3.5),
		CFrame.new(-6, 13, -6.5),
		PAL.stoneDark,
		Enum.Material.Cobblestone
	)
	addSmoke(chimney)
	local mouth =
		block(ctx, Vector3.new(4, 2.6, 0.4), CFrame.new(-6, 3.4, -0.85), PAL.fireGlow, Enum.Material.Neon)
	addLight(mouth, 24, 2.5)
	local coals =
		block(ctx, Vector3.new(4, 0.6, 4), CFrame.new(-6, 7.8, -5), PAL.fireGlow, Enum.Material.Neon)
	addEmbers(coals, 6)

	-- enclume
	cylinder(ctx, 2.6, 2.4, upright(Vector3.new(4, 1.3, 1)), PAL.bark, Enum.Material.Wood)
	block(ctx, Vector3.new(3.6, 1.2, 1.6), CFrame.new(4, 3.2, 1), PAL.iron, Enum.Material.Metal)
	block(ctx, Vector3.new(1.4, 0.8, 1), CFrame.new(6.2, 3.4, 1), PAL.iron, Enum.Material.Metal)

	-- râtelier d'armes
	for _, x in { 6, 10 } do
		block(ctx, Vector3.new(0.6, 6, 0.6), CFrame.new(x, 3, -8.2), PAL.woodDark, Enum.Material.Wood)
	end
	block(ctx, Vector3.new(5, 0.5, 0.5), CFrame.new(8, 5.2, -8.2), PAL.woodDark, Enum.Material.Wood)
	for i = 0, 2 do
		block(
			ctx,
			Vector3.new(0.3, 4.2, 0.7),
			CFrame.new(6.8 + i * 1.2, 3.4, -7.8),
			C(170, 170, 176),
			Enum.Material.Metal
		)
	end

	-- tonneau de trempe
	cylinder(ctx, 3, 3, upright(Vector3.new(-1, 1.5, 4)), PAL.wood, Enum.Material.WoodPlanks)
	local water =
		cylinder(ctx, 0.2, 2.6, upright(Vector3.new(-1, 2.95, 4)), C(60, 110, 140), Enum.Material.Glass)
	water.Transparency = 0.3
end

function Kit.Roost(ctx: Ctx)
	for i = 0, 2 do
		local a = rad(i * 120)
		cylinder(
			ctx,
			16,
			4.5,
			upright(Vector3.new(math.sin(a) * 7, 8, math.cos(a) * 7)),
			PAL.stone,
			Enum.Material.Slate
		)
	end
	cylinder(ctx, 1.6, 24, upright(Vector3.new(0, 16.8, 0)), PAL.wood, Enum.Material.WoodPlanks)
	ellipsoid(ctx, Vector3.new(15, 3.5, 15), CFrame.new(0, 18.2, 0), PAL.straw, Enum.Material.Fabric)
	local ladder = Instance.new("TrussPart")
	finish(ladder, ctx, Vector3.new(2, 16, 2), CFrame.new(0, 8, 12.5), PAL.woodDark, Enum.Material.Wood)
	-- abreuvoir à poissons
	block(ctx, Vector3.new(7, 1.6, 3), CFrame.new(10, 0.8, 9), PAL.wood, Enum.Material.WoodPlanks)
	for i = 0, 3 do
		block(
			ctx,
			Vector3.new(0.8, 0.5, 2),
			CFrame.new(8 + i * 1.3, 1.8, 9) * CFrame.Angles(0, rad(i * 25), 0),
			C(200, 120, 70),
			Enum.Material.SmoothPlastic
		)
	end
end

function Kit.Stall(ctx: Ctx, variant: number)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(
				ctx,
				Vector3.new(0.8, 8, 0.8),
				CFrame.new(sx * 5, 4, sz * 3.5),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	block(ctx, Vector3.new(10, 3, 2.4), CFrame.new(0, 1.5, 2.6), PAL.wood, Enum.Material.WoodPlanks)
	local stripe = if variant == 1 then PAL.red elseif variant == 2 then PAL.blue else PAL.green
	for i = -1, 1 do
		block(
			ctx,
			Vector3.new(3.5, 0.3, 8.6),
			CFrame.new(i * 3.5, 8.2, 0) * CFrame.Angles(rad(-8), 0, 0),
			if i == 0 then PAL.cloth else stripe,
			Enum.Material.Fabric
		)
	end
	if variant == 1 then
		for i = 0, 4 do
			block(
				ctx,
				Vector3.new(0.8, 0.5, 2.2),
				CFrame.new(-3.5 + i * 1.7, 3.25, 2.6) * CFrame.Angles(0, rad(10 * i), 0),
				C(176, 186, 196),
				Enum.Material.SmoothPlastic
			)
		end
	elseif variant == 2 then
		for i = 0, 5 do
			ball(
				ctx,
				0.9,
				CFrame.new(-3 + i * 1.2, 3.45, 2.4 + (i % 2) * 0.6),
				if i % 2 == 0 then C(180, 40, 36) else C(110, 160, 60),
				Enum.Material.SmoothPlastic
			)
		end
	else
		for i = 0, 2 do
			cylinder(
				ctx,
				2,
				1.6,
				upright(Vector3.new(-3 + i * 3, 4, 2.6)),
				C(170, 96, 60),
				Enum.Material.Slate
			)
		end
	end
	barrel(ctx, Vector3.new(-6.5, 0, 0))
	crate(ctx, Vector3.new(6.5, 0, -1), 2.4, 20)
end

function Kit.Brazier(ctx: Ctx)
	cylinder(ctx, 2.4, 8, upright(Vector3.new(0, 1.2, 0)), PAL.stoneDark, Enum.Material.Slate)
	cylinder(ctx, 3.2, 3, upright(Vector3.new(0, 4, 0)), PAL.stone, Enum.Material.Cobblestone)
	cylinder(ctx, 1.6, 6.5, upright(Vector3.new(0, 6.3, 0)), PAL.iron, Enum.Material.Metal)
	local fire = flame(ctx, Vector3.new(0, 7.8, 0), 8, 42)
	addEmbers(fire, 10)
end

function Kit.Watchtower(ctx: Ctx)
	local h = 26
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(
				ctx,
				Vector3.new(1.8, h, 1.8),
				CFrame.new(sx * 5, h / 2, sz * 5),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
		-- croisillons
		for _, s in { -1, 1 } do
			block(
				ctx,
				Vector3.new(0.7, 15, 0.7),
				CFrame.new(sx * 5, h / 2, 0) * CFrame.Angles(s * rad(34), 0, 0),
				PAL.wood,
				Enum.Material.Wood
			)
			block(
				ctx,
				Vector3.new(0.7, 15, 0.7),
				CFrame.new(0, h / 2, sx * 5) * CFrame.Angles(0, 0, s * rad(34)),
				PAL.wood,
				Enum.Material.Wood
			)
		end
	end
	block(ctx, Vector3.new(13, 1.2, 13), CFrame.new(0, h + 0.6, 0), PAL.plank, Enum.Material.WoodPlanks)
	for _, s in { -1, 1 } do
		block(
			ctx,
			Vector3.new(13, 0.6, 0.6),
			CFrame.new(0, h + 3.4, s * 6.2),
			PAL.woodDark,
			Enum.Material.Wood
		)
		block(
			ctx,
			Vector3.new(0.6, 0.6, 13),
			CFrame.new(s * 6.2, h + 3.4, 0),
			PAL.woodDark,
			Enum.Material.Wood
		)
		for _, t in { -1, 1 } do
			block(
				ctx,
				Vector3.new(0.8, 7, 0.8),
				CFrame.new(s * 6, h + 4.7, t * 6),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	gableRoof(ctx, CFrame.new(0, h + 8.2, 0), 13, 13, 5, 1.5, PAL.shingle, Enum.Material.Wood, PAL.plank)
	cylinder(ctx, 1.2, 3.6, upright(Vector3.new(0, h + 1.8, 0)), PAL.iron, Enum.Material.Metal)
	flame(ctx, Vector3.new(0, h + 3, 0), 4, 30)
	local ladder = Instance.new("TrussPart")
	finish(ladder, ctx, Vector3.new(2, h, 2), CFrame.new(0, h / 2, 7), PAL.woodDark, Enum.Material.Wood)
end

function Kit.Arena(ctx: Ctx)
	local radius, segments, wallH = 58, 28, 10
	local gateHalf = rad(16)
	local segmentLength = 2 * math.pi * radius / segments + 0.8
	for i = 0, segments - 1 do
		local a = (i + 0.5) * 2 * math.pi / segments
		local fromGate = math.abs(((a + math.pi) % (2 * math.pi)) - math.pi)
		if fromGate > gateHalf then
			local cf = CFrame.new(math.sin(a) * radius, 0, math.cos(a) * radius) * CFrame.Angles(0, a, 0)
			block(
				ctx,
				Vector3.new(segmentLength, wallH, 4),
				cf * CFrame.new(0, wallH / 2 - 1, 0),
				PAL.stone,
				Enum.Material.Cobblestone
			)
			block(
				ctx,
				Vector3.new(segmentLength, 1, 5),
				cf * CFrame.new(0, wallH - 0.5, 0),
				PAL.stoneDark,
				Enum.Material.Slate
			)
		end
	end
	-- portail
	for _, s in { -1, 1 } do
		local a = s * gateHalf
		block(
			ctx,
			Vector3.new(4, 17, 4),
			CFrame.new(math.sin(a) * radius, 7.5, math.cos(a) * radius),
			PAL.stoneDark,
			Enum.Material.Slate
		)
	end
	block(
		ctx,
		Vector3.new(2 * math.sin(gateHalf) * radius + 4, 2.4, 4),
		CFrame.new(0, 16.5, math.cos(gateHalf) * radius),
		PAL.woodDark,
		Enum.Material.Wood
	)
	-- dôme de chaînes
	local domeHeight, steps = 32, 10
	for arc = 0, 3 do
		local yaw = rad(arc * 45)
		local previous: Vector3? = nil
		for step = 0, steps do
			local t = step / steps * math.pi
			local point = CFrame.Angles(0, yaw, 0)
				* Vector3.new(math.cos(t) * radius, wallH + math.sin(t) * domeHeight, 0)
			if previous then
				local mid = (previous + point) / 2
				block(
					ctx,
					Vector3.new(0.6, 0.6, (point - previous).Magnitude + 0.4),
					CFrame.lookAt(mid, point),
					PAL.iron,
					Enum.Material.Metal
				)
			end
			previous = point
		end
	end
	-- torches
	for i = 0, 5 do
		local a = rad(30 + i * 60)
		local position = Vector3.new(math.sin(a) * (radius - 1), wallH + 1.5, math.cos(a) * (radius - 1))
		block(ctx, Vector3.new(0.8, 3, 0.8), CFrame.new(position), PAL.woodDark, Enum.Material.Wood)
		flame(ctx, position + Vector3.new(0, 2, 0), 2.5, 22)
	end
	-- mannequins d'entraînement
	for _, x in { -14, 14 } do
		block(ctx, Vector3.new(1, 7, 1), CFrame.new(x, 3.5, -10), PAL.wood, Enum.Material.Wood)
		block(ctx, Vector3.new(6, 0.8, 0.8), CFrame.new(x, 5.5, -10), PAL.wood, Enum.Material.Wood)
		ellipsoid(ctx, Vector3.new(3, 3.6, 3), CFrame.new(x, 7.6, -10), PAL.straw, Enum.Material.Fabric)
	end
end

function Kit.Dock(ctx: Ctx)
	local top = 3.5
	block(ctx, Vector3.new(10, 1, 92), CFrame.new(0, top - 0.5, 44), PAL.plank, Enum.Material.WoodPlanks)
	block(ctx, Vector3.new(34, 1, 12), CFrame.new(0, top - 0.5, 86), PAL.plank, Enum.Material.WoodPlanks)
	for z = 6, 80, 15 do
		for _, s in { -1, 1 } do
			block(
				ctx,
				Vector3.new(1.6, 22, 1.6),
				CFrame.new(s * 5.6, top - 11, z),
				PAL.woodDark,
				Enum.Material.Wood
			)
		end
	end
	for _, x in { -16, -6, 6, 16 } do
		block(ctx, Vector3.new(1.6, 22, 1.6), CFrame.new(x, top - 11, 92.5), PAL.woodDark, Enum.Material.Wood)
		cylinder(ctx, 1.6, 1.4, upright(Vector3.new(x, top + 0.8, 92.5)), PAL.iron, Enum.Material.Metal)
	end
	crate(ctx, Vector3.new(-12, top, 84), 3, 10)
	crate(ctx, Vector3.new(-12, top + 3, 84), 2.2, 35)
	barrel(ctx, Vector3.new(12, top, 83))
	barrel(ctx, Vector3.new(13.5, top, 86))
	cylinder(ctx, 0.8, 3, upright(Vector3.new(3, top + 0.4, 60)), C(150, 126, 90), Enum.Material.Fabric)
	for _, z in { 20, 50, 80 } do
		block(ctx, Vector3.new(0.8, 7, 0.8), CFrame.new(-4.6, top + 3.5, z), PAL.woodDark, Enum.Material.Wood)
		local lamp = block(
			ctx,
			Vector3.new(1, 1.3, 1),
			CFrame.new(-4.6, top + 7.4, z),
			PAL.fireGlow,
			Enum.Material.Neon
		)
		addLight(lamp, 18, 1.6)
	end
end

function Kit.Longship(ctx: Ctx)
	-- coque
	block(ctx, Vector3.new(2, 2, 40), CFrame.new(0, -0.6, 0), PAL.woodDark, Enum.Material.Wood)
	block(ctx, Vector3.new(8.4, 0.8, 24), CFrame.new(0, 0.4, 0), PAL.wood, Enum.Material.WoodPlanks)
	local hullYaw = math.atan2(4, 10)
	for _, side in { -1, 1 } do
		block(ctx, Vector3.new(1, 4, 24), CFrame.new(side * 4.6, 1.8, 0), PAL.wood, Enum.Material.WoodPlanks)
		block(
			ctx,
			Vector3.new(1, 4, 11.4),
			CFrame.new(side * 2.6, 2, 17) * CFrame.Angles(0, -side * hullYaw, 0),
			PAL.wood,
			Enum.Material.WoodPlanks
		)
		block(
			ctx,
			Vector3.new(1, 4, 11.4),
			CFrame.new(side * 2.6, 2, -17) * CFrame.Angles(0, side * hullYaw, 0),
			PAL.wood,
			Enum.Material.WoodPlanks
		)
		block(
			ctx,
			Vector3.new(1.2, 0.6, 24.5),
			CFrame.new(side * 4.6, 4, 0),
			PAL.woodDark,
			Enum.Material.Wood
		)
		for i = 0, 4 do
			shield(
				ctx,
				CFrame.new(side * 5.3, 3.4, -10 + i * 5)
					* CFrame.Angles(0, if side > 0 then 0 else rad(180), 0),
				3.2,
				i + (if side > 0 then 1 else 3)
			)
		end
	end
	-- proue (tête de serpent) et poupe
	for _, endSide in { -1, 1 } do
		block(
			ctx,
			Vector3.new(1.2, 5, 2.4),
			CFrame.new(0, 3.4, endSide * 22) * CFrame.Angles(endSide * rad(18), 0, 0),
			PAL.woodDark,
			Enum.Material.Wood
		)
		block(
			ctx,
			Vector3.new(1.2, 4, 2),
			CFrame.new(0, 7.4, endSide * 23.4) * CFrame.Angles(endSide * rad(-10), 0, 0),
			PAL.woodDark,
			Enum.Material.Wood
		)
	end
	block(ctx, Vector3.new(1.6, 2.2, 4), CFrame.new(0, 9.6, 24.4), PAL.woodDark, Enum.Material.Wood)
	wedge(
		ctx,
		Vector3.new(1.6, 1.4, 2),
		CFrame.new(0, 11.3, 23.6) * CFrame.Angles(0, rad(180), 0),
		PAL.red,
		Enum.Material.Wood
	)
	for _, s in { -1, 1 } do
		block(ctx, Vector3.new(0.2, 0.5, 0.5), CFrame.new(s * 0.85, 10, 25.4), PAL.ochre, Enum.Material.Neon)
	end
	-- mât et voile rayée
	cylinder(ctx, 24, 1.2, upright(Vector3.new(0, 12.5, 2)), PAL.woodDark, Enum.Material.Wood)
	cylinder(ctx, 18, 0.8, CFrame.new(0, 22, 2.6), PAL.woodDark, Enum.Material.Wood)
	block(ctx, Vector3.new(16, 13, 0.3), CFrame.new(0, 15, 2.8), PAL.cloth, Enum.Material.Fabric)
	for _, x in { -5.3, 0, 5.3 } do
		block(ctx, Vector3.new(2.6, 13, 0.35), CFrame.new(x, 15, 2.8), PAL.red, Enum.Material.Fabric)
	end
end

function Kit.Sheep(ctx: Ctx): BasePart
	local body = ellipsoid(
		ctx,
		Vector3.new(4.2, 3.4, 5.2),
		CFrame.new(0, 3, 0),
		C(240, 236, 228),
		Enum.Material.Fabric
	)
	body.CanCollide = true
	body.Name = "Body"
	ellipsoid(ctx, Vector3.new(3, 1.6, 3.6), CFrame.new(0, 4.6, -0.2), C(248, 244, 236), Enum.Material.Fabric)
	block(ctx, Vector3.new(1.6, 1.8, 2), CFrame.new(0, 3.7, 2.9), PAL.black, Enum.Material.SmoothPlastic)
	for _, s in { -1, 1 } do
		block(
			ctx,
			Vector3.new(0.9, 0.3, 0.5),
			CFrame.new(s * 1.1, 4.2, 2.6),
			PAL.black,
			Enum.Material.SmoothPlastic
		)
		block(
			ctx,
			Vector3.new(0.25, 0.25, 0.1),
			CFrame.new(s * 0.45, 4.1, 3.92),
			C(255, 255, 255),
			Enum.Material.SmoothPlastic
		)
		for _, t in { -1, 1 } do
			block(
				ctx,
				Vector3.new(0.7, 1.8, 0.7),
				CFrame.new(s * 1.1, 0.9, t * 1.5),
				PAL.black,
				Enum.Material.SmoothPlastic
			)
		end
	end
	return body
end

---------------------------------------------------------------------------------------------------
-- Nature
---------------------------------------------------------------------------------------------------

function Kit.Pine(ctx: Ctx, scale: number, shade: number)
	local trunk = 14 * scale
	cylinder(ctx, trunk, 1.6 * scale, upright(Vector3.new(0, trunk / 2, 0)), PAL.bark, Enum.Material.Wood)
	local color = PAL.pineDark:Lerp(PAL.pine, shade)
	local tiers = {
		{ y = 0.45, w = 11, h = 8 },
		{ y = 0.75, w = 8, h = 7 },
		{ y = 1.02, w = 5, h = 6 },
	}
	for _, tier in tiers do
		ellipsoid(
			ctx,
			Vector3.new(tier.w * scale, tier.h * scale, tier.w * scale),
			CFrame.new(0, trunk * tier.y + tier.h * scale * 0.3, 0),
			color,
			Enum.Material.Grass
		)
	end
end

function Kit.Broadleaf(ctx: Ctx, scale: number, autumn: boolean)
	local trunk = 10 * scale
	cylinder(ctx, trunk, 1.8 * scale, upright(Vector3.new(0, trunk / 2, 0)), PAL.bark, Enum.Material.Wood)
	local color = if autumn then PAL.autumn else PAL.leaf
	ellipsoid(
		ctx,
		Vector3.new(12, 9, 12) * scale,
		CFrame.new(0, trunk + 2 * scale, 0),
		color,
		Enum.Material.Grass
	)
	ellipsoid(
		ctx,
		Vector3.new(8, 7, 8) * scale,
		CFrame.new(3 * scale, trunk + 5 * scale, 1 * scale),
		color:Lerp(PAL.pine, 0.15),
		Enum.Material.Grass
	)
end

function Kit.Rock(ctx: Ctx, size: number, yaw: number)
	local part = block(
		ctx,
		Vector3.new(size, size * 0.65, size * 0.85),
		CFrame.new(0, size * 0.2, 0) * CFrame.Angles(rad(8), rad(yaw), rad(-6)),
		PAL.rock,
		Enum.Material.Rock
	)
	return part
end

return Kit
