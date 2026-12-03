-- All tunable game content: blades, skills, virtues (boons), enemies, palette.
local D = {}

-- Player doublet colors: lapis, crimson, verdigris, tyrian purple
D.playerColors = {
  {0.22, 0.38, 0.72},
  {0.70, 0.16, 0.18},
  {0.22, 0.52, 0.36},
  {0.56, 0.30, 0.62},
}

-- Melee weapons. dmg per hit, rate = seconds between swings, reach in px, arc in radians.
-- combo = hits in a chain; the last hit is a finisher (x finisher dmg, wider arc, more knockback).
D.weapons = {
  spada    = {name = "Spada", desc = "Balanced arming sword. 3-hit combo.",
              dmg = 14, rate = 0.32, reach = 64, arc = 1.8, combo = 3, finisher = 1.8, knock = 220, lunge = 140, len = 30},
  stocco   = {name = "Stocco Rapier", desc = "Quick, long thrusts. Ripostes deal triple damage.",
              dmg = 11, rate = 0.2, reach = 100, arc = 0.6, combo = 2, finisher = 1.5, knock = 100, lunge = 230, len = 40, thrust = true, riposte = 3},
  spadone  = {name = "Spadone", desc = "Two-handed greatsword. Slow, huge arc, heavy knockback.",
              dmg = 32, rate = 0.66, reach = 94, arc = 2.7, combo = 2, finisher = 1.5, knock = 440, lunge = 60, len = 46, slow = 0.55},
  alabarda = {name = "Alabarda", desc = "Halberd. Sweeping chops from a safe distance.",
              dmg = 21, rate = 0.48, reach = 116, arc = 1.3, combo = 3, finisher = 1.6, knock = 280, lunge = 80, len = 54, pole = true},
  stiletti = {name = "Twin Stiletti", desc = "Lightning-fast daggers. 4-hit combo.",
              dmg = 7, rate = 0.12, reach = 46, arc = 2.0, combo = 4, finisher = 2.2, knock = 70, lunge = 100, len = 16, twin = true},
  mazza    = {name = "Mazza", desc = "War hammer. Its finisher cracks the ground around you.",
              dmg = 27, rate = 0.6, reach = 68, arc = 1.9, combo = 2, finisher = 1.4, knock = 360, lunge = 40, len = 34, quake = 96},
}
D.weaponPool = {"stocco", "spadone", "alabarda", "stiletti", "mazza"}

-- Projectiles a player can own (wheellock shot skill, parried missiles thrown back).
D.bolts = {
  shot    = {dmg = 40, speed = 1500, life = 0.7, size = 4, pierce = 2, trail = true, color = {1, 0.85, 0.5}},
  reflect = {dmg = 30, speed = 950, life = 1.2, size = 7, pierce = 1, color = {1, 0.85, 0.35}},
}

-- Parry (right mouse): a short window that negates a hit, stuns the attacker and throws missiles back.
D.parry = {window = 0.2, cd = 0.55, stun = 1.8, riposteTime = 1.2, riposteMul = 2}

-- Active skill (Shift / E). One slot; picking up a relic swaps it.
D.skills = {
  passo      = {name = "Passo Lungo", cd = 1.1, desc = "Lunging dash toward the cursor, untouchable mid-dash"},
  aegis      = {name = "Aegis", cd = 9, dur = 1.6, desc = "A gilded ward makes you invulnerable"},
  lux        = {name = "Lux", cd = 16, desc = "Burst of holy light: shove the darkness back, stun foes"},
  fumo       = {name = "Fumo", cd = 4, range = 260, desc = "Vanish in smoke and reappear at the cursor"},
  furia      = {name = "Furia", cd = 14, dur = 4, desc = "Swing 80% faster for 4 seconds"},
  archibugio = {name = "Archibugio", cd = 2.5, desc = "Fire a piercing wheellock shot"},
}
D.skillPool = {"passo", "aegis", "lux", "fumo", "furia", "archibugio"}

-- Virtues offered at altars (pick 1 of 3).
D.perks = {
  {id = "vital",   name = "Fortitudo",   short = "FORT", desc = "+25 max HP and heal fully"},
  {id = "power",   name = "Ira",         short = "IRA",  desc = "+20% damage"},
  {id = "haste",   name = "Celeritas",   short = "CEL",  desc = "+15% attack speed"},
  {id = "jump",    name = "Levitas",     short = "LEV",  desc = "+1 mid-air jump"},
  {id = "reach",   name = "Longa Manus", short = "LONG", desc = "+20% weapon reach"},
  {id = "leech",   name = "Sanguis",     short = "SANG", desc = "Heal 4 HP per kill"},
  {id = "swift",   name = "Velocitas",   short = "VEL",  desc = "+12% move speed"},
  {id = "focus",   name = "Prudentia",   short = "PRUD", desc = "-20% skill cooldown"},
  {id = "lantern", name = "Lumen",       short = "LUM",  desc = "Take 40% less damage from the darkness"},
  {id = "parry",   name = "Constantia",  short = "CONS", desc = "+50% parry window; each parry heals 6 HP"},
}

-- Internal kind keys stay short; names are what the player sees.
D.enemies = {
  crawler = {name = "Ombra Hound",   hp = 30,  w = 30, h = 20},
  spitter = {name = "Plague Doctor", hp = 40,  w = 22, h = 34},
  shade   = {name = "Gargoyle",      hp = 36,  w = 30, h = 28},
  brute   = {name = "Landsknecht",   hp = 150, w = 38, h = 48, heavy = true},
}

-- Shared palette
D.ink = {0.22, 0.14, 0.08}
D.parchment = {0.93, 0.86, 0.70}
D.gold = {0.80, 0.62, 0.24}
D.crimson = {0.66, 0.10, 0.12}
D.lapis = {0.20, 0.30, 0.62}

return D
