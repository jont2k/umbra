-- All tunable game content: weapons, spells, relics, the bestiary, chapters, palette.
-- Internal ids (spada, passo, crawler, citta ...) are stable keys; names are what the player sees.
local D = {}

-- Player cloak colours: forest green, crimson, royal blue, amethyst
D.playerColors = {
  {0.24, 0.5, 0.3},
  {0.7, 0.18, 0.18},
  {0.24, 0.38, 0.72},
  {0.55, 0.34, 0.68},
}

-- Weapons. dmg per hit, rate = seconds between attacks, reach in px, arc in radians.
-- combo = hits in a chain; the last is a finisher (x finisher dmg, wider arc, more knockback).
-- Ranged weapons (ranged = bolt id) loose a shot at the cursor instead of swinging; their melee
-- stats are only used for spin-bashes.
D.weapons = {
  spada    = {name = "Longsword", desc = "A knight's blade. Balanced 3-hit combo.",
              dmg = 14, rate = 0.32, reach = 64, arc = 1.8, combo = 3, finisher = 1.8, knock = 220, lunge = 140, len = 30},
  stocco   = {name = "Elven Rapier", desc = "Quick, long thrusts. Ripostes deal triple damage.",
              dmg = 11, rate = 0.2, reach = 100, arc = 0.6, combo = 2, finisher = 1.5, knock = 100, lunge = 230, len = 40, thrust = true, riposte = 3},
  spadone  = {name = "Runic Greatsword", desc = "Slow, huge arc, heavy knockback.",
              dmg = 32, rate = 0.66, reach = 94, arc = 2.7, combo = 2, finisher = 1.5, knock = 440, lunge = 60, len = 46, slow = 0.55},
  alabarda = {name = "Moonglaive", desc = "Sweeping chops from a safe distance.",
              dmg = 21, rate = 0.48, reach = 116, arc = 1.3, combo = 3, finisher = 1.6, knock = 280, lunge = 80, len = 54, pole = true},
  stiletti = {name = "Twin Daggers", desc = "Lightning-fast 4-hit combo.",
              dmg = 7, rate = 0.12, reach = 46, arc = 2.0, combo = 4, finisher = 2.2, knock = 70, lunge = 100, len = 16, twin = true},
  mazza    = {name = "Dwarven Warhammer", desc = "Its finisher cracks the ground around you and breaks shields.",
              dmg = 27, rate = 0.6, reach = 68, arc = 1.9, combo = 2, finisher = 1.4, knock = 360, lunge = 40, len = 34, quake = 96},
  longbow  = {name = "Hunter's Longbow", desc = "Ranged. Arrows pierce one foe and drop with distance. Every 3rd shot is a 3-arrow volley.",
              ranged = "arrow", volley = true, dmg = 8, rate = 0.42, reach = 52, arc = 1.4, combo = 3, finisher = 1, knock = 120, lunge = 0, len = 34},
  staff    = {name = "Ember Staff", desc = "Ranged. Hurls quick firebolts. Every 3rd cast is a fireball that bursts on impact.",
              ranged = "firebolt", finBolt = "fireball", dmg = 9, rate = 0.34, reach = 60, arc = 1.4, combo = 3, finisher = 1, knock = 160, lunge = 0, len = 42},
}
D.weaponPool = {"stocco", "spadone", "alabarda", "stiletti", "mazza", "longbow", "staff"}

-- Projectiles a player can own. relic = your relics' on-hit effects apply (like a blade's).
D.bolts = {
  arrow    = {dmg = 15, speed = 1050, life = 0.9, size = 4, pierce = 1, gravity = 280, relic = true, color = {0.85, 0.75, 0.55}, arrow = true},
  firebolt = {dmg = 12, speed = 760, life = 0.8, size = 6, pierce = 0, relic = true, color = {1, 0.55, 0.15}, fire = true},
  fireball = {dmg = 30, speed = 560, life = 1.0, size = 10, pierce = 0, explode = 76, relic = true, color = {1, 0.45, 0.1}, fire = true, big = true},
  shot     = {dmg = 40, speed = 1500, life = 0.7, size = 4, pierce = 2, trail = true, color = {1, 0.97, 0.85}},
  reflect  = {dmg = 30, speed = 950, life = 1.2, size = 7, pierce = 1, color = {0.75, 0.9, 1}},
  wave     = {dmg = 18, speed = 720, life = 0.42, size = 16, pierce = 8, color = {0.75, 1, 0.9}, wave = true},
  mine     = {dmg = 34, speed = 0, life = 8, size = 22, pierce = 0, explode = 74, arm = 0.35, color = {0.75, 0.5, 1}, mine = true},
  star     = {dmg = 26, speed = 950, life = 0.44, size = 8, pierce = 0, explode = 70, color = {1, 0.95, 0.6}, star = true},
  shock    = {dmg = 20, speed = 0, life = 0.02, size = 4, pierce = 0, explode = 120, stun = 1.2, color = {0.55, 0.85, 1}, shock = true},
}

