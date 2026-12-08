--!strict
-- Menu d'entrée cinématique : la caméra suit un dragon qui survole Halvik en boucle,
-- avec le titre et les boutons Jouer / Dragons / Boutique / Paramètres.
-- « Jouer » : le serveur fait apparaître le personnage, puis plongée + carton-titre (Lib/Intro).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Strings = require(Shared.Strings)
local Spline = require(Shared.Util.Spline)
local HeightmapModule = require(Shared.World.Heightmap)

local Lib = script.Parent.Parent.Lib
local Intro = require(Lib.Intro)
local MenuDragon = require(Lib.MenuDragon)
local Ui = require(Lib.Ui)

local AudioController = require(script.Parent.AudioController)
local GameHud = require(script.Parent.GameHud)
local SettingsPanel = require(script.Parent.SettingsPanel)
local Toast = require(script.Parent.Toast)

local SPAWN_TIMEOUT = 12
local CAMERA_CLEARANCE = 14

local MainMenu = {}

local player = Players.LocalPlayer
local menuGui: ScreenGui? = nil
local canvas: CanvasGroup? = nil
local frameConnection: RBXScriptConnection? = nil
local dragon: MenuDragon.MenuDragon? = nil
local playing = false

local function setCoreGui(inGame: boolean)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
		if inGame then
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, true)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, true)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.EmotesMenu, true)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, true)
		end
	end)
end

local function depthOfField(): DepthOfFieldEffect?
	local effect = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	return effect
end

---------------------------------------------------------------------------------------------------
-- Interface
---------------------------------------------------------------------------------------------------

