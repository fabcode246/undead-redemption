-- res/game/rules.lua -- dead-cells branch: the whole side-view simulation.
-- Pure Lua, deterministic, no engine calls.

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
function R.max_bottles(sim) return D.WATER.max + sim.up.vessel end
function R.splash_r(sim) return D.WATER.radius + 14 * sim.up.reach end
function R.speed(sim) return D.SIDE.speed * (1 + 0.12 * sim.up.sandals) end
function R.magnet(sim) return (sim.up.draw > 0) and D.SOUL.magnet_draw or D.SOUL.magnet end
function R.soul_value(sim) return 1 + ((sim.up.draw > 0) and 1 or 0) end
function R.swing_recover(sim, def)
	return max(D.CROSS.quick_min, def.r - D.CROSS.quick_recover * sim.up.quick)
end

function R.toast(sim, text)
	sim.msg = text
	sim.msg_t = 2.4
end

-- --------------------------------------------------------------------------
-- tiles, collision
-- --------------------------------------------------------------------------
-- tile codes: 0 empty, 1 solid, 3 one-way platform
function R.tile_at(sim, tx, ty)
	if tx < 1 or tx > sim.w then return 1 end
	if ty < 1 or ty > sim.h then return 0 end
	local t = sim.tiles[ty][tx]
	if t ~= 1 and sim.arena and sim.arena.sealed and tx == sim.arena.seal_tx then return 1 end
	return t
end

local function support_at(sim, px, py)
	local tx = floor(px / T) + 1
	local ty = floor(py / T) + 1
	local t = R.tile_at(sim, tx, ty)
	return t == 1 or t == 3
end

function R.ground_ahead(sim, e, face)
	local feet = e.y + e.r
	return support_at(sim, e.x + face * (e.r + 8), feet + 6)
end

