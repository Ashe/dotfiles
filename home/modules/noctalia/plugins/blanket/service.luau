--!nonstrict
-- Publishes Blanket's state for the widget, panel and shortcut, refreshing on every D-Bus change

local blanket = require("./lib/blanket.luau")

local refreshing = false
local dirty = false

-- There are no timers, so changes that land mid-refresh queue one more refresh instead of a debounce
local function refresh()
  if refreshing then
    dirty = true
    return
  end
  refreshing = true
  blanket.fetch(function(state)
    noctalia.state.set("blanket", state)
    refreshing = false
    if dirty then
      dirty = false
      refresh()
    end
  end)
end

noctalia.runStream(blanket.monitorCommand(), function(_line)
  refresh()
end)

-- Catches a change whose signal was missed, such as while busctl restarts
noctalia.setUpdateInterval(60000)

function update()
  refresh()
end

refresh()
