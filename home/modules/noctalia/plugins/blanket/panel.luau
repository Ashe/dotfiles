--!nonstrict
-- Ambient sounds panel, standing in for a Control Center tab, which plugins can't add

local blanket = require("./lib/blanket.luau")

local state = noctalia.state.get("blanket")
local open = false

local render

local function header(running)
  return ui.row({ gap = 10, align = "center" }, {
    ui.glyph({ name = "cloud-rain", size = 20, color = "primary" }),
    ui.label({ text = "Ambient sounds", fontSize = 16, fontWeight = "bold" }),
    ui.spacer({ flexGrow = 1 }),
    ui.button({
      glyph = "external-link",
      variant = "ghost",
      controlSize = "sm",
      tooltip = "Open Blanket",
      enabled = running,
      onClick = function()
        blanket.raise()
        panel.close()
      end,
    }),
  })
end

local function card(children)
  return ui.column({ gap = 14, padding = 16, fill = "surface_container", radius = 12 }, children)
end

local function notRunning()
  return card({
    ui.row({ gap = 12, align = "center" }, {
      ui.glyph({ name = "cloud-off", size = 28, color = "on_surface_variant" }),
      ui.label({ text = "Blanket isn't running", fontSize = 14, flexGrow = 1 }),
    }),
    ui.button({
      text = "Start Blanket",
      glyph = "media-play",
      variant = "primary",
      onClick = function()
        blanket.start()
      end,
    }),
  })
end

local function volumeGlyph(volume)
  if volume <= 0 then
    return "volume-3"
  elseif volume < 0.5 then
    return "volume-2"
  end
  return "volume"
end

local function player(s)
  local volume = blanket.volume(s.volume)
  return card({
    ui.row({ gap = 12, align = "center" }, {
      ui.column({ width = 48, height = 48, radius = 12, fill = "primary/0.15", align = "center", justify = "center" }, {
        ui.glyph({ name = if s.playing then "cloud-rain" else "cloud", size = 26, color = "primary" }),
      }),
      ui.column({ gap = 2, flexGrow = 1 }, {
        ui.label({ text = if s.preset ~= "" then s.preset else "Blanket", fontSize = 15, fontWeight = "bold", maxLines = 1 }),
        ui.label({ text = if s.playing then "Playing" else "Paused", fontSize = 12, color = "on_surface_variant" }),
      }),
    }),
    ui.row({ gap = 12, align = "center", justify = "center" }, {
      ui.button({
        glyph = "media-prev",
        variant = "ghost",
        tooltip = "Previous preset",
        enabled = s.canPrev,
        onClick = function()
          blanket.previous()
        end,
      }),
      ui.button({
        glyph = if s.playing then "media-pause" else "media-play",
        variant = "primary",
        controlSize = "lg",
        tooltip = if s.playing then "Pause" else "Play",
        onClick = function()
          blanket.playPause()
        end,
      }),
      ui.button({
        glyph = "media-next",
        variant = "ghost",
        tooltip = "Next preset",
        enabled = s.canNext,
        onClick = function()
          blanket.next()
        end,
      }),
    }),
    ui.row({ gap = 10, align = "center" }, {
      ui.glyph({ name = volumeGlyph(volume), size = 18, color = "on_surface_variant" }),
      ui.slider({
        key = "volume",
        min = 0,
        max = 100,
        step = 1,
        value = math.floor(volume * 100 + 0.5),
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(value)
          blanket.setVolume((tonumber(value) or 0) / 100)
        end,
      }),
      ui.label({ text = blanket.percent(volume), fontSize = 12, width = 40, textAlign = "end" }),
    }),
  })
end

local function presets(s)
  local names = {}
  for _, preset in s.presets do
    table.insert(names, preset.name)
  end
  return ui.column({ gap = 6 }, {
    ui.label({ text = "Preset", fontSize = 12, fontWeight = "bold", color = "on_surface_variant" }),
    ui.select({
      key = "presets",
      options = names,
      selectedIndex = s.activeIndex - 1,
      controlSize = "sm",
      onChange = function(index)
        blanket.jumpToPreset(s.activeIndex, (tonumber(index) or 0) + 1)
      end,
    }),
  })
end

render = function()
  if not open then
    return
  end
  local s = state
  local running = s ~= nil and s.running
  local children = { header(running) }
  if s == nil then
    table.insert(children, card({ ui.label({ text = "Checking Blanket…", color = "on_surface_variant" }) }))
  elseif not running then
    table.insert(children, notRunning())
  else
    table.insert(children, player(s))
    if #s.presets > 1 and s.activeIndex > 0 then
      table.insert(children, presets(s))
    end
    table.insert(
      children,
      ui.label({
        text = "Individual sounds are mixed in Blanket's own window.",
        fontSize = 12,
        color = "on_surface_variant",
      })
    )
  end
  panel.render(ui.column({ gap = 14 }, children))
end

noctalia.state.watch("blanket", function(value)
  state = value
  render()
end)

function onOpen(_context)
  open = true
  state = noctalia.state.get("blanket")
  render()
end

function onClose()
  open = false
end
