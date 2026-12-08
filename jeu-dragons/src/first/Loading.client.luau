--!strict
-- Écran de chargement (ReplicatedFirst : il s'affiche avant tout le reste).
-- Seule exception à la règle « un seul LocalScript » : il doit tourner avant le chargement du jeu.
-- Il disparaît quand le monde est construit ET que le menu est prêt (attribut MenuReady).

local LocalizationService = game:GetService("LocalizationService")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local MIN_SECONDS = 2.5
local TIP_SECONDS = 4.5

local TIPS_FR = {
	"Astuce : un dragon nourri régulièrement te fera confiance plus vite.",
	"Astuce : en piqué, ton dragon prend de la vitesse… sans fatiguer.",
	"Astuce : les moutons de Halvik adorent les caresses.",
	"Astuce : le brasero de la place marque le centre du village.",
	"Astuce : on raconte qu'un sanctuaire caché brille quelque part au-delà de la brume…",
}
local TIPS_EN = {
	"Tip: a well-fed dragon learns to trust you faster.",
	"Tip: diving makes your dragon faster… without tiring it.",
	"Tip: the sheep of Halvik love a good pat.",
	"Tip: the brazier on the square marks the heart of the village.",
	"Tip: they say a hidden sanctuary glows somewhere beyond the mist…",
}

ReplicatedFirst:RemoveDefaultLoadingScreen()

local player = Players.LocalPlayer
local started = os.clock()
local french = false
pcall(function()
	french = string.sub(string.lower(LocalizationService.RobloxLocaleId), 1, 2) == "fr"
end)
local tips = if french then TIPS_FR else TIPS_EN

local gui = Instance.new("ScreenGui")
gui.Name = "LoadingScreen"
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
gui.ResetOnSpawn = false

local background = Instance.new("Frame")
background.Name = "Background"
background.BorderSizePixel = 0
background.Size = UDim2.fromScale(1, 1)
background.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
background.Parent = gui
local gradient = Instance.new("UIGradient")
gradient.Rotation = 90
gradient.Color = ColorSequence.new(Color3.fromRGB(16, 20, 34), Color3.fromRGB(58, 34, 30))
gradient.Parent = background

local function text(
	name: string,
	value: string,
	font: Enum.Font,
	size: number,
	y: number,
	color: Color3
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, y)
	label.Size = UDim2.new(0.9, 0, 0, size + 10)
	label.Font = font
	label.Text = value
	label.TextSize = size
	label.TextWrapped = true
	label.TextColor3 = color
	label.Parent = background
	return label
end

local title = text("Title", "SKYFJORD", Enum.Font.GrenzeGotisch, 96, 0.38, Color3.fromRGB(240, 200, 120))
local status = text(
	"Status",
	if french then "Le village de Halvik se réveille…" else "The village of Halvik is waking up…",
	Enum.Font.Fondamento,
	26,
	0.5,
	Color3.fromRGB(222, 210, 190)
)
local tip = text("Tip", tips[1], Enum.Font.Fondamento, 22, 0.86, Color3.fromRGB(190, 178, 160))

-- losange doré qui tourne
local spinner = Instance.new("Frame")
spinner.Name = "Spinner"
spinner.AnchorPoint = Vector2.new(0.5, 0.5)
spinner.Position = UDim2.fromScale(0.5, 0.62)
spinner.Size = UDim2.fromOffset(28, 28)
spinner.BackgroundTransparency = 1
spinner.Rotation = 45
spinner.Parent = background
local spinnerStroke = Instance.new("UIStroke")
spinnerStroke.Color = Color3.fromRGB(232, 186, 98)
spinnerStroke.Thickness = 2
spinnerStroke.Parent = spinner

local uiScale = Instance.new("UIScale")
uiScale.Parent = gui
local function rescale()
	local viewport = workspace.CurrentCamera.ViewportSize
	uiScale.Scale = math.clamp(math.min(viewport.X / 1280, viewport.Y / 760), 0.62, 1.35)
end
rescale()

gui.Parent = player:WaitForChild("PlayerGui")

local spin = RunService.RenderStepped:Connect(function(dt: number)
	spinner.Rotation = (spinner.Rotation + dt * 120) % 360
end)

local tipIndex = 1
local tipThread = task.spawn(function()
	while true do
		task.wait(TIP_SECONDS)
		tipIndex = tipIndex % #tips + 1
		tip.Text = tips[tipIndex]
	end
end)

if not game:IsLoaded() then
	game.Loaded:Wait()
end
while workspace:GetAttribute("WorldReady") ~= true do
	task.wait(0.2)
end
-- le menu prévient quand il est prêt ; sécurité : on n'attend jamais plus de 20 s de plus
local menuDeadline = os.clock() + 20
while player:GetAttribute("MenuReady") ~= true and os.clock() < menuDeadline do
	task.wait(0.2)
end
local remaining = MIN_SECONDS - (os.clock() - started)
if remaining > 0 then
	task.wait(remaining)
end

task.cancel(tipThread)
local fade = TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
TweenService:Create(background, fade, { BackgroundTransparency = 1 }):Play()
for _, label in { title, status, tip } do
	TweenService:Create(label, fade, { TextTransparency = 1 }):Play()
end
TweenService:Create(spinnerStroke, fade, { Transparency = 1 }):Play()
task.wait(1)
spin:Disconnect()
gui:Destroy()
