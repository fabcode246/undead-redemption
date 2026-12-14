-- tests/smoke.lua -- dead-cells branch smoke checks (pure simulation).  Run from the game root:
--   lua tests/smoke.lua        (any Lua 5.4 interpreter works; no engine needed)
package.path = "res/game/?.lua;" .. package.path
local D = require("data")
local R = require("rules")
local MG = require("mapgen")

local pass, fail = 0, 0
local function ok(c, label, detail)
	if c then pass = pass + 1 else fail = fail + 1; print("FAIL " .. label .. "  " .. tostring(detail)) end
end

local function step(sim, n, inp)
	inp = inp or {}
	for i = 1, (n or 1) do R.update(sim, 1 / 60, inp) end
end

-- 1. mapgen invariants -------------------------------------------------------
local mg_ok, bad = true, nil
for fi = 1, 3 do
	for seed = 1, 60 do
		local fl = MG.generate(seed * 977 + fi, fi)
		local GY = fl.ground_row
		local function ground(x) return fl.tiles[GY][x] == 1 end
		-- start / fonts / angel / exit are on solid ground
		for _, p in ipairs({fl.start, fl.angel, fl.exit, fl.fonts[1], fl.fonts[2]}) do
			local tx = math.floor(p.x / D.TILE) + 1
			if not (ground(tx) and ground(tx - 1) and ground(tx + 1)) then mg_ok = false; bad = "prop off ground " .. seed .. "/" .. fi end
		end
		-- platforms reachable
		for y = 1, fl.h do
			for x = 1, fl.w do
				if fl.tiles[y][x] == 3 then
					local okr = false
					if y == 9 then for k = -3, 3 do local x2 = x + k; if fl.tiles[GY][x2] == 1 then okr = true end end
					elseif y == 7 then for k = -3, 3 do local x2 = x + k; if fl.tiles[9] and fl.tiles[9][x2] == 3 then okr = true end end
					else okr = true end
					if not okr then mg_ok = false; bad = "floating platform " .. seed .. "/" .. fi .. " at " .. x .. "," .. y end
				end
			end
		end
		if #fl.ghoul_spawns ~= D.SIDE.GHOULS[fi] then mg_ok = false; bad = "ghoul count " .. #fl.ghoul_spawns end
		local vc = {}
		for _, s in ipairs(fl.ghoul_spawns) do vc[s.variant or "ghoul"] = (vc[s.variant or "ghoul"] or 0) + 1 end
		local mix = D.SIDE.GHOUL_MIX[fi]
		if (vc.ghoul or 0) ~= mix.ghoul or (vc.tank or 0) ~= mix.tank or (vc.runner or 0) ~= mix.runner then
			mg_ok = false; bad = "ghoul mix " .. seed .. "/" .. fi
		end
		if #fl.spirit_spawns ~= D.SIDE.SPIRITS[fi] then mg_ok = false; bad = "spirit count" end
		-- arena ground fully solid
		for x = fl.arena.x0 - 1, fl.w - 1 do if fl.tiles[GY][x] ~= 1 then mg_ok = false; bad = "arena pit" end end
		-- determinism
		local fl2 = MG.generate(seed * 977 + fi, fi)
		for x = 1, fl.w, 7 do if fl.tiles[8][x] ~= fl2.tiles[8][x] or fl.tiles[GY][x] ~= fl2.tiles[GY][x] then mg_ok = false; bad = "nondet" end end
	end
end
ok(mg_ok, "mapgen invariants (180 biomes)", bad)

-- 2. spawn + landing + jump -------------------------------------------------
local sim = R.make_sim(1234)
R.begin(sim)
local pl = sim.player
local gfeet = sim.floor.ground_y
step(sim, 30, {})
ok(pl.on_ground and math.abs((pl.y + D.SIDE.half_h) - gfeet) < 0.6, "player lands on ground", pl.y + D.SIDE.half_h - gfeet)
local y0 = pl.y
step(sim, 3, { jump_pressed = true, jump_held = true })
step(sim, 12, { jump_held = true })
local apex = y0 - pl.y
ok(apex > 90, "full jump climbs (px)", apex)
step(sim, 80, {})
ok(pl.on_ground, "lands again after jump")

-- coyote: walk off a ledge is hard to stage; test jump buffer instead
local sim2 = R.make_sim(1234)
R.begin(sim2)
local p2 = sim2.player
step(sim2, 30, {})
step(sim2, 1, { jump_pressed = true }) -- press, release immediately
local low = 0
for i = 1, 40 do step(sim2, 1, {}); low = math.max(low, (sim2.floor.ground_y - D.SIDE.half_h) - p2.y) end
ok(low > 10 and low < 90, "short hop on tapped jump", low)

