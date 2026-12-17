--!nonstrict
-- Talks to Blanket over D-Bus, since the MPRIS blacklist hides it from noctalia.mediaPlayer()

local paths = require("../paths.luau")
local parse = require("./parse.luau")

local M = {}

local BUS = "org.mpris.MediaPlayer2.Blanket"
local APP = "com.rafaelmardojai.Blanket"
local OBJECT = "/org/mpris/MediaPlayer2"
local ROOT = "org.mpris.MediaPlayer2"
local PLAYER = ROOT .. ".Player"
local SETTINGS = "/com/rafaelmardojai/Blanket/"

-- Volume change per wheel notch
M.STEP = 0.05

-- How long a writer trusts its own volume over the service's echoes
local LOCAL_VOLUME_MS = 1000

local function run(argv, cb)
  local ok = noctalia.runAsync(argv, cb, 5000)
  -- A command that never started never calls back, so report it as failed
  if not ok then
    cb({ exitCode = -1, stdout = "", stderr = "", timedOut = false })
  end
end

local function busctl(args, cb)
  local argv = { paths.busctl, "--user", "--timeout=2", "--json=short" }
  for _, arg in args do
    table.insert(argv, arg)
  end
  run(argv, cb or function() end)
end

local function call(method, cb, interface)
  busctl({ "call", BUS, OBJECT, interface or PLAYER, method }, cb)
end

-- Shell command whose stdout gets a line on every change to Blanket's state, restarting if busctl exits
function M.monitorCommand()
  local properties = `type='signal',sender='{BUS}',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',path='{OBJECT}'`
  local owner = `type='signal',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='{BUS}'`
  -- The active preset and preset names come from dconf, whose writes can land after Blanket's own signal
  local settings = `type='signal',interface='ca.desrt.dconf.Writer',member='Notify',arg0path='{SETTINGS}'`
  return `while :; do echo restart; {paths.busctl} --user --json=short monitor --match "{properties}" --match "{owner}" --match "{settings}"; {paths.sleep} 5; done`
end

function M.fetch(cb)
  busctl({ "call", BUS, OBJECT, "org.freedesktop.DBus.Properties", "GetAll", "s", PLAYER }, function(reply)
    local player = nil
    if reply.exitCode == 0 then
      player = parse.player(noctalia.json.decode(reply.stdout))
    end
    run({ paths.dconf, "dump", SETTINGS }, function(dump)
      local presets, activeIndex = parse.presets(if dump.exitCode == 0 then dump.stdout else "")
      cb(parse.state(player, presets, activeIndex))
    end)
  end)
end

function M.playPause()
  call("PlayPause")
end

-- Direct calls rather than jumpToPreset, whose dconf index can lag just behind Blanket's own switch
function M.previous()
  call("Previous")
end

function M.next()
  call("Next")
end

-- Shows Blanket's window, which exists hidden after `blanket --hidden`
function M.raise()
  call("Raise", nil, ROOT)
end

-- Starts Blanket hidden unless its application already owns its bus name, even if MPRIS isn't up yet
function M.start()
  busctl({
    "call",
    "org.freedesktop.DBus",
    "/org/freedesktop/DBus",
    "org.freedesktop.DBus",
    "NameHasOwner",
    "s",
    APP,
  }, function(reply)
    local decoded = reply.exitCode == 0 and noctalia.json.decode(reply.stdout) or nil
    local owned = type(decoded) == "table" and type(decoded.data) == "table" and decoded.data[1] == true
    if reply.exitCode == 0 and not owned then
      noctalia.runAsync({ paths.blanket, "--hidden" })
    end
  end)
end

-- Steps through presets with Next or Previous, as Blanket only reloads sounds when it switches presets itself
function M.jumpToPreset(activeIndex, target)
  local method, count = parse.presetSteps(activeIndex, target)
  local function step(left)
    if left > 0 then
      call(method, function(reply)
        if reply.exitCode == 0 then
          step(left - 1)
        end
      end)
    end
  end
  step(count)
end

local target = nil
local changedAt = 0
local inFlight = false
local pending = nil

local function sendVolume(volume)
  inFlight = true
  busctl({ "set-property", BUS, OBJECT, PLAYER, "Volume", "d", parse.volumeText(volume) }, function(reply)
    if pending ~= nil then
      local nextVolume = pending
      pending = nil
      sendVolume(nextVolume)
      return
    end
    inFlight = false
    -- Blanket only saves its volume on a clean exit, so save the settled value too
    if reply.exitCode == 0 then
      run({ paths.dconf, "write", SETTINGS .. "volume", parse.volumeText(volume) }, function() end)
    end
  end)
end

-- Sets Blanket's master volume, keeping at most one request in flight and sending only the latest value
function M.setVolume(volume)
  volume = parse.roundVolume(volume)
  target = volume
  changedAt = noctalia.nowMs()
  if inFlight then
    pending = volume
  else
    sendVolume(volume)
  end
end

-- The volume to show and step from: this entry's own request for a moment, then the published one
function M.volume(published)
  if target ~= nil and noctalia.nowMs() - changedAt < LOCAL_VOLUME_MS then
    return target
  end
  return published or 0
end

function M.scroll(published, steps)
  M.setVolume(parse.scrolled(M.volume(published), steps, M.STEP))
end

function M.percent(volume)
  return `{math.floor(volume * 100 + 0.5)}%`
end

return M
