-- Standard: sound follows what you put on.
--
-- WirePlumber chooses where the sound goes by score: the output you chose
-- last gets 30000 on top of its priority, every output you chose before gets
-- 20000 minus its place in that history, and an output never chosen has only
-- its priority (Bluetooth 1010, the laptop's speaker 1000). Once the speaker
-- had been chosen by hand, no headphones that connected afterwards could ever
-- win: the AirPods connected and the music stayed on the speaker (2026-11-27,
-- the study "Bluetooth in Standard").
--
-- This script makes the choice a person would. Headphones or a speaker that
-- CONNECT become the output you chose (the same "default.configured" key a
-- pick in the dock or `wpctl set-default` writes), so they take the sound at
-- once and the apps already playing move with it. When they leave, WirePlumber
-- falls back on its own to the output chosen before them.
--
--   • Bluetooth outputs, and USB ones, when their device appears.
--   • Wired headphones, when the jack says they were plugged in — and a
--     wired headset's own mic with them (no quality is lost on a wire).
--   • Never a screen (HDMI, DisplayPort) nor the laptop's own speaker: those
--     take the sound only if you chose them once before (WirePlumber's own
--     history does that).
--   • Never the outputs that were there when WirePlumber started (a restart
--     with headphones connected keeps what you chose), nor a device that
--     only changed its profile (high quality ↔ calls makes new nodes, not a
--     new device).
--   • While a call runs (something records from a microphone), a speaker
--     does not take the sound; headphones do — you put them on to hear it.
--
-- THE MICROPHONE. A headset lists a microphone of its own whose priority
-- (2010) is higher than the laptop's (2009), so it became the default mic, and
-- every app that opened it switched the headphones to call quality. The first
-- time a headset's mic appears and no mic was ever chosen, the mic in use then
-- is pinned as the chosen one: music stays in high quality and the laptop's
-- mic is used, until the headset's mic is picked by hand.
--
-- THE HOLD (2026-11-28, Max: "when i put one [AirPod] on the case … the
-- music pauses when the put away one disconnect, there is a cut"). AirPods
-- hang the whole link up when the bud that carries it goes into the case, and
-- the bud left in the ear answers only when it is called: the dock calls it
-- at once (bt_reach.rs, THE REDIAL) and it is back in about two seconds. In
-- between, the music would have gone to the speaker (or a speaker still
-- connected) and come back. Instead, when Bluetooth HEADPHONES leave, the
-- players' streams wait, linked to nothing, for up to HOLD_MS: back in time,
-- the music goes on in them; not back, it goes where it always went, the
-- output used before them. A Bluetooth speaker that leaves is never held.

cutils = require ("common-utils")
log = Log.open_topic ("s-default-nodes")

-- Devices that appear in the first moments are WirePlumber's own start
-- (its monitors list what was already there).
local GRACE_MS = 3000
-- After a jack reports headphones, how long the card may take to bring up
-- the output that carries them (a profile change makes new nodes).
local JACK_SETTLE_MS = 1500
-- How long the music waits for Bluetooth headphones that left to come back.
local HOLD_MS = 3000

local started = false
Core.timeout_add (GRACE_MS, function ()
  started = true
  return false
end)

-- Devices that appeared after the start and have not yet given an output:
-- bound id → their kind.
golem_follow_fresh = {}
-- Each ALSA card's output routes as last seen: bound id → name → available.
golem_follow_routes = {}
-- Bluetooth headphones' outputs, by node name (a speaker's is not held).
golem_follow_headset = {}
-- The hold on now: { prefix, source, timer }, or nil.
golem_follow_hold = nil

-- The kind of device that takes the sound when it appears, or nil.
function golemFollowKind (props)
  local api = props ["device.api"]
  if api == "bluez5" then
    return "bluetooth"
  end
  if api == "alsa" and props ["device.bus"] == "usb" then
    return "usb"
  end
  return nil
end

-- Headphones (rather than a speaker): they follow even during a call.
function golemFollowIsHeadphones (props)
  local f = props ["device.form-factor"] or ""
  local icon = props ["device.icon-name"] or ""
  return f == "headphone" or f == "headset" or f == "hands-free"
      or icon:find ("headphone") ~= nil or icon:find ("headset") ~= nil
end

-- A route a jack plugs: headphones out, or the mic of a wired headset in
-- (a route with an availability of its own; the laptop's built-in mic and
-- speaker report "unknown" and never change).
function golemFollowIsJackRoute (route)
  local words = string.lower ((route.name or "") .. " " .. (route.description or ""))
  if route.direction == "Output" then
    return words:find ("headphone") ~= nil
  end
  return route.direction == "Input" and (words:find ("mic") ~= nil or words:find ("headset") ~= nil)
end

-- Which jack routes went from unplugged to plugged: before maps a route's
-- name to its availability then; now lists { name, available, direction,
-- description, devices }.
function golemFollowPlugged (before, now)
  local out = {}
  for _, r in ipairs (now) do
    if r.available == "yes" and before [r.name] == "no" and golemFollowIsJackRoute (r) then
      table.insert (out, r)
    end
  end
  return out
end

-- The part of a Bluetooth output's name that stays the same from one
-- connection to the next: "bluez_output.38_C4_3A_49_7B_19.1" →
-- "bluez_output.38_C4_3A_49_7B_19" (nil for any other output).
function golemFollowHoldPrefix (name)
  return (name or ""):match ("^(bluez_output%.[%w_]+)")
end

-- Whether a node of the card carries this route (its card.profile.device is
-- one of the route's devices).
function golemFollowCarries (route, profile_device)
  local want = tonumber (profile_device)
  for _, d in ipairs (route.devices or {}) do
    if tonumber (d) == want then
      return true
    end
  end
  return false
end

local function nodes ()
  return cutils.get_object_manager ("node")
end

local function devices ()
  return cutils.get_object_manager ("device")
end

local function device_props (id)
  local d = id and devices ():lookup {
    Constraint { "bound-id", "=", id, type = "gobject" },
  }
  return d and d.properties or {}
end

-- Something records from a real microphone: a call, a voice note.
local function call_running ()
  for n in nodes ():iterate {
    Constraint { "media.class", "matches", "Stream/Input/Audio*" },
  } do
    local p = n.properties
    local class = p ["media.class"] or ""
    if n ["state"] == "running" and not class:find ("Internal")
        and p ["stream.monitor"] ~= "true" and p ["stream.capture.sink"] ~= "true" then
      return true
    end
  end
  return false
end

local function configured (kind)
  local metadata = cutils.get_default_metadata_object ()
  local v = metadata and metadata:find (0, "default.configured." .. kind)
  if not v then
    return nil
  end
  local ok, parsed = pcall (function () return Json.Raw (v):parse () end)
  return ok and type (parsed) == "table" and parsed.name or nil
end

local function choose (kind, name, why)
  local metadata = cutils.get_default_metadata_object ()
  if not metadata then
    return
  end
  log:info (string.format ("golem-follow: %s → %s (%s)", kind, name, why))
  metadata:set (0, "default.configured." .. kind, "Spa:String:JSON",
      Json.Object { ["name"] = name }:to_string ())
end

-- The new output takes the sound, unless a call holds a speaker back.
local function follow (node, why)
  local p = node.properties
  local name = p ["node.name"]
  if not name or configured ("audio.sink") == name then
    return
  end
  local dev = device_props (tonumber (p ["device.id"]))
  if call_running () and not golemFollowIsHeadphones (dev) then
    log:info (node, "golem-follow: a call is running; " .. name .. " waits to be chosen")
    return
  end
  choose ("audio.sink", name, why)
end

-- The mic in use now, chosen once, the first time a headset brings its own.
local function pin_mic ()
  if configured ("audio.source") then
    return
  end
  local metadata = cutils.get_default_metadata_object ()
  local v = metadata and metadata:find (0, "default.audio.source")
  local ok, cur = pcall (function () return v and Json.Raw (v):parse () end)
  local name = ok and type (cur) == "table" and cur.name or nil
  if name and name:find ("^bluez_") then
    name = nil
  end
  if not name then
    -- the best of the computer's own, as WirePlumber would rank them
    local best = -1
    for n in nodes ():iterate { Constraint { "media.class", "=", "Audio/Source" } } do
      local np = n.properties
      local prio = tonumber (np ["priority.session"]) or 0
      if not (np ["node.name"] or ""):find ("^bluez_") and np ["device.api"] ~= "bluez5"
          and prio > best then
        best, name = prio, np ["node.name"]
      end
    end
  end
  if name then
    choose ("audio.source", name, "a headset's mic appeared; the mic in use stays the chosen one")
  end
end

SimpleEventHook {
  name = "device/golem-follow-added",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "device-added" },
    },
  },
  execute = function (event)
    local device = event:get_subject ()
    local kind = golemFollowKind (device.properties)
    if started and kind then
      golem_follow_fresh [device ["bound-id"]] = kind
    end
  end
}:register ()

