-- res/game/data.lua -- every tunable number, colour and word in one place.

local D = {}

D.TITLE = "UNDEAD REDEMPTION"

-- Geometry. Tiles are 56 px; a floor is a 7x7 grid of 16x12-tile cells.
D.TILE = 56
D.COLS, D.ROWS = 7, 7
D.CELL_W, D.CELL_H = 16, 12
D.ROOM_COUNTS = {9, 10, 11}
D.ROOM_W = {8, 10, 12}
D.ROOM_H = {6, 8}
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
	paper = 0xe7d8b2, paper2 = 0xf1e5c6, paper3 = 0xd3c39c, paperEdge = 0x2a1d12,
	inkText = 0x1d1610, inkTextDim = 0x5a4a36,
	wood = 0x6a4a2b, woodHi = 0x8f663a,
	glass = {0x2f5fb3, 0x9c2f2c, 0xd9a441, 0x4f7a4a, 0x6a3fa0},
}
D.PLAYER = {hp = 6, speed = 150, r = 13, iframe = 0.9}
D.CROSS = {
	windup = 0.05, active = 0.10, recover = 0.12, -- phases: raise, sweep, settle
	quick_recover = 0.04, quick_min = 0.06,
	arc = 120, reach = 62, dmg = 2, lunge = 18, buffer = 0.15,
	kb = 540, kb_decay = 9, stun = 0.22, weight_kb = 1.35, weight_stun = 0.6,
	hitstop = 0.055, assist_cone = 30, assist_margin = 26,
}
D.GHOUL = {hp = 4, speed = 70, r = 15, dmg = 1}
D.SPIRIT = {hp = 4, speed = 42, r = 14, dmg = 1, wobble = 22, freq = 2.2}
D.WATER = {max = 3, range = 240, flight = 0.35, radius = 56, dmg_ghoul = 2, dmg_spirit = 4, cd = 0.45}
D.SOUL = {magnet = 80, magnet_draw = 190, pick = 24, speed = 250, ghoul_drop = 0.2}
D.ANGEL_COST = {4, 5, 6}
D.ANGEL_REACH = 88
D.FONT_REACH = 74
D.GATE_REACH = 100
D.FLOOR_BUDGET = {4, 5, 6}
D.EXIT_EXTRA = 2

D.UPGRADES = {
	{id = "zeal", name = "ZEAL", desc = "Cross strikes harder. +1 damage.", max = 3},
	{id = "quick", name = "QUICK HANDS", desc = "Swing again sooner. -0.04s recovery.", max = 2},
	{id = "vessel", name = "DEEPER VESSEL", desc = "Carry one more holy water. Refilled.", max = 2},
	{id = "reach", name = "ISAIAH'S REACH", desc = "Splash reaches further. +14 radius.", max = 2},
	{id = "sandals", name = "SANDALS", desc = "Walk faster. +12% speed.", max = 2},
	{id = "weight", name = "WEIGHT OF THE SPIRIT", desc = "Heavy knockback, long stun on ghouls.", max = 1},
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
