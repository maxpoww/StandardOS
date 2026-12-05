---- ANIMATIONS ----
-- THE STANDARD's tempos (D13, 2026-12-05): what ARRIVES takes 230 ms (speed
-- 2.3), what LEAVES 115 ms (1.15), the large or background 350 ms (3.5) —
-- nothing over 400 ms. The windows' spring ("easy") settles in ~240 ms, the
-- arrival tempo; the dock's tokens.rs holds the same numbers.
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })

-- 0.85⁴·0.9 the time of 71.2633/15.8273644 (same shape); waveview's SPRING_K/SPRING_C match — keep them equal
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 322.8714, dampening = 33.6891 })

hl.animation({ leaf = "global",        enabled = true,  speed = 3.5,  bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 3.5,  bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4.1,  spring = "easy",         style = "popin 1%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 1.15, bezier = "linear",       style = "popin 1%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 2.3,  bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 1.15, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 2.3,  bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true,  speed = 3.5,  bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 2.3,  bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 1.15, bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 2.3,  bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 1.15, bezier = "almostLinear" })
-- Desks SLIDE, on the windows' own spring (Max, 2026-11-12, of the shared
-- desks: a desk called from elsewhere "slides (gets pulled from the edge
-- where it goes)", and the swipe's end and the push on the other screen ride
-- the same motion as the overview). Was a 0.12 s fade.
hl.animation({ leaf = "workspaces",    enabled = true,  speed = 4.79, spring = "easy",         style = "slide" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = 4.79, spring = "easy",         style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = 4.79, spring = "easy",         style = "slide" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 3.5,  bezier = "quick" })
