# UMBRA — Outrun the Dark

A roguelike platformer written in Lua for [LÖVE 11.x](https://love2d.org).
A wall of darkness is consuming the world from the left. Run right through a freshly generated level, grab weapons, skills and shrine boons, then kill **the Devourer** at the end. You can play solo or in online co-op with up to 4 players.

**Play in your browser:** https://jont2k.github.io/umbra/ (singleplayer)

## Run it on desktop (needed for co-op)

1. Install LÖVE 11.4 or newer from https://love2d.org
2. Run the game, either way:
   - Download [`umbra.love`](https://jont2k.github.io/umbra/umbra.love) and double-click it, or
   - clone this repo and run `love .` inside the folder.
   On Windows, if `love` isn't on your PATH, drag the folder (or `umbra.love`) onto `love.exe`. On macOS, run `/Applications/love.app/Contents/MacOS/love .`

## Build the web version

```
zip -9 -r umbra.love main.lua conf.lua src
npx love.js -c -t "UMBRA" -m 67108864 umbra.love web
```
`-c` (compatibility mode) is needed for GitHub Pages, because Pages can't send the headers that the threaded build requires. Online co-op is desktop-only, since browsers can't open raw UDP sockets.

## Controls

| Input | Action |
|---|---|
| A / D | Move |
| W (or Space) | Jump; hold for a higher jump |
| S | Drop through platforms / fast-fall |
| Mouse | Aim |
| Left click | Shoot |
| Right click (or Shift) | Use your active skill |
| Q / mouse wheel / 1–2 | Swap between the pistol and your special weapon |
| 1 / 2 / 3 or click | Pick a boon at a shrine |
| Esc | Pause / menu |

## How a run works

- **The darkness** starts behind you and speeds up over time. It also rushes forward if you dawdle. Standing in it drains HP fast. Enemies it catches are consumed.
- **Levels** are generated from a seed: gaps, steps, platform bridges over pits, cover blocks and floating ledges. Every run is different. Falling into a pit costs 15 HP and puts you back on solid ground.
- **Weapons** come from glowing crates. The Lantern Pistol is infinite; special weapons have ammo and drop back to the pistol when empty.
  - Scattergun (7-pellet spread, recoil), Ember SMG (fast), Lightspear (pierces everything), Flare Launcher (arcing explosive), Prism Ricochet (bounces off walls 3×)
- **Skills** come from blue orbs, one active slot: Shadowstep dash (i-frames), Radiant Shield, Sunburst (shoves the darkness back and stuns enemies), Blink, Overcharge (double fire rate).
- **Shrines** (golden flames) heal 30% and offer 1 of 3 boons: +max HP, +damage, +fire rate, extra air jump, piercing, life-steal, speed, cooldown reduction, darkness resistance, more ammo.
- **Enemies always telegraph their attacks.** Red zones and lines show where an attack will land, fill up as it charges, and flash once they're locked in:
  - **Crawler**: a red lane shows its lunge path.
  - **Spitter**: a laser sight tracks you, then locks and flashes before it fires.
  - **Shade**: paints a strike column under you, then smites it.
  - **Brute**: raises its fists while a shockwave zone appears on the ground both sides. Jump over it.
- **The Devourer** (boss) cycles through beam volleys, a tracking slam, orb barrages, floor eruptions and summons. At 50% HP it enrages: faster wind-ups, more beams, double waves, and shockwaves from its slam.

## Co-op (online, up to 4 players)

- One player picks **Host Co-op**. The lobby shows their LAN IP.
- Everyone else picks **Join Co-op** and types that IP.
- The host presses **Enter** to start. After a run, the host presses Enter again to start a new level for everyone.
- The game uses **UDP port 22122**. It works on a LAN out of the box. Over the internet, the host needs to forward that UDP port, or you can all join a virtual LAN like Tailscale or ZeroTier and use those IPs.
- If you die, you become a ghost. A living ally who reaches a shrine revives everyone at 50% HP. The run is lost only when everyone is down.
- Boss HP and enemy HP scale with player count.

Under the hood, the host is authoritative for enemies, the boss, the darkness, enemy projectiles, pickups and everyone's HP. Each player simulates their own movement and shooting, so controls feel instant. Messages are encoded with a small custom serializer, so no remote code is ever `load()`ed.

## Code map

```
main.lua          menus, lobby, state machine, LÖVE callbacks
conf.lua          window settings
src/data.lua      ALL tunables: weapons, skills, perks, enemy stats  <- start here to tweak
src/level.lua     procedural level + boss arena generation
src/player.lua    movement (coyote time, jump buffer, air jumps), shooting, skills, perks
src/enemies.lua   enemy AI state machines with telegraphs
src/boss.lua      the Devourer
src/game.lua      world update, darkness, bullets, damage, shrines, netcode, rendering, HUD
src/physics.lua   tile collision (solid + one-way platforms)
src/net.lua       lua-enet wrapper (bundled with LÖVE)
src/serialize.lua safe message encoder/decoder
```

### Easy extensions
- **New weapon:** add an entry to `D.weapons` and its id to `D.weaponPool` (fields: `dmg, rate, speed, spread, count, life, size, ammo`, plus optional `pierce, bounces, gravity, explode, recoil, trail`).
- **New boon:** add to `D.perks`, then handle its id in `Player:applyPerk`.
- **New enemy:** add stats to `D.enemies`, write `E.<kind>(e, dt, game)` in `enemies.lua` (set `e.tele` during the wind-up), add a draw branch, and add it to `randomEnemy` in `level.lua`.
- **Difficulty:** darkness speed is in `Game:hostUpdate`; level length and enemy density are in `Level.generate`.
