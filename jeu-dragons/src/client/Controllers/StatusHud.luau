--!strict
-- Panneau de diagnostic de la Phase 0 : prouve que client, serveur, remotes et sauvegarde
-- fonctionnent ensemble. Il sera remplacé par la vraie interface en Phase 1.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)

local StatusHud = {}

local label: TextLabel? = nil

local function render(view: Types.ProfileView?)
	local target = label
	if target == nil then
		return
	end
	if view == nil then
		target.Text = `<b>{Config.GAME_NAME}</b>  ·  Phase {Config.BUILD_PHASE}\nChargement du profil…`
		return
	end
	local modeText = if view.dataMode == "DataStore"
		then `<font color="#7CE38B">Sauvegarde : DataStore ✔</font>`
		else `<font color="#FFC861">Sauvegarde : Mémoire (Studio, rien n'est enregistré)</font>`
	target.Text = table.concat({
		`<b>{Config.GAME_NAME}</b>  ·  Phase {Config.BUILD_PHASE}`,
		modeText,
		`Visites : {view.visits}   ·   Temps de jeu : {view.playTimeMinutes} min`,
		`Version du profil : v{view.version}`,
	}, "\n")
end

function StatusHud.init()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "StatusHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0, 0)
	frame.Position = UDim2.fromOffset(12, 12)
	frame.Size = UDim2.fromScale(0.3, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
	frame.BackgroundTransparency = 0.25
	frame.Parent = gui

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MinSize = Vector2.new(260, 0)
	sizeLimit.MaxSize = Vector2.new(420, math.huge)
	sizeLimit.Parent = frame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = frame

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 0)
	text.AutomaticSize = Enum.AutomaticSize.Y
	text.Font = Enum.Font.GothamMedium
	text.TextSize = 16
	text.TextColor3 = Color3.fromRGB(235, 230, 220)
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextWrapped = true
	text.RichText = true
	text.Parent = frame

	label = text
	render(nil)
	gui.Parent = playerGui
end

function StatusHud.start()
	Net.onClient("ProfileView", function(view: Types.ProfileView)
		render(view)
	end)
	Net.send("ClientReady")
end

return StatusHud
