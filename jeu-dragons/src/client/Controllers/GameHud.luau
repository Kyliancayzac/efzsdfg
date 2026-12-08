--!strict
-- Interface en jeu (après le menu) : bouton Réglages, message d'accueil,
-- et traduction des textes des interactions (ProximityPrompt) dans la langue du joueur.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Strings = require(Shared.Strings)
local SettingsPanel = require(script.Parent.SettingsPanel)
local Toast = require(script.Parent.Toast)
local Ui = require(script.Parent.Parent.Lib.Ui)

local GameHud = {}

local gui: ScreenGui? = nil

local function localizePrompt(prompt: ProximityPrompt)
	local actionKey = prompt:GetAttribute("ActionKey")
	if type(actionKey) == "string" then
		prompt.ActionText = Strings.get(actionKey)
	end
	local objectKey = prompt:GetAttribute("ObjectKey")
	if type(objectKey) == "string" then
		prompt.ObjectText = Strings.get(objectKey)
	end
end

function GameHud.show()
	local g = gui
	if g then
		g.Enabled = true
	end
	Toast.show(Strings.get("hud.hint"), 7)
end

function GameHud.init()
	local screen = Instance.new("ScreenGui")
	screen.Name = "Hud"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 20
	screen.Enabled = false

	local button = Ui.button(screen, "HudSettings", Strings.get("hud.settings"), 18)
	button.AnchorPoint = Vector2.new(1, 0)
	button.Position = UDim2.new(1, -12, 0, 12)
	button.Size = UDim2.fromOffset(130, 40)
	Ui.stroke(button, Ui.COLORS.gold, 1, 0.5)
	button.Activated:Connect(SettingsPanel.open)
	Ui.autoScale(screen)

	gui = screen
	screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function GameHud.start()
	ProximityPromptService.PromptShown:Connect(localizePrompt)
end

return GameHud
