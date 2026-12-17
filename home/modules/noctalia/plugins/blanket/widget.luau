--!nonstrict
-- Bar button: left click opens the panel, right click plays or pauses, scrolling sets the volume

local blanket = require("./lib/blanket.luau")

local state = noctalia.state.get("blanket")

local function render()
  if state == nil then
    barWidget.setGlyph("cloud")
    barWidget.setTooltip("Blanket")
    return
  end
  if not state.running then
    barWidget.setGlyph("cloud-off")
    barWidget.setTooltip({ { "Blanket", "Not running" }, { "Right click", "Start" } })
    return
  end
  barWidget.setGlyph(if state.playing then "cloud-rain" else "cloud")
  barWidget.setTooltip({
    { "Blanket", if state.playing then "Playing" else "Paused" },
    { "Preset", state.preset },
    { "Volume", blanket.percent(blanket.volume(state.volume)) },
  })
end

noctalia.state.watch("blanket", function(value)
  state = value
  render()
end)

function onClick()
  noctalia.togglePanel("dotfiles/blanket:panel")
end

function onRightClick()
  if state ~= nil and state.running then
    blanket.playPause()
  else
    blanket.start()
  end
end

function onScroll(axis, steps)
  if axis ~= "vertical" or state == nil or not state.running then
    return
  end
  blanket.scroll(state.volume, steps)
  render()
end

render()
