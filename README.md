# Undead Redemption

A repent roguelike for the **Undo Something** theme — theme tie-in: your sin
ledger has three lines, every floor you clear strikes one, and the run ends with
"YOUR SIN IS UNDONE".

You are a sinner with a cross used as a bat and three bottles of holy water,
descending three generated floors of a dead cathedral. Ghouls are solid — the
cross breaks them. Spirits are hollow: they walk through walls and through you,
and the cross passes straight through them. Only holy water can exorcise a
spirit, and a spirit leaves a soul behind. Trade souls to an angel for one of
three gifts. Clear the third gate and it is finished. Die and you die in your
sin.

Built on the local [loom](../loom) engine (Odin + raylib, Lua game layer).

## Run

    ln -sfn ../loom/build/loom build/loom      # once
    ./run.sh                                    # uses DISPLAY=:0 (WSLg is fine)

    UR_SEED=1234 ./run.sh                       # replay an exact dungeon
    UR_STATE=play|angel|win|lose ./run.sh       # jump straight to a screen
    LOOM_HUD=0 ./run.sh                         # hide engine debug block

## Controls

    WASD / arrows     move
    mouse             aim
    LMB  or  O        swing the cross (ghouls only)
    RMB  or  P        throw holy water (ghouls a little, spirits a lot)
    E                 speak to the angel / drink from the font / descend the gate
    LEFT / RIGHT (A/D) choose a gift in the angel panel
    ENTER / SPACE / click   begin, take the selected gift
    R  or click       new penance after death / victory

## The loop

- Three floors: 9 / 10 / 11 rooms on a 7x7 cell grid, seeded. Start room is
  safe; every other combat room seals its doors when you enter and opens them
  when its wave is dead. The exit room's gate (top centre) takes you down; the
  floor 3 gate ends the run.
- Ghoul (olive, solid): 4 HP, two cross hits. Collides with walls, pillars and
  you.
- Spirit (hollow outline, no shadow): 4 HP, drifts through pillars, walls and
  you. Cross damage = 0. One bottle of water kills it; on death it drops a
  golden soul wisp.
- Cross: 0.42 s cooldown, 110° arc, 52 px reach, 2 dmg to ghouls only.
- Holy water: 3 bottles, splash radius 56 px, 4 dmg to spirits, 2 dmg to
  ghouls. Bottles refill only at a font (2 per floor, one use each).
- Angel: 1 per floor in a safe room. E opens the panel: 3 distinct generated
  offers, cost 4 / 5 / 6 souls on floors 1 / 2 / 3, one gift per angel you can
  come back later if you are short.
- Ten upgrades: Zeal, Quick Hands, Deeper Vessel, Isaiah's Reach, Sandals,
  Weight of the Spirit, Soul Draw, Transfiguration, Second Baptism,
  Consecration.
- Death is permanent; a new run rolls a new seed. No meta-progression.

## Files

    res/game/data.lua      every tunable number, colour, name and word list
    res/game/rng.lua       seeded Park-Miller PRNG (no math.random in the sim)
    res/game/mapgen.lua    cells -> rooms, corridors, walls, pillars, props, spawns
    res/game/rules.lua     the whole simulation, pure Lua, deterministic
    res/game/main.lua      loom host hooks, input, rendering, UI
    shots/                 screenshots taken with --shot

## Deliberately not in v1

No audio, no boss entity, no extra enemy types, no save/meta-progression,
no gamepad, no test suite yet.
