--!strict
-- POINT D'ENTRÉE SERVEUR (le seul Script serveur du jeu).
-- Démarrage en 2 étapes : init() de TOUS les systèmes (branchements, sans attente),
-- puis start() de tous (boucles, chargements). Tout le reste est en ModuleScripts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

type System = {
	init: (() -> ())?,
	start: (() -> ())?,
}

-- Les remotes doivent exister avant que les systèmes s'y branchent.
Net.setupServer()

local systemsFolder = script:WaitForChild("Systems")
local systems: { [string]: System } = {}

for _, child in systemsFolder:GetChildren() do
	if child:IsA("ModuleScript") then
		systems[child.Name] = require(child) :: any
	end
end

for name, system in systems do
	if system.init then
		local ok, err = pcall(system.init)
		if not ok then
			warn(`[Server] init de {name} a échoué : {err}`)
		end
	end
end

for _, system in systems do
	if system.start then
		task.spawn(system.start)
	end
end

print("[Server] démarré")