-- Parry (right mouse): a short window that negates a hit, stuns the attacker and throws missiles back.
D.parry = {window = 0.2, cd = 0.55, stun = 1.8, riposteTime = 1.2, riposteMul = 2}

-- Spells (E). One slot; picking up another scroll swaps it.
D.skills = {
  passo      = {name = "Shadowstep", cd = 1.1, desc = "Dash toward the cursor, untouchable mid-step"},
  aegis      = {name = "Arcane Ward", cd = 9, dur = 1.6, desc = "A shimmering ward makes you invulnerable"},
  lux        = {name = "Sunburst", cd = 16, desc = "Blinding light: drives the Gloom back, stuns foes"},
  fumo       = {name = "Mistwalk", cd = 4, range = 260, desc = "Dissolve into mist and reform at the cursor"},
  furia      = {name = "Berserker Draught", cd = 14, dur = 4, desc = "Attack 80% faster for 4 seconds"},
  archibugio = {name = "Lance of Light", cd = 2.5, desc = "Fire a piercing bolt of white light"},
}
D.skillPool = {"passo", "aegis", "lux", "fumo", "furia", "archibugio"}

-- Relics: enchanted trinkets that change how you fight. Found at shrines, sold by the wandering
-- merchant, and offered after every boss. Each can be held once.
D.relics = {
  {id = "roulette",  name = "Trickster's Coin",  short = "COIN", desc = "Every 4th attack is made with a random other weapon, at full finisher power."},
  {id = "echo",      name = "Phantom Blade",     short = "PHAN", desc = "A ghostly copy repeats each of your attacks a moment later for half damage."},
  {id = "arc",       name = "Storm Rune",        short = "STRM", desc = "Your hits arc lightning to up to 2 nearby foes for 40% damage."},
  {id = "thermal",   name = "Ember Sigil",       short = "EMBR", desc = "Hits set foes ablaze. Burning foes that die spread the fire."},
  {id = "execute",   name = "Reaper's Mark",     short = "REAP", desc = "Any foe under 25% health is slain by your next hit."},
  {id = "mines",     name = "Rune Traps",        short = "TRAP", desc = "Every dodge roll leaves a glyph that bursts when a foe steps on it."},
  {id = "capacitor", name = "Thunder Ward",      short = "THND", desc = "A successful parry calls a thunderclap that stuns everything nearby."},
  {id = "overpress", name = "Gale Crest",        short = "GALE", desc = "Combo finishers send a piercing wind blade down the line of your attack."},
  {id = "momentum",  name = "Swiftwind Feather", short = "WIND", desc = "Every kill refunds your roll and grants an extra mid-air jump."},
  {id = "dynamo",    name = "Soul Lantern",      short = "SOUL", desc = "Every 8 kills fills a ward that absorbs the next hit."},
  {id = "deadman",   name = "Wrath Amulet",      short = "WRTH", desc = "When you're hit, you unleash a stunning burst around you."},
  {id = "spin",      name = "Whirlwind Charm",   short = "WHRL", desc = "Attack while rolling to spin, slashing everything around you."},
  {id = "heart",     name = "Phoenix Feather",   short = "PHNX", desc = "Once per chapter, survive a killing blow and become untouchable for 2s."},
  {id = "deflect",   name = "Mirror Shield",     short = "MIRR", desc = "Missiles you cut out of the air fly back as your own."},
  {id = "vampire",   name = "Vampire Fang",      short = "FANG", desc = "Every kill heals you for 3 HP."},
  {id = "frost",     name = "Frost Rune",        short = "FRST", desc = "Every 4th hit freezes the foe solid for 1.2s."},
  {id = "thorns",    name = "Bramble Mail",      short = "BRMB", desc = "Foes that hurt you take 25 damage back."},
  {id = "hawk",      name = "Hawk Familiar",     short = "HAWK", desc = "A spirit hawk looses an arrow at the nearest foe every 2.5s."},
  {id = "starfall",  name = "Starfall Sigil",    short = "STAR", desc = "Combo finishers call a falling star down onto the cursor."},
  {id = "bloodpact", name = "Blood Pact",        short = "PACT", desc = "While below 40% health, your attacks deal double damage."},
  {id = "battery",   name = "Arcane Battery",    short = "BATT", desc = "Every kill cuts 1.5s off your spell's recharge."},
  {id = "midas",     name = "Midas Coin",        short = "MIDS", desc = "Foes you slay drop 50% more gold."},
  {id = "cloud",     name = "Cloud Boots",       short = "CLOD", desc = "Gain a double jump (one more mid-air jump)."},
}
D.relicById = {}
for _, r in ipairs(D.relics) do D.relicById[r.id] = r end

