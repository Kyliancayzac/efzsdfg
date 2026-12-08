--!strict
-- Dragon provisoire du menu (« Écaillevent »), construit en pièces et animé par le code
-- (battements d'ailes, queue qui ondule). Il sera remplacé par le vrai modèle 3D.
-- Toutes les pièces sont locales au joueur (rien n'est envoyé au serveur).

local C = Color3.fromRGB
local rad = math.rad

export type MenuDragon = {
	model: Model,
	update: (root: CFrame, time: number, flapStrength: number) -> (),
	destroy: () -> (),
}

type Piece = { part: BasePart, offset: CFrame, kind: string, side: number, index: number }

local SCALE = 1.6
local SCALES = C(48, 128, 126)
local SCALES_DARK = C(30, 86, 90)
local BELLY = C(214, 192, 140)
local MEMBRANE = C(64, 150, 140)
local HORN = C(236, 222, 196)

local MenuDragon = {}

function MenuDragon.new(parent: Instance): MenuDragon
	local model = Instance.new("Model")
	model.Name = "MenuDragon"
	local pieces: { Piece } = {}

	local function add(
		kind: string,
		shape: string,
		size: Vector3,
		offset: CFrame,
		color: Color3,
		side: number?,
		index: number?
	): BasePart
		local part: BasePart
		if shape == "wedge" then
			part = Instance.new("WedgePart")
		else
			local p = Instance.new("Part")
			if shape == "ellipsoid" then
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = p
			end
			part = p
		end
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Size = size * SCALE
		part.Color = color
		part.Material = if color == MEMBRANE then Enum.Material.SmoothPlastic else Enum.Material.Slate
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = model
		local scaled = offset.Rotation + offset.Position * SCALE
		table.insert(
			pieces,
			{ part = part, offset = scaled, kind = kind, side = side or 0, index = index or 0 }
		)
		return part
	end

	-- corps (le dragon regarde vers -Z)
	add("body", "ellipsoid", Vector3.new(4, 3.6, 9), CFrame.new(0, 0, 0), SCALES)
	add("body", "ellipsoid", Vector3.new(3.2, 2.4, 7.4), CFrame.new(0, -0.8, -0.2), BELLY)
	add(
		"body",
		"ellipsoid",
		Vector3.new(2.4, 2.4, 4.4),
		CFrame.new(0, 1, -5.2) * CFrame.Angles(rad(20), 0, 0),
		SCALES
	)
	add("body", "ellipsoid", Vector3.new(2.6, 2.2, 3.8), CFrame.new(0, 1.9, -8.4), SCALES)
	add("body", "ellipsoid", Vector3.new(1.8, 1.3, 2.6), CFrame.new(0, 1.5, -10.2), SCALES_DARK)
	for _, s in { -1, 1 } do
		add("body", "block", Vector3.new(0.3, 0.3, 0.3), CFrame.new(s * 0.9, 2.4, -9.4), C(255, 214, 80))
		add(
			"body",
			"wedge",
			Vector3.new(0.4, 1.2, 2.6),
			CFrame.new(s * 0.7, 3, -7.2) * CFrame.Angles(rad(-25), 0, 0),
			HORN
		)
		-- pattes repliées
		add(
			"body",
			"ellipsoid",
			Vector3.new(1.2, 1.2, 2.6),
			CFrame.new(s * 1.4, -1.6, 2) * CFrame.Angles(rad(30), 0, 0),
			SCALES_DARK
		)
	end
	-- crête dorsale
	for i = 0, 3 do
		add("body", "wedge", Vector3.new(0.3, 1, 1.4), CFrame.new(0, 1.9, -2 + i * 1.8), SCALES_DARK)
	end
	-- queue
	for i = 1, 5 do
		local w = 2.4 - i * 0.38
		add(
			"tail",
			"ellipsoid",
			Vector3.new(w, w * 0.9, 3.4),
			CFrame.new(0, 0, 0),
			if i % 2 == 0 then SCALES_DARK else SCALES,
			0,
			i
		)
	end
	add("tail", "wedge", Vector3.new(0.3, 1.8, 2.4), CFrame.new(0, 0, 0), MEMBRANE, 0, 6)
	-- ailes : bras + membrane intérieure + membrane extérieure (triangle)
	for _, s in { -1, 1 } do
		add("arm", "block", Vector3.new(7, 0.5, 0.6), CFrame.new(s * 3.5, 0, 0), SCALES_DARK, s)
		add("arm", "block", Vector3.new(7, 0.2, 5.4), CFrame.new(s * 3.5, 0, 2.6), MEMBRANE, s)
		add("hand", "block", Vector3.new(7, 0.4, 0.5), CFrame.new(s * 3.5, 0, 0), SCALES_DARK, s)
		add(
			"hand",
			"wedge",
			Vector3.new(0.2, 7, 5.4),
			CFrame.new(s * 3.5, 0, 2.6) * CFrame.Angles(0, 0, rad(-90 * s)),
			MEMBRANE,
			s
		)
	end

	model.Parent = parent

	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	for i, piece in pieces do
		parts[i] = piece.part
		cframes[i] = CFrame.identity
	end

	local shoulder = Vector3.new(1.6, 1.2, -1.5) * SCALE
	local wingSpan = 7 * SCALE

	local function update(root: CFrame, time: number, flapStrength: number)
		local flap = math.sin(time * 6.5) * rad(38) * flapStrength + rad(8)
		local fold = math.sin(time * 6.5 - 0.8) * rad(22) * flapStrength
		for i, piece in pieces do
			local cf: CFrame
			if piece.kind == "arm" or piece.kind == "hand" then
				local s = piece.side
				local shoulderCf = root
					* CFrame.new(shoulder.X * s, shoulder.Y, shoulder.Z)
					* CFrame.Angles(0, 0, s * flap)
				if piece.kind == "arm" then
					cf = shoulderCf * piece.offset
				else
					cf = shoulderCf
						* CFrame.new(s * wingSpan, 0, 0)
						* CFrame.Angles(0, 0, s * fold)
						* piece.offset
				end
			elseif piece.kind == "tail" then
				local link = root * CFrame.new(0, 0, 4.2 * SCALE)
				for k = 1, piece.index do
					link = link
						* CFrame.Angles(0, math.sin(time * 2.2 - k * 0.7) * rad(9), 0)
						* CFrame.new(0, 0, 2.6 * SCALE)
				end
				cf = link
			else
				cf = root * piece.offset
			end
			cframes[i] = cf
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end

	return {
		model = model,
		update = update,
		destroy = function()
			model:Destroy()
		end,
	}
end

return MenuDragon
