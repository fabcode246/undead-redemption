-- res/game/data.lua -- dead-cells branch: side-view tunables, colours, words.

local D = {}

D.TITLE = "UNDEAD REDEMPTION"
D.TILE = 56
D.FLOOR_NAMES = {"THE THRESHOLD", "THE CHOIR", "THE SANCTUM"}
D.FLOOR_NUM = {"I", "II", "III"}

-- Palette: ink, candle-lit parchment, oxblood, gold, lapis, olive.
D.C = {
	ink = 0x0f0c0a, ink2 = 0x1a1410, ink3 = 0x2a211a,
	stone0 = 0x15110e, stone1 = 0x1c1612, stone2 = 0x2c231b, stone3 = 0x3a2d21,
	parch0 = 0xb9a47c, parch1 = 0xd8c497, parch2 = 0xefe0b8,
	wall0 = 0x0b0908, wallHatch = 0x2a2019, wallRim = 0x543f2a,
	red = 0x9c2b26, redHi = 0xd74a3c,
	gold = 0xd6a646, goldHi = 0xf3d27a,
	lapis = 0x3567c4, lapisHi = 0x8ab5ff,
	olive = 0x656f3e, oliveHi = 0x99a35e,
	spirit = 0xb9cfe2, spiritDim = 0x6f88a0,
	violet = 0x6a4a8c, violetHi = 0x9c78c2,
	runner = 0x9ba245, runnerHi = 0xccd478,
	paper = 0xe7d8b2, paper2 = 0xf1e5c6, paper3 = 0xd3c39c, paperEdge = 0x2a1d12,
	inkText = 0x1d1610, inkTextDim = 0x5a4a36,
	wood = 0x6a4a2b, woodHi = 0x8f663a,
	glass = {0x2f5fb3, 0x9c2f2c, 0xd9a441, 0x4f7a4a, 0x6a3fa0},
}

-- Side-view physics and level layout.
D.SIDE = {
	gravity = 1600, max_fall = 950,
	speed = 220, accel = 2400, friction = 2800,
	jump = 640, coyote = 0.10, jump_buf = 0.14, jump_cut = 0.45,
	roll_speed = 340, roll_time = 0.32, roll_iframe = 0.22, roll_cd = 0.50,
	drop_time = 0.22,
	half_w = 11, half_h = 16,
	combo_window = 0.42,
	water_vx = 330, water_vy = -300, water_g = 1200, water_life = 0.75,
	camera_look = 80,
	pit_damage = 1,
	ROWS = 13, GROUND_ROW = 11,
	WIDTHS = {156, 172, 188},
	GHOULS = {9, 12, 15}, SPIRITS = {5, 7, 9},
	GHOUL_MIX = {
		{ghoul = 6, runner = 2, tank = 1},
		{ghoul = 7, runner = 3, tank = 2},
		{ghoul = 8, runner = 4, tank = 3},
	},
	ARENA_GHOULS = {
		{"ghoul", "runner"},
		{"ghoul", "tank", "runner"},
		{"ghoul", "tank", "runner"},
	},
}

D.CROSS = {arc = 130, buffer = 0.15, kb_decay = 9, hitstop = 0.055, quick_recover = 0.03, quick_min = 0.05}

D.SIDE_SWING = {
	light = {w = 0.05, a = 0.09, r = 0.10, dmg = 2, reach = 60, kb = 430, stun = 0.18, lunge = 14},
	heavy = {w = 0.07, a = 0.11, r = 0.14, dmg = 3, reach = 68, kb = 780, stun = 0.34, lunge = 22},
}

D.PLAYER = {hp = 6, iframe = 0.9}

-- Ghoul varieties: all deal the same contact damage (1).
--   ghoul  : olive, 4 HP, the baseline walker
--   tank   : purple, 10 HP, bulkier, shrugs off knockback, always drops a soul
--   runner : pale yellow-green, 3 HP, much faster with a shorter wind-up
D.GHOUL_KINDS = {
	ghoul = {
		hp = 4, r = 15, dmg = 1, kb_scale = 1.0, soul_drop = 0.20,
		patrol = 45, chase = 92, aggro_x = 430, aggro_y = 180,
		windup_range = 112, windup = 0.42, lunge = 330, lunge_t = 0.20, recover = 0.45, cd = 1.0,
	},
	tank = {
		hp = 10, r = 18, dmg = 1, kb_scale = 0.45, soul_drop = 1.0,
		patrol = 38, chase = 92, aggro_x = 430, aggro_y = 180,
		windup_range = 116, windup = 0.46, lunge = 330, lunge_t = 0.22, recover = 0.50, cd = 1.0,
	},
	runner = {
		hp = 3, r = 12, dmg = 1, kb_scale = 1.2, soul_drop = 0.20,
		patrol = 60, chase = 150, aggro_x = 470, aggro_y = 190,
		windup_range = 96, windup = 0.26, lunge = 400, lunge_t = 0.16, recover = 0.34, cd = 0.8,
	},
}
D.GHOUL = D.GHOUL_KINDS.ghoul
D.SPIRIT = {hp = 4, r = 14, dmg = 1, speed = 64, aggro = 560, wobble = 28, freq = 2.2}

