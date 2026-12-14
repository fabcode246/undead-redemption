# Undead Redemption — dead-cells branch (side-view)

The same repent roguelike, rebuilt as a side-scrolling action platformer in the
spirit of Dead Cells (theme: **Undo Something** — three sins on the ledger, one
struck per biome, "YOUR SIN IS UNDONE" after the third gate).

Branch map: `main` keeps the top-down room build; `dead-cells` is this one.

Built on the local [loom](../loom) engine (Odin + raylib, Lua game layer).

## Run

    ln -sfn ../loom/build/loom build/loom      # once
    ./run.sh                                    # uses DISPLAY=:0 (WSLg is fine)
    UR_SEED=1234 ./run.sh                       # replay an exact run
    UR_STATE=play|angel|win|lose ./run.sh       # jump to a screen
    lua tests/smoke.lua                         # 43 pure-sim checks, no engine

## Controls

    A / D  or  arrows      run
    SPACE                  jump (hold higher; coyote + buffer included)
    S + SPACE              drop through a one-way plank
    SHIFT  or  K           roll (i-frames 0.22 s, passes through enemies)
    O  or  LMB             cross: light swing, then heavy combo swing
    W + O                  swing the cross upward
    P  or  RMB             holy water: lobbed arc, splashes on landing
    S + P                  short toss at your feet
    E                      speak to the angel / drink from the font / take the gate
    LEFT / RIGHT (A/D)     choose a gift in the angel panel
    ENTER / SPACE / click  begin, take the selected gift
    R  or  click           new penance after death / victory

## What changed from the top-down build

- One continuous generated biome per floor (156 / 172 / 188 tiles wide, one
  screen tall): ground slabs with 2-tile pits, one-way planks on rows 9/7/5,
  a safe start, 2 fonts, 1 angel, roamers, and a sealed exit arena before the
  gate at the far right.
- Platformer body: gravity 1600, run 220 px/s, jump 640 (about 128 px apex),
  coyote 0.10 s, jump buffer 0.14 s, variable jump height, roll 340 px/s for
  0.32 s with 0.22 s i-frames and a 0.50 s tail cooldown, S+SPACE drop-through.
- Cross is facing-based (no mouse aim; mouse only for menus):
  light swing 0.05 / 0.09 / 0.10 s, 2 dmg, 60 px reach, 430 knockback;
  heavy follow-up 0.07 / 0.11 / 0.14 s, 3 dmg, 68 px reach, 780 knockback,
  0.34 s stun.  W + O swings up.  Light+heavy kills a ghoul.  Spirits stay
  immune — hollow, fly through everything, cross passes through.
- Holy water is now a lobbed arc (vx 330, vy -300, gravity 1200): lands about
  180 px ahead when thrown from the ground; S + P is a short toss that bursts
  right in front.  3 bottles, splash 56 px (4 dmg spirits, 2 dmg ghouls),
  refilled only at a font.  Souls drift down to the floor after an air kill.
- Ghouls are walkers with gravity, in three varieties that all deal 1 contact
  damage:
    olive ghoul   4 HP  — baseline: chase 92 px/s, 0.42 s wind-up, 0.2 s lunge, 1 s cooldown
    purple tank  10 HP  — same damage and chase, bigger (r 18), 0.46 s wind-up,
                          0.5 s recovery, takes 45% knockback (kb_scale 0.45),
                          always drops 1 soul; two full light+heavy combos kill it
    pale runner   3 HP  — chase 150 px/s, 0.26 s wind-up, 0.4 s lunge at 400 px/s,
                          0.34 s recovery, one heavy swing (3 dmg) kills it
  Roll through the lunge or jump over it.
- Spawn mix per biome (ghouls / runners / tanks): 6/2/1, 7/3/2, 8/4/3 (9 / 12 / 15
  roamers); spirits 5 / 7 / 9; arena wave: ghoul+runner + 1 spirit, then
  ghoul+tank+runner + 2 spirits.  Crossing the arena line seals the gate
  with a barrier; killing every arena enemy opens it and the exit door.
- Pits cost 1 HP and spit you back to the last solid ground.
- Angels, fonts, souls, 10 upgrades, sin ledger, win/lose, seed system and the
  palette/UI carried over from the top-down build.

## Files

    res/game/data.lua      side-view physics, swing tables, enemy stats, words
    res/game/rng.lua       seeded Park-Miller PRNG
    res/game/mapgen.lua    biome generator + reachability validation
    res/game/rules.lua     side-view simulation (pure Lua, deterministic)
    res/game/main.lua      loom hooks, input, renderer, UI
    tests/smoke.lua        pure-sim smoke checks (43)
    shots/                 screenshots

## Deliberately not in v2 yet

No audio, no boss, no permanent unlocks, no extra weapons, no save.
