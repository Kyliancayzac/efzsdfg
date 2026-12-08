--!strict
-- Transition après « Jouer » : la caméra plonge du ciel vers le personnage,
-- puis un carton-titre en format cinéma (« HALVIK ») pendant que la caméra tourne lentement.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Strings = require(Shared.Strings)
local Ui = require(script.Parent.Ui)

local DIVE_SECONDS = 3
local TITLE_SECONDS = 3.6

local Intro = {}

local function easeInOut(t: number): number
	return if t < 0.5 then 4 * t * t * t else 1 - (-2 * t + 2) ^ 3 / 2
end

local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
end

-- Joue une animation image par image pendant `seconds` ; step(t) avec t de 0 à 1.
local function animate(seconds: number, step: (number) -> ())
	local elapsed = 0
	while elapsed < seconds do
		elapsed += RunService.RenderStepped:Wait()
		step(math.min(elapsed / seconds, 1))
	end
	step(1)
end

local function buildTitleCard(): (ScreenGui, Frame, Frame, TextLabel, TextLabel)
	local gui = Instance.new("ScreenGui")
	gui.Name = "Intro"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 60
	gui.ResetOnSpawn = false

	local function bar(name: string, anchorY: number): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.AnchorPoint = Vector2.new(0, anchorY)
		frame.Position = UDim2.fromScale(0, anchorY)
		frame.Size = UDim2.fromScale(1, 0)
		frame.Parent = gui
		return frame
	end
	local top = bar("TopBar", 0)
	local bottom = bar("BottomBar", 1)

	local title = Ui.label(gui, Strings.get("intro.title"), Ui.TITLE_FONT, 96, Ui.COLORS.gold)
	title.Name = "Title"
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.42)
	title.Size = UDim2.new(1, 0, 0, 110)
	title.TextTransparency = 1
	local stroke = Ui.stroke(title, Color3.fromRGB(40, 22, 10), 2, 1)
	stroke.Name = "Stroke"

	local subtitle = Ui.label(gui, Strings.get("intro.subtitle"), Ui.BODY_FONT, 30)
	subtitle.Name = "Subtitle"
	subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
	subtitle.Position = UDim2.fromScale(0.5, 0.52)
	subtitle.TextTransparency = 1
	Ui.autoScale(gui)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui, top, bottom, title, subtitle
end

function Intro.play(camera: Camera, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local walkSpeed, jumpHeight = 16, 7.2
	if humanoid then
		walkSpeed, jumpHeight = humanoid.WalkSpeed, humanoid.JumpHeight
		humanoid.WalkSpeed = 0
		humanoid.JumpHeight = 0
	end

	-- 1) plongée
	camera.CameraType = Enum.CameraType.Scriptable
	local start = camera.CFrame
	local focus = root.Position + Vector3.new(0, 2.5, 0)
	local back = root.CFrame.LookVector
	local finish = root.Position - back * 16 + Vector3.new(0, 7, 0)
	local startFocus = start.Position + start.LookVector * 60
	local p1 = start.Position + start.LookVector * 120
	local p2 = finish + Vector3.new(0, 160, 0) - back * 40
	animate(DIVE_SECONDS, function(t: number)
		local e = easeInOut(t)
		local position = bezier(start.Position, p1, p2, finish, e)
		camera.CFrame = CFrame.lookAt(position, startFocus:Lerp(focus, easeInOut(math.min(t * 1.4, 1))))
		camera.FieldOfView = 70 + 22 * math.sin(math.pi * e)
	end)
	camera.FieldOfView = 70

	-- 2) carton-titre en format cinéma
	local gui, top, bottom, title, subtitle = buildTitleCard()
	Ui.tween(top, 0.6, { Size = UDim2.fromScale(1, 0.11) })
	Ui.tween(bottom, 0.6, { Size = UDim2.fromScale(1, 0.11) })
	task.delay(0.4, function()
		Ui.tween(title, 1, { TextTransparency = 0 })
		Ui.tween(subtitle, 1.2, { TextTransparency = 0 })
	end)
	local offset = finish - focus
	animate(TITLE_SECONDS, function(t: number)
		local angle = math.rad(24) * easeInOut(t)
		camera.CFrame = CFrame.lookAt(focus + CFrame.Angles(0, angle, 0) * offset, focus)
	end)
	Ui.tween(title, 0.5, { TextTransparency = 1 })
	Ui.tween(subtitle, 0.5, { TextTransparency = 1 })
	Ui.tween(top, 0.6, { Size = UDim2.fromScale(1, 0) })
	Ui.tween(bottom, 0.6, { Size = UDim2.fromScale(1, 0) })
	task.delay(0.7, function()
		gui:Destroy()
	end)

	if humanoid then
		humanoid.WalkSpeed = walkSpeed
		humanoid.JumpHeight = jumpHeight
	end
end

return Intro
