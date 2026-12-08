--!strict
-- Petits messages temporaires en bas de l'écran.

local Players = game:GetService("Players")

local Ui = require(script.Parent.Parent.Lib.Ui)

local Toast = {}

local frame: Frame? = nil
local label: TextLabel? = nil
local token = 0

function Toast.init()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Toasts"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	gui.IgnoreGuiInset = true

	local box = Instance.new("Frame")
	box.Name = "Toast"
	box.AnchorPoint = Vector2.new(0.5, 1)
	box.Position = UDim2.fromScale(0.5, 0.9)
	box.Size = UDim2.fromOffset(560, 0)
	box.AutomaticSize = Enum.AutomaticSize.Y
	box.BackgroundColor3 = Ui.COLORS.panel
	box.BackgroundTransparency = 1
	box.Visible = false
	Ui.corner(box, 10)
	Ui.padding(box, 12)
	box.Parent = gui

	local text = Ui.label(box, "", Ui.BODY_FONT, 22)
	text.AutomaticSize = Enum.AutomaticSize.Y
	text.TextTransparency = 1
	Ui.autoScale(gui)

	frame = box
	label = text
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function Toast.show(message: string, seconds: number?)
	local box, text = frame, label
	if box == nil or text == nil then
		return
	end
	token += 1
	local myToken = token
	text.Text = message
	box.Visible = true
	Ui.tween(box, 0.25, { BackgroundTransparency = 0.2 })
	Ui.tween(text, 0.25, { TextTransparency = 0 })
	task.delay(seconds or 3, function()
		if token ~= myToken then
			return
		end
		Ui.tween(box, 0.4, { BackgroundTransparency = 1 })
		Ui.tween(text, 0.4, { TextTransparency = 1 })
		task.wait(0.45)
		if token == myToken then
			box.Visible = false
		end
	end)
end

function Toast.current(): string
	return if label then label.Text else ""
end

return Toast
