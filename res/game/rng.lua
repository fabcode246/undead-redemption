-- res/game/rng.lua -- seeded Park-Miller PRNG. No math.random anywhere in the sim.

local Rng = {}
Rng.__index = Rng

function Rng.new(seed)
	local s = math.floor(math.abs(tonumber(seed) or 1)) % 2147483646 + 1
	return setmetatable({s = s}, Rng)
end

function Rng:next()
	self.s = (self.s * 48271) % 2147483647
	return self.s
end

function Rng:float()
	return (self:next() - 1) / 2147483646
end

-- inclusive range; one argument means 1..n
function Rng:int(lo, hi)
	if hi == nil then hi = lo; lo = 1 end
	return lo + math.floor(self:float() * (hi - lo + 1))
end

function Rng:chance(p)
	return self:float() < p
end

function Rng:pick(t)
	return t[self:int(#t)]
end

function Rng:shuffle(t)
	for i = #t, 2, -1 do
		local j = self:int(i)
		t[i], t[j] = t[j], t[i]
	end
	return t
end

return Rng