-- Blessings: offered in place of relics once every relic has been claimed (so a shrine or a fallen
-- boss always has something to give). Unlike relics they can be taken again and again.
D.boons = {
  {id = "vigor",   name = "Blessing of Vigor",   desc = "+20 max HP and heal fully."},
  {id = "might",   name = "Blessing of Might",   desc = "All your attacks deal 15% more damage."},
  {id = "fortune", name = "Dragon's Hoard",      desc = "A heap of gold: +60 gold, more in later chapters."},
  {id = "haste",   name = "Blessing of Haste",   desc = "Your spell recharges 15% faster."},
  {id = "reach",   name = "Blessing of Reach",   desc = "Your blades reach 10% further."},
}
D.boonById = {}
for _, b in ipairs(D.boons) do b.boon = true; D.boonById[b.id] = b end

-- The bestiary. boxes = hurtboxes {ox, oy, w, h} drawn facing right (mirrored when facing left):
-- your blades, arrows and spells hit these. touch = contact damage when you run into one.
-- fixed = never moves; flyer = ignores gravity; heavy = shrugs off most knockback.
D.enemies = {
  crawler = {name = "Shadow Wolf",      hp = 30,  w = 30, h = 20, touch = 8,
             boxes = {{2, 6, 20, 14}, {18, 0, 13, 12}}},
  spitter = {name = "Goblin Archer",    hp = 40,  w = 22, h = 34, touch = 6,
             boxes = {{3, 0, 16, 14}, {2, 13, 18, 21}}},
  shade   = {name = "Wraith",           hp = 36,  w = 30, h = 28, touch = 8, flyer = true,
             boxes = {{6, 6, 18, 18}}},
  brute   = {name = "Ogre",             hp = 150, w = 38, h = 48, touch = 12, heavy = true,
             boxes = {{8, 0, 22, 16}, {5, 14, 28, 34}}},
  bomber  = {name = "Kobold Alchemist", hp = 45,  w = 24, h = 34, touch = 6,
             boxes = {{4, 0, 16, 14}, {3, 12, 18, 22}}},
  turret  = {name = "Eye Totem",        hp = 70,  w = 34, h = 30, touch = 6, fixed = true, heavy = true,
             boxes = {{4, 2, 26, 16}, {8, 16, 18, 14}}},
  mortar  = {name = "Goblin Catapult",  hp = 64,  w = 40, h = 26, touch = 6, fixed = true, heavy = true,
             boxes = {{2, 10, 36, 16}, {12, 0, 14, 12}}},
  gunship = {name = "Wyvern",           hp = 230, w = 80, h = 40, touch = 14, flyer = true, heavy = true,
             boxes = {{6, 4, 66, 24}, {24, 26, 30, 14}}},
  shield  = {name = "Skeleton Shieldbearer", hp = 90, w = 28, h = 40, touch = 10, heavy = true,
             boxes = {{4, 0, 18, 14}, {2, 12, 22, 28}}},
  sapper  = {name = "Boomcap",          hp = 24,  w = 20, h = 26, touch = 4,
             boxes = {{2, 0, 16, 26}}},
  flamer  = {name = "Salamander",       hp = 84,  w = 26, h = 38, touch = 8,
             boxes = {{4, 0, 18, 14}, {2, 12, 22, 26}}},
}

