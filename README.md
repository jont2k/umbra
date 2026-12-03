# UMBRA — Fuge Tenebras

A melee roguelike platformer set in a painted Renaissance Italy, written in Lua for [LÖVE 11.x](https://love2d.org).
A wall of darkness is swallowing the world from the left. Run right through five Cantos, from the rooftops of Florence through the catacombs, a cathedral building site and the Venetian lagoon to a palace. Parry what the shadows throw at you, and slay **Il Divoratore**, the black sun, at the end. Play solo or in online co-op with up to 4 players.

**Play in your browser:** https://jont2k.github.io/umbra/ (singleplayer)

Fonts: [Cinzel](https://github.com/googlefonts/cinzel) and [EB Garamond](https://github.com/octaviopardo/EBGaramond12), both under the SIL Open Font License.

## Run it on desktop (needed for co-op)

1. Install LÖVE 11.4 or newer from https://love2d.org
2. Run the game, either way:
   - Download [`umbra.love`](https://jont2k.github.io/umbra/umbra.love) and double-click it, or
   - clone this repo and run `love .` inside the folder.
   On Windows, if `love` isn't on your PATH, drag the folder (or `umbra.love`) onto `love.exe`. On macOS, run `/Applications/love.app/Contents/MacOS/love .`

## Build the web version

```
zip -9 -r umbra.love main.lua conf.lua src assets
npx love.js -c -t "UMBRA" -m 67108864 umbra.love web
```
`-c` (compatibility mode) is needed for GitHub Pages, because Pages can't send the headers that the threaded build requires. Online co-op is desktop-only, since browsers can't open raw UDP sockets.

## Controls

| Input | Action |
|---|---|
| A / D | Move |
| W (or Space) | Jump; hold for a higher jump |
| S | Drop through scaffolds / fast-fall |
| Mouse | Aim your blade |
| Left click (hold) | Strike; chain hits into a combo that ends in a finisher |
| Right click (or F) | Parry |
| Shift (or E) | Use your relic skill |
| 1 / 2 / 3 or click | Choose a virtue at an altar |
| Esc | Pause / menu |

## The journey: five Cantos

A run crosses five Cantos, each harder than the last, with its own level pieces, foes and palette. Your blade, relic, virtues and HP carry over. Walk through the gilded **Porta** at the end of each Canto to go on; Il Divoratore waits at the end of the fifth.

| Canto | Setting | What's new |
|---|---|---|
| I · La Città | Rooftops of Florence at sunset | Gaps, steps, scaffold bridges, floating ledges |
| II · Le Catacombe | Torchlit bone halls | Low crypt tunnels under a vaulted ceiling, spike pits, Landsknechts |
| III · Il Cantiere | The unfinished cathedral | Scaffold climbs to high walkways, rope lifts up cliffs, Bombardieri |
| IV · La Laguna | Venice's drowned canals | Gondolas ferrying you across canals, hops between mooring posts |
| V · Il Palazzo | The Devourer's palace | Marble colonnades, spiked halls under gliding chandeliers, then the boss |

Each Canto spawns more foes with more HP, the darkness starts faster, and from Canto II on some foes are gilded **elites** (+80% HP, +30% damage, wearing a gold crown).

**Unlocks:** the furthest Canto you reach is saved. Singleplayer lets you begin at any unlocked Canto, and so does a co-op host (A/D in the lobby). Starting later gives you a random blade plus one virtue per Canto skipped.

## Combat

- **Combos:** every blade has a combo chain (shown as dots in the HUD). The last hit is a **finisher**: more damage, a wider arc, bigger knockback, and it staggers light foes.
- **Parry (RMB/F):** a short guard window. A hit that lands during it is negated, and:
  - melee attackers (hounds, Landsknechts, gargoyle strikes) are **stunned**;
  - missiles are **thrown back** at your enemies;
  - parrying Il Divoratore's slam knocks it to the floor, **staggered** and taking +50% damage.
  A successful parry resets your parry and readies a **riposte**: your next strike deals double damage.
- **Stunned foes** take double damage (triple with the rapier).
- **Swings cut missiles** out of the air.
- **Downward strikes** in mid-air bounce you off whatever you hit (pogo).

### Blades (found on the ground; picking one up drops your current blade)
| Blade | Style |
|---|---|
| Spada | Balanced arming sword, 3-hit combo (starting weapon) |
| Stocco Rapier | Fast, long, narrow thrusts; triple-damage ripostes |
| Spadone | Two-handed greatsword: slow, huge arc, heavy knockback |
| Alabarda | Halberd: longest reach, sweeping chops |
| Twin Stiletti | Very fast daggers, 4-hit combo |
| Mazza | War hammer; its finisher cracks the ground in a shockwave |

### Relic skills (one slot)
Passo Lungo (dash), Aegis (invulnerability), Lux (shoves the darkness back and stuns foes), Fumo (smoke teleport), Furia (attack speed), Archibugio (piercing wheellock shot).

### Virtues (pick 1 of 3 at each altar; altars also heal 30%)
Fortitudo (+max HP), Ira (+damage), Celeritas (+attack speed), Levitas (+air jump), Longa Manus (+reach), Sanguis (heal per kill), Velocitas (+speed), Prudentia (-cooldowns), Lumen (darkness resistance), Constantia (longer parry, parries heal).

### Foes (every attack is telegraphed in red, then flashes when locked in)
- **Ombra Hound:** a red lane shows its pounce.
- **Plague Doctor:** a sight line tracks you, locks, then a vial is thrown (parry it back!).
- **Gargoyle:** marks a column of falling stone beneath you.
- **Landsknecht:** heaves his hammer while a shockwave zone appears on the ground; jump it or parry it.
- **Bombardiere:** lights a fuse while a blast circle marks where his bomb will land.
- **Il Divoratore** (boss): beam volleys, a tracking slam, rings of missiles, floor eruptions and summons. Enrages at half health.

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
src/data.lua      ALL tunables: blades, skills, virtues, enemy stats, palette  <- start here
src/level.lua     procedural level + boss arena generation
src/player.lua    movement (coyote time, jump buffer, air jumps), combos, parry, skills, character art
src/enemies.lua   enemy AI state machines with telegraphs
src/boss.lua      the Devourer
src/game.lua      world update, darkness, swing resolution, parries, altars, netcode, rendering, HUD
assets/fonts/     Cinzel + EB Garamond (SIL Open Font License, see OFL-*.txt)
src/physics.lua   tile collision (solid + one-way platforms)
src/net.lua       lua-enet wrapper (bundled with LÖVE)
src/serialize.lua safe message encoder/decoder
```

### Easy extensions
- **New blade:** add an entry to `D.weapons` and its id to `D.weaponPool` (fields: `dmg, rate, reach, arc, combo, finisher, knock, lunge, len`, plus optional `thrust, slow, pole, twin, quake, riposte`).
- **New virtue:** add to `D.perks`, then handle its id in `Player:applyPerk`.
- **New foe:** add stats to `D.enemies`, write `E.<kind>(e, dt, game)` in `enemies.lua` (set `e.tele` during the wind-up and pass `e` as the source to `hurtPlayersInRect` so it can be parried), add a draw branch, and add it to `randomEnemy` in `level.lua`.
- **Difficulty:** each Canto's length, foe weights, elite chance and darkness speed are in `D.stages`; parry timing is in `D.parry`.
- **New level piece:** write a builder `S.<name>()` in `Level.generate` (it advances `x`, may change the ground height `gh`, and can add spawns, loot or moving platforms), then give it a weight in a Canto's `segs`.