SimpleEventHook {
  name = "device/golem-follow-removed",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "device-removed" },
    },
  },
  execute = function (event)
    local id = event:get_subject () ["bound-id"]
    golem_follow_fresh [id] = nil
    golem_follow_routes [id] = nil
  end
}:register ()

-- The hold ends: the streams are linked again, to the headphones if they
-- came back (their output is the chosen one again), else as ever.
local function release (why)
  local h = golem_follow_hold
  if not h then
    return
  end
  golem_follow_hold = nil
  if h.timer then
    h.timer:destroy ()
  end
  log:info ("golem-follow: the music waited for " .. h.prefix .. "; " .. why)
  h.source:call ("push-event", "rescan-for-linking", nil, nil)
end

-- Bluetooth headphones' output leaves: hold the streams that played on it.
SimpleEventHook {
  name = "linking/golem-follow-hold",
  before = "linking/linkable-removed",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "session-item-removed" },
      Constraint { "item.node.type", "=", "device" },
      Constraint { "item.node.direction", "=", "input" },
    },
  },
  execute = function (event)
    local si = event:get_subject ()
    local node = si:get_associated_proxy ("node")
    local name = (node and node.properties ["node.name"]) or si.properties ["node.name"]
    local prefix = golemFollowHoldPrefix (name)
    if not prefix or not golem_follow_headset [name] then
      return
    end
    release ("other headphones left")
    local h = { prefix = prefix, source = event:get_source () }
    h.timer = Core.timeout_add (HOLD_MS, function ()
      h.timer = nil
      if golem_follow_hold == h then
        release ("not back in time")
      end
      return false
    end)
    golem_follow_hold = h
    log:info ("golem-follow: " .. name .. " left; the music waits for it")
  end
}:register ()

