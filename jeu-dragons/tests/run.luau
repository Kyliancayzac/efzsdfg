--!strict
-- Tests de la logique pure (hors Roblox), lancés avec Lune :  lune run tests/run.luau
local ProfileSchema = require("../src/shared/Data/ProfileSchema")
local RateLimiter = require("../src/shared/Util/RateLimiter")
local Guard = require("../src/shared/Util/Guard")
local Noise = require("../src/shared/World/Noise")

local passed, failed = 0, 0

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print(`  ✔ {name}`)
	else
		failed += 1
		print(`  ✘ {name}\n      {err}`)
	end
end

local function expectEqual(actual: any, expected: any, what: string?)
	if actual ~= expected then
		error(`{what or "valeur"} : attendu {tostring(expected)}, obtenu {tostring(actual)}`, 2)
	end
end

print("ProfileSchema")
test("nouveau joueur -> profil par défaut", function()
	local p = ProfileSchema.load(nil, 1000)
	expectEqual(p.version, ProfileSchema.CURRENT_VERSION, "version")
	expectEqual(p.coins, 0, "coins")
	expectEqual(p.stats.firstJoin, 1000, "firstJoin")
	expectEqual(p.settings.graphics, "auto", "graphics")
end)
test("profils par défaut indépendants (pas de table partagée)", function()
	local a = ProfileSchema.new(1)
	local b = ProfileSchema.new(1)
	a.story.flags.x = true
	expectEqual(b.story.flags.x, nil, "flag partagé")
end)
test("ancien profil incomplet -> champs manquants ajoutés, valeurs gardées", function()
	local p = ProfileSchema.load({ version = 1, coins = 42, stats = { visits = 7 } }, 5)
	expectEqual(p.coins, 42, "coins conservés")
	expectEqual(p.stats.visits, 7, "visits conservées")
	expectEqual(p.stats.playTime, 0, "playTime ajouté")
	expectEqual(type(p.dragons), "table", "dragons ajouté")
end)
test("champ de mauvais type -> remplacé par la valeur par défaut", function()
	local p = ProfileSchema.load({ version = 1, coins = "beaucoup", settings = 3 }, 5)
	expectEqual(p.coins, 0, "coins")
	expectEqual(p.settings.music, 0.8, "settings")
end)
test("la donnée brute n'est pas modifiée", function()
	local raw = { version = 1, coins = 1 }
	ProfileSchema.load(raw, 5)
	expectEqual(raw.stats, nil, "raw modifiée")
end)
test("profil d'une version future -> erreur (pas de rétrogradation)", function()
	local ok = pcall(ProfileSchema.load, { version = ProfileSchema.CURRENT_VERSION + 1 }, 5)
	expectEqual(ok, false, "aurait dû échouer")
end)
test("donnée corrompue -> erreur (jamais de profil vide)", function()
	local ok = pcall(ProfileSchema.load, "n'importe quoi", 5)
	expectEqual(ok, false, "aurait dû échouer")
end)

print("RateLimiter")
test("rafale limitée à la capacité", function()
	local limiter = RateLimiter.new(3, 1)
	expectEqual(limiter:allow("p", 0), true)
	expectEqual(limiter:allow("p", 0), true)
	expectEqual(limiter:allow("p", 0), true)
	expectEqual(limiter:allow("p", 0), false, "4e message")
end)
test("recharge dans le temps, plafonnée", function()
	local limiter = RateLimiter.new(2, 1)
	limiter:allow("p", 0)
	limiter:allow("p", 0)
	expectEqual(limiter:allow("p", 0.5), false, "trop tôt")
	expectEqual(limiter:allow("p", 1.6), true, "après recharge")
	expectEqual(limiter:allow("p", 100), true)
	expectEqual(limiter:allow("p", 100), true)
	expectEqual(limiter:allow("p", 100), false, "plafond = capacité")
end)
test("clés indépendantes + forget", function()
	local limiter = RateLimiter.new(1, 0.01)
	expectEqual(limiter:allow("a", 0), true)
	expectEqual(limiter:allow("b", 0), true)
	expectEqual(limiter:allow("a", 0), false)
	limiter:forget("a")
	expectEqual(limiter:allow("a", 0), true, "après forget")
end)
test("horloge qui recule -> pas de jetons négatifs ni bonus", function()
	local limiter = RateLimiter.new(1, 1)
	limiter:allow("p", 10)
	expectEqual(limiter:allow("p", 5), false)
end)

print("Guard")
test("nombres", function()
	expectEqual(Guard.isFiniteNumber(1.5), true)
	expectEqual(Guard.isFiniteNumber(0 / 0), false, "NaN")
	expectEqual(Guard.isFiniteNumber(math.huge), false, "inf")
	expectEqual(Guard.isFiniteNumber("1"), false, "string")
	expectEqual(Guard.isNumberInRange(5, 0, 10), true)
	expectEqual(Guard.isNumberInRange(11, 0, 10), false)
	expectEqual(Guard.isInteger(3), true)
	expectEqual(Guard.isInteger(3.2), false)
end)
test("chaînes", function()
	expectEqual(Guard.isShortString("abc", 3), true)
	expectEqual(Guard.isShortString("abcd", 3), false)
	expectEqual(Guard.isShortString("\255\254", 10), false, "UTF-8 invalide")
	expectEqual(Guard.isOneOf("fr", { "fr", "en" }), true)
	expectEqual(Guard.isOneOf("de", { "fr", "en" }), false)
	expectEqual(Guard.isOneOf(1, { "fr" }), false)
end)

print("Noise (relief de l'île)")
test("même graine = même monde", function()
	local a, b = Noise.new(42), Noise.new(42)
	for i = 1, 50 do
		local x, y = i * 13.37, i * -7.1
		expectEqual(a.fbm(x, y, 4), b.fbm(x, y, 4), "fbm")
	end
end)
test("graines différentes = mondes différents", function()
	local a, b = Noise.new(1), Noise.new(2)
	local different = 0
	for i = 1, 20 do
		if a.sample(i * 3.3, i * 1.7) ~= b.sample(i * 3.3, i * 1.7) then
			different += 1
		end
	end
	assert(different > 10, "les deux graines donnent presque le même bruit")
end)
test("valeurs bornées et finies", function()
	local n = Noise.new(20261207)
	for i = 1, 2000 do
		local v = n.fbm(i * 0.731, i * -1.213, 5)
		assert(v == v and math.abs(v) <= 1.5, `valeur hors bornes : {v}`)
	end
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	error("des tests ont échoué")
end
