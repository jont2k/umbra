# UMBRA: Outrun the Gloom

A high-fantasy roguelike platformer written in Lua for [LÖVE 11.x](https://love2d.org).
The Gloom, a tide of living shadow, is swallowing the realm from the west. Run right through five chapters (each rolls one of two settings, from a thatched village at dusk and moonlit elven ruins to candlelit barrows, a dwarven forge, a witch's bog and pirate galleons). Every chapter ends with a boss: slay it and the portcullis rises. Fight up close with blades and hammers or from range with a longbow or an ember staff. Earn gold from every kill, spend it with the wandering merchant, and build your run from relics that change how you fight. Play solo or in online co-op with up to 4 players.

**Play in your browser:** https://jont2k.github.io/umbra/ (singleplayer)

Fonts: [Uncial Antiqua](https://fonts.google.com/specimen/Uncial+Antiqua), [Alegreya SC](https://fonts.google.com/specimen/Alegreya+SC) and [Alegreya Sans](https://fonts.google.com/specimen/Alegreya+Sans), all under the SIL Open Font License.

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
| S | Drop through bridges / fast-fall |
| Mouse | Aim |
| Left click (hold) | Strike or shoot; chain attacks into a combo that ends in a finisher |
| Right click (or F) | Parry |
| Shift | Dodge roll (brief invulnerability; once per jump in the air) |
| E | Cast your spell |
| Q | Trade with a nearby merchant |
| 1 / 2 / 3 or click | Choose a relic at a shrine or after a boss |
| 1–6 / R / Q (in the shop) | Buy an item / new stock / leave |
| F3 | Show hitboxes (enemy hurtboxes in green) |
| Esc | Pause / menu |

## Five chapters

A run crosses five chapters, each harder than the last. Each chapter rolls one of two settings (the same seed gives everyone in co-op the same one), with its own level pieces, foes and palette. Every chapter ends in an arena with a boss; slay it and the portcullis rises onto a waystone to the next chapter. Your weapon, spell, relics, HP and gold carry over.

| Chapter | Settings (one per run) | Boss |
|---|---|---|
| I | **Thornwick Village**: thatched cottages, windmills and castle keeps at dusk · **The Elven Ruins**: moonlit arches and silver trees | **The Ironbound Knight**: a giant in black-iron plate. Greatsword thrust across the arena (parry it to stagger), cleaves, leaps onto you, summons shadow wolves |
| II | **The Barrow Deep**: candlelit crypts and skull niches · **The Drowned Grotto**: glowing crystals and mushrooms over black water | **Morwen the Bone Witch**: a floating hag in a halo of bones. Hex columns, curse volleys (parry them back), blinks into ring bursts, raises wolves |
| III | **The Dwarven Forge**: carved kings, lava falls and floating rune stones · **Frostpeak Pass**: watchtowers and pines on the frozen heights | **The Rune Golem**: a stone colossus with a rune core. Tracking fist slams (parry one to make it slump within reach), floor sweeps, falling rocks, rune-eye beams |
| IV | **The Witchmarsh**: log rafts, stilt huts and will-o'-wisps · **Corsair Cove**: boarding pirate galleons | **The Marsh Wyrm**: a horned serpent. Surfaces from bog pools (watch the ripples), bites along the floor (parry it), spits, tail sweeps |
| V | **The Lich's Citadel**: black stone, violet ghostfire and skull banners · **The Astral Sanctum**: white pillars before a starfield of rune circles | **The Hollow Sun**: an eclipsed sun with one great eye. Beams, a tracking slam (parry it), sigil rings, eruptions, summons |

Every boss telegraphs every attack in red, has one attack you can parry to stagger it (staggered bosses take +50% damage), and enrages at half health. Every boss you slay also offers you a choice of three relics.

**Escalation:** deeper chapters send roughly twice as many foes (about 10 per chapter at the start, about 25 by the end). Encounters increasingly come in pairs, more kinds of foe appear (4 kinds in chapter I, 11 by chapter IV), the Gloom starts faster, and from chapter II on some foes are **elites** (+80% HP, +30% damage, a violet aura and a little crown).

**Unlocks:** the furthest chapter you reach is saved. Singleplayer lets you begin at any unlocked chapter, and so does a co-op host (A/D in the lobby). Starting later gives you a random weapon plus one relic per chapter skipped.

## Weapons (found on the ground; picking one up drops your current one)

| Weapon | Style |
|---|---|
| Longsword | Balanced, 3-hit combo (starting weapon) |
| Elven Rapier | Fast, long, narrow thrusts; triple-damage ripostes |
| Runic Greatsword | Slow, huge arc, heavy knockback |
| Moonglaive | Longest melee reach, sweeping chops |
| Twin Daggers | Very fast, 4-hit combo |
| Dwarven Warhammer | Its finisher cracks the ground in a shockwave and breaks shields |
| **Hunter's Longbow** | Ranged. Arrows pierce one foe and drop with distance; every 3rd shot is a 3-arrow volley |
| **Ember Staff** | Ranged. Quick firebolts; every 3rd cast is a fireball that bursts on impact |

The two ranged weapons fire at the cursor instead of swinging. Your relics work with them too: arrows and firebolts burn, arc lightning and reap like a blade does, the Phantom Blade looses a ghostly second shot, and the Trickster's Coin can swap a bow shot for a sword swing (or the other way round).

## Relics

Relics are enchanted trinkets that change how you fight, not stat boosts. There are 23 of them. You get them from **shrines of the old gods** (pick 1 of 3; the shrine also heals you 30%), from every **boss** (pick 1 of 3), or from the merchant. Each can be held once. Your relics sit as icons beside the health bar, with counters where they have one; hover an icon to read what it does.

| Relic | What it does |
|---|---|
| Trickster's Coin | Every 4th attack is made with a random other weapon, at full finisher power |
| Phantom Blade | A ghostly copy repeats each attack a moment later for half damage |
| Storm Rune | Hits arc lightning to up to 2 nearby foes for 40% damage (and briefly stun them) |
| Ember Sigil | Hits set foes ablaze; burning foes that die spread the fire |
| Reaper's Mark | Any foe under 25% health is slain by your next hit |
| Rune Traps | Every dodge roll leaves a glyph that bursts when a foe steps on it |
| Thunder Ward | A successful parry calls a thunderclap that stuns everything nearby |
| Gale Crest | Combo finishers send a piercing wind blade down the line of your attack |
| Swiftwind Feather | Every kill refunds your roll and grants an extra mid-air jump |
| Soul Lantern | Every 8 kills fills a ward that absorbs the next hit |
| Wrath Amulet | When you're hit, you unleash a stunning burst around you |
| Whirlwind Charm | Attack while rolling to spin, slashing everything around you |
| Phoenix Feather | Once per chapter, survive a killing blow at 1 HP and become untouchable for 2s |
| Mirror Shield | Missiles you cut out of the air fly back as your own |
| Vampire Fang | Every kill heals you for 3 HP |
| Frost Rune | Every 4th hit freezes the foe solid for 1.2s |
| Bramble Mail | Foes that hurt you take 25 damage back |
| Hawk Familiar | A spirit hawk looses an arrow at the nearest foe every 2.5s |
| Starfall Sigil | Combo finishers call a falling star down onto the cursor |
| Blood Pact | While below 40% health, your attacks deal double damage |
| Arcane Battery | Every kill cuts 1.5s off your spell's recharge |
| Midas Coin | Foes you slay drop 50% more gold |
| Cloud Boots | Gain a double jump |

**When you hold every relic,** shrines, bosses and the merchant offer **blessings** instead, which can be taken any number of times: Blessing of Vigor (+20 max HP and a full heal), Blessing of Might (+15% damage), Dragon's Hoard (a pile of gold), Blessing of Haste (spells recharge 15% faster) and Blessing of Reach (+10% blade reach). If only one or two relics are left, the offer is topped up with blessings, so it always has three choices.

## Gold and the wandering merchant

Every foe drops **gold** when slain (more for heavies and elites, and more in later chapters); the killer takes it and co-op allies get half. Coins also lie around the levels, and each boss pays a bounty. Spend it at the **wandering merchant's** cart (one mid-chapter, one before the boss arena): the shop opens the first time you walk up, and Q reopens it.

| Item | Effect |
|---|---|
| Two weapons | Swap to a new weapon (bows and staves included) |
| A spell scroll | Swap your E spell |
| A relic | Any relic you don't have (gets pricier each time) |
| Healing Potion | Restore 40 HP |
| Heart Crystal | +15 max HP and heal fully |
| New stock | Reroll the weapons, spell and relic |

Prices rise with each chapter. In singleplayer the game pauses while you shop.

## Combat

- **Hurtboxes:** every foe has hurtboxes fitted to its body (a wolf's head and torso, not the empty air above it). Your blades, arrows and spells hit those. Press **F3** to see them.
- **Contact damage:** running into a foe's hurtbox hurts and knocks you back. Rolling goes straight through, and stunned foes are harmless.
- **Combos:** every weapon has a combo chain (squares on the HUD). The last hit is a **finisher**: more damage, a wider arc, bigger knockback, and it staggers light foes. For the bow and staff, the finisher is the volley or the fireball.
- **Parry (RMB/F):** a short guard window. A hit that lands during it is negated, and:
  - melee attackers are **stunned** (including foes you were touching);
  - missiles are **thrown back** at your enemies;
  - each boss has one attack that you can parry to **stagger** it.
  A successful parry resets your parry and readies a **riposte**: your next attack deals double damage.
- **Stunned foes** take double damage from blades (triple with the rapier).
- **Blades cut missiles** out of the air.
- **Downward strikes** in mid-air bounce you off whatever you hit (pogo).
- **Dodge roll (Shift):** a quarter-second of invulnerability and a burst of speed. Use it for attacks too big to parry and to pass through foes. You can jump out of a roll to keep the momentum.

### Spells (one slot, on E)
Shadowstep (dash), Arcane Ward (invulnerability), Sunburst (drives the Gloom back and stuns foes), Mistwalk (teleport), Berserker Draught (attack speed), Lance of Light (piercing bolt).

### Bestiary

Missiles and ground attacks are marked in red first (sight lines, blast circles, shockwave zones). Body attacks (the wolf's pounce, the wraith's swoop, the skeleton's shield bash, the salamander's fire breath) have no marker: watch for the creature tensing up and its eyes flaring red.

| Foe | From | Attack |
|---|---|---|
| Shadow Wolf | Chapter I | Crouches, eyes flaring, then pounces along the ground |
| Goblin Archer | Chapter I | A sight line tracks you, locks, then he looses (parry it back) |
| Wraith | Chapter I | Hovers over you, reaches out its claws, then swoops straight down |
| Eye Totem | Chapter I | Fixed. Its eye swivels onto you, locks, then fires a three-bolt burst |
| Ogre | Chapter II | Heaves its club while a shockwave zone lights up on both sides |
| Skeleton Shieldbearer | Chapter II | Blocks blows from the front; shoves forward with a shield bash. Get behind it, hit from above, or break the shield with a warhammer finisher |
| Boomcap | Chapter II | Waddles at you, swells (blast circle), then bursts. Kill it first and it goes off among its friends |
| Kobold Alchemist | Chapter III | A blast circle marks where its flask will land |
| Goblin Catapult | Chapter III | Fixed. Two blast circles bloom on the ground around you, then the stones come down |
| Wyvern | Chapter III | A big flyer. Firebombs a row of three columns, or rakes the ground with a fan of five fireballs |
| Salamander | Chapter IV | Rears up, then breathes a stream of fire ahead of it for a second |

## Co-op (online, up to 4 players)

- One player picks **Host Co-op**. The lobby shows their LAN IP.
- Everyone else picks **Join Co-op** and types that IP.
- The host presses **Enter** to start. After a run, the host presses Enter again to start a new level for everyone.
- The game uses **UDP port 22122**. It works on a LAN out of the box. Over the internet, the host needs to forward that UDP port, or you can all join a virtual LAN like Tailscale or ZeroTier and use those IPs.
- If you die, you become a spirit. A living ally who reaches a shrine revives everyone at 50% HP. The run is lost only when everyone is down.
- Boss HP and enemy HP scale with player count.

Under the hood, the host is authoritative for enemies, the boss, the Gloom, enemy projectiles, pickups and everyone's HP. Each player simulates their own movement, swings and shots, so controls feel instant. Each client tells the host which relics it holds, so the host can apply on-hit effects like storm arcs, burns and reaping to that player's blades and arrows. Messages are encoded with a small custom serializer, so no remote code is ever `load()`ed.

## Code map

```
main.lua          menus, lobby, state machine, LÖVE callbacks
conf.lua          window settings
src/data.lua      ALL tunables: weapons, bolts, spells, relics, bestiary (+ hurtboxes), chapters, palette  <- start here
src/level.lua     procedural level + boss arena generation, encounter density
src/player.lua    movement, combos, ranged shots, parry, roll, spells, relic behaviour, hero and weapon art
src/enemies.lua   foe AI state machines with telegraphs, hurtboxes, creature art
src/boss.lua      the Hollow Sun (final boss)
src/bosses.lua    boss registry + Ironbound Knight, Bone Witch, Rune Golem, Marsh Wyrm
src/game.lua      world update, the Gloom, contact damage, swing and bolt resolution, relic effects, shop, netcode
src/render.lua    backdrops, tiles, props, HUD and menus' shared UI pieces
src/physics.lua   tile collision (solid + one-way platforms)
src/net.lua       lua-enet wrapper (bundled with LÖVE)
src/serialize.lua safe message encoder/decoder
assets/fonts/     Uncial Antiqua + Alegreya SC + Alegreya Sans (SIL Open Font License, see OFL-*.txt)
```

### Easy extensions
- **New melee weapon:** add an entry to `D.weapons` and its id to `D.weaponPool` (fields: `dmg, rate, reach, arc, combo, finisher, knock, lunge, len`, plus optional `thrust, slow, pole, twin, quake, riposte`), and give it art in `Player.drawWeapon`.
- **New ranged weapon:** give the weapon `ranged = "<bolt id>"`, plus `volley = true` or `finBolt = "<bolt id>"` for its finisher, and define the bolt in `D.bolts` (`relic = true` lets relics ride on it).
- **New relic:** add it to `D.relics`, then check `p:hasRelic("id")` where it should act (local effects in `player.lua`, host-side hit effects in `Game:bladeHitsEnemy`, which bolts also go through).
- **New foe:** add stats and `boxes` (hurtboxes) to `D.enemies`, write `E.<kind>(e, dt, game)` in `enemies.lua` (set `e.tele` during the wind-up and pass `e` as the source to `hurtPlayersInRect` so it can be parried), add a draw branch, and give it a weight in a variant's `foes`.
- **Difficulty:** each chapter's length, boss, elite chance, `pack` chance and Gloom speed are in `D.stages`, with level pieces, foes and palette per variant; parry timing is in `D.parry`, the roll in `D.roll`, prices in `D.shop` and kill rewards in `D.coinValue`.
- **New chapter variant:** add an entry to a chapter's `variants` in `D.stages` (id, title, `segs` weights, `foes`, palette), then give its id backdrop art in `render.lua`.
- **New boss:** in `bosses.lua`, write a class with `new / update / draw / hitCircles / onParried` (the shared `Base` gives you telegraphs, phases, stagger and syncing), register it in `kinds`, and name it as a chapter's `boss`.
- **New level piece:** write a builder `S.<name>()` in `Level.generate` (it advances `x`, may change the ground height `gh`, and can add spawns, loot or moving platforms), then give it a weight in a variant's `segs`.
