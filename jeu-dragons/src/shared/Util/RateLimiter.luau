--!strict
-- Limiteur de fréquence « seau à jetons », un seau par clé (en général un Player).
-- Module PUR : l'appelant fournit l'heure (os.clock()), donc testable hors Roblox.

export type RateLimiter = {
	allow: (self: RateLimiter, key: any, now: number) -> boolean,
	forget: (self: RateLimiter, key: any) -> (),
}

type Bucket = { tokens: number, last: number }

local RateLimiter = {}

function RateLimiter.new(capacity: number, refillPerSecond: number): RateLimiter
	assert(capacity >= 1, "RateLimiter: capacity doit être >= 1")
	assert(refillPerSecond > 0, "RateLimiter: refillPerSecond doit être > 0")

	local buckets: { [any]: Bucket } = {}

	local limiter: RateLimiter = {
		allow = function(_self: RateLimiter, key: any, now: number): boolean
			local bucket = buckets[key]
			if bucket == nil then
				bucket = { tokens = capacity, last = now }
				buckets[key] = bucket
			end
			local elapsed = math.max(0, now - bucket.last)
			bucket.tokens = math.min(capacity, bucket.tokens + elapsed * refillPerSecond)
			bucket.last = now
			if bucket.tokens >= 1 then
				bucket.tokens -= 1
				return true
			end
			return false
		end,
		forget = function(_self: RateLimiter, key: any)
			buckets[key] = nil
		end,
	}
	return limiter
end

return RateLimiter