local function menuButton(
	parent: Instance,
	name: string,
	text: string,
	order: number,
	primary: boolean
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.LayoutOrder = order
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromOffset(340, if primary then 64 else 46)
	button.Font = Ui.BODY_FONT
	button.Text = text
	button.TextSize = if primary then 46 else 30
	button.TextColor3 = if primary then Ui.COLORS.gold else Ui.COLORS.text
	button.TextTransparency = if primary then 0 else 0.12
	button.TextXAlignment = Enum.TextXAlignment.Left
	button.Parent = parent

	local underline = Instance.new("Frame")
	underline.Name = "Underline"
	underline.BorderSizePixel = 0
	underline.BackgroundColor3 = Ui.COLORS.gold
	underline.AnchorPoint = Vector2.new(0, 1)
	underline.Position = UDim2.fromScale(0, 1)
	underline.Size = UDim2.fromOffset(0, 2)
	underline.Parent = button

	button.MouseEnter:Connect(function()
		Ui.tween(underline, 0.2, { Size = UDim2.new(0.55, 0, 0, 2) })
		Ui.tween(button, 0.2, { TextTransparency = 0 })
	end)
	button.MouseLeave:Connect(function()
		Ui.tween(underline, 0.25, { Size = UDim2.fromOffset(0, 2) })
		Ui.tween(button, 0.25, { TextTransparency = if primary then 0 else 0.12 })
	end)
	return button
end

local function buildUi(): (ScreenGui, CanvasGroup)
	local gui = Instance.new("ScreenGui")
	gui.Name = "MainMenu"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10

	local group = Instance.new("CanvasGroup")
	group.Name = "Canvas"
	group.BackgroundTransparency = 1
	group.Size = UDim2.fromScale(1, 1)
	group.GroupTransparency = 1
	group.Parent = gui

	-- voile sombre à gauche pour la lisibilité
	local shade = Instance.new("Frame")
	shade.Name = "Shade"
	shade.BorderSizePixel = 0
	shade.BackgroundColor3 = Color3.fromRGB(8, 8, 14)
	shade.Size = UDim2.fromScale(0.62, 1)
	shade.Parent = group
	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.6, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = shade

	local column = Instance.new("Frame")
	column.Name = "Column"
	column.BackgroundTransparency = 1
	column.AnchorPoint = Vector2.new(0, 0.5)
	column.Position = UDim2.new(0, 70, 0.5, 0)
	column.Size = UDim2.fromOffset(520, 560)
	column.Parent = group
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = column

	local title =
		Ui.label(column, string.upper(Config.GAME_NAME), Ui.TITLE_FONT, 104, Color3.fromRGB(255, 255, 255))
	title.Name = "Title"
	title.LayoutOrder = 1
	title.Size = UDim2.new(1, 0, 0, 112)
	title.TextXAlignment = Enum.TextXAlignment.Left
	local titleGradient = Instance.new("UIGradient")
	titleGradient.Rotation = 90
	titleGradient.Color = ColorSequence.new(Color3.fromRGB(255, 226, 150), Color3.fromRGB(196, 120, 52))
	titleGradient.Parent = title
	Ui.stroke(title, Color3.fromRGB(36, 20, 10), 2, 0.2)

	local subtitle = Ui.label(column, Strings.get("menu.subtitle"), Ui.BODY_FONT, 28, Ui.COLORS.muted)
	subtitle.Name = "Subtitle"
	subtitle.LayoutOrder = 2
	subtitle.TextXAlignment = Enum.TextXAlignment.Left

	local spacer = Instance.new("Frame")
	spacer.BackgroundTransparency = 1
	spacer.Size = UDim2.fromOffset(10, 40)
	spacer.LayoutOrder = 3
	spacer.Parent = column

	local play = menuButton(column, "Play", Strings.get("menu.play"), 4, true)
	local dragons = menuButton(column, "Dragons", Strings.get("menu.dragons"), 5, false)
	local shop = menuButton(column, "Shop", Strings.get("menu.shop"), 6, false)
	local settings = menuButton(column, "SettingsButton", Strings.get("menu.settings"), 7, false)

	local version = Ui.label(group, Strings.get("menu.version"), Ui.UI_FONT, 14, Ui.COLORS.muted)
	version.Name = "Version"
	version.AnchorPoint = Vector2.new(1, 1)
	version.Position = UDim2.new(1, -16, 1, -10)
	version.Size = UDim2.fromOffset(360, 20)
	version.TextXAlignment = Enum.TextXAlignment.Right

	Ui.autoScale(gui)

	play.Activated:Connect(function()
		task.spawn(MainMenu.play)
	end)
	dragons.Activated:Connect(function()
		Toast.show(Strings.get("toast.dragons"))
	end)
	shop.Activated:Connect(function()
		Toast.show(Strings.get("toast.shop"))
	end)
	settings.Activated:Connect(SettingsPanel.open)

	gui.Parent = player:WaitForChild("PlayerGui")
	return gui, group
end

---------------------------------------------------------------------------------------------------
-- Vol du dragon et caméra
---------------------------------------------------------------------------------------------------

local function startFlight(camera: Camera)
	local path = Spline.loop(Config.MENU_PATH)
	local map = HeightmapModule.new()
	local menuDragon = MenuDragon.new(workspace)
	dragon = menuDragon

	local distance = 0
	local clock = 0
	local bank = 0
	local _, previousDirection = path.sample(0)
	local cameraCf: CFrame? = nil

	frameConnection = RunService.RenderStepped:Connect(function(dt: number)
		dt = math.min(dt, 0.1)
		clock += dt
		distance += Config.MENU_DRAGON_SPEED * dt
		local position, direction = path.sample(distance)

		-- inclinaison dans les virages, battements plus forts en montée
		local turn = previousDirection:Cross(direction).Y / math.max(dt, 1e-3)
		previousDirection = direction
		bank += (math.clamp(-turn * 0.9, -0.65, 0.65) - bank) * math.min(dt * 2, 1)
		local flap = math.clamp(0.4 + direction.Y * 4, 0.15, 1)
		local root = CFrame.lookAt(position, position + direction) * CFrame.Angles(0, 0, bank)
		menuDragon.update(root, clock, flap)

		-- caméra derrière le dragon, légèrement décalée, toujours au-dessus du sol
		local flat = Vector3.new(direction.X, 0, direction.Z)
		flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
		local right = flat:Cross(Vector3.yAxis)
		local wanted = position - flat * 36 + Vector3.new(0, 9, 0) + right * math.sin(clock * 0.13) * 16
		local floor = math.max(map.height(wanted.X, wanted.Z), 0) + CAMERA_CLEARANCE
		if wanted.Y < floor then
			wanted = Vector3.new(wanted.X, floor, wanted.Z)
		end
		local target = CFrame.lookAt(wanted, position + direction * 10)
		local current = cameraCf or target
		current = current:Lerp(target, 1 - math.exp(-dt * 3))
		cameraCf = current
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = current
		camera.FieldOfView = 68

		local dof = depthOfField()
		if dof and dof.Enabled then
			dof.FocusDistance = (current.Position - position).Magnitude
			dof.InFocusRadius = 24
			dof.FarIntensity = 0.35
		end
	end)
end

local function stopFlight()
	local connection = frameConnection
	if connection then
		connection:Disconnect()
		frameConnection = nil
	end
	local d = dragon
	if d then
		d.destroy()
		dragon = nil
	end
	local dof = depthOfField()
	if dof then
		dof.FocusDistance = 80
		dof.InFocusRadius = 140
		dof.FarIntensity = 0.12
	end
end

local function waitForCharacter(timeout: number): Model?
	local deadline = os.clock() + timeout
	while os.clock() < deadline do
		local character = player.Character
		if character and character:FindFirstChild("HumanoidRootPart") then
			return character
		end
		task.wait(0.1)
	end
	return nil
end

---------------------------------------------------------------------------------------------------
-- API
---------------------------------------------------------------------------------------------------

function MainMenu.play()
	local group = canvas
	if playing or group == nil then
		return
	end
	if workspace:GetAttribute("WorldReady") ~= true then
		Toast.show(Strings.get("toast.worldLoading"))
		return
	end
	playing = true
	SettingsPanel.close()
	Ui.tween(group, 0.6, { GroupTransparency = 1 })
	Net.send("RequestSpawn")

	local character = waitForCharacter(SPAWN_TIMEOUT)
	if character == nil then
		Toast.show(Strings.get("toast.spawnFailed"))
		Ui.tween(group, 0.6, { GroupTransparency = 0 })
		playing = false
		return
	end

	local camera = workspace.CurrentCamera
	stopFlight()
	AudioController.setScene("village")
	Intro.play(camera, character)

	camera.CameraType = Enum.CameraType.Custom
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	setCoreGui(true)
	local gui = menuGui
	if gui then
		gui:Destroy()
		menuGui = nil
		canvas = nil
	end
	player:SetAttribute("InGame", true)
	GameHud.show()
end

function MainMenu.init()
	setCoreGui(false)
	local gui, group = buildUi()
	menuGui, canvas = gui, group
end

function MainMenu.start()
	local camera = workspace.CurrentCamera
	startFlight(camera)

	-- le menu apparaît quand le monde est prêt (l'écran de chargement attend MenuReady)
	if workspace:GetAttribute("WorldReady") ~= true then
		workspace:GetAttributeChangedSignal("WorldReady"):Wait()
	end
	task.wait(0.5)
	player:SetAttribute("MenuReady", true)
	local group = canvas
	if group then
		Ui.tween(group, 1.2, { GroupTransparency = 0 })
	end
end

return MainMenu
