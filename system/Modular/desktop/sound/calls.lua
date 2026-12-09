-- Standard: a call uses the headphones' microphone (the study "Bluetooth in
-- Standard: round 2", I5 and Q2: "yes, for call apps, back to the laptop mic
-- after").
--
-- The computer's own mic stays the DEFAULT one (follow.lua pins it the first
-- time a headset brings a mic), so music keeps its quality: a headset whose
-- mic is opened switches to call quality. But on a call the other side then
-- heard the laptop, not you. Now, while a CALL runs and Bluetooth headphones
-- are the output, their mic is the default mic; when the last call ends, the
-- mic chosen before comes back (unless the owner chose another meanwhile).
-- WirePlumber's autoswitch takes the headset to call quality and back.
--
-- (Not the call stream's own target in the metadata: WirePlumber keeps a
-- stream's target as that APP's choice, so one Meet call sent every later
-- Firefox recording to the AirPods — found in the isolated rig.)
--
-- A CALL is a recording stream whose app says so (media.role
-- "Communication" or "phone"), or whose app is playing at the same time —
-- the same process, or the same client (Meet, Discord, a softphone: they talk
-- AND listen). A voice note, a dictation, an audio recorder record only: they
-- keep the laptop's mic. A stream that names its own target is left alone.
--
-- A MIC YOU PLUGGED IN STAYS (2026-12-09). The headphones' mic stands in
-- only for the computer's own. With a USB microphone in use (Max's RØDE
-- NT-USB) and the AirPods as the output, a Meet call — or Audacity or Ardour
-- recording over a track (they record AND play) — took the AirPods' mic: the
-- other side heard the AirPods instead of the studio mic, the AirPods dropped
-- to call quality, and a recording that followed the default mic changed mic
-- halfway. A mic on USB is one the owner plugged in to be heard through.

cutils = require ("common-utils")
log = Log.open_topic ("s-default-nodes")

-- An app may open its microphone before its speaker: looked at again then.
local LOOK_AGAIN_MS = 2500
local CALL_ROLES = { Communication = true, communication = true, phone = true, Phone = true }

-- Whether a recording stream (its properties) is a call: its role says so,
-- or its app is playing too — the same process, or the same client
-- (`playing` = the process ids and client ids playing now; a native stream
-- carries no process id of its own).
function golemCallsIsCall (props, playing)
  if CALL_ROLES [props ["media.role"] or ""] then
    return true
  end
  local pid = props ["application.process.id"]
  local client = props ["client.id"]
  return (pid ~= nil and playing ["pid:" .. pid] == true)
      or (client ~= nil and playing ["client:" .. client] == true)
end

