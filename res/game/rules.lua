-- res/game/rules.lua -- the whole simulation. Pure Lua, deterministic, no engine
-- calls: the view and the tests drive exactly the same code.

local D = require("data")
local Rng = require("rng")
local MG = require("mapgen")
local R = {}

local T = D.TILE
local floor, sqrt, min, max, abs = math.floor, math.sqrt, math.min, math.max, math.abs
local cos, sin, atan = math.cos, math.sin, math.atan
local PI2 = math.pi * 2

local function dist(ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	return sqrt(dx * dx + dy * dy)
end

local function angdiff(a, b)
	local d = (a - b) % PI2
	if d > math.pi then d = d - PI2 end
	return d
end

local function floor_seed(sim, fi, salt)
	return (sim.seed * 131 + fi * 977 + salt) % 2147483000 + 1
end

local function blank_up()
	local up = {}
	for _, u in ipairs(D.UPGRADES) do up[u.id] = 0 end
	return up
end

-- --------------------------------------------------------------------------
-- derived stats
-- --------------------------------------------------------------------------
function R.cross_dmg(sim) return D.CROSS.dmg + sim.up.zeal end
function R.cross_times(sim)
	local rec = max(D.CROSS.quick_min, D.CROSS.recover - D.CROSS.quick_recover * sim.up.quick)
	return D.CROSS.windup, D.CROSS.active, rec
end
function R.swing_cd(sim)
	local w, a, r = R.cross_times(sim)
	return w + a + r
end
function R.max_bottles(sim) return D.WATER.max + sim.up.vessel end
function R.splash_r(sim) return D.WATER.radius + 14 * sim.up.reach end
function R.speed(sim) return D.PLAYER.speed * (1 + 0.12 * sim.up.sandals) end
function R.magnet(sim) return (sim.up.draw > 0) and D.SOUL.magnet_draw or D.SOUL.magnet end
function R.soul_value(sim) return 1 + ((sim.up.draw > 0) and 1 or 0) end

function R.toast(sim, text)
	sim.msg = text
	sim.msg_t = 2.4
end

-- --------------------------------------------------------------------------
-- geometry helpers
-- --------------------------------------------------------------------------
function R.is_solid(sim, tx, ty)
	if tx < 1 or ty < 1 or tx > sim.mapw or ty > sim.maph then return true end
	if sim.tiles[ty][tx] ~= 2 then return true end
	if sim.sealed[ty * 10000 + tx] then return true end
	return false
end

local function box_hits_solid(sim, x, y, hb)
	local tx1 = floor((x - hb) / T) + 1
	local tx2 = floor((x + hb - 0.001) / T) + 1
	local ty1 = floor((y - hb) / T) + 1
	local ty2 = floor((y + hb - 0.001) / T) + 1
	for ty = ty1, ty2 do
		for tx = tx1, tx2 do
			if R.is_solid(sim, tx, ty) then return true, tx, ty end
		end
	end
	return false
end
R.box_hits_solid = box_hits_solid

function R.move_box(sim, x, y, hb, dx, dy)
	if dx ~= 0 then
		local nx = x + dx
		local hit, tx = box_hits_solid(sim, nx, y, hb)
		if hit then
			if dx > 0 then nx = (tx - 1) * T - hb - 0.01 else nx = tx * T + hb + 0.01 end
			if box_hits_solid(sim, nx, y, hb) then nx = x end
		end
		x = nx
	end
	if dy ~= 0 then
		local ny = y + dy
		local hit, _, ty = box_hits_solid(sim, x, ny, hb)
		if hit then
			if dy > 0 then ny = (ty - 1) * T - hb - 0.01 else ny = ty * T + hb + 0.01 end
			if box_hits_solid(sim, x, ny, hb) then ny = y end
		end
		y = ny
	end
	return x, y
end

-- room whose interior (shrunk by inset px) contains the point
function R.room_at(sim, px, py, inset)
	inset = inset or 0
	for _, r in ipairs(sim.rooms) do
		local x1 = (r.x0 - 1) * T + inset
		local y1 = (r.y0 - 1) * T + inset
		local x2 = (r.x0 - 1 + r.w) * T - inset
		local y2 = (r.y0 - 1 + r.h) * T - inset
		if px >= x1 and px <= x2 and py >= y1 and py <= y2 then return r end
	end
	return nil
end

function R.room_tile_at(sim, r, px, py)
	local tx = floor(px / T) + 1
	local ty = floor(py / T) + 1
	if tx >= r.x0 and tx < r.x0 + r.w and ty >= r.y0 and ty < r.y0 + r.h then return tx, ty end
	return nil
end

-- --------------------------------------------------------------------------
-- fx
-- --------------------------------------------------------------------------
function R.burst(sim, x, y, n, color, speed)
	local rng = sim.rng
	for _ = 1, n do
		local a = rng:float() * PI2
		local sp = speed * (0.35 + 0.65 * rng:float())
		local life = 0.22 + 0.28 * rng:float()
		sim.fx[#sim.fx + 1] = {
			kind = "dot", x = x, y = y, vx = cos(a) * sp, vy = sin(a) * sp,
			t = 0, dur = life, color = color, size = 2 + 2.5 * rng:float(),
		}
	end
end

local function update_fx(sim, dt)
	local keep = {}
	for _, f in ipairs(sim.fx) do
		f.t = f.t + dt
		if f.kind == "dot" then
			f.x = f.x + f.vx * dt
			f.y = f.y + f.vy * dt
			f.vx = f.vx * math.exp(-4 * dt)
			f.vy = f.vy * math.exp(-4 * dt)
		end
		if f.t < f.dur then keep[#keep + 1] = f end
	end
	sim.fx = keep
end

-- --------------------------------------------------------------------------
-- enemies
-- --------------------------------------------------------------------------
local function spawn_enemy(sim, r, kind, x, y)
	local t = (kind == "ghoul") and D.GHOUL or D.SPIRIT
	return {
		kind = kind, x = x, y = y, hp = t.hp, max = t.hp, r = t.r,
		flash = 0, stun = 0, kx = 0, ky = 0, spawn_t = 0.45,
		phase = ((x * 0.013 + y * 0.017) % PI2), wob = 0, dead = false, room = r.i,
	}
end

function R.fill_wave(sim, r, fi, rng)
	local budget = D.FLOOR_BUDGET[fi] + ((r.type == "exit") and D.EXIT_EXTRA or 0)
	local ns
	if r.type == "exit" then
		ns = (fi == 1) and 1 or 2
	elseif fi == 1 then
		ns = rng:chance(0.55) and 1 or 0
	elseif fi == 2 then
		ns = rng:chance(0.6) and 2 or 1
	else
		ns = 2
	end
	local ng = max(1, budget - 2 * ns)
	local list = {}
	for _ = 1, ng do list[#list + 1] = "ghoul" end
	for _ = 1, ns do list[#list + 1] = "spirit" end
	rng:shuffle(list)
	r.wave = {}
	local sp = r.spawns
	for i, kind in ipairs(list) do
		local s = sp[((i - 1) % #sp) + 1]
		r.wave[i] = {kind = kind, x = s.x, y = s.y}
	end
end

function R.roll_offers(rng, up)
	local cand = {}
	for _, u in ipairs(D.UPGRADES) do
		if (up[u.id] or 0) < u.max then cand[#cand + 1] = u.id end
	end
	rng:shuffle(cand)
	local out = {}
	for k = 1, min(3, #cand) do out[k] = cand[k] end
	return out
end

function R.damage_enemy(sim, e, dmg, dx, dy)
	if e.dead or e.spawn_t > 0 then return end
	e.hp = e.hp - dmg
	e.flash = 0.12
	R.burst(sim, e.x, e.y, 5, (e.kind == "spirit") and D.C.lapisHi or D.C.red, 110)
	if e.hp <= 0 then R.kill_enemy(sim, e) end
end

function R.kill_enemy(sim, e)
	if e.dead then return end
	e.dead = true
	sim.stats.kills = sim.stats.kills + 1
	if e.kind == "spirit" then
		sim.stats.spirits = sim.stats.spirits + 1
		for i = 1, R.soul_value(sim) do
			sim.wisps[#sim.wisps + 1] = {x = e.x + (i - 1) * 8, y = e.y - (i - 1) * 5, age = 0}
		end
	else
		sim.stats.ghouls = sim.stats.ghouls + 1
		if sim.rng:chance(D.SOUL.ghoul_drop) then
			sim.wisps[#sim.wisps + 1] = {x = e.x, y = e.y, age = 0}
		end
	end
	R.burst(sim, e.x, e.y, 10, D.C.parch1, 150)
end

-- --------------------------------------------------------------------------
-- run / floor setup
-- --------------------------------------------------------------------------
function R.load_floor(sim, fi)
	sim.floor_idx = fi
	local fl = MG.generate(floor_seed(sim, fi, 11), fi, D.ROOM_COUNTS[fi])
	sim.floor = fl
	sim.rooms = fl.rooms
	sim.mapw, sim.maph = fl.w, fl.h
	sim.tiles = fl.tiles
	sim.enemies = {}
	sim.projectiles = {}
	sim.wisps = {}
	sim.puddles = {}
	sim.sealed = {}
	sim.fx = {}
	sim.current = fl.start
	sim.room = sim.rooms[fl.start]
	sim.msg = nil
	sim.msg_t = 0
	local rng = Rng.new(floor_seed(sim, fi, 23))
	for _, r in ipairs(sim.rooms) do
		r.spawned = false
		r.visited = false
		r.locked = false
		r.wave = {}
		if r.type == "start" then
			r.cleared = true
		elseif r.type == "font" then
			r.cleared = true
			r.font = r.font or {used = false}
			r.font.used = false
		elseif r.type == "angel" then
			r.cleared = true
			local aname = rng:pick(D.ANGEL_NAMES)
			local atitle = rng:pick(D.ANGEL_TITLES)
			local apal = D.ANGEL_PALETTES[rng:int(#D.ANGEL_PALETTES)]
			r.angel = {
				name = aname, title = atitle, palette = apal,
				offers = R.roll_offers(rng, sim.up),
				cost = D.ANGEL_COST[fi], sold = false,
				x = r.angel_pos.x, y = r.angel_pos.y,
			}
		elseif r.type == "exit" then
			r.cleared = false
		end
		if r.type == "combat" or r.type == "exit" then
			r.cleared = false
			R.fill_wave(sim, r, fi, rng)
		end
	end
	local sr = sim.rooms[fl.start]
	local pl = sim.player
	pl.x, pl.y = sr.center_x, sr.center_y
	pl.iframe = 0.5
	pl.swing = nil
	pl.swing_buf = 0
	pl.swing_cd = 0
	pl.throw_cd = 0
	sim.hitstop = 0
end

function R.make_sim(seed)
	seed = math.floor(abs(tonumber(seed) or 1)) % 2000000000 + 1
	local sim = {
		seed = seed,
		state = "title",
		time = 0,
		floor_idx = 1,
		up = blank_up(),
		souls = 0,
		stats = {kills = 0, ghouls = 0, spirits = 0, thrown = 0, bought = 0},
		fx = {},
		shake = 0,
		dry_flash = 0,
		hitstop = 0,
		angel_sel = 1,
		msg = nil,
		msg_t = 0,
		rng = Rng.new(seed * 53 + 19),
	}
	sim.sins = {}
	local srng = Rng.new(seed * 31 + 7)
	local pool = {}
	for i = 1, #D.SINS do pool[i] = i end
	srng:shuffle(pool)
	for i = 1, 3 do sim.sins[i] = D.SINS[pool[i]] end
	sim.hp = D.PLAYER.hp
	sim.max_hp = D.PLAYER.hp
	sim.bottles = D.WATER.max
	sim.baptism_used = false
	sim.player = {x = 0, y = 0, aim = 0, iframe = 0, swing = nil, swing_buf = 0, swing_cd = 0, throw_cd = 0}
	R.load_floor(sim, 1)
	return sim
end

function R.begin(sim)
	sim.state = "play"
	sim.player.iframe = 0.8
	R.toast(sim, "FLOOR " .. D.FLOOR_NUM[sim.floor_idx] .. " — " .. D.FLOOR_NAMES[sim.floor_idx])
	return sim
end

function R.enter_room(sim, r)
	sim.current = r.i
	sim.room = r
	if r.visited then return end
	r.visited = true
	if (r.type == "combat" or r.type == "exit") and not r.spawned then
		r.spawned = true
		if #r.wave > 0 then
			r.cleared = false
			r.locked = true
			for _, d in ipairs(r.doors) do sim.sealed[d.y * 10000 + d.x] = true end
			for _, w in ipairs(r.wave) do
				sim.enemies[#sim.enemies + 1] = spawn_enemy(sim, r, w.kind, w.x, w.y)
			end
		else
			r.cleared = true
		end
	end
end

-- --------------------------------------------------------------------------
-- player actions
-- --------------------------------------------------------------------------
function R.hurt_player(sim, dmg, sx, sy)
	local pl = sim.player
	if pl.iframe > 0 then return false end
	sim.hp = sim.hp - dmg
	pl.iframe = D.PLAYER.iframe
	sim.shake = 7
	R.burst(sim, pl.x, pl.y, 10, D.C.redHi, 140)
	if sx then
		local dx, dy = pl.x - sx, pl.y - sy
		local d = sqrt(dx * dx + dy * dy)
		if d > 0.01 then
			pl.x, pl.y = R.move_box(sim, pl.x, pl.y, D.PLAYER.r * 0.8, dx / d * 22, dy / d * 22)
		end
	end
	return true
end

function R.do_swing(sim, angle)
	local pl = sim.player
	local w, a, r = R.cross_times(sim)
	local half = math.rad(D.CROSS.arc) * 0.5
	-- light aim assist: snap to the nearest ghoul in a 30 degree cone within reach + margin
	local best, best_da = nil, math.rad(D.CROSS.assist_cone)
	for _, e in ipairs(sim.enemies) do
		if e.kind == "ghoul" and not e.dead and e.spawn_t <= 0 then
			local dx, dy = e.x - pl.x, e.y - pl.y
			local d = sqrt(dx * dx + dy * dy)
			if d <= D.CROSS.reach + e.r + D.CROSS.assist_margin then
				local da = abs(angdiff(atan(dy, dx), angle))
				if da <= best_da then
					best_da = da
					best = atan(dy, dx)
				end
			end
		end
	end
	if best then angle = best end
	pl.swing = {t = 0, w = w, a = a, r = r, dur = w + a + r, dir = angle, hit = {}, any = false}
	pl.swing_cd = w + a + r
	return true
end

-- advance the swing: raise (w), sweep (a) with a short lunge, then settle (r).
-- Damage is dealt while the crescent passes over a ghoul, once per swing per ghoul.
function R.update_swing(sim, dt)
	local pl = sim.player
	local sw = pl.swing
	if not sw then return end
	sw.t = sw.t + dt
	local t = sw.t
	if t >= sw.w and t < sw.w + sw.a then
		local prog = (t - sw.w) / sw.a
		local half = math.rad(D.CROSS.arc) * 0.5
		local lunge = D.CROSS.lunge / sw.a
		pl.x, pl.y = R.move_box(sim, pl.x, pl.y, D.PLAYER.r * 0.8,
			cos(sw.dir) * lunge * dt, sin(sw.dir) * lunge * dt)
		local reach = D.CROSS.reach
		local sweep_end = -half + math.rad(D.CROSS.arc) * prog + 0.12
		for _, e in ipairs(sim.enemies) do
			if e.kind == "ghoul" and not e.dead and e.spawn_t <= 0 and not sw.hit[e] then
				local dx, dy = e.x - pl.x, e.y - pl.y
				local d = sqrt(dx * dx + dy * dy)
				if d <= reach + e.r then
					local rel = angdiff(atan(dy, dx), sw.dir)
					if rel >= -half - 0.12 and rel <= sweep_end then
						sw.hit[e] = true
						local dd = (d > 0.01) and d or 1
						local kb = D.CROSS.kb * ((sim.up.weight > 0) and D.CROSS.weight_kb or 1)
						e.kx, e.ky = dx / dd * kb, dy / dd * kb
						e.stun = (sim.up.weight > 0) and D.CROSS.weight_stun or D.CROSS.stun
						R.damage_enemy(sim, e, R.cross_dmg(sim), dx, dy)
						sim.hitstop = max(sim.hitstop, D.CROSS.hitstop)
						sim.shake = max(sim.shake, 3.5)
						sim.fx[#sim.fx + 1] = {kind = "ring", x = e.x, y = e.y, r = 22, t = 0, dur = 0.12, color = D.C.goldHi}
						sw.any = true
					end
				end
			end
		end
	end
	if t >= sw.dur then pl.swing = nil end
end

function R.do_water(sim, tx, ty)
	local pl = sim.player
	if sim.bottles <= 0 then
		sim.dry_flash = 0.25
		return false
	end
	if pl.throw_cd > 0 then return false end
	sim.bottles = sim.bottles - 1
	pl.throw_cd = D.WATER.cd
	local dx, dy = tx - pl.x, ty - pl.y
	local d = sqrt(dx * dx + dy * dy)
	if d < 0.01 then d = 0.01 end
	local go = min(d, D.WATER.range)
	local ux, uy = dx / d, dy / d
	sim.projectiles[#sim.projectiles + 1] = {
		x = pl.x, y = pl.y, x0 = pl.x, y0 = pl.y,
		ex = pl.x + ux * go, ey = pl.y + uy * go,
		t = 0, dur = D.WATER.flight,
	}
	sim.stats.thrown = sim.stats.thrown + 1
	return true
end

function R.explode_water(sim, x, y)
	local rad = R.splash_r(sim)
	for _, e in ipairs(sim.enemies) do
		if not e.dead and e.spawn_t <= 0 and dist(x, y, e.x, e.y) <= rad + e.r then
			local dmg = (e.kind == "spirit") and D.WATER.dmg_spirit or D.WATER.dmg_ghoul
			R.damage_enemy(sim, e, dmg, e.x - x, e.y - y)
		end
	end
	sim.fx[#sim.fx + 1] = {kind = "ring", x = x, y = y, r = rad, t = 0, dur = 0.28, color = D.C.lapisHi}
	R.burst(sim, x, y, 14, D.C.lapisHi, 170)
	if sim.up.consecration > 0 then
		sim.puddles[#sim.puddles + 1] = {x = x, y = y, r = rad * 0.85, t = 2.5, tick = 0}
	end
	sim.shake = max(sim.shake, 2)
end

function R.update_projectiles(sim, dt)
	local keep = {}
	for _, p in ipairs(sim.projectiles) do
		p.t = p.t + dt
		local k = min(1, p.t / p.dur)
		p.x = p.x0 + (p.ex - p.x0) * k
		p.y = p.y0 + (p.ey - p.y0) * k
		if p.t >= p.dur then
			R.explode_water(sim, p.ex, p.ey)
		else
			local tx = floor(p.x / T) + 1
			local ty = floor(p.y / T) + 1
			if R.is_solid(sim, tx, ty) then
				R.explode_water(sim, p.x, p.y)
			else
				keep[#keep + 1] = p
			end
		end
	end
	sim.projectiles = keep
end

function R.update_puddles(sim, dt)
	local keep = {}
	for _, pd in ipairs(sim.puddles) do
		pd.t = pd.t - dt
		pd.tick = pd.tick + dt
		if pd.tick >= 0.5 then
			pd.tick = pd.tick - 0.5
			for _, e in ipairs(sim.enemies) do
				if not e.dead and e.spawn_t <= 0 and dist(pd.x, pd.y, e.x, e.y) <= pd.r + e.r then
					R.damage_enemy(sim, e, 1, e.x - pd.x, e.y - pd.y)
				end
			end
		end
		if pd.t > 0 then keep[#keep + 1] = pd end
	end
	sim.puddles = keep
end

function R.update_wisps(sim, dt)
	local pl = sim.player
	local keep = {}
	for _, w in ipairs(sim.wisps) do
		w.age = w.age + dt
		local dx, dy = pl.x - w.x, pl.y - w.y
		local d = sqrt(dx * dx + dy * dy)
		if d <= D.SOUL.pick then
			sim.souls = sim.souls + 1
			R.burst(sim, w.x, w.y, 3, D.C.goldHi, 70)
		else
			if d <= R.magnet(sim) and d > 0.01 then
				local step = min(d, D.SOUL.speed * dt)
				w.x = w.x + dx / d * step
				w.y = w.y + dy / d * step
			end
			keep[#keep + 1] = w
		end
	end
	sim.wisps = keep
end

local function update_enemies(sim, dt)
	local pl = sim.player
	local alive = {}
	for _, e in ipairs(sim.enemies) do
		if not e.dead then
			if e.flash > 0 then e.flash = max(0, e.flash - dt) end
			if e.spawn_t > 0 then e.spawn_t = e.spawn_t - dt end
			local dx, dy = pl.x - e.x, pl.y - e.y
			local d = sqrt(dx * dx + dy * dy)
			if d < 0.001 then d = 0.001 end
			local ux, uy = dx / d, dy / d
			if e.spawn_t <= 0 then
				if e.stun > 0 then e.stun = e.stun - dt end
				if e.kind == "ghoul" then
					if e.stun <= 0 then
						local sx, sy = 0, 0
						for _, o in ipairs(sim.enemies) do
							if o ~= e and not o.dead and o.kind == "ghoul" and o.spawn_t <= 0 then
								local ox, oy = e.x - o.x, e.y - o.y
								local od = sqrt(ox * ox + oy * oy)
								if od < 34 and od > 0.01 then
									sx = sx + ox / od * (34 - od) * 3
									sy = sy + oy / od * (34 - od) * 3
								end
							end
						end
						local sp = D.GHOUL.speed
						local vx = ux * sp + e.kx + sx
						local vy = uy * sp + e.ky + sy
						e.kx = e.kx * math.exp(-D.CROSS.kb_decay * dt)
						e.ky = e.ky * math.exp(-D.CROSS.kb_decay * dt)
						e.x, e.y = R.move_box(sim, e.x, e.y, e.r * 0.78, vx * dt, vy * dt)
					else
						e.x, e.y = R.move_box(sim, e.x, e.y, e.r * 0.78, e.kx * dt, e.ky * dt)
						e.kx = e.kx * math.exp(-D.CROSS.kb_decay * dt)
						e.ky = e.ky * math.exp(-D.CROSS.kb_decay * dt)
					end
				else
					-- spirit: hollow. Ignores tiles and bodies; bound to its room by rule.
					local sp = D.SPIRIT.speed
					e.wob = e.wob + dt
					local wob = sin(e.wob * D.SPIRIT.freq + e.phase) * D.SPIRIT.wobble
					local vx = ux * sp + (-uy) * wob + e.kx
					local vy = uy * sp + ux * wob + e.ky
					e.kx = e.kx * math.exp(-10 * dt)
					e.ky = e.ky * math.exp(-10 * dt)
					e.x = e.x + vx * dt
					e.y = e.y + vy * dt
					local r = sim.rooms[e.room] or sim.room
					if r then
						local x1 = (r.x0 - 1) * T + e.r
						local x2 = (r.x0 - 1 + r.w) * T - e.r
						local y1 = (r.y0 - 1) * T + e.r
						local y2 = (r.y0 - 1 + r.h) * T - e.r
						e.x = min(max(e.x, x1), x2)
						e.y = min(max(e.y, y1), y2)
					end
				end
				if pl.iframe <= 0 and dist(pl.x, pl.y, e.x, e.y) < (D.PLAYER.r + e.r - 2) then
					R.hurt_player(sim, 1, e.x, e.y)
				end
			end
			alive[#alive + 1] = e
		end
	end
	sim.enemies = alive

	local r = sim.room
	if r and not r.cleared then
		local any = false
		for _, e in ipairs(sim.enemies) do
			if not e.dead and e.room == r.i then any = true end
		end
		if not any then
			r.cleared = true
			if r.locked then
				r.locked = false
				for _, d in ipairs(r.doors) do sim.sealed[d.y * 10000 + d.x] = nil end
			end
			sim.shake = max(sim.shake, 2)
			R.burst(sim, pl.x, pl.y, 12, D.C.gold, 120)
		end
	end
end

function R.do_interact(sim)
	local pl = sim.player
	local r = sim.room
	if not r then return false end
	if r.type == "angel" and r.angel then
		if dist(pl.x, pl.y, r.angel.x, r.angel.y) <= D.ANGEL_REACH then
			sim.state = "angel"
			sim.angel_sel = 1
			return true
		end
	elseif r.type == "font" and r.font then
		if not r.font.used and dist(pl.x, pl.y, r.font.x, r.font.y) <= D.FONT_REACH then
			r.font.used = true
			sim.bottles = R.max_bottles(sim)
			R.burst(sim, r.font.x, r.font.y, 14, D.C.lapisHi, 130)
			R.toast(sim, "THE FONT FILLS YOUR BOTTLES")
			return true
		end
	elseif r.type == "exit" and r.gate then
		if r.cleared and dist(pl.x, pl.y, r.gate.x, r.gate.y) <= D.GATE_REACH then
			if sim.floor_idx >= 3 then
				sim.state = "win"
			else
				R.load_floor(sim, sim.floor_idx + 1)
				sim.current = sim.floor.start
				sim.room = sim.rooms[sim.floor.start]
				sim.player.iframe = 0.8
				R.toast(sim, "FLOOR " .. D.FLOOR_NUM[sim.floor_idx] .. " — " .. D.FLOOR_NAMES[sim.floor_idx])
			end
			return true
		end
	end
	return false
end

function R.prompt(sim)
	local pl = sim.player
	local r = sim.room
	if not r or sim.state ~= "play" then return nil end
	if r.type == "angel" and r.angel and dist(pl.x, pl.y, r.angel.x, r.angel.y) <= D.ANGEL_REACH then
		return "E — speak with " .. r.angel.name
	elseif r.type == "font" and r.font and not r.font.used and dist(pl.x, pl.y, r.font.x, r.font.y) <= D.FONT_REACH then
		return "E — drink from the font"
	elseif r.type == "exit" and r.gate and r.cleared and dist(pl.x, pl.y, r.gate.x, r.gate.y) <= D.GATE_REACH then
		if sim.floor_idx >= 3 then return "E — open the Sanctum gate" end
		return "E — descend"
	end
	return nil
end

function R.buy(sim, i)
	local r = sim.room
	if sim.state ~= "angel" or not r or not r.angel then return false end
	local a = r.angel
	if a.sold then return false end
	local id = a.offers[i]
	if not id then return false end
	local u = D.UP_BY_ID[id]
	if (sim.up[id] or 0) >= u.max then return false end
	if sim.souls < a.cost then
		sim.shake = 3
		return false
	end
	sim.souls = sim.souls - a.cost
	sim.up[id] = sim.up[id] + 1
	a.sold = true
	sim.stats.bought = sim.stats.bought + 1
	if id == "vessel" then
		sim.bottles = min(R.max_bottles(sim), sim.bottles + 1)
	end
	if id == "transfig" then
		sim.max_hp = sim.max_hp + 2
		sim.hp = min(sim.max_hp, sim.hp + 2)
	end
	sim.state = "play"
	return true
end

function R.close_angel(sim)
	if sim.state == "angel" then sim.state = "play" end
end

-- --------------------------------------------------------------------------
-- the tick
-- --------------------------------------------------------------------------
local function play_update(sim, dt, inp)
	local pl = sim.player
	if sim.hitstop > 0 then
		sim.hitstop = sim.hitstop - dt
		return
	end
	sim.time = sim.time + dt
	pl.iframe = max(0, pl.iframe - dt)
	pl.swing_cd = max(0, pl.swing_cd - dt)
	pl.throw_cd = max(0, pl.throw_cd - dt)
	pl.swing_buf = max(0, (pl.swing_buf or 0) - dt)
	sim.dry_flash = max(0, sim.dry_flash - dt)
	if sim.msg_t > 0 then
		sim.msg_t = max(0, sim.msg_t - dt)
		if sim.msg_t == 0 then sim.msg = nil end
	end
	sim.shake = sim.shake * math.exp(-8 * dt)
	if sim.shake < 0.1 then sim.shake = 0 end

	pl.aim = atan(inp.my - pl.y, inp.mx - pl.x)

	local mx, my = inp.move_x or 0, inp.move_y or 0
	local len = sqrt(mx * mx + my * my)
	if len > 0 then mx, my = mx / len, my / len end
	local sp = R.speed(sim)
	pl.x, pl.y = R.move_box(sim, pl.x, pl.y, D.PLAYER.r * 0.8, mx * sp * dt, my * sp * dt)

	local r = R.room_at(sim, pl.x, pl.y, 6)
	if r and r.i ~= sim.current then R.enter_room(sim, r) end

	-- buffer the swing: pressing (or holding) fills a 0.15 s window that fires as
	-- soon as the cross is ready, so the next swing starts the moment recovery ends
	if inp.cross or inp.cross_pressed then pl.swing_buf = D.CROSS.buffer end
	if pl.swing_buf > 0 and pl.swing_cd <= 0 and not pl.swing then
		pl.swing_buf = 0
		R.do_swing(sim, pl.aim)
	end
	if inp.water and pl.throw_cd <= 0 then R.do_water(sim, inp.mx, inp.my) end

	R.update_swing(sim, dt)
	update_enemies(sim, dt)
	R.update_projectiles(sim, dt)
	R.update_wisps(sim, dt)
	R.update_puddles(sim, dt)
	update_fx(sim, dt)

	if inp.interact then R.do_interact(sim) end

	if sim.hp <= 0 then
		if sim.up.baptism > 0 and not sim.baptism_used then
			sim.baptism_used = true
			sim.hp = 2
			pl.iframe = 1.6
			sim.shake = 8
			R.burst(sim, pl.x, pl.y, 18, D.C.goldHi, 170)
		else
			sim.state = "lose"
		end
	end
end

function R.update(sim, dt, inp)
	inp = inp or {}
	dt = min(dt or 0, 0.05)
	if sim.state == "play" then
		play_update(sim, dt, inp)
	elseif sim.state == "angel" then
		local a = sim.room and sim.room.angel
		local n = (a and #a.offers) or 0
		if n > 0 then
			if inp.sel_prev then sim.angel_sel = ((sim.angel_sel - 2) % n) + 1 end
			if inp.sel_next then sim.angel_sel = (sim.angel_sel % n) + 1 end
			if inp.confirm then R.buy(sim, sim.angel_sel) end
		end
		if inp.interact or inp.close then R.close_angel(sim) end
	end
end

-- --------------------------------------------------------------------------
-- test / screenshot helpers (not used by gameplay)
-- --------------------------------------------------------------------------
function R.place_in_room(sim, r)
	local pl = sim.player
	pl.x, pl.y = r.center_x, r.center_y
	sim.current = r.i
	sim.room = r
	if not r.visited then R.enter_room(sim, r) end
	return r
end

function R.debug_clear(sim)
	for _, e in ipairs(sim.enemies) do
		if not e.dead then
			e.hp = 0
			R.kill_enemy(sim, e)
		end
	end
	sim.enemies = {}
	if sim.state == "play" then R.update(sim, 1 / 60, {}) end
end

function R.debug_state(sim, name)
	if name == "title" then
		sim.state = "title"
		return sim
	end
	R.begin(sim)
	if name == "play" then
		local best
		for _, r in ipairs(sim.rooms) do
			if r.type == "combat" then
				if best == nil then best = r end
				if #r.wave >= 3 then best = r; break end
			end
		end
		if best then
			R.place_in_room(sim, best)
			sim.player.x = best.center_x - 64
			sim.player.y = best.center_y + 36
			sim.hp = 4
			if sim.enemies[1] then R.damage_enemy(sim, sim.enemies[1], 2, 0, 0) end
			sim.souls = 3
			sim.player.aim = -0.55
			R.update(sim, 1 / 60, {mx = sim.player.x + 100, my = sim.player.y - 60})
		end
	elseif name == "angel" then
		local ar = sim.rooms[sim.floor.angel]
		R.place_in_room(sim, ar)
		sim.souls = 6
		sim.player.x = ar.angel.x - 12
		sim.player.y = ar.angel.y + 74
		sim.state = "angel"
		sim.angel_sel = 1
	elseif name == "win" then
		sim.souls = 14
		sim.stats.bought = 3
		sim.stats.kills = 31
		sim.time = 612
		sim.state = "win"
	elseif name == "lose" then
		R.load_floor(sim, 2)
		sim.up.zeal = 1
		sim.souls = 5
		sim.stats.kills = 12
		sim.time = 187
		sim.state = "lose"
	end
	return sim
end

return R