-- The five chapters of a run. Each rolls one of its variants (same seed => same variant everywhere)
-- and ends with its own boss. segs: level-piece weights; foes: spawn weights; elite: chance of an
-- elite; pack: chance an encounter brings a second foe.
D.stages = {
  {name = "Chapter I", boss = "condottiere", len = 165, elite = 0, pack = 0.1, dark = 40, variants = {
    {id = "citta", title = "Thornwick Village", sub = "Thatched rooftops at the edge of the Gloom",
     segs = {gap = 2, step = 2, bridge = 1.5, cover = 1.5, ledge = 1.5, float = 1.5, bunker = 0.6},
     foes = {crawler = 4, spitter = 2, shade = 1.2, turret = 0.6},
     sky = {{0.2, 0.26, 0.5}, {0.62, 0.5, 0.62}, {1, 0.72, 0.48}},
     stone = {0.5, 0.42, 0.34}, cornice = {0.32, 0.5, 0.26}},
    {id = "rovine", title = "The Elven Ruins", sub = "Moonlit arches of a fallen kingdom",
     segs = {arches = 2.5, colonnade = 2, gap = 1.5, step = 1.5, cover = 1.5, ledge = 1, bunker = 0.8},
     foes = {crawler = 4, spitter = 2, shade = 1.5, turret = 0.8},
     sky = {{0.05, 0.08, 0.2}, {0.18, 0.24, 0.42}, {0.42, 0.5, 0.66}},
     stone = {0.66, 0.68, 0.7}, cornice = {0.32, 0.52, 0.34}, gold = 1.5},
  }},
  {name = "Chapter II", boss = "badessa", len = 175, elite = 0.06, pack = 0.2, dark = 48, variants = {
    {id = "catacombe", title = "The Barrow Deep", sub = "Candlelit crypts of the old kings",
     segs = {corridor = 3, spikepit = 2, gap = 1.5, step = 1.5, cover = 1.5, ledge = 1, bridge = 1, bunker = 0.8},
     foes = {crawler = 4, spitter = 2, shade = 1.5, brute = 1, shield = 1.2, sapper = 1.5, turret = 0.8},
     interior = true, ceiling = true,
     stone = {0.34, 0.31, 0.3}, cornice = {0.46, 0.42, 0.38}},
    {id = "cisterne", title = "The Drowned Grotto", sub = "Glowing caverns over black water",
     segs = {pali = 2.5, bridge = 2, corridor = 1.5, spikepit = 1, step = 1, cover = 1, bunker = 0.6},
     foes = {crawler = 3, spitter = 2.5, shade = 2.5, brute = 1, shield = 1, sapper = 1.2, turret = 1},
     interior = true, ceiling = true, water = true,
     stone = {0.3, 0.32, 0.4}, cornice = {0.34, 0.62, 0.66}},
  }},
  {name = "Chapter III", boss = "colosso", len = 185, elite = 0.1, pack = 0.42, dark = 55, variants = {
    {id = "cantiere", title = "The Dwarven Forge", sub = "Halls of anvils over rivers of lava",
     segs = {climb = 2.5, lift = 2, bridge = 2, step = 1.5, float = 1.5, gap = 1, cover = 1, bunker = 1},
     foes = {crawler = 3, spitter = 2, shade = 1.5, brute = 1.5, bomber = 2, shield = 1.2, sapper = 1.5,
             turret = 1.2, mortar = 1, gunship = 0.6},
     sky = {{0.12, 0.05, 0.05}, {0.4, 0.12, 0.06}, {0.95, 0.42, 0.12}},
     stone = {0.36, 0.33, 0.34}, cornice = {0.76, 0.56, 0.26}},
    {id = "monastero", title = "Frostpeak Pass", sub = "Watchtowers on the frozen heights",
     segs = {step = 2.5, lift = 2, climb = 2, gap = 2, ledge = 1.5, bridge = 1, bunker = 1.2},
     foes = {crawler = 3, spitter = 2, shade = 2.5, brute = 1.5, bomber = 1.5, shield = 1, sapper = 1,
             turret = 1.5, mortar = 1.2, gunship = 0.8},
     sky = {{0.14, 0.2, 0.42}, {0.5, 0.6, 0.78}, {0.9, 0.84, 0.88}},
     stone = {0.48, 0.5, 0.56}, cornice = {0.92, 0.94, 0.98}},
  }},
  {name = "Chapter IV", boss = "leviatano", len = 195, elite = 0.16, pack = 0.58, dark = 62, variants = {
    {id = "laguna", title = "The Witchmarsh", sub = "Rafts across a misty bog",
     segs = {gondola = 2.5, pali = 2, bridge = 1.5, gap = 1.5, cover = 1.5, ledge = 1, float = 1, bunker = 1},
     foes = {crawler = 3, spitter = 2.5, shade = 2, brute = 1.5, bomber = 2, shield = 1.2, sapper = 1.5,
             turret = 1.2, mortar = 1.2, gunship = 1, flamer = 1.5}, water = true,
     sky = {{0.06, 0.12, 0.12}, {0.22, 0.34, 0.28}, {0.55, 0.62, 0.42}},
     stone = {0.34, 0.3, 0.24}, cornice = {0.3, 0.44, 0.22}},
    {id = "porto", title = "Corsair Cove", sub = "Boarding pirate galleons",
     segs = {ship = 2.5, gondola = 2, cover = 2, bridge = 1.5, gap = 1.5, step = 1, bunker = 1},
     foes = {crawler = 3, spitter = 2, shade = 2, brute = 2, bomber = 2.5, shield = 1.2, sapper = 1.2,
             turret = 1.5, mortar = 1, gunship = 1.2, flamer = 1.2}, water = true,
     sky = {{0.16, 0.36, 0.62}, {0.5, 0.72, 0.86}, {1, 0.86, 0.62}},
     stone = {0.72, 0.62, 0.46}, cornice = {0.5, 0.36, 0.22}, gold = 1.3},
  }},
  {name = "Chapter V", boss = "divoratore", len = 175, elite = 0.24, pack = 0.78, dark = 70, final = true, variants = {
    {id = "palazzo", title = "The Lich's Citadel", sub = "Black spires burning with violet fire",
     segs = {colonnade = 2.5, hall = 2, spikepit = 1.5, cover = 1.5, ledge = 1.5, step = 1, gap = 1, bunker = 1},
     foes = {crawler = 2.5, spitter = 2.5, shade = 2, brute = 2, bomber = 2, shield = 1.5, sapper = 1.5,
             turret = 1.5, mortar = 1, gunship = 1.2, flamer = 1.5}, interior = true,
     stone = {0.2, 0.18, 0.25}, cornice = {0.62, 0.36, 0.86}},
    {id = "basilica", title = "The Astral Sanctum", sub = "Where the Hollow Sun was born",
     segs = {colonnade = 2.5, hall = 1.5, arches = 1.5, spikepit = 1.5, ledge = 1.5, step = 1, gap = 1, bunker = 1},
     foes = {crawler = 2.5, spitter = 3, shade = 2.5, brute = 2, bomber = 1.5, shield = 1.5, sapper = 1.5,
             turret = 1.5, mortar = 1, gunship = 1.2, flamer = 1.5}, interior = true,
     stone = {0.62, 0.64, 0.74}, cornice = {0.86, 0.7, 0.3}},
  }},
}

