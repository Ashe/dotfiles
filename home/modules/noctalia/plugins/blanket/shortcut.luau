--!nonstrict
-- Control Center tile: click plays or pauses, right click opens the panel

local blanket = require("./lib/blanket.luau")

local state = noctalia.state.get("blanket")

local function render()
  shortcut.setLabel("Blanket")
  shortcut.setIcon("cloud-rain", if state ~= nil and state.running then "cloud" else "cloud-off")
  shortcut.setActive(state ~= nil and state.running and state.playing)
end

noctalia.state.watch("blanket", function(value)
  state = value
  render()
end)

function onClick()
  if state ~= nil and state.running then
    blanket.playPause()
  else
    blanket.start()
  end
end

function onRightClick()
  noctalia.togglePanel("dotfiles/blanket:panel")
end

render()
