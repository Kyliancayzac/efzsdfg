--!strict
-- Musique et ambiance. Les identifiants de sons sont dans Config.AUDIO (vides = silence).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local ProfileState = require(script.Parent.ProfileState)

export type Scene = "menu" | "village"

local AudioController = {}

local musicGroup: SoundGroup? = nil
local sfxGroup: SoundGroup? = nil
local music: Sound? = nil
local scene: Scene? = nil

local function applyVolumes()
	local view = ProfileState.get()
	if musicGroup then
		musicGroup.Volume = if view then view.settings.music else 0.8
	end
	if sfxGroup then
		sfxGroup.Volume = if view then view.settings.sfx else 1
	end
end

function AudioController.getSfxGroup(): SoundGroup?
	return sfxGroup
end

function AudioController.setScene(newScene: Scene)
	if scene == newScene then
		return
	end
	scene = newScene
	local sound = music
	if sound == nil then
		return
	end
	local id = if newScene == "menu" then Config.AUDIO.MENU_MUSIC else Config.AUDIO.VILLAGE_MUSIC
	if id == "" then
		sound:Stop()
		return
	end
	sound.SoundId = id
	sound.Volume = 0
	sound:Play()
	TweenService:Create(sound, TweenInfo.new(2.5), { Volume = 0.5 }):Play()
end

function AudioController.init()
	local mg = Instance.new("SoundGroup")
	mg.Name = "Music"
	mg.Parent = SoundService
	local sg = Instance.new("SoundGroup")
	sg.Name = "Sfx"
	sg.Parent = SoundService
	musicGroup, sfxGroup = mg, sg

	local sound = Instance.new("Sound")
	sound.Name = "Music"
	sound.Looped = true
	sound.SoundGroup = mg
	sound.Parent = SoundService
	music = sound
	applyVolumes()
end

function AudioController.start()
	ProfileState.Changed:Connect(applyVolumes)
	AudioController.setScene("menu")
end

return AudioController
