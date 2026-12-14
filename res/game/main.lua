-- res/game/main.lua -- Undead Redemption: the loom host glue, input, render, UI.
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

-- filled polygon from absolute world points (winding normalised: engine culls back faces)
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

local function in_view(x, y, pad)
	local vw, vh = view.size()
	local cx, cy = camera.pos()
	return x > cx - vw * 0.5 - pad and x < cx + vw * 0.5 + pad
		and y > cy - vh * 0.5 - pad and y < cy + vh * 0.5 + pad
end

local function light_level(sim, wx, wy)
	local pl = sim.player
	local dx, dy = wx - pl.x, wy - pl.y
	local d2 = dx * dx + dy * dy
	local lv = 0
	if d2 < 150 * 150 then lv = 2 elseif d2 < 265 * 265 then lv = 1 end
	local r = sim.room
	if r then
		local lx = r.center_x
		local ly = (r.y0 - 0.5 + r.h * 0.3) * T
		local ex, ey = wx - lx, wy - ly
		local dw2 = ex * ex + ey * ey
		local wl = 0
		if dw2 < 175 * 175 then wl = 2 elseif dw2 < 300 * 300 then wl = 1 end
		if wl > lv then lv = wl end
	end
	return lv
end

local FLOOR_COLS = {
	[0] = {C.stone0, 0x13100d},
	[1] = {C.stone2, 0x31271e},
	[2] = {C.parch0, 0xc4ae83, 0xd0ba8e},
}

