--!strict
-- La vie du village. Pour l'instant : les moutons qu'on peut caresser (ils sautent et bêlent).

local ServerScriptService = game:GetService("ServerScriptService")

local WorldBuilder =
	require(ServerScriptService:WaitForChild("Server"):WaitForChild("Systems"):WaitForChild("WorldBuilder"))

local HOP_HEIGHT = 2.2
local HOP_STEPS = 14
local COOLDOWN = 2.5

local VillageLife = {}

local busy: { [BasePart]: boolean } = {}

local function bubble(body: BasePart)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Baa"
	gui.Size = UDim2.fromOffset(120, 44)
	gui.StudsOffset = Vector3.new(0, 4.5, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.Text = "Bêêê !"
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.3
	label.Parent = gui
	gui.Parent = body
	task.delay(1.6, function()
		gui:Destroy()
	end)
end

local function hop(body: BasePart, prompt: ProximityPrompt)
	if busy[body] then
		return
	end
	busy[body] = true
	prompt.Enabled = false -- l'invite disparaît pendant que le mouton récupère
	local model = body.Parent
	local parts: { BasePart } = {}
	local origins: { CFrame } = {}
	if model then
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") then
				table.insert(parts, child)
				table.insert(origins, child.CFrame)
			end
		end
	end
	bubble(body)
	for step = 1, HOP_STEPS do
		local lift = math.sin(step / HOP_STEPS * math.pi) * HOP_HEIGHT
		for i, part in parts do
			part.CFrame = origins[i] + Vector3.new(0, lift, 0)
		end
		task.wait(1 / 30)
	end
	for i, part in parts do
		part.CFrame = origins[i]
	end
	task.wait(COOLDOWN)
	busy[body] = nil
	prompt.Enabled = true
end

local function setupSheep(body: BasePart)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pet"
	prompt.ObjectText = "Sheep"
	prompt:SetAttribute("ActionKey", "prompt.sheep.action")
	prompt:SetAttribute("ObjectKey", "prompt.sheep.object")
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
	prompt.Triggered:Connect(function()
		task.spawn(hop, body, prompt)
	end)
end

function VillageLife.start()
	local function setupAll()
		for _, body in WorldBuilder.getSheep() do
			setupSheep(body)
		end
	end
	if WorldBuilder.isReady() then
		setupAll()
	else
		WorldBuilder.Ready:Once(setupAll)
	end
end

return VillageLife
