--!strict
-- POINT D'ENTRÉE CLIENT (le seul LocalScript du jeu).
-- Même démarrage en 2 étapes que le serveur, avec des « Controllers ».

type Controller = {
	init: (() -> ())?,
	start: (() -> ())?,
}

local controllersFolder = script:WaitForChild("Controllers")
local controllers: { [string]: Controller } = {}

for _, child in controllersFolder:GetChildren() do
	if child:IsA("ModuleScript") then
		controllers[child.Name] = require(child) :: any
	end
end

for name, controller in controllers do
	if controller.init then
		local ok, err = pcall(controller.init)
		if not ok then
			warn(`[Client] init de {name} a échoué : {err}`)
		end
	end
end

for _, controller in controllers do
	if controller.start then
		task.spawn(controller.start)
	end
end

print("[Client] démarré")