-- Whether the mic in use (its node's properties) is one plugged in to be heard
-- through — a USB microphone — which a headset's mic never replaces.
function golemCallsKeepsMic (props)
  return props ~= nil and props ["device.bus"] == "usb"
end

-- The headset mic that goes with an output: "bluez_output.38_C4_….1" →
-- "bluez_input.38_C4_…" (WirePlumber's headset mic); nil for any other.
function golemCallsMicFor (sink_name)
  local addr = (sink_name or ""):match ("^bluez_output%.([%w_]+)")
  return addr and ("bluez_input." .. addr) or nil
end

local function nodes ()
  return cutils.get_object_manager ("node")
end

local function default_sink ()
  local metadata = cutils.get_default_metadata_object ()
  local v = metadata and metadata:find (0, "default.audio.sink")
  local ok, parsed = pcall (function () return v and Json.Raw (v):parse () end)
  return ok and type (parsed) == "table" and parsed.name or nil
end

-- The call in course: the mic it made the default, and the one before.
golem_calls_on = nil

local function playing_now ()
  local out = {}
  for n in nodes ():iterate { Constraint { "media.class", "=", "Stream/Output/Audio" } } do
    local pid = n.properties ["application.process.id"]
    local client = n.properties ["client.id"]
    if pid then
      out ["pid:" .. pid] = true
    end
    if client then
      out ["client:" .. client] = true
    end
  end
  return out
end

local function configured_source ()
  local metadata = cutils.get_default_metadata_object ()
  local v = metadata and metadata:find (0, "default.configured.audio.source")
  local ok, parsed = pcall (function () return v and Json.Raw (v):parse () end)
  return ok and type (parsed) == "table" and parsed.name or nil
end

local function choose_source (name)
  local metadata = cutils.get_default_metadata_object ()
  if metadata and name then
    metadata:set (0, "default.configured.audio.source", "Spa:String:JSON",
        Json.Object { ["name"] = name }:to_string ())
  end
end

-- The mic in use now (WirePlumber's choice, not only the owner's): its node.
local function default_source_node ()
  local metadata = cutils.get_default_metadata_object ()
  local v = metadata and metadata:find (0, "default.audio.source")
  local ok, parsed = pcall (function () return v and Json.Raw (v):parse () end)
  local name = ok and type (parsed) == "table" and parsed.name or nil
  return name and nodes ():lookup {
    Constraint { "media.class", "=", "Audio/Source" },
    Constraint { "node.name", "=", name },
  } or nil
end

local function own_target (p)
  return p ["target.object"] ~= nil or p ["node.target"] ~= nil
end

-- A recording stream to consider: true once decided, false to look again
-- later (its app's speaker may come after its mic).
local function consider (node)
  local p = node.properties
  if own_target (p) then
    return true
  end
  local mic_name = golemCallsMicFor (default_sink ())
  if not mic_name then
    return true
  end
  if not golemCallsIsCall (p, playing_now ()) then
    return false
  end
  if golem_calls_on then
    return true
  end
  local in_use = default_source_node ()
  if in_use and golemCallsKeepsMic (in_use.properties) then
    log:info (string.format ("golem-calls: %s is a call; the mic stays %s (plugged in)",
        p ["application.name"] or p ["node.name"] or "?", in_use.properties ["node.name"] or "?"))
    return true
  end
  local mic = nodes ():lookup {
    Constraint { "media.class", "=", "Audio/Source" },
    Constraint { "node.name", "=", mic_name },
  }
  if not mic then
    return true
  end
  golem_calls_on = { mic = mic_name, before = configured_source () }
  log:info (string.format ("golem-calls: %s is a call; the mic is %s until it ends",
      p ["application.name"] or p ["node.name"] or "?", mic_name))
  choose_source (mic_name)
  return true
end

-- Whether any recording stream left is a call.
local function a_call_left ()
  local playing = playing_now ()
  for n in nodes ():iterate { Constraint { "media.class", "=", "Stream/Input/Audio" } } do
    local p = n.properties
    if p ["stream.monitor"] ~= "true" and p ["bluez5.loopback"] ~= "true"
        and not own_target (p) and golemCallsIsCall (p, playing) then
      return true
    end
  end
  return false
end

SimpleEventHook {
  name = "node/golem-calls",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-added" },
      Constraint { "media.class", "=", "Stream/Input/Audio" },
    },
  },
  execute = function (event)
    local node = event:get_subject ()
    local p = node.properties
    if p ["stream.monitor"] == "true" or p ["bluez5.loopback"] == "true" then
      return
    end
    if consider (node) then
      return
    end
    local id = node ["bound-id"]
    Core.timeout_add (LOOK_AGAIN_MS, function ()
      local again = nodes ():lookup { Constraint { "bound-id", "=", id, type = "gobject" } }
      if again then
        consider (again)
      end
      return false
    end)
  end
}:register ()

-- A recording ends: with no call left, the mic chosen before comes back
-- (looked at a moment later, when the stream is gone from the lists).
SimpleEventHook {
  name = "node/golem-calls-ended",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-removed" },
      Constraint { "media.class", "=", "Stream/Input/Audio" },
    },
  },
  execute = function (event)
    if not golem_calls_on then
      return
    end
    Core.timeout_add (500, function ()
      local on = golem_calls_on
      if on and not a_call_left () then
        golem_calls_on = nil
        if configured_source () == on.mic and on.before then
          log:info ("golem-calls: the call ended; the mic is " .. on.before .. " again")
          choose_source (on.before)
        end
      end
      return false
    end)
  end
}:register ()
