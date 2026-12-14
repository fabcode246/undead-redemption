-- res/game/mapgen.lua -- dead-cells branch: seeded side-view biome.
-- Tiles: 0 empty, 1 solid, 3 one-way platform.  Pure Lua, deterministic.

local D = require("data")
local Rng = require("rng")
local MG = {}

local T = D.TILE
local H = D.SIDE.ROWS          -- 13 rows = 728 px (one screen tall)
local GY = D.SIDE.GROUND_ROW   -- first ground row (1-based), top surface at (GY-1)*T

function MG.ground_y()
	return (GY - 1) * T
end

function MG.ground_feet()
	return (GY - 1) * T
end

function MG.generate(seed, floor_idx)
	local rng = Rng.new(seed)
	local W = D.SIDE.WIDTHS[floor_idx] or D.SIDE.WIDTHS[1]
	local tiles = {}
	for y = 1, H do
		local row = {}
		for x = 1, W do row[x] = 0 end
		tiles[y] = row
	end
	local gfeet = MG.ground_feet()

	-- ground slab + side walls
	for x = 1, W do
		for y = GY, H do tiles[y][x] = 1 end
	end
	for y = 1, H do tiles[y][1] = 1; tiles[y][W] = 1 end

	local arena_x0 = W - 19
	local arena_x1 = W - 1

	-- pits (2 tiles wide, never near the start or inside the arena)
	local x = 12
	while x < arena_x0 - 8 do
		if rng:chance(0.55) then
			for k = 0, 1 do
				for y = GY, H do tiles[y][x + k] = 0 end
			end
			x = x + 2 + rng:int(10, 16)
		else
			x = x + rng:int(7, 11)
		end
	end

	-- one-way platform beats
	local platforms_ok = function(sx, len, row)
		for k = 0, len - 1 do
			local tx = sx + k
			if tx >= 3 and tx < arena_x0 - 2 and tiles[row] and tiles[row][tx] == 0 then
				tiles[row][tx] = 3
			end
		end
	end
	local px = 8
	while px < arena_x0 - 12 do
		local beat = rng:float()
		if beat < 0.30 then
			-- nothing, let the ground breathe
		elseif beat < 0.56 then
			platforms_ok(px, rng:int(4, 7), 9)
		elseif beat < 0.80 then
			local len = rng:int(4, 5)
			platforms_ok(px, len, 9)
			platforms_ok(px + len + rng:int(1, 2), rng:int(3, 4), 7)
		else
			platforms_ok(px, 4, 9)
			platforms_ok(px + 1, 4, 7)
			platforms_ok(px + 2, 3, 5)
		end
		px = px + rng:int(8, 12)
	end

	-- validate reachability: row 9 needs ground within 3 tiles; row 7 needs a
	-- row 9 tile within 3; row 5 needs a row 7 tile within 3.
	local function near_row(tx, row, rad)
		for k = -rad, rad do
			local x2 = tx + k
			if x2 >= 1 and x2 <= W and tiles[row][x2] == 3 then return true end
		end
		return false
	end
	local function near_ground(tx, rad)
		for k = -rad, rad do
			local x2 = tx + k
			if x2 >= 1 and x2 <= W and tiles[GY][x2] == 1 then return true end
		end
		return false
	end
	for _, row in ipairs({9, 7, 5}) do
		for x2 = 1, W do
			if tiles[row][x2] == 3 then
				local ok
				if row == 9 then ok = near_ground(x2, 3)
				elseif row == 7 then ok = near_row(x2, 9, 3)
				else ok = near_row(x2, 7, 3) end
				if not ok then tiles[row][x2] = 0 end
			end
		end
	end

	-- make sure the arena ground is continuous (pits were kept out anyway)
	for x2 = arena_x0 - 2, W do
		for y = GY, H do tiles[y][x2] = 1 end
	end

	local function ground_col(x2)
		return x2 >= 1 and x2 <= W and tiles[GY][x2] == 1
	end
	local function find_ground(xt, minx, maxx)
		for d = 0, 30 do
			for _, x2 in ipairs({xt - d, xt + d}) do
				if x2 >= minx and x2 <= maxx and ground_col(x2) and ground_col(x2 - 1) and ground_col(x2 + 1) then
					return x2
				end
			end
		end
		return xt
	end

	local start_tx = 4
	local font1_tx = find_ground(math.floor(W * 0.30), 12, arena_x0 - 8)
	local angel_tx = find_ground(math.floor(W * 0.47), 16, arena_x0 - 10)
	local font2_tx = find_ground(math.floor(W * 0.66), 16, arena_x0 - 8)
	local exit_tx = W - 5

	-- ghouls on the ground: a per-biome mix of olive ghouls, purple tanks and pale runners
	local spirit_n = D.SIDE.SPIRITS[floor_idx] or D.SIDE.SPIRITS[1]
	local mix = D.SIDE.GHOUL_MIX[floor_idx] or D.SIDE.GHOUL_MIX[1]
	local variants = {}
	for _, name in ipairs({"ghoul", "runner", "tank"}) do
		for _ = 1, (mix[name] or 0) do variants[#variants + 1] = name end
	end
	rng:shuffle(variants)
	local ghoul_n = #variants
	local cand = {}
	for x2 = 10, arena_x0 - 4 do
		if ground_col(x2) and ground_col(x2 + 1) and ground_col(x2 - 1) then cand[#cand + 1] = x2 end
	end
	rng:shuffle(cand)
	local used = {}
	local function allowed(x2)
		if math.abs(x2 - start_tx) < 12 then return false end
		if math.abs(x2 - font1_tx) < 5 or math.abs(x2 - font2_tx) < 5 or math.abs(x2 - angel_tx) < 8 then return false end
		for _, u in ipairs(used) do
			if math.abs(u - x2) < 4 then return false end
		end
		return true
	end
	local ghoul_spawns = {}
	local vi = 0
	for _, x2 in ipairs(cand) do
		if #ghoul_spawns >= ghoul_n then break end
		if allowed(x2) then
			used[#used + 1] = x2
			vi = vi + 1
			local variant = variants[vi]
			ghoul_spawns[#ghoul_spawns + 1] = {
				kind = "ghoul", variant = variant,
				x = (x2 - 0.5) * T, y = gfeet - D.GHOUL_KINDS[variant].r,
			}
		end
	end

	-- spirits in the air
	local spirit_spawns = {}
	for _ = 1, spirit_n do
		local tx = rng:int(14, arena_x0 - 4)
		local row = rng:int(4, 9)
		spirit_spawns[#spirit_spawns + 1] = {kind = "spirit", x = (tx - 0.5) * T, y = (row - 0.5) * T}
	end

	-- exit arena wave (spawned when the player crosses arena.trigger_x)
	local arena_wave = {}
	local gvariants = D.SIDE.ARENA_GHOULS[floor_idx] or D.SIDE.ARENA_GHOULS[1]
	for i, variant in ipairs(gvariants) do
		local tx = W - 10 + (i - 1) * 3
		arena_wave[#arena_wave + 1] = {
			kind = "ghoul", variant = variant,
			x = (tx - 0.5) * T, y = gfeet - D.GHOUL_KINDS[variant].r,
		}
	end
	local scount = (floor_idx == 1) and 1 or 2
	for i = 1, scount do
		local tx = W - 15 + i * 2
		arena_wave[#arena_wave + 1] = {kind = "spirit", x = (tx - 0.5) * T, y = (6 - (i - 1)) * T}
	end

	return {
		w = W, h = H, tiles = tiles, ground_y = gfeet,
		ground_row = GY,
		start = {x = (start_tx - 0.5) * T, y = gfeet},
		fonts = {
			{x = (font1_tx - 0.5) * T, y = gfeet},
			{x = (font2_tx - 0.5) * T, y = gfeet},
		},
		angel = {x = (angel_tx - 0.5) * T, y = gfeet},
		exit = {x = (exit_tx - 0.5) * T, y = gfeet},
		arena = {
			x0 = arena_x0, x1 = arena_x1,
			trigger_x = (arena_x0 - 0.5) * T,
			seal_tx = arena_x0 - 1,
		},
		ghoul_spawns = ghoul_spawns,
		spirit_spawns = spirit_spawns,
		arena_wave = arena_wave,
	}
end

return MG