-- 3. roll -------------------------------------------------------------------
local sim3 = R.make_sim(1234)
R.begin(sim3)
local p3 = sim3.player
step(sim3, 30, {})
ok(p3.on_ground, "grounded before roll")
step(sim3, 1, { roll_pressed = true })
ok(p3.roll_t > 0, "roll starts")
ok(R.invulnerable(sim3), "roll i-frames at start")
ok(not p3.swing, "no swing while rolling")
step(sim3, 18, {}) -- 0.30s
steps_needed = nil
step(sim3, 4, {})
ok(p3.roll_t <= 0, "roll ends at 0.32s")
ok(not R.invulnerable(sim3), "vulnerable after roll i-frames")
ok(p3.roll_cd > 0, "roll cooldown running")

-- 4. combat -----------------------------------------------------------------
local simc = R.make_sim(77)
R.begin(simc)
local pc = simc.player
step(simc, 20, {})
-- isolate a ghoul in front of the player on the ground
local gh
for _, e in ipairs(simc.enemies) do if e.kind == "ghoul" then gh = e break end end
gh.x, gh.y, gh.spawn_t, gh.state, gh.cool = pc.x + 48, gfeet - D.GHOUL.r, 0, "patrol", 99
gh.kx, gh.ky, gh.vx, gh.vy = 0, 0, 0, 0
local hp0 = gh.hp
R.do_swing(simc, "fwd")
ok(pc.swing and pc.swing.step == 1, "light swing starts")
step(simc, 12, {})
ok(gh.hp < hp0, "light swing hit the ghoul", gh.hp)
local hp1 = gh.hp
gh.x = pc.x + 48; gh.y = gfeet - D.GHOUL.r; gh.kx, gh.ky, gh.vx, gh.vy = 0, 0, 0, 0
R.do_swing(simc, "fwd")
ok(pc.swing and pc.swing.step == 2, "second swing is the heavy combo step", pc.swing and pc.swing.step)
step(simc, 14, {})
ok(gh.hp < hp1 or gh.dead, "heavy swing hit too", gh.hp)

-- 4b. ghoul varieties: purple tank (more HP, same damage), pale runner (fast, frail)
local base_def, tank_def, run_def = D.GHOUL_KINDS.ghoul, D.GHOUL_KINDS.tank, D.GHOUL_KINDS.runner
ok(tank_def.hp > base_def.hp and tank_def.dmg == base_def.dmg, "purple tank: more HP, same damage", tank_def.hp .. " vs " .. base_def.hp)
ok(run_def.hp < base_def.hp and run_def.chase > base_def.chase, "pale runner: frailer and faster", run_def.chase .. " vs " .. base_def.chase)
ok(run_def.dmg == base_def.dmg and tank_def.dmg == run_def.dmg, "every ghoul variety deals the same damage")
local simv = R.make_sim(77)
R.begin(simv)
local pv = simv.player
step(simv, 20, {})
local seen = {}
for _, e in ipairs(simv.enemies) do
	if e.kind == "ghoul" then seen[e.variant] = e end
end
ok(seen.ghoul ~= nil and seen.tank ~= nil and seen.runner ~= nil, "biome 1 spawns all three varieties", (seen.ghoul and "g" or "-") .. (seen.tank and "t" or "-") .. (seen.runner and "r" or "-"))
local tk = seen.tank
if tk then
	ok(tk.hp == tank_def.hp and tk.max == tank_def.hp, "tank spawns with its 10 HP", tk.hp)
	local hp0 = tk.hp
	-- one full light+heavy combo = 5 damage: a normal ghoul dies, the tank lives
	tk.x, tk.y = pv.x + 48, simv.floor.ground_y - tk.r
	tk.spawn_t, tk.state, tk.cool, tk.kx, tk.ky, tk.vx, tk.vy, tk.on_ground = 0, "patrol", 99, 0, 0, 0, 0, true
	R.do_swing(simv, "fwd")
	step(simv, 12, {})
	tk.x, tk.y = pv.x + 48, simv.floor.ground_y - tk.r
	tk.kx, tk.ky, tk.vx, tk.vy = 0, 0, 0, 0
	R.do_swing(simv, "fwd")
	step(simv, 14, {})
	ok(tk.hp == hp0 - 5 and not tk.dead, "tank survives a full light+heavy combo (10 -> 5)", tk.hp)
	ok(tk.kx ~= nil, "tank keeps its knockback state")
end
-- knockback scales per variety: a tank flies less than a base ghoul from the same hit
local simk = R.make_sim(77)
R.begin(simk)
local pk = simk.player
step(simk, 20, {})
local gbase, gtank
for _, e in ipairs(simk.enemies) do
	if e.kind == "ghoul" then
		if e.variant == "ghoul" and not gbase then gbase = e end
		if e.variant == "tank" and not gtank then gtank = e end
	end
