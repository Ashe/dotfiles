--!nonstrict
-- Pure helpers with no host globals, so the build can test them under plain luau

local M = {}

-- Blanket's schema default for both `presets` and `active-preset`, used while the user never changed them
M.DEFAULT_PRESET = "e52f7134-cff9-463b-9f7d-3740d2cc1d57"

-- Reads the player properties from busctl's --json=short GetAll reply, after JSON decoding
function M.player(reply: any)
  local props = type(reply) == "table" and type(reply.data) == "table" and reply.data[1] or nil
  if type(props) ~= "table" then
    return nil
  end

  local function value(name: string): any
    local prop = props[name]
    if type(prop) == "table" then
      return prop.data
    end
    return nil
  end

  local metadata = value("Metadata")
  local title = type(metadata) == "table" and type(metadata["xesam:title"]) == "table" and metadata["xesam:title"].data
    or nil

  return {
    playing = value("PlaybackStatus") == "Playing",
    volume = math.clamp(tonumber(value("Volume")) or 0, 0, 1),
    title = type(title) == "string" and title or "",
    canPrev = value("CanGoPrevious") == true,
    canNext = value("CanGoNext") == true,
  }
end

local function readString(text: string, i: number): (string, number)
  local quote = string.sub(text, i, i)
  local out = {}
  i += 1
  while i <= #text do
    local c = string.sub(text, i, i)
    if c == "\\" then
      local n = string.sub(text, i + 1, i + 1)
      table.insert(out, if n == "n" then "\n" elseif n == "t" then "\t" else n)
      i += 2
    elseif c == quote then
      return table.concat(out), i + 1
    else
      table.insert(out, c)
      i += 1
    end
  end
  return table.concat(out), i
end

function M.strings(text: string): { string }
  local list = {}
  local i = 1
  while i <= #text do
    local c = string.sub(text, i, i)
    if c == "'" or c == '"' then
      local s
      s, i = readString(text, i)
      table.insert(list, s)
    else
      i += 1
    end
  end
  return list
end

-- Presets in Blanket's order from `dconf dump /com/rafaelmardojai/Blanket/`, and the active one's index (0 if unknown)
function M.presets(dump: string): ({ { id: string, name: string } }, number)
  local section: string? = nil
  local root: { [string]: string } = {}
  local names: { [string]: string } = {}

  for line in string.gmatch(dump .. "\n", "([^\n]*)\n") do
    local header = string.match(line, "^%[(.*)%]$")
    if header then
      section = string.gsub(header, "/$", "")
    else
      local key, value = string.match(line, "^([%w%-]+)=(.*)$")
      if key and value and section then
        if section == "" then
          root[key] = value
        elseif key == "visible-name" then
          names[section] = M.strings(value)[1]
        end
      end
    end
  end

  -- Orphan sections of deleted presets stay in dconf, so only `presets` decides the list
  local ids = if root.presets then M.strings(root.presets) else {}
  if #ids == 0 then
    ids = { M.DEFAULT_PRESET }
  end
  local active = if root["active-preset"] then M.strings(root["active-preset"])[1] else M.DEFAULT_PRESET

  local presets = {}
  local activeIndex = 0
  for i, id in ids do
    table.insert(presets, { id = id, name = names[id] or "Default" })
    if id == active then
      activeIndex = i
    end
  end
  return presets, activeIndex
end

function M.state(player: any, presets: { { id: string, name: string } }, activeIndex: number)
  local activeName = presets[activeIndex] and presets[activeIndex].name or ""
  if player == nil then
    return {
      running = false,
      playing = false,
      volume = 0,
      preset = activeName,
      canPrev = false,
      canNext = false,
      presets = presets,
      activeIndex = activeIndex,
    }
  end
  return {
    running = true,
    playing = player.playing,
    volume = player.volume,
    -- MPRIS has the live name, dconf the saved one
    preset = if player.title ~= "" then player.title else activeName,
    canPrev = player.canPrev,
    canNext = player.canNext,
    presets = presets,
    activeIndex = activeIndex,
  }
end

function M.presetSteps(activeIndex: number, target: number): (string, number)
  if activeIndex < 1 or target < 1 or target == activeIndex then
    return "Next", 0
  end
  if target > activeIndex then
    return "Next", target - activeIndex
  end
  return "Previous", activeIndex - target
end

-- Volume after `steps` wheel notches, where negative steps scroll up
function M.scrolled(volume: number, steps: number, step: number): number
  return M.roundVolume(volume - steps * step)
end

-- Clamps to 0..1 and rounds to whole percent, so repeated steps land on round values
function M.roundVolume(volume: number): number
  return math.clamp(math.floor(volume * 100 + 0.5) / 100, 0, 1)
end

-- Formats a volume as GVariant double text, which needs a decimal point so dconf doesn't read an integer
function M.volumeText(volume: number): string
  return string.format("%.4f", volume)
end

return M
