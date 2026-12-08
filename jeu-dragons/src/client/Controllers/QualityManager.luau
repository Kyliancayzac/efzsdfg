--!strict
-- Qualité graphique : « auto » choisit selon l'appareil (mobile = bas) puis baisse d'un cran
-- si le jeu tourne lentement. Le joueur peut forcer Bas / Moyen / Élevé dans les paramètres.

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Signal = require(Shared.Util.Signal)
local ProfileState = require(script.Parent.ProfileState)

export type Level = "low" | "medium" | "high"

local SAMPLE_SECONDS = 5
local LOW_FPS = 32

local QualityManager = {}

QualityManager.Changed = Signal.new() :: Signal.Signal<Level>

local level: Level = "high"
local autoLevel: Level = "high"

local function isMobile(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function setting(): string
	local view = ProfileState.get()
	return if view then view.settings.graphics else "auto"
end

local function wanted(): Level
	local s = setting()
	if s == "low" or s == "medium" or s == "high" then
		return s
	end
	return autoLevel
end

local function setEffect(className: string, enabled: boolean)
	for _, child in Lighting:GetChildren() do
		if child.ClassName == className then
			(child :: any).Enabled = enabled
		end
	end
end

local function apply()
	local new = wanted()
	setEffect("BloomEffect", new ~= "low")
	setEffect("SunRaysEffect", new == "high")
	setEffect("DepthOfFieldEffect", new == "high")
	Lighting.GlobalShadows = new ~= "low"
	if new ~= level then
		level = new
		QualityManager.Changed:Fire(new)
	end
end

function QualityManager.getLevel(): Level
	return level
end

function QualityManager.init()
	autoLevel = if isMobile() then "low" else "high"
	level = autoLevel
end

function QualityManager.start()
	apply()
	ProfileState.Changed:Connect(apply)

	-- surveillance des images par seconde (mode auto uniquement)
	local frames, elapsed = 0, 0
	RunService.Heartbeat:Connect(function(dt: number)
		frames += 1
		elapsed += dt
		if elapsed >= SAMPLE_SECONDS then
			local fps = frames / elapsed
			frames, elapsed = 0, 0
			if setting() == "auto" and fps < LOW_FPS and autoLevel ~= "low" then
				autoLevel = if autoLevel == "high" then "medium" else "low"
				apply()
			end
		end
	end)
end

return QualityManager