end
if gbase and gtank then
	-- swing lands on the active ticks; sample the impulse right after a hit tick
	gbase.x, gbase.y = pk.x + 48, simk.floor.ground_y - gbase.r
	gbase.spawn_t, gbase.state, gbase.cool, gbase.kx, gbase.ky, gbase.vx, gbase.vy, gbase.on_ground = 0, "patrol", 99, 0, 0, 0, 0, true
	R.do_swing(simk, "fwd")
	local kbg = 0
	for i = 1, 10 do
		R.update(simk, 1 / 60, {})
		kbg = math.max(kbg, math.abs(gbase.kx))
	end
	gtank.x, gtank.y = pk.x + 48, simk.floor.ground_y - gtank.r
	gtank.spawn_t, gtank.state, gtank.cool, gtank.kx, gtank.ky, gtank.vx, gtank.vy, gtank.on_ground = 0, "patrol", 99, 0, 0, 0, 0, true
	pk.swing_cd = 0; pk.swing = nil; simk.hitstop = 0; pk.combo = 0; pk.combo_t = 0
	R.do_swing(simk, "fwd")
	local kbt = 0
	for i = 1, 10 do
		R.update(simk, 1 / 60, {})
		kbt = math.max(kbt, math.abs(gtank.kx))
	end
	ok(kbt > 0 and kbg > 0 and kbt < kbg, "tank shrugs off more knockback than a base ghoul", string.format("%.0f vs %.0f", kbt, kbg))
end

-- spirit immunity
local sims = R.make_sim(77)
R.begin(sims)
local ps = sims.player
step(sims, 20, {})
local sp
for _, e in ipairs(sims.enemies) do if e.kind == "spirit" then sp = e break end end
sp.x, sp.y, sp.spawn_t, sp.kx, sp.ky = ps.x + 44, ps.y, 0, 0, 0
local shp = sp.hp
R.do_swing(sims, "fwd")
for i = 1, 14 do R.update(sims, 1 / 60, {}) end
ok(sp.hp == shp, "spirit is immune to the cross", sp.hp)

-- water kills a spirit in one bottle (stand at splash range, ~180 px away)
ps.x, ps.y = sp.x - 180, gfeet - D.SIDE.half_h
ps.on_ground = true
ps.vy = 0
ps.facing = 1
step(sims, 2, {})
sp.x, sp.y = ps.x + 186, ps.y
sp.spawn_t, sp.kx, sp.ky, sp.hp = 0, 0, 0, sp.max
sp.aggro = false; sp.anchor_x, sp.anchor_y = sp.x, sp.y
local bottles0 = sims.bottles
local okw = R.do_water(sims)
ok(okw and sims.bottles == bottles0 - 1, "water threw, bottle spent")
local dead = false
for i = 1, 90 do
	R.update(sims, 1 / 60, {})
	sp.kx, sp.ky = 0, 0
	if sp.dead then dead = true; break end
end
ok(dead, "one water splash exorcises the spirit", sp.hp)
-- the wisp drifts down to the floor; walk over to collect it
ps.x, ps.y = sp.x, gfeet - D.SIDE.half_h
step(sims, 60, {})
ok(sims.souls >= 1, "spirit dropped a soul wisp that was collected", sims.souls)

