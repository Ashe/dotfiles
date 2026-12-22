-- Run by the plugin build with plain luau, whose require takes no extension unlike Noctalia's
local parse = require("./lib/parse")

local failures = 0
local function check(label: string, actual: any, expected: any)
  if actual ~= expected then
    failures += 1
    print(`FAIL {label}: expected {tostring(expected)}, got {tostring(actual)}`)
  end
end

-- busctl --user --json=short call … GetAll s org.mpris.MediaPlayer2.Player, as noctalia.json.decode returns it
local getAll = {
  type = "a{sv}",
  data = {
    {
      PlaybackStatus = { type = "s", data = "Playing" },
      Metadata = {
        type = "a{sv}",
        data = {
          ["mpris:trackid"] = { type = "o", data = "/com/rafaelmardojai/Blanket/Track/75727050" },
          ["xesam:title"] = { type = "s", data = "Rainy night" },
          ["xesam:album"] = { type = "s", data = "Listen to different sounds" },
          ["xesam:artist"] = { type = "as", data = { "Blanket" } },
        },
      },
      Volume = { type = "d", data = 2.52336e-01 },
      CanGoNext = { type = "b", data = true },
      CanGoPrevious = { type = "b", data = false },
      CanPlay = { type = "b", data = true },
      CanPause = { type = "b", data = true },
      CanControl = { type = "b", data = true },
    },
  },
}

local player = parse.player(getAll)
check("player exists", player ~= nil, true)
check("playing", player.playing, true)
check("volume", player.volume, 0.252336)
check("title", player.title, "Rainy night")
check("canNext", player.canNext, true)
check("canPrev", player.canPrev, false)
check("paused", parse.player({ data = { { PlaybackStatus = { data = "Paused" } } } }).playing, false)
check("volume above 1 clamps", parse.player({ data = { { Volume = { data = 3 } } } }).volume, 1)
check("no reply", parse.player(nil), nil)
check("empty reply", parse.player({ type = "a{sv}", data = {} }), nil)

-- dconf dump /com/rafaelmardojai/Blanket/ as captured, where presets and active-preset were never changed
local untouched = [[
[/]
background-playback=true
playing=true
volume=0.25233644859813081

[e52f7134-cff9-463b-9f7d-3740d2cc1d57]
sounds-mute={'rain': false, 'storm': false, 'wind': true}
sounds-volume={'rain': 0.23000000000000001, 'storm': 0.20999999999999999}
]]

local presets, active = parse.presets(untouched)
check("default preset count", #presets, 1)
check("default preset id", presets[1].id, parse.DEFAULT_PRESET)
check("default preset name", presets[1].name, "Default")
check("default active", active, 1)

-- Several presets, a renamed default, an apostrophe, an escaped quote and an orphan section
local several = [[
[/]
active-preset='b2'
custom-audios={'x': 'file:///tmp/it\'s.ogg'}
presets=['e52f7134-cff9-463b-9f7d-3740d2cc1d57', 'b2', 'c3']

[e52f7134-cff9-463b-9f7d-3740d2cc1d57]
visible-name='Rain only'

[b2]
visible-name="Winter's storm"

[c3]
visible-name='Say \'hi\''

[deleted]
visible-name='Gone'
]]

presets, active = parse.presets(several)
check("several count", #presets, 3)
check("renamed default", presets[1].name, "Rain only")
check("double-quoted name", presets[2].name, "Winter's storm")
check("escaped name", presets[3].name, "Say 'hi'")
check("active index", active, 2)

presets, active = parse.presets("[/]\nactive-preset='missing'\npresets=['a', 'b']\n")
check("unknown active", active, 0)
check("unnamed preset", presets[2].name, "Default")

presets, active = parse.presets("")
check("empty dump", #presets, 1)
check("empty dump active", active, 1)

local state = parse.state(player, parse.presets(several))
check("state running", state.running, true)
check("state live title", state.preset, "Rainy night")
check("state presets", #state.presets, 3)

state = parse.state(nil, parse.presets(several))
check("state not running", state.running, false)
check("state saved name", state.preset, "Winter's storm")

local method, count = parse.presetSteps(2, 3)
check("next method", method, "Next")
check("next count", count, 1)
method, count = parse.presetSteps(3, 1)
check("previous method", method, "Previous")
check("previous count", count, 2)
_, count = parse.presetSteps(0, 2)
check("unknown active steps", count, 0)

check("scroll up", parse.scrolled(0.25, -1, 0.05), 0.3)
check("scroll down twice", parse.scrolled(0.25, 2, 0.05), 0.15)
check("scroll clamps low", parse.scrolled(0.02, 3, 0.05), 0)
check("scroll clamps high", parse.scrolled(0.98, -3, 0.05), 1)
check("odd volume rounds", parse.scrolled(0.252336, -1, 0.05), 0.3)
check("volume text", parse.volumeText(1), "1.0000")

if failures > 0 then
  error(`{failures} check(s) failed`)
end
print("all checks passed")
