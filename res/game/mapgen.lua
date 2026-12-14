-- res/game/mapgen.lua -- seeded cathedral floor: cells, rooms, corridors, walls,
-- pillars, props and spawn tiles.  Pure Lua: no engine calls, deterministic.

local D = require("data")
local Rng = require("rng")
local MG = {}

local T = D.TILE
local DIRS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}

-- obstacle patterns, interior tile coords 1..w / 1..h
local function pattern_tiles(kind, w, h)
	local out = {}
	local function add(x, y) out[#out + 1] = {x = x, y = y} end
	if kind == "pillars" then
		add(3, 2); add(w - 2, 2); add(3, h - 1); add(w - 2, h - 1)
	elseif kind == "centre" then
		local px, py = math.floor(w / 2), math.floor(h / 2)
		add(px, py); add(px + 1, py); add(px, py + 1); add(px + 1, py + 1)
	elseif kind == "bars" then
		add(3, 2); add(4, 2); add(w - 3, 2); add(w - 2, 2)
		add(3, h - 1); add(4, h - 1); add(w - 3, h - 1); add(w - 2, h - 1)
	elseif kind == "cross" then
		local cy = math.floor(h / 2)
		for x = 3, w - 2 do add(x, cy) end
		local cx = math.floor(w / 2)
		for y = 2, h - 1 do add(cx, y) end
	elseif kind == "diagonal" then
		add(3, 2); add(4, 3); add(w - 2, h - 1); add(w - 3, h - 2)
	end
	return out
end

-- door-side tile names, interior-local coords
local function door_inside(r, d)
	local ix, iy
	if d.x < r.x0 then ix, iy = r.x0, d.y
	elseif d.x >= r.x0 + r.w then ix, iy = r.x0 + r.w - 1, d.y
	elseif d.y < r.y0 then ix, iy = d.x, r.y0
	else ix, iy = d.x, r.y0 + r.h - 1 end
	return ix - r.x0 + 1, iy - r.y0 + 1
end

-- obstacles must not seal any door off from the rest of the room
local function pattern_ok(r, obs)
	local total, reach = 0, 0
	local seen = {}
	for y = 1, r.h do
		for x = 1, r.w do
			if not obs[y * 100 + x] then total = total + 1 end
		end
	end
	local starts = {}
	for _, d in ipairs(r.doors) do
		local lx, ly = door_inside(r, d)
		if obs[ly * 100 + lx] then return false end
		starts[#starts + 1] = {x = lx, y = ly}
	end
	if #starts == 0 then return true end
	local q = {starts[1]}
	seen[starts[1].y * 100 + starts[1].x] = true
	reach = 1
	local head = 1
	while head <= #q do
		local c = q[head]; head = head + 1
		for _, d in ipairs(DIRS) do
			local nx, ny = c.x + d[1], c.y + d[2]
			local key = ny * 100 + nx
			if nx >= 1 and ny >= 1 and nx <= r.w and ny <= r.h and not obs[key] and not seen[key] then
				seen[key] = true
				reach = reach + 1
				q[#q + 1] = {x = nx, y = ny}
			end
		end
	end
	if reach ~= total then return false end
	for k = 2, #starts do
		if not seen[starts[k].y * 100 + starts[k].x] then return false end
	end
	return true
end

function MG.generate(seed, floor_idx, room_count)
	local rng = Rng.new(seed)
	local w, h = D.COLS * D.CELL_W, D.ROWS * D.CELL_H
	local tiles = {}
	for y = 1, h do
		local row = {}
		for x = 1, w do row[x] = 0 end
		tiles[y] = row
	end

	-- 1. cells by random growth
	local used, cells = {}, {}
	local sx, sy = rng:int(D.COLS), rng:int(D.ROWS)
	used[sy * 100 + sx] = true
	cells[1] = {x = sx, y = sy}
	while #cells < room_count do
		local cands = {}
		for _, c in ipairs(cells) do
			for _, d in ipairs(DIRS) do
				local nx, ny = c.x + d[1], c.y + d[2]
				if nx >= 1 and nx <= D.COLS and ny >= 1 and ny <= D.ROWS and not used[ny * 100 + nx] then
					cands[#cands + 1] = {x = nx, y = ny}
				end
			end
		end
		if #cands == 0 then break end
		local p = cands[rng:int(#cands)]
		used[p.y * 100 + p.x] = true
		cells[#cells + 1] = {x = p.x, y = p.y}
	end
	local n = #cells
	local by_cell = {}
	for i, c in ipairs(cells) do by_cell[c.y * 100 + c.x] = i end

	-- 2. edges: BFS tree + up to 2 loop edges
	local edges, has_edge = {}, {}
	local function add_edge(a, b)
		if has_edge[a * 100 + b] then return end
		has_edge[a * 100 + b] = true
		has_edge[b * 100 + a] = true
		edges[#edges + 1] = {a = a, b = b}
	end
	local visited = {[1] = true}
	local q = {1}
	local head = 1
	while head <= #q do
		local cur = q[head]; head = head + 1
		local c = cells[cur]
		local nb = {}
		for _, d in ipairs(DIRS) do
			local j = by_cell[(c.y + d[2]) * 100 + (c.x + d[1])]
			if j and not visited[j] then nb[#nb + 1] = j end
		end
		rng:shuffle(nb)
		for _, j in ipairs(nb) do
			if not visited[j] then
				visited[j] = true
				add_edge(cur, j)
				q[#q + 1] = j
			end
		end
	end
	local extra = {}
	for a = 1, n do
		local ca = cells[a]
		for _, d in ipairs({{1, 0}, {0, 1}}) do
			local b = by_cell[(ca.y + d[2]) * 100 + (ca.x + d[1])]
			if b and not has_edge[a * 100 + b] then extra[#extra + 1] = {a = a, b = b} end
		end
	end
	rng:shuffle(extra)
	for k = 1, math.min(2, #extra) do add_edge(extra[k].a, extra[k].b) end

	-- 3. room geometry, carve interiors
	local rooms = {}
	for i, c in ipairs(cells) do
		local rw = rng:pick(D.ROOM_W)
		local rh = rng:pick(D.ROOM_H)
		local x0 = (c.x - 1) * D.CELL_W + math.floor((D.CELL_W - rw) / 2) + 1
		local y0 = (c.y - 1) * D.CELL_H + math.floor((D.CELL_H - rh) / 2) + 1
		local r = {
			i = i, cx = c.x, cy = c.y, x0 = x0, y0 = y0, w = rw, h = rh,
			type = "combat", doors = {}, nb = {}, obs = {}, spawns = {},
			center_x = (x0 - 0.5 + rw / 2) * T,
			center_y = (y0 - 0.5 + rh / 2) * T,
		}
		rooms[i] = r
		for y = y0, y0 + rh - 1 do
			for x = x0, x0 + rw - 1 do tiles[y][x] = 2 end
		end
	end

	-- 4. corridors and door tiles
	for _, e in ipairs(edges) do
		local a, b = rooms[e.a], rooms[e.b]
		a.nb[#a.nb + 1] = b.i
		b.nb[#b.nb + 1] = a.i
		if a.cy == b.cy then
			local l, r = a, b
			if a.cx > b.cx then l, r = b, a end
			local y1 = (l.cy - 1) * D.CELL_H + D.CELL_H / 2
			local y2 = y1 + 1
			local x1, x2 = l.x0 + l.w, r.x0 - 1
			for x = x1, x2 do tiles[y1][x] = 2; tiles[y2][x] = 2 end
			l.doors[#l.doors + 1] = {x = x1, y = y1}
			l.doors[#l.doors + 1] = {x = x1, y = y2}
			r.doors[#r.doors + 1] = {x = x2, y = y1}
			r.doors[#r.doors + 1] = {x = x2, y = y2}
		else
			local t, btm = a, b
			if a.cy > b.cy then t, btm = b, a end
			local x1 = (t.cx - 1) * D.CELL_W + D.CELL_W / 2
			local x2 = x1 + 1
			local y1, y2 = t.y0 + t.h, btm.y0 - 1
			for y = y1, y2 do tiles[y][x1] = 2; tiles[y][x2] = 2 end
			t.doors[#t.doors + 1] = {x = x1, y = y1}
			t.doors[#t.doors + 1] = {x = x2, y = y1}
			btm.doors[#btm.doors + 1] = {x = x1, y = y2}
			btm.doors[#btm.doors + 1] = {x = x2, y = y2}
		end
	end

	-- 5. wall ring around every floor tile
	for y = 1, h do
		local row = tiles[y]
		for x = 1, w do
			if row[x] ~= 2 then
				local near = false
				for dy = -1, 1 do
					local ry = tiles[y + dy]
					if ry then
						for dx = -1, 1 do
							if ry[x + dx] == 2 then near = true end
						end
					end
				end
				if near then row[x] = 1 end
			end
		end
	end

	-- 6. room graph distances -> special rooms
	local dist = {[1] = 0}
	local bq = {1}
	local bh = 1
	while bh <= #bq do
		local cur = bq[bh]; bh = bh + 1
		for _, nb in ipairs(rooms[cur].nb) do
			if dist[nb] == nil then
				dist[nb] = dist[cur] + 1
				bq[#bq + 1] = nb
			end
		end
	end
	local exit_i, best = 2, -1
	for i = 1, n do
		if (dist[i] or -1) > best and i ~= 1 then best = dist[i] or -1; exit_i = i end
	end
	rooms[1].type = "start"
	rooms[exit_i].type = "exit"
	local function pick_room(min_dist)
		local cand = {}
		for i = 1, n do
			if rooms[i].type == "combat" and (dist[i] or 0) >= min_dist then cand[#cand + 1] = i end
		end
		if #cand == 0 then
			for i = 1, n do
				if rooms[i].type == "combat" then cand[#cand + 1] = i end
			end
		end
		if #cand == 0 then return nil end
		return cand[rng:int(#cand)]
	end
	local angel_i = pick_room(2)
	if angel_i then rooms[angel_i].type = "angel" end
	local fonts = {}
	for _ = 1, 2 do
		local fi = pick_room(0)
		if fi then rooms[fi].type = "font"; fonts[#fonts + 1] = fi end
	end

	-- 7. props, obstacles, spawns
	local wall_kinds = {
		{"none", "pillars", "bars"},
		{"none", "pillars", "centre", "bars", "cross"},
		{"none", "pillars", "centre", "bars", "cross", "diagonal"},
	}
	for i = 1, n do
		local r = rooms[i]
		local res = {}
		local function reserve(lx, ly)
			res[(r.y0 + ly - 1) * 1000 + (r.x0 + lx - 1)] = true
		end
		local cx1, cy1 = math.floor(r.w / 2), math.floor(r.h / 2)
		if r.type == "font" then
			reserve(3, r.h - 2)
			r.font = {used = false, x = (r.x0 + 2 - 0.5) * T, y = (r.y0 + r.h - 3 - 0.5) * T}
		elseif r.type == "angel" then
			for dx = 0, 1 do for dy = 0, 1 do reserve(cx1 + dx, cy1 + dy) end end
			r.angel_pos = {x = r.center_x, y = r.center_y - 4}
		elseif r.type == "exit" then
			reserve(cx1, 1); reserve(cx1 + 1, 1)
			r.gate = {x = r.center_x, y = (r.y0 - 0.5 + 0.95) * T}
		elseif r.type == "start" then
			for dx = 0, 1 do for dy = 0, 1 do reserve(cx1 + dx, cy1 + dy) end end
		end

		local obs = nil
		if r.type == "combat" or r.type == "exit" then
			local kinds = wall_kinds[floor_idx] or wall_kinds[1]
			local chosen = kinds[rng:int(#kinds)]
			if chosen ~= "none" then
				local set = {}
				for _, p in ipairs(pattern_tiles(chosen, r.w, r.h)) do
					if p.x >= 2 and p.x <= r.w - 1 and p.y >= 2 and p.y <= r.h - 1 then
						local ax, ay = r.x0 + p.x - 1, r.y0 + p.y - 1
						if not res[ay * 1000 + ax] then set[p.y * 100 + p.x] = {x = p.x, y = p.y} end
					end
				end
				if pattern_ok(r, set) then obs = set end
			end
		end
		if obs then
			for _, p in pairs(obs) do
				local ax, ay = r.x0 + p.x - 1, r.y0 + p.y - 1
				tiles[ay][ax] = 1
				r.obs[#r.obs + 1] = {x = ax, y = ay}
			end
		end

		-- spawn tiles: BFS over free interior tiles starting at the door-inside tiles
		local distf, fq = {}, {}
		for _, d in ipairs(r.doors) do
			local lx, ly = door_inside(r, d)
			local key = ly * 100 + lx
			if not distf[key] then
				distf[key] = 0
				fq[#fq + 1] = {x = lx, y = ly}
			end
		end
		local fh = 1
		while fh <= #fq do
			local c = fq[fh]; fh = fh + 1
			local dc = distf[c.y * 100 + c.x]
			for _, d in ipairs(DIRS) do
				local nx, ny = c.x + d[1], c.y + d[2]
				local key = ny * 100 + nx
				if nx >= 1 and ny >= 1 and nx <= r.w and ny <= r.h and distf[key] == nil then
					local ax, ay = r.x0 + nx - 1, r.y0 + ny - 1
					if tiles[ay][ax] == 2 then
						distf[key] = dc + 1
						fq[#fq + 1] = {x = nx, y = ny}
					end
				end
			end
		end
		local function collect(mind)
			local out = {}
			for ly = 1, r.h do
				for lx = 1, r.w do
					local key = ly * 100 + lx
					local dc = distf[key]
					if dc and dc >= mind then
						local ax, ay = r.x0 + lx - 1, r.y0 + ly - 1
						if not res[ay * 1000 + ax] then
							out[#out + 1] = {x = (ax - 0.5) * T, y = (ay - 0.5) * T}
						end
					end
				end
			end
			return out
		end
		local cand = collect(3)
		if #cand < 2 then cand = collect(2) end
		if #cand < 2 then cand = collect(1) end
		if #cand < 2 then
			cand = {}
			for ly = 1, r.h do
				for lx = 1, r.w do
					local ax, ay = r.x0 + lx - 1, r.y0 + ly - 1
					if tiles[ay][ax] == 2 then
						cand[#cand + 1] = {x = (ax - 0.5) * T, y = (ay - 0.5) * T}
					end
				end
			end
		end
		rng:shuffle(cand)
		for k = 1, math.min(8, #cand) do r.spawns[k] = cand[k] end
	end

	return {
		w = w, h = h, tiles = tiles, rooms = rooms, start = 1, exit = exit_i,
		angel = angel_i, fonts = fonts, edges = edges, dist = dist,
	}
end

-- flood-fill floor tiles from a start tile; returns the set and count
function MG.flood(floor, tx, ty)
	local seen, count = {}, 0
	local q = {{x = tx, y = ty}}
	seen[ty * 10000 + tx] = true
	local head = 1
	while head <= #q do
		local c = q[head]; head = head + 1
		count = count + 1
		for _, d in ipairs(DIRS) do
			local nx, ny = c.x + d[1], c.y + d[2]
			local row = floor.tiles[ny]
			if row and row[nx] == 2 and not seen[ny * 10000 + nx] then
				seen[ny * 10000 + nx] = true
				q[#q + 1] = {x = nx, y = ny}
			end
		end
	end
	return seen, count
end

MG.door_inside = door_inside

return MG
