-- All tunable game content lives here: weapons, skills, perks, enemies.
local D = {}

D.playerColors = {
  {0.45, 0.85, 1.0},
  {1.0, 0.62, 0.3},
  {0.6, 1.0, 0.5},
  {1.0, 0.5, 0.85},
}

-- dmg per projectile, rate = seconds between shots, count = projectiles per shot
D.weapons = {
  pistol  = {name = "Lantern Pistol", dmg = 12, rate = 0.26, speed = 950, spread = 0.03, count = 1, life = 0.9, size = 4, color = {1, 0.95, 0.6}},
  shotgun = {name = "Scattergun", dmg = 8, rate = 0.8, speed = 820, spread = 0.30, count = 7, life = 0.36, size = 3, ammo = 26, recoil = 160, color = {1, 0.65, 0.3}},
  smg     = {name = "Ember SMG", dmg = 6, rate = 0.075, speed = 1000, spread = 0.12, count = 1, life = 0.7, size = 3, ammo = 160, color = {1, 0.8, 0.25}},
  rail    = {name = "Lightspear", dmg = 60, rate = 1.05, speed = 2300, spread = 0, count = 1, life = 0.6, size = 5, ammo = 14, pierce = 99, trail = true, recoil = 100, color = {0.6, 0.9, 1}},
  grenade = {name = "Flare Launcher", dmg = 34, rate = 0.85, speed = 640, spread = 0.02, count = 1, life = 1.6, size = 6, ammo = 18, gravity = 1100, explode = 85, color = {1, 0.4, 0.2}},
  bouncer = {name = "Prism Ricochet", dmg = 15, rate = 0.32, speed = 860, spread = 0.04, count = 1, life = 1.6, size = 4, ammo = 70, bounces = 3, color = {0.7, 1, 0.6}},
}
D.weaponPool = {"shotgun", "smg", "rail", "grenade", "bouncer"}

-- Active skill (right mouse / Shift). One slot; picking up a skill orb swaps it.
D.skills = {
  dash       = {name = "Shadowstep", cd = 1.2, desc = "Dash toward the cursor, invulnerable mid-dash"},
  shield     = {name = "Radiant Shield", cd = 9, dur = 1.6, desc = "Brief invulnerability bubble"},
  flare      = {name = "Sunburst", cd = 16, desc = "Shove the darkness back, stun nearby enemies"},
  blink      = {name = "Blink", cd = 4, range = 260, desc = "Teleport toward the cursor"},
  overcharge = {name = "Overcharge", cd = 14, dur = 4, desc = "Double fire rate for 4s"},
}
D.skillPool = {"dash", "shield", "flare", "blink", "overcharge"}

-- Passive boons offered at shrines (pick 1 of 3).
D.perks = {
  {id = "vital",   name = "Vital Flame",    short = "HP+",   desc = "+25 max HP and heal fully"},
  {id = "power",   name = "Kindled Rounds", short = "DMG+",  desc = "+20% damage"},
  {id = "haste",   name = "Quick Trigger",  short = "RATE+", desc = "+15% fire rate"},
  {id = "jump",    name = "Feather Soul",   short = "JUMP+", desc = "+1 mid-air jump"},
  {id = "pierce",  name = "Piercing Light", short = "PIERCE",desc = "Shots pass through +1 enemy"},
  {id = "leech",   name = "Soul Leech",     short = "LEECH", desc = "Heal 4 HP per kill"},
  {id = "swift",   name = "Swiftfoot",      short = "SPD+",  desc = "+12% move speed"},
  {id = "focus",   name = "Focus",          short = "CD-",   desc = "-20% skill cooldown"},
  {id = "lantern", name = "Lantern Heart",  short = "WARD",  desc = "Take 40% less damage from the darkness"},
  {id = "ammo",    name = "Deep Pockets",   short = "AMMO+", desc = "+50% ammo from weapons, refill current"},
}

D.enemies = {
  crawler = {name = "Crawler", hp = 30,  w = 26, h = 20},
  spitter = {name = "Spitter", hp = 40,  w = 24, h = 32},
  shade   = {name = "Shade",   hp = 34,  w = 28, h = 28},
  brute   = {name = "Brute",   hp = 150, w = 40, h = 46},
}

return D