-- Gold: what foes are worth, scaled +20% per chapter (elites x3).
D.coinValue = {crawler = 3, spitter = 4, shade = 4, brute = 10, bomber = 5, turret = 6, mortar = 7,
               gunship = 16, shield = 7, sapper = 3, flamer = 7}
D.bossBounty = 60
D.currency = "gold"

-- The wandering merchant's wares. Prices scale with the chapter.
D.shop = {blade = 40, gadget = 30, relic = 70, ration = 15, plate = 35, reroll = 10}

-- Dodge roll (Shift)
D.roll = {time = 0.34, iframes = 0.26, speed = 520, cd = 0.7}

D.bossNames = {
  condottiere = "The Ironbound Knight", badessa = "Morwen the Bone Witch", colosso = "The Rune Golem",
  leviatano = "The Marsh Wyrm", divoratore = "The Hollow Sun",
}

-- Shared palette: night, slate, gold, ember, candlelight, crimson, parchment, arcane
D.oil     = {0.06, 0.06, 0.1}
D.steel   = {0.16, 0.17, 0.24}
D.plate   = {0.26, 0.27, 0.36}
D.brass   = {0.9, 0.72, 0.34}
D.rust    = {0.6, 0.3, 0.16}
D.sodium  = {1, 0.82, 0.42}
D.signal  = {0.86, 0.2, 0.2}
D.paper   = {0.94, 0.9, 0.8}
D.teal    = {0.45, 0.82, 1}
D.violet  = {0.62, 0.36, 0.95}
-- legacy names used around the codebase
D.ink = D.oil
D.parchment = D.paper
D.gold = D.brass
D.crimson = D.signal
D.lapis = {0.28, 0.5, 0.72}

return D