-- moves an AABB (centre x,y, half extents hw,hh) by (dx,dy).
-- solid tiles block every direction; one-way platforms (3) only catch a fall
-- from above, unless drop_through is set.
function R.move_aabb(sim, x, y, hw, hh, dx, dy, drop_through)
	local hit_x, hit_y = false, false
	if dx ~= 0 then
		local nx = x + dx
		local tx1 = floor((nx - hw) / T) + 1
		local tx2 = floor((nx + hw - 0.001) / T) + 1
		local ty1 = floor((y - hh) / T) + 1
		local ty2 = floor((y + hh - 0.001) / T) + 1
		for ty = ty1, ty2 do
			for tx = tx1, tx2 do
				if R.tile_at(sim, tx, ty) == 1 then
					if dx > 0 then nx = (tx - 1) * T - hw - 0.001 else nx = tx * T + hw + 0.001 end
					hit_x = true
				end
			end
		end
		x = nx
	end
	local on_ground = false
	if dy ~= 0 then
		local ny = y + dy
		local prev_bottom = y + hh
		local tx1 = floor((x - hw) / T) + 1
		local tx2 = floor((x + hw - 0.001) / T) + 1
		local ty1 = floor((ny - hh) / T) + 1
		local ty2 = floor((ny + hh - 0.001) / T) + 1
		for ty = ty1, ty2 do
			for tx = tx1, tx2 do
				local t = R.tile_at(sim, tx, ty)
				if t == 1 then
					if dy > 0 then
						ny = (ty - 1) * T - hh - 0.001
						on_ground = true
					else
						ny = ty * T + hh + 0.001
					end
					hit_y = true
				elseif t == 3 and dy > 0 and not drop_through then
					local top = (ty - 1) * T
					if prev_bottom <= top + 0.5 and ny + hh > top then
						ny = top - hh - 0.0005
						on_ground = true
						hit_y = true
					end
				end
			end
		end
		y = ny
	end
	return x, y, on_ground, hit_x, hit_y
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
			kind = "dot", x = x, y = y, vx = cos(a) * sp, vy = sin(a) * sp - 40,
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
local function spawn_enemy(sim, kind, x, y, variant)
	local t, vname
	if kind == "ghoul" then
		vname = (variant and D.GHOUL_KINDS[variant]) and variant or "ghoul"
		t = D.GHOUL_KINDS[vname]
	else
		t = D.SPIRIT
	end
	local e = {
		kind = kind, variant = vname, def = t, x = x, y = y, hp = t.hp, max = t.hp, r = t.r,
		flash = 0, stun = 0, kx = 0, ky = 0, spawn_t = 0.45, dead = false,
		phase = ((x * 0.013 + y * 0.017) % PI2), wob = 0, arena = false,
	}
	if kind == "ghoul" then
		e.vx, e.vy = 0, 0
		e.face = -1
		e.state = "patrol"
		e.state_t = 0
		e.cool = 0
		e.anchor_x = x
		e.on_ground = true
	else
		e.anchor_x, e.anchor_y = x, y
		e.aggro = false
		e.bob = 0
	end
	return e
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
		if sim.rng:chance((e.def and e.def.soul_drop) or D.SOUL.ghoul_drop) then
			sim.wisps[#sim.wisps + 1] = {x = e.x, y = e.y, age = 0}
		end
	end
	R.burst(sim, e.x, e.y, 10, D.C.parch1, 150)
end

local function update_ghoul(sim, e, dt)
	local t = e.def or D.GHOUL_KINDS.ghoul
	local pl = sim.player
	local S = D.SIDE
	e.cool = max(0, (e.cool or 0) - dt)
	local vx = 0
	if e.stun > 0 then
		e.stun = e.stun - dt
	else
		local dx, dy = pl.x - e.x, pl.y - e.y
		local adx, ady = abs(dx), abs(dy)
		local st = e.state or "patrol"
		if st == "windup" then
			e.state_t = e.state_t - dt
			if e.state_t <= 0 then
				e.state = "lunge"
				e.state_t = t.lunge_t
				e.lunge_dir = e.face
			end
		elseif st == "lunge" then
			vx = e.lunge_dir * t.lunge
			e.state_t = e.state_t - dt
			if e.state_t <= 0 then
				e.state = "recover"
				e.state_t = t.recover
				e.cool = t.cd
			end
		elseif st == "recover" then
			vx = (e.vx or 0) * math.exp(-8 * dt)
			e.state_t = e.state_t - dt
			if e.state_t <= 0 then e.state = "patrol" end
		else
			local aggro = adx < t.aggro_x and ady < t.aggro_y
			if aggro then
				e.face = (dx >= 0) and 1 or -1
				if st == "patrol" then e.state = "chase" end
				if adx <= t.windup_range and ady <= 120 and (e.cool or 0) <= 0 and e.on_ground then
					e.state = "windup"
					e.state_t = t.windup
					vx = 0
				else
					e.state = "chase"
					vx = e.face * t.chase
					if e.on_ground and not R.ground_ahead(sim, e, e.face) then vx = 0 end
				end
			else
				if st == "chase" then e.state = "patrol" end
				if e.x > e.anchor_x + 2 * T then e.face = -1 elseif e.x < e.anchor_x - 2 * T then e.face = 1 end
				if e.on_ground and not R.ground_ahead(sim, e, e.face) then e.face = -e.face end
				vx = e.face * t.patrol
			end
		end
	end
	local kx, ky = e.kx or 0, e.ky or 0
	e.vy = min(S.max_fall, (e.vy or 0) + S.gravity * dt)
	local nx, ny, grounded, hit_x = R.move_aabb(sim, e.x, e.y, e.r * 0.78, e.r,
		(vx + kx) * dt, (e.vy + ky) * dt, false)
	e.kx = kx * math.exp(-D.CROSS.kb_decay * dt)
	e.ky = ky * math.exp(-D.CROSS.kb_decay * dt)
	if grounded then e.vy = 0 end
	if hit_x and e.stun <= 0 then
		if e.state == "patrol" or e.state == "chase" then e.face = -e.face end
		vx = 0
	end
	e.x, e.y = nx, ny
	e.on_ground = grounded
	e.vx = vx
end

local function update_spirit(sim, e, dt)
	local t = D.SPIRIT
	local pl = sim.player
	e.wob = (e.wob or 0) + dt
	local dx, dy = pl.x - e.x, pl.y - e.y
	local d = sqrt(dx * dx + dy * dy)
	if not e.aggro and d <= t.aggro then e.aggro = true end
	if e.aggro and d > 900 then e.aggro = false end
	local tx, ty
	if e.aggro then
		tx, ty = pl.x, pl.y - 4
	else
		e.bob = (e.bob or 0) + dt
		tx = e.anchor_x + cos(e.bob * 0.7 + e.phase) * 26
		ty = e.anchor_y + sin(e.bob * 1.1 + e.phase) * 16
	end
	local ux, uy = tx - e.x, ty - e.y
	local ud = sqrt(ux * ux + uy * uy)
	if ud > 0.01 then ux, uy = ux / ud, uy / ud else ux, uy = 0, 0 end
	local wob = sin(e.wob * t.freq + e.phase) * t.wobble
	local vx = ux * t.speed + (-uy) * wob + (e.kx or 0)
	local vy = uy * t.speed + ux * wob + (e.ky or 0)
	e.kx = (e.kx or 0) * math.exp(-8 * dt)
	e.ky = (e.ky or 0) * math.exp(-8 * dt)
	e.x = e.x + vx * dt
	e.y = e.y + vy * dt
	e.x = min(max(e.x, T * 2), (sim.w - 1.5) * T)
	e.y = min(max(e.y, T * 1.5), sim.floor.ground_y - 24)
end

-- --------------------------------------------------------------------------
-- run / floor setup
-- --------------------------------------------------------------------------
function R.load_floor(sim, fi)
	sim.floor_idx = fi
	local fl = MG.generate(floor_seed(sim, fi, 11), fi)
	sim.floor = fl
	sim.w, sim.h = fl.w, fl.h
	sim.tiles = fl.tiles
	sim.enemies = {}
	sim.projectiles = {}
	sim.wisps = {}
	sim.puddles = {}
	sim.fx = {}
	sim.msg = nil
	sim.msg_t = 0
	sim.hitstop = 0
	sim.shake = 0
	sim.arena = {x0 = fl.arena.x0, x1 = fl.arena.x1, trigger_x = fl.arena.trigger_x,
		seal_tx = fl.arena.seal_tx, sealed = false}
	sim.arena_state = "idle"
	sim.arena_wave = fl.arena_wave
	sim.door_x, sim.door_y = fl.exit.x, fl.exit.y
	sim.door_open = false
	local rng = Rng.new(floor_seed(sim, fi, 23))
	sim.fonts = {}
	for i, f in ipairs(fl.fonts) do sim.fonts[i] = {x = f.x, y = f.y, used = false} end
	sim.angel = {
		name = rng:pick(D.ANGEL_NAMES),
		title = rng:pick(D.ANGEL_TITLES),
		palette = D.ANGEL_PALETTES[rng:int(#D.ANGEL_PALETTES)],
		offers = R.roll_offers(rng, sim.up),
		cost = D.ANGEL_COST[fi], sold = false,
		x = fl.angel.x, y = fl.angel.y,
	}
	for _, s in ipairs(fl.ghoul_spawns) do sim.enemies[#sim.enemies + 1] = spawn_enemy(sim, "ghoul", s.x, s.y, s.variant) end
	for _, s in ipairs(fl.spirit_spawns) do sim.enemies[#sim.enemies + 1] = spawn_enemy(sim, "spirit", s.x, s.y) end

	local pl = sim.player
	pl.x, pl.y = fl.start.x, fl.start.y - D.SIDE.half_h
	pl.vx, pl.vy = 0, 0
	pl.on_ground = false
	pl.on_plat = false
	pl.facing = 1
	pl.coyote = 0
	pl.jump_buf = 0
	pl.roll_t = 0
	pl.roll_cd = 0
	pl.iframe = 0.6
	pl.swing = nil
	pl.swing_buf = 0
	pl.swing_cd = 0
	pl.combo = 0
	pl.combo_t = 0
	pl.throw_cd = 0
	pl.drop_t = 0
	pl.safe_x, pl.safe_y, pl.safe_t = pl.x, pl.y, 0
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
	sim.player = {
		x = 0, y = 0, vx = 0, vy = 0,
		on_ground = false, on_plat = false, facing = 1,
		coyote = 0, jump_buf = 0, drop_t = 0,
		roll_t = 0, roll_cd = 0, roll_dir = 1,
		iframe = 0, swing = nil, swing_buf = 0, swing_cd = 0,
		combo = 0, combo_t = 0, throw_cd = 0,
		safe_x = 0, safe_y = 0, safe_t = 0,
	}
	R.load_floor(sim, 1)
	return sim
end

function R.begin(sim)
	sim.state = "play"
	sim.player.iframe = 0.8
	R.toast(sim, "FLOOR " .. D.FLOOR_NUM[sim.floor_idx] .. " — " .. D.FLOOR_NAMES[sim.floor_idx])
	return sim
end

-- --------------------------------------------------------------------------
-- player actions
-- --------------------------------------------------------------------------
function R.invulnerable(sim)
	local pl = sim.player
	if pl.iframe > 0 then return true end
	if pl.roll_t > 0 and (D.SIDE.roll_time - pl.roll_t) <= D.SIDE.roll_iframe then return true end
	return false
end

function R.damage_player(sim, dmg)
	sim.hp = sim.hp - dmg
	local pl = sim.player
	pl.iframe = D.PLAYER.iframe
	sim.shake = 8
	R.burst(sim, pl.x, pl.y, 10, D.C.redHi, 140)
end

function R.hurt_player(sim, dmg, sx)
	if R.invulnerable(sim) then return false end
	R.damage_player(sim, dmg)
	local pl = sim.player
	if sx then
		pl.vx = ((pl.x < sx) and -1 or 1) * 180
		pl.vy = -170
		pl.on_ground = false
	end
	return true
end

function R.do_swing(sim, mode)
	local pl = sim.player
	local step = 1
	if pl.combo == 1 and pl.combo_t > 0 then step = 2 end
	local def = (step == 2) and D.SIDE_SWING.heavy or D.SIDE_SWING.light
	local rec = R.swing_recover(sim, def)
	local dir = (mode == "up") and (-math.pi / 2) or ((pl.facing > 0) and 0 or math.pi)
	pl.swing = {
		t = 0, w = def.w, a = def.a, r = rec, dur = def.w + def.a + rec,
		dir = dir, mode = mode, step = step, def = def, hit = {},
	}
	pl.swing_cd = def.w + def.a + rec
	pl.combo = step
	pl.combo_t = def.w + def.a + rec + D.SIDE.combo_window
	return true
end

-- raises, sweeps with a short lunge, settles. Damage lands while the crescent
-- crosses a ghoul, once per swing per ghoul.  Spirits are hollow: never touched.
function R.update_swing(sim, dt)
	local pl = sim.player
	local sw = pl.swing
	if not sw then return end
	sw.t = sw.t + dt
	local t = sw.t
	if t >= sw.w and t < sw.w + sw.a then
		local prog = (t - sw.w) / sw.a
		local half = math.rad(D.CROSS.arc) * 0.5
		local lx = cos(sw.dir) * (sw.def.lunge / sw.a) * dt
		pl.x, pl.y = R.move_aabb(sim, pl.x, pl.y, D.SIDE.half_w, D.SIDE.half_h, lx, 0, true)
		local sweep_end = -half + math.rad(D.CROSS.arc) * prog + 0.14
		for _, e in ipairs(sim.enemies) do
			if e.kind == "ghoul" and not e.dead and e.spawn_t <= 0 and not sw.hit[e] then
				local dx, dy = e.x - pl.x, e.y - pl.y
				local d = sqrt(dx * dx + dy * dy)
				if d <= sw.def.reach + e.r then
					local rel = angdiff(atan(dy, dx), sw.dir)
					if rel >= -half - 0.14 and rel <= sweep_end then
						sw.hit[e] = true
						local dd = (d > 0.01) and d or 1
						local kb = sw.def.kb * ((sim.up.weight > 0) and 1.35 or 1) * ((e.def and e.def.kb_scale) or 1)
						e.kx, e.ky = dx / dd * kb, dy / dd * kb
						if sw.mode == "up" then e.ky = -abs(kb) * 0.9; e.kx = dx / dd * kb * 0.4 end
						e.stun = sw.def.stun * ((sim.up.weight > 0) and 1.6 or 1)
						if e.state == "windup" or e.state == "lunge" then e.state = "patrol" end
						R.damage_enemy(sim, e, sw.def.dmg + sim.up.zeal, dx, dy)
						sim.hitstop = max(sim.hitstop, D.CROSS.hitstop)
						sim.shake = max(sim.shake, 3.5)
						sim.fx[#sim.fx + 1] = {kind = "ring", x = e.x, y = e.y, r = 22, t = 0, dur = 0.12, color = D.C.goldHi}
					end
				end
			end
		end
	end
	if t >= sw.dur then pl.swing = nil end
end

function R.do_water(sim, inp)
	local pl = sim.player
	if sim.bottles <= 0 then
		sim.dry_flash = 0.25
		return false
	end
	if pl.throw_cd > 0 then return false end
	sim.bottles = sim.bottles - 1
	pl.throw_cd = D.WATER.cd
	local S = D.SIDE
	local short = inp and (inp.move_y or 0) > 0
	local vx = short and (pl.facing * 150) or (pl.facing * S.water_vx)
	local vy = short and -160 or S.water_vy
	sim.projectiles[#sim.projectiles + 1] = {
		x = pl.x + pl.facing * (short and 18 or 12), y = pl.y - 8,
		vx = vx, vy = vy,
		t = 0, life = short and 0.5 or S.water_life, facing = pl.facing,
	}
	sim.stats.thrown = sim.stats.thrown + 1
	return true
end

local function floor_below(sim, px, py)
	local tx = floor(px / T) + 1
	local ty = max(1, floor(py / T) + 1)
	for y = ty, sim.h do
		local t = R.tile_at(sim, tx, y)
		if t == 1 or t == 3 then return (y - 1) * T end
	end
	return nil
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
		local fy = floor_below(sim, x, y) or y
		sim.puddles[#sim.puddles + 1] = {x = x, y = fy, r = rad * 0.85, t = 2.5, tick = 0}
	end
	sim.shake = max(sim.shake, 2)
end

function R.update_projectiles(sim, dt)
	local S = D.SIDE
	local keep = {}
	for _, p in ipairs(sim.projectiles) do
		p.t = p.t + dt
		p.vy = p.vy + S.water_g * dt
		p.x = p.x + p.vx * dt
		p.y = p.y + p.vy * dt
		local tx = floor(p.x / T) + 1
		local ty = floor(p.y / T) + 1
		local t = R.tile_at(sim, tx, ty)
		local hit_enemy = false
		for _, e in ipairs(sim.enemies) do
			if not e.dead and e.spawn_t <= 0 then
				local dx, dy = e.x - p.x, e.y - p.y
				if dx * dx + dy * dy <= (e.r + 6) * (e.r + 6) then hit_enemy = true; break end
			end
		end
		if p.t >= p.life or t == 1 or t == 3 or hit_enemy then
			R.explode_water(sim, p.x, p.y)
		else
			keep[#keep + 1] = p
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
				if not e.dead and e.spawn_t <= 0 then
					if abs(e.x - pd.x) <= pd.r and abs((e.y + e.r * 0.6) - pd.y) <= pd.r * 0.75 then
						R.damage_enemy(sim, e, 1, e.x - pd.x, e.y - pd.y)
					end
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
		-- souls drift down to the floor so an air kill is still collectable
		local fy = floor_below(sim, w.x, w.y)
		if fy and w.y < fy - 10 then w.y = min(fy - 10, w.y + 90 * dt) end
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
			if e.spawn_t > 0 then
				e.spawn_t = e.spawn_t - dt
			else
				if e.kind == "ghoul" then update_ghoul(sim, e, dt) else update_spirit(sim, e, dt) end
				if not e.dead and not R.invulnerable(sim) then
					local hw = D.SIDE.half_w + e.r * 0.72
					local hh = D.SIDE.half_h + e.r * 0.72
					if abs(e.x - pl.x) <= hw and abs(e.y - pl.y) <= hh then
						R.hurt_player(sim, 1, e.x)
					end
				end
			end
			alive[#alive + 1] = e
		end
	end
	sim.enemies = alive

	if sim.arena_state == "fighting" then
		local any = false
		for _, e in ipairs(sim.enemies) do
			if e.arena and not e.dead then any = true end
		end
		if not any then
			sim.arena_state = "cleared"
			sim.arena.sealed = false
			sim.door_open = true
			sim.shake = max(sim.shake, 3)
			R.toast(sim, "THE GATE OPENS")
			R.burst(sim, sim.door_x, sim.door_y - 60, 16, D.C.gold, 150)
		end
	end
end

function R.start_arena(sim)
	if sim.arena_state ~= "idle" then return end
	sim.arena_state = "fighting"
	sim.arena.sealed = true
	for _, w in ipairs(sim.arena_wave) do
		local e = spawn_enemy(sim, w.kind, w.x, w.y, w.variant)
		e.arena = true
		sim.enemies[#sim.enemies + 1] = e
	end
	R.toast(sim, "THE GATE STANDS FAST")
	sim.shake = max(sim.shake, 3)
end

-- --------------------------------------------------------------------------
-- interaction
-- --------------------------------------------------------------------------
function R.do_interact(sim)
	local pl = sim.player
	local feet = pl.y + D.SIDE.half_h
	if math.abs(pl.x - sim.angel.x) <= D.ANGEL_REACH and abs(feet - sim.angel.y) <= 110 then
		sim.state = "angel"
		sim.angel_sel = 1
		return true
	end
	for _, f in ipairs(sim.fonts) do
		if not f.used and math.abs(pl.x - f.x) <= D.FONT_REACH and abs(feet - f.y) <= 110 then
			f.used = true
			sim.bottles = R.max_bottles(sim)
			R.burst(sim, f.x, f.y - 24, 14, D.C.lapisHi, 130)
			R.toast(sim, "THE FONT FILLS YOUR BOTTLES")
			return true
		end
	end
	if sim.door_open and math.abs(pl.x - sim.door_x) <= D.DOOR_REACH and abs(feet - sim.door_y) <= 120 then
		if sim.floor_idx >= 3 then
			sim.state = "win"
		else
			R.load_floor(sim, sim.floor_idx + 1)
			sim.player.iframe = 0.8
			R.toast(sim, "FLOOR " .. D.FLOOR_NUM[sim.floor_idx] .. " — " .. D.FLOOR_NAMES[sim.floor_idx])
		end
		return true
	end
	return false
end

function R.prompt(sim)
	if sim.state ~= "play" then return nil end
	local pl = sim.player
	local feet = pl.y + D.SIDE.half_h
	if math.abs(pl.x - sim.angel.x) <= D.ANGEL_REACH and abs(feet - sim.angel.y) <= 110 then
		return "E — speak with " .. sim.angel.name
	end
	for _, f in ipairs(sim.fonts) do
		if not f.used and math.abs(pl.x - f.x) <= D.FONT_REACH and abs(feet - f.y) <= 110 then
			return "E — drink from the font"
		end
	end
	if sim.door_open and math.abs(pl.x - sim.door_x) <= D.DOOR_REACH and abs(feet - sim.door_y) <= 120 then
		return (sim.floor_idx >= 3) and "E — open the Sanctum gate" or "E — descend"
	end
	return nil
end

function R.buy(sim, i)
	if sim.state ~= "angel" or not sim.angel then return false end
	local a = sim.angel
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
local function update_player(sim, dt, inp)
	local pl = sim.player
	local S = D.SIDE
	pl.iframe = max(0, pl.iframe - dt)
	pl.roll_cd = max(0, pl.roll_cd - dt)
	pl.swing_cd = max(0, pl.swing_cd - dt)
	pl.throw_cd = max(0, pl.throw_cd - dt)
	pl.jump_buf = max(0, pl.jump_buf - dt)
	pl.coyote = max(0, pl.coyote - dt)
	pl.combo_t = max(0, pl.combo_t - dt)
	if pl.combo_t <= 0 then pl.combo = 0 end
	pl.drop_t = max(0, (pl.drop_t or 0) - dt)

	local rolling = pl.roll_t > 0
	if rolling then
		pl.roll_t = pl.roll_t - dt
		pl.vx = pl.roll_dir * S.roll_speed
		pl.vy = min(S.max_fall, pl.vy + S.gravity * dt)
	else
		local ax = inp.move_x or 0
		if ax > 0 then pl.facing = 1 elseif ax < 0 then pl.facing = -1 end
		local target = ax * R.speed(sim)
		if ax ~= 0 then
			local a = S.accel * dt
			if pl.vx < target then pl.vx = min(target, pl.vx + a) else pl.vx = max(target, pl.vx - a) end
		else
			local f = S.friction * dt
			if pl.vx > 0 then pl.vx = max(0, pl.vx - f) else pl.vx = min(0, pl.vx + f) end
		end
		pl.vy = min(S.max_fall, pl.vy + S.gravity * dt)
		if inp.jump_pressed then
			if (inp.move_y or 0) > 0 and pl.on_ground and pl.on_plat then
				pl.drop_t = S.drop_time
				pl.on_ground = false
				pl.on_plat = false
				pl.jump_buf = 0
			else
				pl.jump_buf = S.jump_buf
			end
		end
		if pl.jump_buf > 0 and (pl.on_ground or pl.coyote > 0) then
			pl.vy = -S.jump
			pl.on_ground = false
			pl.on_plat = false
			pl.coyote = 0
			pl.jump_buf = 0
		end
		if not inp.jump_held and pl.vy < -S.jump * S.jump_cut then
			pl.vy = -S.jump * S.jump_cut
		end
		if inp.roll_pressed and pl.roll_cd <= 0 and pl.on_ground then
			pl.roll_t = S.roll_time
			pl.roll_dir = pl.facing
			pl.roll_cd = S.roll_time + S.roll_cd
			pl.swing = nil
			pl.vx = pl.roll_dir * S.roll_speed
		end
		if inp.cross or inp.cross_pressed then pl.swing_buf = D.CROSS.buffer end
		if pl.swing_buf > 0 and pl.swing_cd <= 0 and not pl.swing then
			pl.swing_buf = 0
			R.do_swing(sim, ((inp.move_y or 0) < 0) and "up" or "fwd")
		end
		if inp.water and pl.throw_cd <= 0 then R.do_water(sim, inp) end
	end

	local nx, ny, grounded, hit_x, hit_y = R.move_aabb(sim, pl.x, pl.y, S.half_w, S.half_h,
		pl.vx * dt, pl.vy * dt, (pl.drop_t or 0) > 0)
	if grounded then
		pl.vy = 0
		pl.on_ground = true
		pl.coyote = S.coyote
		local ty = floor((ny + S.half_h + 2) / T) + 1
		local tx = floor(nx / T) + 1
		pl.on_plat = (R.tile_at(sim, tx, ty) == 3)
		pl.safe_t = (pl.safe_t or 0) + dt
		if pl.safe_t > 0.2 and not pl.on_plat then
			pl.safe_t = 0
			pl.safe_x, pl.safe_y = nx, ny
		end
	else
		pl.on_ground = false
		pl.on_plat = false
		if hit_y and pl.vy < 0 then pl.vy = 0 end
	end
	if hit_x then pl.vx = 0 end
	pl.x, pl.y = nx, ny

	-- pit: one damage and back to the last solid ground
	if pl.y - S.half_h > sim.h * T + 10 then
		R.damage_player(sim, D.SIDE.pit_damage)
		pl.x = pl.safe_x or sim.floor.start.x
		pl.y = pl.safe_y or (sim.floor.start.y - S.half_h)
		pl.vx, pl.vy = 0, 0
		pl.iframe = 1.2
		R.toast(sim, "THE PIT SPITS YOU BACK")
	end

	-- exit arena trigger
	if sim.arena_state == "idle" and pl.x >= sim.arena.trigger_x then
		R.start_arena(sim)
	end
end

local function play_update(sim, dt, inp)
	local pl = sim.player
	if sim.hitstop > 0 then
		sim.hitstop = sim.hitstop - dt
		return
	end
	sim.time = sim.time + dt
	sim.dry_flash = max(0, sim.dry_flash - dt)
	if sim.msg_t > 0 then
		sim.msg_t = max(0, sim.msg_t - dt)
		if sim.msg_t == 0 then sim.msg = nil end
	end
	sim.shake = sim.shake * math.exp(-8 * dt)
	if sim.shake < 0.1 then sim.shake = 0 end

	update_player(sim, dt, inp)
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
		local a = sim.angel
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
function R.debug_kill_all(sim)
	for _, e in ipairs(sim.enemies) do
		if not e.dead then
			e.hp = 0
			R.kill_enemy(sim, e)
		end
	end
	sim.enemies = {}
end

function R.debug_state(sim, name)
	if name == "title" then
		sim.state = "title"
		return sim
	end
	R.begin(sim)
	if name == "play" then
		local g
		for _, e in ipairs(sim.enemies) do
			if e.kind == "ghoul" and e.x > sim.w * T * 0.25 then
				if e.variant == "tank" then g = e; break end
				if not g then g = e end
			end
		end
		local pl = sim.player
		if g then
			pl.x = g.x - 118
			pl.y = g.y - 6
			pl.facing = 1
			pl.vy = 0
			pl.on_ground = true
			pl.iframe = 60
			sim.hp = 4
			sim.souls = 3
			g.hp = g.max - 2
			g.state = "windup"
			g.state_t = 0.25
			g.cool = 1
			pl.swing = {t = 0.085, w = 0.05, a = 0.09, r = 0.10, dur = 0.24, dir = 0,
				mode = "fwd", step = 1, hit = {}, def = D.SIDE_SWING.light}
			pl.swing_cd = 0.15
			-- line up a base ghoul and a runner either side for the bestiary shot
			local base, runner
			for _, e in ipairs(sim.enemies) do
				if e.kind == "ghoul" and e ~= g then
					if e.variant == "ghoul" and not base then base = e end
					if e.variant == "runner" and not runner then runner = e end
				end
			end
			if base then
				base.x, base.y = pl.x - 150, sim.floor.ground_y - base.r
				base.spawn_t, base.state, base.cool, base.on_ground, base.face = 0, "patrol", 99, true, 1
				base.stun = 999
			end
			if runner then
				runner.x, runner.y = g.x + 150, sim.floor.ground_y - runner.r
				runner.spawn_t, runner.state, runner.cool, runner.on_ground, runner.face = 0, "chase", 99, true, -1
				runner.stun = 999
			end
			g.stun = 999
		end
	elseif name == "angel" then
		local pl = sim.player
		pl.x = sim.angel.x - 14
		pl.y = sim.angel.y - D.SIDE.half_h
		pl.facing = 1
		sim.souls = 6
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
