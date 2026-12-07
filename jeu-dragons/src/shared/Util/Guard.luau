--!strict
-- Vérifications de type pour TOUT ce qui arrive du client. Le client peut envoyer
-- n'importe quoi (NaN, inf, tables piégées, chaînes géantes) : on vérifie avant d'utiliser.

local Guard = {}

function Guard.isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function Guard.isNumberInRange(value: any, min: number, max: number): boolean
	return Guard.isFiniteNumber(value) and value >= min and value <= max
end

function Guard.isInteger(value: any): boolean
	return Guard.isFiniteNumber(value) and math.floor(value) == value
end

function Guard.isShortString(value: any, maxLength: number): boolean
	return type(value) == "string" and #value <= maxLength and utf8.len(value) ~= nil
end

function Guard.isOneOf(value: any, options: { string }): boolean
	return type(value) == "string" and table.find(options, value) ~= nil
end

function Guard.isFiniteVector3(value: any): boolean
	return typeof(value) == "Vector3"
		and Guard.isFiniteNumber(value.X)
		and Guard.isFiniteNumber(value.Y)
		and Guard.isFiniteNumber(value.Z)
end

return Guard
