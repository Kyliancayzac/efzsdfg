--!strict
-- Petits outils d'interface : création d'éléments au style du jeu, animations.

local TweenService = game:GetService("TweenService")

local Ui = {}

Ui.COLORS = {
	text = Color3.fromRGB(242, 234, 220),
	muted = Color3.fromRGB(196, 186, 170),
	gold = Color3.fromRGB(232, 186, 98),
	goldDark = Color3.fromRGB(150, 96, 40),
	panel = Color3.fromRGB(22, 24, 32),
	panelLight = Color3.fromRGB(44, 46, 58),
	accent = Color3.fromRGB(206, 92, 52),
}

Ui.TITLE_FONT = Enum.Font.GrenzeGotisch
Ui.BODY_FONT = Enum.Font.Fondamento
Ui.UI_FONT = Enum.Font.GothamMedium

function Ui.tween(
	instance: Instance,
	seconds: number,
	goals: { [string]: any },
	style: Enum.EasingStyle?
): Tween
	local tween = TweenService:Create(
		instance,
		TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		goals
	)
	tween:Play()
	return tween
end

function Ui.corner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

function Ui.stroke(parent: Instance, color: Color3, thickness: number, transparency: number?)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency or 0
	stroke.Parent = parent
	return stroke
end

function Ui.padding(parent: Instance, pixels: number)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, pixels)
	padding.PaddingBottom = UDim.new(0, pixels)
	padding.PaddingLeft = UDim.new(0, pixels)
	padding.PaddingRight = UDim.new(0, pixels)
	padding.Parent = parent
end

function Ui.label(parent: Instance, text: string, font: Enum.Font, size: number, color: Color3?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Text = text
	label.Font = font
	label.TextSize = size
	label.TextColor3 = color or Ui.COLORS.text
	label.Size = UDim2.new(1, 0, 0, size + 6)
	label.TextWrapped = true
	label.Parent = parent
	return label
end

-- Bouton texte sobre ; renvoie le bouton.
function Ui.button(parent: Instance, name: string, text: string, size: number): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AutoButtonColor = false
	button.BackgroundColor3 = Ui.COLORS.panelLight
	button.BackgroundTransparency = 0.15
	button.Text = text
	button.Font = Ui.UI_FONT
	button.TextSize = size
	button.TextColor3 = Ui.COLORS.text
	button.Size = UDim2.fromOffset(size * 3, size + 18)
	Ui.corner(button, 8)
	button.Parent = parent
	return button
end

-- Échelle de l'interface selon la taille de l'écran (téléphone -> grand écran).
function Ui.autoScale(gui: Instance): UIScale
	local scale = Instance.new("UIScale")
	scale.Parent = gui
	local camera = workspace.CurrentCamera
	local function update()
		local viewport = camera.ViewportSize
		scale.Scale = math.clamp(math.min(viewport.X / 1280, viewport.Y / 760), 0.62, 1.35)
	end
	update()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	return scale
end

return Ui