D.WATER = {max = 3, radius = 56, dmg_ghoul = 2, dmg_spirit = 4, cd = 0.45}
D.SOUL = {magnet = 80, magnet_draw = 190, pick = 26, speed = 260, ghoul_drop = 0.2}
D.ANGEL_COST = {4, 5, 6}
D.ANGEL_REACH = 86
D.FONT_REACH = 78
D.DOOR_REACH = 96

D.UPGRADES = {
	{id = "zeal", name = "ZEAL", desc = "Cross strikes harder. +1 damage.", max = 3},
	{id = "quick", name = "QUICK HANDS", desc = "Swing again sooner. -0.03s recovery.", max = 2},
	{id = "vessel", name = "DEEPER VESSEL", desc = "Carry one more holy water. Refilled.", max = 2},
	{id = "reach", name = "ISAIAH'S REACH", desc = "Splash reaches further. +14 radius.", max = 2},
	{id = "sandals", name = "SANDALS", desc = "Run faster. +12% speed.", max = 2},
	{id = "weight", name = "WEIGHT OF THE SPIRIT", desc = "Heavier knockback, longer stun on ghouls.", max = 1},
	{id = "draw", name = "SOUL DRAW", desc = "Souls fly to you. Spirits give +1 soul.", max = 1},
	{id = "transfig", name = "TRANSFIGURATION", desc = "+2 max HP, and heal 2.", max = 2},
	{id = "baptism", name = "SECOND BAPTISM", desc = "Once a run, rise from a killing blow at 2 HP.", max = 1},
	{id = "consecration", name = "CONSECRATION", desc = "Splash leaves a puddle that burns enemies.", max = 1},
}
D.UP_BY_ID = {}
D.UP_IDS = {}
for i, u in ipairs(D.UPGRADES) do
	D.UP_BY_ID[u.id] = u
	D.UP_IDS[i] = u.id
end

D.SINS = {
	"You turned the stranger from your door.",
	"You kept back the worker's wage.",
	"You called your brother a fool.",
	"You swore falsely on your neighbour's name.",
	"You took what was set aside for the poor.",
	"You forsook the widow in her need.",
	"You coveted your neighbour's field.",
	"You bore false witness at the gate.",
	"You hardened your heart against the beggar.",
	"You loved the praise of men more than the right.",
	"You buried the talent given into your hand.",
	"You feasted while the orphan went hungry.",
	"You made a promise and broke it at your ease.",
	"You mocked the lame man at the roadside.",
	"You counted your neighbour as a stranger.",
	"You kept silence when the innocent was condemned.",
	"You did to the least of these what you would not bear.",
	"You forgot the pit from which you were dug.",
}

D.ANGEL_NAMES = {
	"Serahel", "Camael", "Zophiel", "Hananel", "Tariel", "Eremiel", "Nisrok", "Adonijah",
	"Melchiah", "Sariel", "Uzziel", "Barachiel", "Jophiel", "Raziel", "Peniel", "Hagith",
}
D.ANGEL_TITLES = {
	"Keeper of the First Seal", "The Quiet Doorkeeper", "Lantern of the Threshold",
	"Who Weighs the Soul", "The Patient Scribe", "Warden of the Choir", "The Open-Handed",
	"Bearer of the Ledger", "The Second Lamp", "Keeper of the Third Seal",
	"The Unhurried", "Watchman of the Sanctum",
}
D.ANGEL_PALETTES = {
	{robe = 0xd9c48b, wing = 0xe9dcb6, aura = 0xf0c96a, trim = 0x8e2a2a},
	{robe = 0xc9d2e8, wing = 0xe6ecf7, aura = 0x8ab5ff, trim = 0x3567c4},
	{robe = 0xe2c9b0, wing = 0xf1e2d0, aura = 0xf4d585, trim = 0x9c2b26},
	{robe = 0xb9c9a8, wing = 0xdfe8d2, aura = 0x9fa962, trim = 0x4f7a4a},
	{robe = 0xd8c2c2, wing = 0xf0dede, aura = 0xd6483c, trim = 0x2a1d12},
}

return D