-- --------------------------------------------------------------------------
-- world drawing
-- --------------------------------------------------------------------------
local function draw_tiles(sim)
	local vw, vh = view.size()
	local cx, cy = camera.pos()
	local tx1 = max(1, floor((cx - vw * 0.5) / T) + 1)
	local tx2 = min(sim.mapw, floor((cx + vw * 0.5) / T) + 1)
	local ty1 = max(1, floor((cy - vh * 0.5) / T) + 1)
	local ty2 = min(sim.maph, floor((cy + vh * 0.5) / T) + 1)
	for ty = ty1, ty2 do
		local row = sim.tiles[ty]
		for tx = tx1, tx2 do
			local t = row[tx]
			local px, py = (tx - 1) * T, (ty - 1) * T
			if t == 2 then
				local lv = light_level(sim, px + T * 0.5, py + T * 0.5)
				local cols = FLOOR_COLS[lv]
				local pick = ((tx * 7 + ty * 13) % #cols) + 1
				draw.rect(px, py, T, T, cols[pick])
			elseif t == 1 then
				draw.rect(px, py, T, T, C.wall0)
				if light_level(sim, px + T * 0.5, py + T * 0.5) > 0 then
					draw.line(px + 6, py + T - 8, px + T - 8, py + 6, 2, C.wallHatch)
					draw.line(px + 6, py + T * 0.5, px + T * 0.5, py + 6, 2, C.wallHatch)
				end
				local below = sim.tiles[ty + 1] and sim.tiles[ty + 1][tx]
				if below == 2 then
					draw.line(px, py + T - 1.5, px + T, py + T - 1.5, 3, C.wallRim)
				end
			end
		end
	end
end

local function draw_window(r)
	-- 2-tile lancet on the top wall, left of the centre door column
	local c1 = r.x0
	local px = (c1 - 1) * T
	local py = (r.y0 - 2) * T + 6
	local ww = 2 * T
	local hh = T - 12
	draw.rect(px - 5, py - 3, ww + 10, hh + 6, 0x070605)
	draw.rect(px, py, ww, hh, 0x090807)
	local pw = (ww - 6) / 2
	local ph = (hh - 6) / 2
	for i = 0, 1 do
		for j = 0, 1 do
			local col = C.glass[((r.i * 3 + i * 2 + j) % 5) + 1]
			draw.rect(px + 3 + i * (pw + 3), py + 3 + j * (ph + 3), pw, ph, col)
			draw.rect(px + 3 + i * (pw + 3) + 3, py + 3 + j * (ph + 3) + 3, pw - 6, 2, 0xf0e3bd)
		end
	end
	draw.line(px, py + hh * 0.5, px + ww, py + hh * 0.5, 3, C.gold)
end

local function draw_door_seals(sim)
	local r = sim.room
	if not r then return end
	for _, d in ipairs(r.doors) do
		if sim.sealed[d.y * 10000 + d.x] then
			local dx, dy = (d.x - 1) * T, (d.y - 1) * T
			draw.rect(dx, dy, T, T, C.ink)
			draw.rect(dx + 5, dy + T * 0.5 - 5, T - 10, 10, C.wood)
			draw.rect(dx + T * 0.5 - 5, dy + 4, 10, T - 8, C.wood)
			draw.rect(dx + T * 0.5 - 3, dy + T * 0.5 - 3, 6, 6, C.gold)
		end
	end
end

local function draw_puddle(pd, pulse)
	local r = pd.r
	draw.ellipse(pd.x, pd.y, r, r * 0.62, {stroke = C.lapis, width = 3})
	draw.ellipse(pd.x, pd.y, r * 0.62, r * 0.38, {stroke = C.lapisHi, width = 2})
end

local function draw_font(f)
	local x, y = f.x, f.y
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
	local x, y = a.x, a.y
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

local function draw_gate(r)
	local g = r.gate
	local x, y = g.x, g.y
	draw.rect(x - 58, y - 30, 20, 76, 0x2e241b)
	draw.rect(x + 38, y - 30, 20, 76, 0x2e241b)
	draw.rect(x - 58, y - 30, 20, 5, C.gold)
	draw.rect(x + 38, y - 30, 20, 5, C.gold)
	draw.ellipse(x, y - 30, 58, 34, {stroke = 0x3e3023, width = 9})
	draw.rect(x - 38, y - 30, 76, 76, C.ink)
	if r.cleared then
		draw.rect(x - 32, y - 28, 64, 70, C.gold)
		draw.rect(x - 24, y - 12, 48, 50, C.goldHi)
		draw.rect(x - 8, y - 24, 16, 30, C.parch2)
		draw.circle(x, y + 8, 6, C.parch2)
	else
		for i = -2, 2 do
			draw.rect(x + i * 15 - 3, y - 28, 6, 68, C.wood)
		end
		draw.rect(x - 38, y + 2, 76, 8, C.woodHi)
		draw.rect(x - 5, y + 12, 10, 10, 0x3b3b3f)
	end
end

local function draw_puddles(sim)
	for _, pd in ipairs(sim.puddles) do
		if in_view(pd.x, pd.y, 120) then draw_puddle(pd) end
	end
end

local function draw_wisps(sim)
	for _, w in ipairs(sim.wisps) do
		if in_view(w.x, w.y, 60) then
			draw.circle(w.x, w.y, 5, C.gold)
			draw.circle(w.x, w.y, 8 + sin(time.elapsed * 6 + w.age * 5) * 1.2, C.goldHi, false)
		end
	end
end

local function draw_ghoul(sim, e)
	local x, y = e.x, e.y
	local pl = sim.player
	local dx, dy = pl.x - x, pl.y - y
	local d = sqrt(dx * dx + dy * dy)
	if d < 0.01 then d = 0.01 end
	local flash = e.flash > 0
	local body = flash and C.parch2 or C.olive
	draw.ellipse(x, y + e.r - 2, e.r * 0.92, e.r * 0.42, {color = 0x090807})
	draw.circle(x, y, e.r, body)
	draw.circle(x, y, e.r, C.ink2, false)
	local hx, hy = x + dx / d * e.r * 0.5, y + dy / d * e.r * 0.5
	draw.circle(hx, hy, 8, flash and C.parch2 or C.oliveHi)
	draw.circle(hx, hy, 8, C.ink2, false)
	draw.circle(hx - 3, hy - 1, 1.6, C.redHi)
	draw.circle(hx + 3, hy - 1, 1.6, C.redHi)
	draw.line(x - e.r * 0.45, y + e.r * 0.4, x - e.r * 0.45 + dx / d * 13, y + e.r * 0.4 + dy / d * 13, 2, C.oliveHi)
	draw.line(x + e.r * 0.45, y + e.r * 0.4, x + e.r * 0.45 + dx / d * 13, y + e.r * 0.4 + dy / d * 13, 2, C.oliveHi)
	if e.hp < e.max then
		draw.rect(x - 15, y - e.r - 13, 30, 5, C.ink)
		draw.rect(x - 15, y - e.r - 13, 30 * max(0, e.hp) / e.max, 5, C.redHi)
	end
end

local function draw_spirit(sim, e)
	local x, y = e.x, e.y
	if e.spawn_t > 0 then
		local k = 1 - e.spawn_t / 0.45
		draw.circle(x, y, e.r * (1.4 - 0.45 * k), C.ink3, false)
		return
	end
	local pul = sin(sim.time * 3 + e.phase) * 1.4
	local r = e.r + pul
	local col = (e.flash > 0) and C.lapisHi or C.spirit
	-- hollow: outline only, no fill, no shadow
	draw.circle(x, y, r, col, false)
	draw.circle(x, y, r * 0.58, C.spiritDim, false)
	draw.line(x - 6, y + r - 2, x - 9, y + r + 9, 2, col)
	draw.line(x, y + r - 2, x, y + r + 11, 2, col)
	draw.line(x + 6, y + r - 2, x + 9, y + r + 9, 2, col)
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
	local r1, r2 = 20, D.CROSS.reach + 14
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
		-- raise: the cross is drawn back, a thin glint shows the coming arc
		local a = sw.dir - half * 0.85
		draw.line(pl.x + cos(a) * r1, pl.y + sin(a) * r1, pl.x + cos(a) * r2, pl.y + sin(a) * r2, 3, C.parch1)
	elseif t < sw.w + sw.a then
		-- sweep: crescent grows behind the leading edge
		local prog = (t - sw.w) / sw.a
		local head = -half + rad(D.CROSS.arc) * prog
		wedge(sw.dir - half - 0.10, sw.dir + head + 0.10, 0xe8d7aa, r2)
		local ah = sw.dir + head
		draw.line(pl.x + cos(ah) * r1, pl.y + sin(ah) * r1, pl.x + cos(ah) * r2, pl.y + sin(ah) * r2, 5, C.goldHi)
	else
		-- settle: fading arc
		local k = 1 - (t - sw.w - sw.a) / max(0.001, sw.r)
		if k > 0.3 then
			wedge(sw.dir - half, sw.dir + half, 0x8a7a5a, r2 * (0.75 + 0.25 * k))
		end
	end
end

local function draw_player(sim)
	local pl = sim.player
	if pl.iframe > 0 and floor(sim.time * 24) % 2 == 0 then return end
	local x, y = pl.x, pl.y
	local aim = (pl.swing and pl.swing.dir) or pl.aim
	local ax, ay = cos(aim), sin(aim)
	draw.ellipse(x, y + 15, 14, 6, {color = 0x0b0907})
	fill_poly({{x - 12, y + 15}, {x + 12, y + 15}, {x + 8, y - 7}, {x - 8, y - 7}}, C.ink2)
	draw.line(x - 12, y + 15, x + 12, y + 15, 2, C.parch0)
	draw.circle(x, y - 10, 8, C.ink2)
	draw.circle(x, y - 10, 8, C.parch0, false)
	draw.circle(x - 2 + ax * 2, y - 10 + ay * 1.5, 1.5, C.parch2)
	draw.circle(x + 2 + ax * 2, y - 10 + ay * 1.5, 1.5, C.parch2)
	local hx, hy = x + ax * 13, y + ay * 13
	local tx, ty = x + ax * 30, y + ay * 30
	draw.line(hx, hy, tx, ty, 4, C.gold)
	local nx, ny = -ay, ax
	local mx, my = hx + (tx - hx) * 0.62, hy + (ty - hy) * 0.62
	draw.line(mx - nx * 8, my - ny * 8, mx + nx * 8, my + ny * 8, 4, C.goldHi)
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

function M.draw()
	local sim = S
	if not sim then return end
	local vw, vh = view.size()
	local cx, cy = camera.pos()
	draw.rect(cx - vw * 0.5, cy - vh * 0.5, vw, vh, C.ink)
	draw_tiles(sim)
	for _, r in ipairs(sim.rooms) do
		if in_view(r.center_x, r.center_y, 420) then draw_window(r) end
	end
	draw_door_seals(sim)
	for _, r in ipairs(sim.rooms) do
		if in_view(r.center_x, r.center_y, 420) then
			if r.type == "font" and r.font and in_view(r.font.x, r.font.y, 120) then
				draw_font(r.font)
			elseif r.type == "angel" and r.angel and in_view(r.angel.x, r.angel.y, 140) then
				draw_angel(r.angel)
			elseif r.type == "exit" and r.gate and in_view(r.gate.x, r.gate.y, 160) then
				draw_gate(r)
			end
		end
	end
	draw_puddles(sim)
	draw_wisps(sim)
	for _, e in ipairs(sim.enemies) do
		if not e.dead and in_view(e.x, e.y, 80) then
			if e.kind == "ghoul" then draw_ghoul(sim, e) else draw_spirit(sim, e) end
		end
	end
	for _, p in ipairs(sim.projectiles) do
		draw.circle(p.x, p.y, 6, C.lapisHi)
		draw.circle(p.x, p.y, 6, C.ink2, false)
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
	ui.text_center(D.TITLE, vw * 0.5, vh * 0.16, 50, C.goldHi)
	ui.text_center("A PENITENT ROGUELIKE", vw * 0.5, vh * 0.16 + 68, 20, C.parch1)
	ui.text_center("Three floors. Three sins. One gate.", vw * 0.5, vh * 0.4, 30, C.paper2)
	ui.text_center("Undo what you did.", vw * 0.5, vh * 0.4 + 44, 30, C.paper2)
	ui.text_center("The cross breaks bone. Only holy water touches what has no body.", vw * 0.5, vh * 0.58, 20, C.parch1)
	ui.text_center("WASD move  ·  MOUSE aim  ·  LMB / O cross  ·  RMB / P holy water  ·  E speak, drink, descend", vw * 0.5, vh * 0.58 + 34, 20, C.parch1)
	if floor(time.elapsed * 1.6) % 2 == 0 then
		ui.text_center("ENTER  or  CLICK  —  BEGIN A PENANCE", vw * 0.5, vh * 0.76, 30, C.gold)
	end
	ui.text_center("seed " .. sim.seed, vw * 0.5, vh - 30, 10, C.parch0)
	if ui.button(ui.id("title_start"), 0, vh * 0.45, vw, vh * 0.55) then pending.start = true end
end

local function draw_hud(sim, vw, vh)
	local xr = vw - 24
	local y = 16
	local fl = "FLOOR " .. D.FLOOR_NUM[sim.floor_idx] .. "  ·  " .. D.FLOOR_NAMES[sim.floor_idx]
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

	-- sin slip
	local sw, sh = 700, 58
	local sx, sy = (vw - sw) * 0.5, vh - sh - 18
	panel(sx, sy, sw, sh, C.paper, C.paperEdge)
	ui.text("SIN " .. D.FLOOR_NUM[sim.floor_idx], sx + 14, sy + 8, 10, C.inkTextDim)
	local sin = sim.sins[sim.floor_idx] or ""
	ui.text_center(sin, vw * 0.5, sy + 24, 20, C.inkText)

	local pr = R.prompt(sim)
	if pr then ui.text_center(pr, vw * 0.5, vh - sh - 62, 20, C.parch2) end
	if sim.msg and sim.msg_t > 0 then
		ui.text_center(sim.msg, vw * 0.5, vh * 0.17, 30, C.goldHi)
	end
end

local function draw_angel_panel(sim, vw, vh)
	local r = sim.room
	if not r or not r.angel then return end
	local a = r.angel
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
		ui.text_center("FLOOR " .. D.FLOOR_NUM[sim.floor_idx] .. "  ·  " .. D.FLOOR_NAMES[sim.floor_idx] .. "  ·  " .. fmt_time(sim.time), vw * 0.5, py + 96, 20, C.inkText)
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
	local mx, my = input.mouse()
	local vw, vh = view.size()
	local cx, cy = camera.pos()
	return {
		mx = mx - vw * 0.5 + cx,
		my = my - vh * 0.5 + cy,
		move_x = input.axis("move_x"),
		move_y = input.axis("move_y"),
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
	-- loom passes the module table first (self, dt); direct calls pass only dt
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
	local r = sim.room
	if r then camera.follow(r.center_x, r.center_y, 1) end
	if sim.shake > 0.15 then camera.shake(sim.shake) end
end

function M.init()
	package.path = package.path .. ";res/game/?.lua;"
	input.bind{
		move_x = {pos = {"key.d", "key.right"}, neg = {"key.a", "key.left"}},
		move_y = {pos = {"key.s", "key.down"}, neg = {"key.w", "key.up"}},
		cross = {"mouse.left", "key.o"},
		water = {"mouse.right", "key.p"},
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
function M._set_state(st)
	R.debug_state(S, st)
end

return M
