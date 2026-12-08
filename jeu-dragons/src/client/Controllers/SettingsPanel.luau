--!strict
-- Fenêtre des paramètres : volume musique / effets, qualité graphique, infos de sauvegarde.
-- Ouverte depuis le menu principal et depuis le bouton « Réglages » en jeu.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Settings = require(Shared.Settings)
local Strings = require(Shared.Strings)
local Types = require(Shared.Types)
local ProfileState = require(script.Parent.ProfileState)
local Ui = require(script.Parent.Parent.Lib.Ui)

local SEND_DELAY = 0.4

local SettingsPanel = {}

local gui: ScreenGui? = nil
local valueLabels: { [string]: TextLabel } = {}
local graphicsButtons: { [string]: TextButton } = {}
local infoLabel: TextLabel? = nil
local pendingTokens: { [string]: number } = {}

-- envoie le réglage au serveur après une courte pause (évite d'en envoyer un par clic)
local function scheduleSend(key: string, value: any)
	local token = (pendingTokens[key] or 0) + 1
	pendingTokens[key] = token
	task.delay(SEND_DELAY, function()
		if pendingTokens[key] == token then
			Net.send("UpdateSetting", key, value)
		end
	end)
end

local function change(key: string, value: any)
	if not Settings.isValid(key, value) then
		return
	end
	value = Settings.normalize(key, value)
	ProfileState.setLocalSetting(key, value)
	scheduleSend(key, value)
end

local function refresh(view: Types.ProfileView?)
	if view == nil then
		return
	end
	for _, key in { "music", "sfx" } do
		local label = valueLabels[key]
		if label then
			label.Text = `{math.floor((view.settings :: any)[key] * 100 + 0.5)} %`
		end
	end
	for option, button in graphicsButtons do
		local selected = view.settings.graphics == option
		button.BackgroundColor3 = if selected then Ui.COLORS.goldDark else Ui.COLORS.panelLight
		button.TextColor3 = if selected then Color3.fromRGB(255, 244, 220) else Ui.COLORS.muted
	end
	local info = infoLabel
	if info then
		local save = if view.dataMode == "DataStore"
			then Strings.get("settings.saveDataStore")
			else Strings.get("settings.saveMemory")
		info.Text = save .. "\n" .. Strings.get("settings.visits", view.visits, view.playTimeMinutes)
	end
end

local function row(parent: Instance, order: number, title: string): Frame
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.new(1, 0, 0, 44)
	frame.LayoutOrder = order
	frame.Parent = parent
	local label = Ui.label(frame, title, Ui.BODY_FONT, 22)
	label.Size = UDim2.fromScale(0.42, 1)
	label.TextXAlignment = Enum.TextXAlignment.Left
	return frame
end

local function volumeRow(parent: Instance, order: number, key: string, prefix: string, title: string)
	local frame = row(parent, order, title)
	local minus = Ui.button(frame, prefix .. "Minus", "–", 22)
	minus.Size = UDim2.fromOffset(44, 40)
	minus.Position = UDim2.new(0.45, 0, 0, 2)
	local value = Ui.label(frame, "", Ui.UI_FONT, 20)
	value.Name = prefix .. "Value"
	value.Size = UDim2.fromScale(0.2, 1)
	value.Position = UDim2.new(0.45, 50, 0, 0)
	local plus = Ui.button(frame, prefix .. "Plus", "+", 22)
	plus.Size = UDim2.fromOffset(44, 40)
	plus.AnchorPoint = Vector2.new(1, 0)
	plus.Position = UDim2.new(1, 0, 0, 2)
	valueLabels[key] = value

	local function step(delta: number)
		local view = ProfileState.get()
		if view then
			change(key, math.clamp((view.settings :: any)[key] + delta, 0, 1))
		end
	end
	minus.Activated:Connect(function()
		step(-0.1)
	end)
	plus.Activated:Connect(function()
		step(0.1)
	end)
end

function SettingsPanel.isOpen(): boolean
	return gui ~= nil and (gui :: ScreenGui).Enabled
end

function SettingsPanel.open()
	local g = gui
	if g then
		refresh(ProfileState.get())
		g.Enabled = true
	end
end

function SettingsPanel.close()
	local g = gui
	if g then
		g.Enabled = false
	end
end

function SettingsPanel.init()
	local screen = Instance.new("ScreenGui")
	screen.Name = "Settings"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 40
	screen.IgnoreGuiInset = true
	screen.Enabled = false

	local dim = Instance.new("TextButton")
	dim.Name = "Backdrop"
	dim.Text = ""
	dim.AutoButtonColor = false
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.45
	dim.Size = UDim2.fromScale(1, 1)
	dim.Parent = screen
	dim.Activated:Connect(SettingsPanel.close)

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(500, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = Ui.COLORS.panel
	panel.BackgroundTransparency = 0.08
	Ui.corner(panel, 14)
	Ui.stroke(panel, Ui.COLORS.gold, 1.5, 0.4)
	Ui.padding(panel, 22)
	panel.Parent = screen

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 12)
	layout.Parent = panel

	local title = Ui.label(panel, Strings.get("settings.title"), Ui.TITLE_FONT, 40, Ui.COLORS.gold)
	title.LayoutOrder = 0

	volumeRow(panel, 1, "music", "Music", Strings.get("settings.music"))
	volumeRow(panel, 2, "sfx", "Sfx", Strings.get("settings.sfx"))

	local graphicsRow = row(panel, 3, Strings.get("settings.graphics"))
	local options = Instance.new("Frame")
	options.BackgroundTransparency = 1
	options.Size = UDim2.fromScale(0.58, 1)
	options.Position = UDim2.fromScale(0.42, 0)
	options.Parent = graphicsRow
	local optionsLayout = Instance.new("UIListLayout")
	optionsLayout.FillDirection = Enum.FillDirection.Horizontal
	optionsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	optionsLayout.Padding = UDim.new(0, 6)
	optionsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	optionsLayout.Parent = options
	for index, option in Settings.GRAPHICS_OPTIONS do
		local button = Ui.button(options, "Graphics_" .. option, Strings.get("settings." .. option), 16)
		button.Size = UDim2.fromOffset(62, 40)
		button.LayoutOrder = index
		graphicsButtons[option] = button
		button.Activated:Connect(function()
			change("graphics", option)
		end)
	end

	local info = Ui.label(panel, "", Ui.UI_FONT, 15, Ui.COLORS.muted)
	info.Name = "Info"
	info.LayoutOrder = 4
	info.AutomaticSize = Enum.AutomaticSize.Y
	infoLabel = info

	local close = Ui.button(panel, "CloseSettings", Strings.get("settings.close"), 20)
	close.LayoutOrder = 5
	close.Size = UDim2.new(1, 0, 0, 44)
	close.BackgroundColor3 = Ui.COLORS.goldDark
	close.Activated:Connect(SettingsPanel.close)

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(560, math.huge)
	sizeLimit.Parent = panel
	Ui.autoScale(screen)

	gui = screen
	screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function SettingsPanel.start()
	ProfileState.Changed:Connect(refresh)
	refresh(ProfileState.get())
end

return SettingsPanel