-- While the hold is on, no stream is linked anywhere.
SimpleEventHook {
  name = "linking/golem-follow-hold-rescan",
  before = "linking/rescan",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "rescan-for-linking" },
    },
  },
  execute = function (event)
    if golem_follow_hold then
      event:stop_processing ()
    end
  end
}:register ()

SimpleEventHook {
  name = "node/golem-follow",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-added" },
    },
  },
  execute = function (event)
    local node = event:get_subject ()
    local p = node.properties
    local class = p ["media.class"]
    if class == "Audio/Source" and (p ["bluez5.loopback"] == "true" or p ["device.api"] == "bluez5") then
      pin_mic ()
      return
    end
    if class ~= "Audio/Sink" then
      return
    end
    local dev = tonumber (p ["device.id"])
    if p ["device.api"] == "bluez5" and p ["node.name"] then
      golem_follow_headset [p ["node.name"]] = golemFollowIsHeadphones (device_props (dev)) or nil
    end
    local kind = dev and golem_follow_fresh [dev]
    if kind then
      golem_follow_fresh [dev] = nil
      follow (node, kind .. " output connected")
    end
    if golem_follow_hold and golemFollowHoldPrefix (p ["node.name"]) == golem_follow_hold.prefix then
      release ("back")
    end
  end
}:register ()

-- Wired headphones: the card's jack route goes from unplugged to plugged.
-- The output that carries them is the card's node named for headphones (a
-- card with a profile of its own for them) or else its one non-screen output
-- (a card that switches the route inside the same node).
local function routes_of (device)
  local out = {}
  for p in device:iterate_params ("EnumRoute") do
    local r = cutils.parseParam (p, "EnumRoute")
    if r and r.name then
      table.insert (out, r)
    end
  end
  return out
end

-- The card's node that carries a plugged route: by the route's devices, else
-- (an output) by a name with "headphone" in it.
local function jack_node (dev_id, route)
  local class = route.direction == "Output" and "Audio/Sink" or "Audio/Source"
  local named = nil
  for n in nodes ():iterate { Constraint { "media.class", "=", class } } do
    local p = n.properties
    if tonumber (p ["device.id"]) == dev_id then
      if golemFollowCarries (route, p ["card.profile.device"]) then
        return n
      end
      if class == "Audio/Sink" and (p ["node.name"] or ""):lower ():find ("headphone") then
        named = n
      end
    end
  end
  return named
end

SimpleEventHook {
  name = "device/golem-follow-jack",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "device-params-changed" },
      Constraint { "event.subject.param-id", "=", "EnumRoute" },
    },
  },
  execute = function (event)
    local device = event:get_subject ()
    if device.properties ["device.api"] ~= "alsa" then
      return
    end
    local id = device ["bound-id"]
    local now = routes_of (device)
    local before = golem_follow_routes [id]
    local seen = {}
    for _, r in ipairs (now) do
      seen [r.name] = r.available
    end
    golem_follow_routes [id] = seen
    if not before or not started then
      return
    end
    local plugged = golemFollowPlugged (before, now)
    if #plugged == 0 then
      return
    end
    Core.timeout_add (JACK_SETTLE_MS, function ()
      for _, route in ipairs (plugged) do
        local node = jack_node (id, route)
        if not node then
          log:info ("golem-follow: " .. route.name .. " plugged in, no node of its own found")
        elseif route.direction == "Output" then
          follow (node, "headphones plugged into the jack")
        else
          choose ("audio.source", node.properties ["node.name"], "a wired headset's mic plugged in")
        end
      end
      return false
    end)
  end
}:register ()

-- The cards already there when this script loads: their routes as they stand,
-- so the first change is judged against something.
golem_follow_cards = ObjectManager {
  Interest {
    type = "device",
    Constraint { "device.api", "=", "alsa" },
  }
}
golem_follow_cards:connect ("object-added", function (_, device)
  local seen = {}
  for _, r in ipairs (routes_of (device)) do
    seen [r.name] = r.available
  end
  golem_follow_routes [device ["bound-id"]] = seen
end)
golem_follow_cards:activate ()