-- empty bottles refuse to throw
sims.bottles = 0
local before = #sims.projectiles
ok(not R.do_water(sims) and #sims.projectiles == before, "no water when empty")

-- short toss (S + P) lands just in front
sims.bottles = 2
sims.projectiles = {}
sims.player.throw_cd = 0
ok(R.do_water(sims, { move_y = 1 }) == true, "short toss throws")
local pj = sims.projectiles[1]
ok(pj and math.abs(pj.vx) < 200 and pj.vy > -200, "short toss is slow and low", pj and pj.vx)

-- 5. ghoul AI: windup -> lunge, contact damage -------------------------------
local simg = R.make_sim(77)
R.begin(simg)
local pg = simg.player
step(simg, 20, {})
local g2 = simg.enemies[1]
g2.aggro = true
g2.x = pg.x + 100; g2.y = gfeet - D.GHOUL.r; g2.spawn_t = 0; g2.cool = 0; g2.state = "patrol"; g2.on_ground = true
local states = {}
local hurt = false
local hp_before = simg.hp
for i = 1, 160 do
	R.update(simg, 1 / 60, {})
	states[g2.state] = true
	if simg.hp < hp_before then hurt = true end
	if g2.state == "lunge" and i > 60 then break end
end
ok(states.windup, "ghoul telegraphs with a windup")
ok(states.lunge, "ghoul lunges after the windup")

-- 6. pit rescue -------------------------------------------------------------
local simpit = R.make_sim(5)
R.begin(simpit)
local pp = simpit.player
step(simpit, 30, {})
-- find a pit column and drop the player in
local pit_x = nil
for x = 12, simpit.w - 25 do
	if simpit.tiles[simpit.floor.ground_row][x] == 0 then pit_x = x; break end
end
if pit_x then
	local hp_p = simpit.hp
	pp.x, pp.y = (pit_x - 0.5) * D.TILE, simpit.floor.ground_y - 100
	pp.vx, pp.vy = 0, 0
	pp.iframe = 0
	for i = 1, 120 do R.update(simpit, 1 / 60, {}) end
	ok(simpit.hp == hp_p - 1 and pp.y + D.SIDE.half_h <= simpit.floor.ground_y + 2, "pit costs 1 HP and spits you back", simpit.hp)
else
	print("note: no pit on seed 5, skipped pit test")
end

-- 7. arena + door + floors -> win ------------------------------------------
local simf = R.make_sim(99)
R.begin(simf)
local pf = simf.player
step(simf, 20, {})
pf.x = simf.arena.trigger_x + 4
pf.y = simf.floor.ground_y - D.SIDE.half_h
pf.vy = 0
step(simf, 2, {})
ok(simf.arena_state == "fighting", "arena triggers and seals")
local alive_ok = true
for _, e in ipairs(simf.enemies) do if e.arena then alive_ok = true end end
local balive = 0
for _, e in ipairs(simf.enemies) do if e.arena and not e.dead then balive = balive + 1 end end
ok(balive > 0, "arena wave spawned", balive)
ok(not simf.door_open, "door shut during the fight")
R.debug_kill_all(simf)
step(simf, 2, {})
ok(simf.arena_state == "cleared" and simf.door_open and not simf.arena.sealed, "killing the wave opens the gate")
-- walk to door and interact through all three biomes
for floor = 1, 3 do
	pf = simf.player
	pf.x = simf.door_x
	pf.y = simf.floor.ground_y - D.SIDE.half_h
	pf.vy = 0
	step(simf, 2, { interact = true })
	if floor < 3 then
		ok(simf.floor_idx == floor + 1, "descend to biome " .. (floor + 1), simf.floor_idx)
		-- clear the next arena then open its door
		pf.x = simf.arena.trigger_x + 4
		pf.y = simf.floor.ground_y - D.SIDE.half_h
		step(simf, 2, {})
		R.debug_kill_all(simf)
		step(simf, 2, {})
	end
end
ok(simf.state == "win", "third gate ends the run in a win", simf.state)

-- 8. fonts, angel, death, baptism -------------------------------------------
local sima = R.make_sim(42)
R.begin(sima)
local pa = sima.player
step(sima, 30, {})
sima.bottles = 0
local f = sima.fonts[1]
pa.x, pa.y = f.x, f.y - D.SIDE.half_h
pa.on_ground = true
pa.vy = 0
step(sima, 2, {})
step(sima, 1, { interact = true })
ok(sima.bottles == D.WATER.max, "refilled at the font", sima.bottles)
local bmax = sima.bottles
step(sima, 1, { interact = true })
ok(f.used and sima.bottles == bmax, "font is one use", sima.bottles)
-- angel
pa.x, pa.y = sima.angel.x, sima.angel.y - D.SIDE.half_h
pa.on_ground = true
pa.vy = 0
step(sima, 2, {})
step(sima, 1, { interact = true })
ok(sima.state == "angel", "angel panel opens", sima.state)
local cost = sima.angel.cost
local offers = sima.angel.offers
ok(#offers == 3 and offers[1] ~= offers[2] and offers[2] ~= offers[3] and offers[1] ~= offers[3], "three distinct offers", #offers)
sima.souls = cost - 1
ok(not R.buy(sima, 1) and sima.state == "angel", "cannot buy short of souls")
sima.souls = cost + 2
ok(R.buy(sima, 1) and sima.souls == 2 and sima.up[offers[1]] == 1, "buys the offered gift and pays", sima.up[offers[1]])
ok(not R.buy(sima, 2), "one gift per angel")
-- death + baptism
local simd = R.make_sim(43)
R.begin(simd)
sima.state = "play"
step(simd, 20, {})
simd.hp = 1
simd.player.iframe = 0
R.hurt_player(simd, 5, simd.player.x + 10)
step(simd, 2, {})
ok(simd.state == "lose", "dying ends the run", simd.state)
local simb = R.make_sim(43)
R.begin(simb)
step(simb, 20, {})
simb.up.baptism = 1
simb.hp = 1
simb.player.iframe = 0
R.hurt_player(simb, 5, simb.player.x + 10)
step(simb, 2, {})
ok(simb.state == "play" and simb.hp == 2 and simb.baptism_used, "second baptism revives once", simb.hp)
simb.player.iframe = 0
R.hurt_player(simb, 5, simb.player.x + 10)
step(simb, 2, {})
ok(simb.state == "lose", "second death sticks", simb.state)

print(string.format("SMOKE %d/%d", pass, pass + fail))
