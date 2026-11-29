-- Standard: play on two outputs at once (the study "Bluetooth in Standard:
-- round 2", I1 and Q4: tick a second output on the output page). The AirPods
-- and the JBL together, or two pairs of headphones.
--
-- The dock writes `golem.both` in the default metadata (subject 0) as
-- {"outputs":["<node name>","<node name>"]}. This script then loads
-- PipeWire's combine-stream as one more output, "golem_both", that plays
-- into both — each stream held back to match the slower device
-- (combine.latency-compensate: Bluetooth devices differ by 100 ms and more) —
-- and makes it the chosen output, so every app plays on both.
--
-- It ends when the key is cleared (the dock chose the one to keep and made
-- it the output first), or when one of the two leaves (switched off, out of
-- range): the one left takes the sound, the key is cleared. The key lives in
-- memory only: a WirePlumber restart ends it, which is what a restart should.

cutils = require ("common-utils")
log = Log.open_topic ("s-default-nodes")

local BOTH = "golem_both"
local KEY = "golem.both"

golem_both_module = nil
golem_both_outputs = nil

-- The outputs named in the key's JSON value, or nil.
function golemBothOutputs (value)
  if not value then
    return nil
  end
  local ok, parsed = pcall (function () return Json.Raw (value):parse () end)
  if not ok or type (parsed) ~= "table" or type (parsed.outputs) ~= "table" then
    return nil
  end
  local out = {}
  for _, n in ipairs (parsed.outputs) do
    if type (n) == "string" and n ~= "" and n ~= BOTH then
      table.insert (out, n)
    end
  end
  return #out >= 2 and out or nil
end

-- The one of the two that is not `gone`.
function golemBothOther (outputs, gone)
  for _, n in ipairs (outputs or {}) do
    if n ~= gone then
      return n
    end
  end
  return nil
end

local function metadata ()
  return cutils.get_default_metadata_object ()
end

local function choose (name)
  local m = metadata ()
  if m and name then
    m:set (0, "default.configured.audio.sink", "Spa:String:JSON", Json.Object { ["name"] = name }:to_string ())
  end
end

-- Ends the pair. The combined output is destroyed at once (the module goes
-- with it); the reference dropped lets Lua free the rest (the sandbox has no
-- collectgarbage).
local function stop (why)
  if golem_both_module then
    golem_both_module = nil
    local both = cutils.get_object_manager ("node"):lookup {
      Constraint { "node.name", "=", BOTH },
    }
    if both then
      both:request_destroy ()
    end
    log:info ("golem-both: stopped (" .. why .. ")")
  end
  golem_both_outputs = nil
end

local function start (outputs)
  stop ("another pair asked")
  local matches = {}
  for _, n in ipairs (outputs) do
    table.insert (matches, Json.Object { ["node.name"] = n })
  end
  local args = Json.Object {
    ["combine.mode"] = "sink",
    ["node.name"] = BOTH,
    ["node.description"] = "Both",
    ["combine.latency-compensate"] = true,
    ["combine.props"] = Json.Object {
      ["audio.position"] = Json.Array { "FL", "FR" },
    },
    ["stream.rules"] = Json.Array {
      Json.Object {
        ["matches"] = Json.Array (matches),
        ["actions"] = Json.Object { ["create-stream"] = Json.Object {} },
      },
    },
  }
  golem_both_module = LocalModule ("libpipewire-module-combine-stream", args:get_data (), {})
  golem_both_outputs = outputs
  log:info ("golem-both: playing on " .. table.concat (outputs, " and "))
end

SimpleEventHook {
  name = "metadata/golem-both",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "metadata-changed" },
      Constraint { "metadata.name", "=", "default" },
      Constraint { "event.subject.key", "=", KEY },
    },
  },
  execute = function (event)
    local outputs = golemBothOutputs (event:get_properties () ["event.subject.value"])
    if outputs then
      start (outputs)
    else
      stop ("the dock asked")
    end
  end
}:register ()

-- The combined output appears: it is the chosen one.
SimpleEventHook {
  name = "node/golem-both-up",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-added" },
      Constraint { "node.name", "=", BOTH },
    },
  },
  execute = function (event)
    if golem_both_outputs then
      choose (BOTH)
    end
  end
}:register ()

-- One of the two leaves: the other takes the sound, the pair ends.
SimpleEventHook {
  name = "node/golem-both-member-gone",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-removed" },
      Constraint { "media.class", "=", "Audio/Sink" },
    },
  },
  execute = function (event)
    -- (The event carries the node's properties; the node itself has
    -- already lost them.)
    local name = event:get_properties () ["node.name"]
    if not golem_both_outputs or name == BOTH then
      return
    end
    local member = false
    for _, n in ipairs (golem_both_outputs) do
      if n == name then
        member = true
      end
    end
    if not member then
      return
    end
    local other = golemBothOther (golem_both_outputs, name)
    stop (name .. " left")
    choose (other)
    local m = metadata ()
    if m then
      m:set (0, KEY, nil, nil)
    end
  end
}:register ()
