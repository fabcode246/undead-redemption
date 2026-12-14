-- res/game/main.lua -- dead-cells branch: side-view renderer, input, UI.
package.path = package.path .. ";res/game/?.lua;"

local D = require("data")
local R = require("rules")

local M = {}
local S = nil
local pending = {}
local seed_n = 0

local floor, min, max, sqrt, abs = math.floor, math.min, math.max, math.sqrt, math.abs
local cos, sin, rad = math.cos, math.sin, math.rad
local T = D.TILE
local C = D.C
local SIDE = D.SIDE

-- --------------------------------------------------------------------------
-- small helpers
-- --------------------------------------------------------------------------
local function tw(s, size) return #s * size * 0.56 end

local function wrap(s, size, maxw)
	local words = {}
	for w in s:gmatch("%S+") do words[#words + 1] = w end
	local lines, cur, n = {}, "", 0
	local cpl = max(1, floor(maxw / (size * 0.56)))
	for _, w in ipairs(words) do
		if n == 0 then
			cur, n = w, #w
		elseif n + 1 + #w <= cpl then
			cur, n = cur .. " " .. w, n + 1 + #w
		else
			lines[#lines + 1] = cur
			cur, n = w, #w
		end
	end
	if n > 0 then lines[#lines + 1] = cur end
	return lines
end

local function fmt_time(t)
	return string.format("%d:%02d", floor(t / 60), floor(t % 60))
end

local function fill_poly(pts, color)
	local n = #pts
	if n < 3 then return end
	local cx, cy = 0, 0
	for _, p in ipairs(pts) do cx = cx + p[1]; cy = cy + p[2] end
	cx, cy = cx / n, cy / n
	local area = 0
	for i = 1, n do
		local p1, p2 = pts[i], pts[(i % n) + 1]
		area = area + (p1[1] * p2[2] - p2[1] * p1[2])
	end
	local loc = {}
	for i = 1, n do loc[i] = {pts[i][1] - cx, pts[i][2] - cy} end
	if area < 0 then
		local rev = {}
		for i = n, 1, -1 do rev[#rev + 1] = loc[i] end
		loc = rev
	end
	draw.poly(cx, cy, 0, 0, {points = loc, color = color})
end

local function light_level(sim, wx, wy)
	local pl = sim.player
	local dx, dy = wx - pl.x, wy - pl.y
	local d2 = dx * dx + dy * dy
	if d2 < 175 * 175 then return 2 end
	if d2 < 320 * 320 then return 1 end
	return 0
end

local function cam_target(sim)
	local vw = view.size()
	local pl = sim.player
	local tx = pl.x + (pl.facing or 1) * SIDE.camera_look
	tx = min(max(tx, vw * 0.5), sim.w * T - vw * 0.5)
	return tx, sim.h * T * 0.5
end

-- --------------------------------------------------------------------------
-- world drawing: background, tiles, props
-- --------------------------------------------------------------------------
local function draw_background(sim, cx, cy, vw, vh)
	local spacing = 11 * T
	local span = (vw * 0.5) / 0.55 + spacing
	local i0 = floor((cx - span) / spacing)
	local i1 = floor((cx + span) / spacing)
	for i = i0, i1 do
		local bwx = cx + (i * spacing - cx) * 0.55
		draw.rect(bwx - 22, cy - vh * 0.5, 44, vh, 0x130f0d)
		draw.line(bwx - 22, cy - vh * 0.5, bwx - 22, cy + vh * 0.5, 2, 0x1d1713)
		draw.line(bwx + 22, cy - vh * 0.5, bwx + 22, cy + vh * 0.5, 2, 0x1d1713)
		local wx = bwx + spacing * 0.55 * 0.5
		local ww, wh = 2 * T, 4.4 * T
		local wy = 54
		draw.rect(wx - ww * 0.5 - 6, wy - 6, ww + 12, wh + 12, 0x0b0908)
		draw.rect(wx - ww * 0.5, wy, ww, wh, 0x090807)
		local cols, rows = 3, 6
		local pw = (ww - (cols + 1) * 3) / cols
		local ph = (wh - (rows + 1) * 3) / rows
		for c = 0, cols - 1 do
			for r2 = 0, rows - 1 do
				local col = C.glass[((i * 3 + c * 2 + r2) % 5) + 1]
				draw.rect(wx - ww * 0.5 + 3 + c * (pw + 3), wy + 3 + r2 * (ph + 3), pw, ph, col)
			end
		end
		draw.rect(wx - ww * 0.5 - 10, wy + wh + 6, ww + 20, 6, 0x241c16)
		if i % 2 == 0 then
			draw.line(wx + 32, 0, wx + 32, 108, 3, 0x241c16)
			draw.circle(wx + 32, 114, 6, 0x241c16)
		end
	end
end

local function draw_tiles(sim, cx, cy, vw, vh)
	local tx1 = max(1, floor((cx - vw * 0.5) / T) + 1)
	local tx2 = min(sim.w, floor((cx + vw * 0.5) / T) + 1)
	local ty1 = max(1, floor((cy - vh * 0.5) / T) + 1)
	local ty2 = min(sim.h, floor((cy + vh * 0.5) / T) + 1)
	for ty = ty1, ty2 do
		local row = sim.tiles[ty]
		for tx = tx1, tx2 do
			local t = row[tx]
			local px, py = (tx - 1) * T, (ty - 1) * T
			if t == 1 then
				local lv = light_level(sim, px + T * 0.5, py + T * 0.5)
				local body = (lv == 2 and 0x3a2d20) or (lv == 1 and 0x241c15) or 0x14100c
				draw.rect(px, py, T, T, body)
				local above = (ty > 1) and sim.tiles[ty - 1][tx] or 0
				if above ~= 1 and above ~= 3 then
					local strip = (lv == 2 and 0xd8c497) or (lv == 1 and 0x8a7550) or 0x4a3a28
					draw.rect(px, py, T, 10, strip)
					if lv >= 1 then draw.line(px, py + 10, px + T, py + 10, 2, 0x120e0b) end
				end
				if lv >= 1 then
					draw.line(px + 8, py + T - 8, px + T - 10, py + 20, 2, 0x2a2019)
				end
			elseif t == 3 then
				local lv = light_level(sim, px + T * 0.5, py + T * 0.25)
				local slab = (lv == 2 and C.woodHi) or (lv == 1 and C.wood) or 0x3a2a1c
				local top = (lv == 2 and C.parch1) or (lv == 1 and 0x8a7550) or 0x4a3a28
				draw.rect(px, py, T, 14, slab)
				draw.rect(px, py, T, 5, top)
				draw.line(px, py + 14, px + T, py + 14, 2, 0x0d0a08)
				draw.line(px + 10, py + 14, px + 10, py + 21, 2, slab)
				draw.line(px + T - 10, py + 14, px + T - 10, py + 21, 2, slab)
			end
		end
	end
end

local function draw_font(f)
	local x, y = f.x, f.y - 10
	draw.ellipse(x, y + 8, 27, 11, {color = 0x120f0c})
	draw.ellipse(x, y + 4, 26, 12, {color = 0x4a3c2e, stroke = C.ink, width = 2})
	if not f.used then
		draw.ellipse(x, y + 2, 18, 8, {color = C.lapis})
		draw.ellipse(x, y, 11, 4, {color = C.lapisHi})
	else
		draw.ellipse(x, y + 2, 18, 8, {color = 0x241d16})
	end
	draw.line(x - 9, y - 14, x + 9, y - 14, 4, C.gold)
	draw.line(x, y - 22, x, y - 6, 4, C.gold)
end

local function draw_angel(a)
	local x, y = a.x, a.y - 38
	local pal = a.palette
	draw.ellipse(x, y + 36, 44, 10, {color = 0x0b0907})
	draw.rect(x - 40, y + 22, 80, 16, 0x3a2d21)
	draw.rect(x - 40, y + 22, 80, 4, C.gold)
	draw.rect(x - 34, y + 38, 68, 6, 0x241b14)
	draw.rect(x - 48, y + 4, 7, 20, C.parch1)
	draw.circle(x - 44, y, 4, C.goldHi)
	fill_poly({{x - 10, y - 18}, {x - 46, y - 44}, {x - 52, y - 10}, {x - 16, y + 8}}, pal.wing)
	fill_poly({{x + 10, y - 18}, {x + 46, y - 44}, {x + 52, y - 10}, {x + 16, y + 8}}, pal.wing)
	fill_poly({{x - 22, y + 24}, {x + 22, y + 24}, {x + 12, y - 16}, {x - 12, y - 16}}, pal.robe)
	draw.line(x, y - 14, x, y + 22, 3, pal.trim)
	draw.line(x - 22, y + 24, x + 22, y + 24, 2, pal.trim)
	draw.circle(x, y - 26, 10, C.parch2)
	draw.circle(x, y - 26, 10, C.ink2, false)
	draw.circle(x, y - 44, 13, C.gold, false)
	draw.circle(x - 4, y - 27, 1.5, C.ink)
	draw.circle(x + 4, y - 27, 1.5, C.ink)
	draw.line(x - 4, y - 8, x - 10, y - 2, 2, pal.wing)
end

local function draw_door(sim)
	local x, y = sim.door_x, sim.door_y
	draw.rect(x - 54, y - 120, 18, 120, 0x2e241b)
	draw.rect(x + 36, y - 120, 18, 120, 0x2e241b)
	draw.rect(x - 58, y - 124, 116, 12, 0x3e3023)
	draw.rect(x - 58, y - 124, 116, 4, C.gold)
	if sim.door_open then
		draw.rect(x - 36, y - 112, 72, 112, C.gold)
		draw.rect(x - 26, y - 96, 52, 96, C.goldHi)
		draw.rect(x - 10, y - 84, 20, 46, C.parch2)
		draw.circle(x, y - 26, 8, C.parch2)
	else
		draw.rect(x - 36, y - 112, 72, 112, 0x3a2818)
		for i = -2, 2 do
			draw.rect(x + i * 14 - 3, y - 108, 6, 108, C.wood)
		end
		draw.rect(x - 36, y - 62, 72, 8, C.woodHi)
		draw.rect(x - 5, y - 38, 10, 10, 0x3b3b3f)
	end
end

local function draw_barrier(sim)
	if sim.arena and sim.arena.sealed then
		local bx = (sim.arena.seal_tx - 0.5) * T
		local top = sim.floor.ground_y - 7 * T
		draw.rect(bx - 7, top, 14, 7 * T, 0x6e2a24)
		draw.rect(bx - 2, top, 4, 7 * T, C.redHi)
		for k = 0, 9 do
			local yy = top + 20 + k * 38
			if (floor(time.elapsed * 6) + k) % 2 == 0 then
				draw.poly(bx, yy, 4, 9, {color = C.goldHi, rot = 45})
			else
				draw.poly(bx, yy, 4, 6, {color = C.redHi, rot = 45})
			end
		end
	end
end

-- --------------------------------------------------------------------------
-- actors
-- --------------------------------------------------------------------------
local function draw_ghoul(sim, e)
	local x, y = e.x, e.y
	local feet = y + e.r
	local f = e.face or 1
	local flash = e.flash > 0
	local v = e.variant or "ghoul"
	local lean = 0
	local body, head, limb
	if v == "tank" then
		body, head, limb = C.violet, C.violetHi, C.violetHi
	elseif v == "runner" then
		body, head, limb = C.runner, C.runnerHi, C.runnerHi
	else
		body, head, limb = C.olive, C.oliveHi, C.oliveHi
	end
	if e.state == "windup" then
		lean = -7 * f
		if v == "tank" then body = 0x8a4a86 elseif v == "runner" then body = 0xb8a03a else body = 0xa9573f end
	elseif e.state == "lunge" then
		lean = 9 * f
	end
	if flash then body, head, limb = C.parch2, C.parch2, C.parch2 end
	local rh = (v == "runner") and e.r * 0.72 or e.r * 0.85
	draw.ellipse(x, feet - 2, 18, 5, {color = 0x0b0907})
	draw.line(x - 8 + lean, y + 6, x - 11 + lean, feet, 4, C.ink2)
	draw.line(x + 8 + lean, y + 6, x + 11 + lean, feet, 4, C.ink2)
	draw.ellipse(x + lean, y + 2, e.r, rh, {color = body, stroke = C.ink2, width = 2})
	if v == "tank" then
		-- back plate ridges: sells the bulk
		draw.ellipse(x + lean, y + 1, e.r * 0.62, rh * 0.55, {stroke = C.ink2, width = 2})
		draw.line(x + lean - e.r * 0.5, y - 4, x + lean + e.r * 0.5, y - 4, 2, C.ink2)
	end
	local hx = x + lean + f * (e.r * 0.82)
	local hy = y - ((v == "runner") and 3 or 5)
	local hr = (v == "runner") and 7 or 9
	draw.circle(hx, hy, hr, flash and C.parch2 or head)
	draw.circle(hx, hy, hr, C.ink2, false)
	draw.circle(hx + f * 3, hy - 1, 1.8, C.redHi)
	if v == "runner" then
		-- swept-back ear spike and a speed line when it is on the move
		fill_poly({{hx - f * 4, hy - 5}, {hx - f * 13, hy - 10}, {hx - f * 5, hy + 1}}, head)
		if e.state == "chase" or e.state == "lunge" then
			draw.line(x - f * (e.r + 6), y + 4, x - f * (e.r + 20), y + 4, 2, C.runnerHi)
		end
	end
	draw.line(x + lean + f * 6, y + 4, x + lean + f * 24, y + 12, 3, limb)
	if e.state == "windup" then
		draw.poly(hx, hy - 28, 4, 8, {color = C.redHi, rot = 45})
		draw.circle(hx, hy - 28, 12, C.redHi, false)
	end
	if e.spawn_t > 0 then
		draw.circle(x, y, e.r * (1.4 - 0.45 * (1 - e.spawn_t / 0.45)), C.ink3, false)
	end
	if e.hp < e.max then
		draw.rect(x - 18, y - e.r - 18, 36, 5, C.ink)
		draw.rect(x - 18, y - e.r - 18, 36 * max(0, e.hp) / e.max, 5, C.redHi)
	end
end

local function draw_spirit(sim, e)
	local x, y = e.x, e.y
	if e.spawn_t > 0 then
		draw.circle(x, y, e.r * (1.4 - 0.45 * (1 - e.spawn_t / 0.45)), C.ink3, false)
		return
	end
	local pul = sin(sim.time * 3 + e.phase) * 1.4
	local r = e.r + pul
	local col = (e.flash > 0) and C.lapisHi or C.spirit
	-- hollow: outline only, no fill, no shadow
	draw.circle(x, y, r, col, false)
	draw.circle(x, y, r * 0.58, C.spiritDim, false)
	draw.line(x - 6, y + r - 2, x - 9, y + r + 10, 2, col)
	draw.line(x, y + r - 2, x, y + r + 12, 2, col)
	draw.line(x + 6, y + r - 2, x + 9, y + r + 10, 2, col)
	draw.circle(x - 4.5, y - 2, 2.2, C.lapisHi)
	draw.circle(x + 4.5, y - 2, 2.2, C.lapisHi)
	if e.flash > 0 then
		draw.circle(x, y, r + 4, C.lapisHi, false)
	end
end

local function draw_swing(sim)
	local pl = sim.player
	local sw = pl.swing
	if not sw then return end
	local half = rad(D.CROSS.arc) * 0.5
	local r1, r2 = 20, sw.def.reach + 14
	local function wedge(a0, a1, col, rr)
		if a1 - a0 < 0.03 then return end
		local pts = {}
		pts[#pts + 1] = {pl.x + cos(a0) * r1, pl.y + sin(a0) * r1}
		local steps = 7
		for i = 0, steps do
			local a = a0 + (a1 - a0) * (i / steps)
			pts[#pts + 1] = {pl.x + cos(a) * rr, pl.y + sin(a) * rr}
		end
		pts[#pts + 1] = {pl.x + cos(a1) * r1, pl.y + sin(a1) * r1}
		fill_poly(pts, col)
	end
	local t = sw.t
	if t < sw.w then
		local a = sw.dir - half * 0.85 * (sw.mode == "up" and -1 or (pl.facing or 1))
		draw.line(pl.x + cos(a) * r1, pl.y + sin(a) * r1, pl.x + cos(a) * r2, pl.y + sin(a) * r2, 3, C.parch1)
	elseif t < sw.w + sw.a then
		local prog = (t - sw.w) / sw.a
		local head = sw.dir - half + rad(D.CROSS.arc) * prog
		wedge(sw.dir - half - 0.10, head + 0.10, 0xe8d7aa, r2)
		draw.line(pl.x + cos(head) * r1, pl.y + sin(head) * r1, pl.x + cos(head) * r2, pl.y + sin(head) * r2, 5, C.goldHi)
	else
		local k = 1 - (t - sw.w - sw.a) / max(0.001, sw.r)
		if k > 0.3 then
			wedge(sw.dir - half, sw.dir + half, 0x8a7a5a, r2 * (0.75 + 0.25 * k))
		end
	end
end

local function draw_player(sim)
	local pl = sim.player
	local x, y = pl.x, pl.y
	local feet = y + SIDE.half_h
	if pl.roll_t > 0 then
		draw.ellipse(x, feet - 3, 20, 6, {color = 0x0b0907})
		draw.circle(x, y + 5, 15, C.ink2)
		draw.circle(x, y + 5, 15, C.parch0, false)
		draw.line(x - 8, y + 2, x + 8, y + 8, 3, C.gold)
		return
	end
	if pl.iframe > 0 and floor(sim.time * 24) % 2 == 0 then return end
	local f = pl.facing or 1
	local aim = (pl.swing and pl.swing.dir) or ((f > 0) and 0 or math.pi)
	local ax, ay = cos(aim), sin(aim)
	draw.ellipse(x, feet - 2, 16, 5, {color = 0x0b0907})
	-- cloak in three-quarter side view
	fill_poly({{x - 12, feet}, {x + 12 * f, feet}, {x + 8 * f, y - 8}, {x - 8 * f, y - 8}}, C.ink2)
	draw.line(x - 12, feet, x + 12 * f, feet, 2, C.parch0)
	-- hood
	draw.circle(x + 2 * f, y - 12, 8, C.ink2)
	draw.circle(x + 2 * f, y - 12, 8, C.parch0, false)
	draw.circle(x + 5 * f, y - 12, 1.6, C.parch2)
	-- cross held toward aim
	local hx, hy = x + ax * 12, y - 2 + ay * 12
	local tx, ty = x + ax * 30, y - 2 + ay * 30
	draw.line(hx, hy, tx, ty, 4, C.gold)
	local nx, ny = -ay, ax
	local mx, my = hx + (tx - hx) * 0.62, hy + (ty - hy) * 0.62
	draw.line(mx - nx * 8, my - ny * 8, mx + nx * 8, my + ny * 8, 4, C.goldHi)
	if not pl.on_ground then
		draw.line(x - 10 * f, feet - 4, x - 15 * f, feet + 3, 2, C.parch0)
	end
end

local function draw_fx(sim)
	for _, f in ipairs(sim.fx) do
		if f.kind == "dot" then
			local k = 1 - f.t / f.dur
			if k > 0 then
				draw.circle(f.x, f.y, max(0.6, f.size * k), f.color)
			end
		elseif f.kind == "ring" then
			local k = f.t / f.dur
			local rr = f.r * (0.35 + 0.65 * k)
			draw.ellipse(f.x, f.y, rr, rr, {stroke = f.color, width = 3})
		end
	end
end

local function draw_puddle(pd)
	local r = pd.r
	draw.ellipse(pd.x, pd.y - 3, r, 10, {stroke = C.lapis, width = 3})
	draw.ellipse(pd.x, pd.y - 3, r * 0.62, 6, {stroke = C.lapisHi, width = 2})
end

function M.draw()
	local sim = S
	if not sim then return end
	local vw, vh = view.size()
	local cx, cy = camera.pos()
	draw.rect(cx - vw * 0.5, cy - vh * 0.5, vw, vh, C.ink)
	draw_background(sim, cx, cy, vw, vh)
	draw_tiles(sim, cx, cy, vw, vh)
	draw_barrier(sim)
	-- props
	if math.abs(sim.angel.x - cx) < vw * 0.5 + 160 then draw_angel(sim.angel) end
	for _, f in ipairs(sim.fonts) do
		if math.abs(f.x - cx) < vw * 0.5 + 120 then draw_font(f) end
	end
	if math.abs(sim.door_x - cx) < vw * 0.5 + 160 then draw_door(sim) end
	for _, pd in ipairs(sim.puddles) do
		if math.abs(pd.x - cx) < vw * 0.5 + 140 then draw_puddle(pd) end
	end
	for _, w in ipairs(sim.wisps) do
		if math.abs(w.x - cx) < vw * 0.5 + 80 then
			draw.circle(w.x, w.y, 5, C.gold)
			draw.circle(w.x, w.y, 8 + sin(time.elapsed * 6 + w.age * 5) * 1.2, C.goldHi, false)
		end
	end
	for _, e in ipairs(sim.enemies) do
		if not e.dead and math.abs(e.x - cx) < vw * 0.5 + 120 then
			if e.kind == "ghoul" then draw_ghoul(sim, e) else draw_spirit(sim, e) end
		end
	end
	for _, p in ipairs(sim.projectiles) do
		draw.circle(p.x, p.y, 6, C.lapisHi)
		draw.circle(p.x, p.y, 6, C.ink2, false)
		draw.circle(p.x - p.vx * 0.02, p.y - p.vy * 0.02, 3, C.lapis)
	end
	draw_swing(sim)
	draw_player(sim)
	draw_fx(sim)
end

-- --------------------------------------------------------------------------
-- UI
-- --------------------------------------------------------------------------
local function panel(x, y, w, h, fill, edge)
	ui.rect(x, y, w, h, fill)
	ui.rect(x, y, w, 4, edge)
	ui.rect(x, y + h - 4, w, 4, edge)
	ui.rect(x, y, 4, h, edge)
	ui.rect(x + w - 4, y, 4, h, edge)
end

local function draw_title(sim, vw, vh)
	ui.rect(0, 0, vw, vh, C.ink, 190)
	ui.text_center(D.TITLE, vw * 0.5, vh * 0.13, 50, C.goldHi)
	ui.text_center("A PENITENT ROGUELIKE", vw * 0.5, vh * 0.13 + 68, 20, C.parch1)
	ui.text_center("Three biomes. Three sins. One gate.", vw * 0.5, vh * 0.36, 30, C.paper2)
	ui.text_center("Undo what you did.", vw * 0.5, vh * 0.36 + 44, 30, C.paper2)
	ui.text_center("The cross breaks bone. Only holy water touches what has no body.", vw * 0.5, vh * 0.54, 20, C.parch1)
	ui.text_center("A/D move  ·  SPACE jump  ·  SHIFT or K roll  ·  S + SPACE drop through planks  ·  E interact", vw * 0.5, vh * 0.54 + 32, 20, C.parch1)
	ui.text_center("O or LMB cross  (hold W + O to swing up)  ·  P or RMB holy water", vw * 0.5, vh * 0.54 + 60, 20, C.parch1)
	if floor(time.elapsed * 1.6) % 2 == 0 then
		ui.text_center("ENTER  or  CLICK  —  BEGIN A PENANCE", vw * 0.5, vh * 0.78, 30, C.gold)
	end
	ui.text_center("seed " .. sim.seed, vw * 0.5, vh - 30, 10, C.parch0)
	if ui.button(ui.id("title_start"), 0, vh * 0.45, vw, vh * 0.55) then pending.start = true end
end

local function draw_hud(sim, vw, vh)
	local xr = vw - 24
	local y = 16
	local fl = "BIOME " .. D.FLOOR_NUM[sim.floor_idx] .. "  ·  " .. D.FLOOR_NAMES[sim.floor_idx]
	ui.text(fl, xr - tw(fl, 20), y, 20, C.parch1)

	local yy = y + 32
	local hp_w = sim.max_hp * 18
	local hx0 = xr - hp_w
	for i = 1, sim.max_hp do
		local on = i <= sim.hp
		local px = hx0 + (i - 1) * 18
		ui.rect(px, yy, 14, 14, on and C.redHi or C.ink3)
		if on then ui.rect(px + 2, yy + 2, 4, 4, C.paper2) end
	end
	local nb = R.max_bottles(sim)
	local bw = nb * 16
	local bx0 = hx0 - 26 - bw
	for i = 1, nb do
		local px = bx0 + (i - 1) * 16
		local on = i <= sim.bottles
		local col = on and C.lapisHi or C.ink3
		if sim.dry_flash > 0 then col = C.redHi end
		ui.rect(px + 2, yy + 4, 9, 12, col)
		ui.rect(px + 4, yy, 5, 5, col)
	end
	local s_txt = "SOULS " .. sim.souls
	ui.text(s_txt, bx0 - 22 - tw(s_txt, 20), yy - 2, 20, C.gold)

	local sw, sh = 700, 58
	local sx, sy = (vw - sw) * 0.5, vh - sh - 18
	panel(sx, sy, sw, sh, C.paper, C.paperEdge)
	ui.text("SIN " .. D.FLOOR_NUM[sim.floor_idx], sx + 14, sy + 8, 10, C.inkTextDim)
	local sin = sim.sins[sim.floor_idx] or ""
	ui.text_center(sin, vw * 0.5, sy + 24, 20, C.inkText)

	local pr = R.prompt(sim)
	if pr then ui.text_center(pr, vw * 0.5, vh - sh - 62, 20, C.parch2) end
	if sim.msg and sim.msg_t > 0 then
		ui.text_center(sim.msg, vw * 0.5, vh * 0.15, 30, C.goldHi)
	end
end

local function draw_angel_panel(sim, vw, vh)
	local a = sim.angel
	if not a then return end
	ui.rect(0, 0, vw, vh, C.ink, 175)
	local pw, ph = 880, 500
	local px, py = (vw - pw) * 0.5, (vh - ph) * 0.5
	panel(px, py, pw, ph, C.paper, C.paperEdge)
	ui.text_center(a.name, vw * 0.5, py + 20, 40, C.inkText)
	ui.text_center(a.title, vw * 0.5, py + 70, 20, C.inkTextDim)
	ui.text("SOULS  " .. sim.souls, px + pw - 170, py + 26, 20, C.inkText)
	ui.text_center("Take one gift, and give what you have gathered.", vw * 0.5, py + 98, 20, C.inkTextDim)
	local n = #a.offers
	local cw, ch, gap = 262, 292, 20
	local total = n * cw + max(0, n - 1) * gap
	local cx0 = (vw - total) * 0.5
	local cy0 = py + 134
	for i, id in ipairs(a.offers) do
		local u = D.UP_BY_ID[id]
		local maxed = (sim.up[id] or 0) >= u.max
		local afford = (sim.souls >= a.cost) and not a.sold and not maxed
		local x = cx0 + (i - 1) * (cw + gap)
		local bg = afford and C.paper2 or C.paper3
		if sim.angel_sel == i and not a.sold then
			ui.rect(x - 6, cy0 - 6, cw + 12, ch + 12, C.goldHi)
		end
		panel(x, cy0, cw, ch, bg, C.paperEdge)
		local lines = wrap(u.name, 20, cw - 28)
		for k, ln in ipairs(lines) do
			ui.text_center(ln, x + cw * 0.5, cy0 + 16 + (k - 1) * 22, 20, C.inkText)
		end
		local dl = wrap(u.desc, 20, cw - 28)
		for k, ln in ipairs(dl) do
			ui.text_center(ln, x + cw * 0.5, cy0 + 78 + (k - 1) * 24, 20, C.inkTextDim)
		end
		local foot, fcol
		if a.sold then
			foot, fcol = "GIVEN", C.inkTextDim
		elseif maxed then
			foot, fcol = "ALREADY FULL", C.inkTextDim
		elseif afford then
			foot, fcol = a.cost .. " SOULS", C.red
		else
			foot, fcol = "NEED " .. (a.cost - sim.souls) .. " MORE", C.red
		end
		ui.text_center(foot, x + cw * 0.5, cy0 + ch - 50, 20, fcol)
		ui.text_center("RANK " .. (sim.up[id] or 0) .. " / " .. u.max, x + cw * 0.5, cy0 + ch - 24, 10, C.inkTextDim)
		if ui.button(ui.id("angel_card_" .. i), x, cy0, cw, ch) then
			pending.buy = i
		end
	end
	ui.text_center("LEFT / RIGHT  choose        ENTER / CLICK  take        E  leave", vw * 0.5, py + ph - 40, 20, C.inkText)
end

local function draw_end_panel(sim, vw, vh, won)
	ui.rect(0, 0, vw, vh, C.ink, 190)
	local pw, ph = 840, won and 520 or 380
	local px, py = (vw - pw) * 0.5, (vh - ph) * 0.5
	panel(px, py, pw, ph, C.paper, C.paperEdge)
	if won then
		ui.text_center("IT IS FINISHED", vw * 0.5, py + 22, 50, C.inkText)
		ui.text_center("YOUR SIN IS UNDONE", vw * 0.5, py + 86, 30, C.red)
		for i = 1, 3 do
			local s = sim.sins[i] or ""
			local y = py + 142 + (i - 1) * 36
			local w = tw(s, 20)
			local x = (vw - w) * 0.5
			ui.text(s, x, y, 20, C.inkTextDim)
			ui.rect(x - 8, y + 11, w + 16, 3, C.red)
		end
		ui.text_center(string.format("TIME %s   ·   KILLS %d   ·   SOULS GIVEN %d", fmt_time(sim.time), sim.stats.kills, sim.souls), vw * 0.5, py + 268, 20, C.inkText)
		ui.text_center("R  or  CLICK  —  begin another penance", vw * 0.5, py + 412, 30, C.gold)
		ui.text_center("seed " .. sim.seed, vw * 0.5, py + 474, 10, C.inkTextDim)
		if ui.button(ui.id("win_restart"), px, py, pw, ph) then pending.restart = true end
	else
		ui.text_center("YOU DIE IN YOUR SIN.", vw * 0.5, py + 24, 40, C.red)
		ui.text_center("BIOME " .. D.FLOOR_NUM[sim.floor_idx] .. "  ·  " .. D.FLOOR_NAMES[sim.floor_idx] .. "  ·  " .. fmt_time(sim.time), vw * 0.5, py + 96, 20, C.inkText)
		ui.text_center("KILLS " .. sim.stats.kills .. "   ·   SOULS LEFT " .. sim.souls .. "   ·   SEED " .. sim.seed, vw * 0.5, py + 134, 20, C.inkTextDim)
		ui.text_center("R  or  CLICK  —  rise again", vw * 0.5, py + 284, 30, C.inkText)
		if ui.button(ui.id("lose_restart"), px, py, pw, ph) then pending.restart = true end
	end
end

function M.draw_ui()
	local sim = S
	if not sim then return end
	local vw, vh = view.size()
	if sim.state == "title" then
		draw_title(sim, vw, vh)
	elseif sim.state == "play" then
		draw_hud(sim, vw, vh)
	elseif sim.state == "angel" then
		draw_angel_panel(sim, vw, vh)
	elseif sim.state == "win" then
		draw_end_panel(sim, vw, vh, true)
	elseif sim.state == "lose" then
		draw_end_panel(sim, vw, vh, false)
	end
end

-- --------------------------------------------------------------------------
-- input + update
-- --------------------------------------------------------------------------
local function read_inp()
	return {
		move_x = input.axis("move_x"),
		move_y = input.axis("move_y"),
		jump_pressed = input.pressed("jump"),
		jump_held = input.down("jump"),
		roll_pressed = input.pressed("roll"),
		cross = input.down("cross"),
		cross_pressed = input.pressed("cross"),
		water = input.pressed("water"),
		interact = input.pressed("interact"),
		confirm = input.pressed("confirm"),
		close = input.pressed("cancel"),
		sel_prev = input.pressed("sel_prev"),
		sel_next = input.pressed("sel_next"),
		start = input.pressed("confirm"),
		restart = input.pressed("restart"),
	}
end

function M.update(self, dt)
	if type(self) == "number" then dt = self end
	dt = dt or (1 / 60)
	local sim = S
	if not sim then return end

	local inp = read_inp()
	if pending.start then inp.start = true; pending.start = false end
	if pending.restart then inp.restart = true; pending.restart = false end
	local click_buy = pending.buy
	pending.buy = nil

	if sim.state == "title" then
		if inp.start then R.begin(sim) end
	elseif sim.state == "win" or sim.state == "lose" then
		if inp.restart then
			seed_n = seed_n + 1
			local ns = floor(os.time() % 1000000) * 37 + seed_n * 7919 + (sim.seed % 9973)
			S = R.make_sim(ns)
			R.begin(S)
			sim = S
		end
	elseif sim.state == "angel" then
		if click_buy then R.buy(sim, click_buy) end
		R.update(sim, dt, inp)
	else
		R.update(sim, dt, inp)
	end

	sim = S
	-- camera: one screen tall, horizontal lookahead, clamped to the biome
	local s2 = S
	if s2 then
		local r_ = s2
		local tx, ty = cam_target(r_)
		camera.follow(tx, ty, 1)
		if r_.shake > 0.15 then camera.shake(r_.shake) end
	end
end

function M.init()
	input.bind{
		move_x = {pos = {"key.d", "key.right"}, neg = {"key.a", "key.left"}},
		move_y = {pos = {"key.s", "key.down"}, neg = {"key.w", "key.up"}},
		jump = {"key.space"},
		roll = {"key.shift", "key.k"},
		cross = {"key.o", "mouse.left"},
		water = {"key.p", "mouse.right"},
		interact = {"key.e"},
		confirm = {"key.enter", "key.space"},
		restart = {"key.r"},
		cancel = {"key.escape"},
		sel_prev = {"key.left", "key.a"},
		sel_next = {"key.right", "key.d"},
	}
	pending = {}
	local seed = tonumber(os.getenv("UR_SEED") or "")
	if not seed or seed <= 0 then seed = floor(os.time() % 1000000000) end
	S = R.make_sim(seed)
	local st = os.getenv("UR_STATE")
	if st and st ~= "" then R.debug_state(S, st) end
end

-- test / tool hooks
function M._sim() return S end

return M
