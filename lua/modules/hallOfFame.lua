-- the hall of fame: all-time boards for overall score (league rating) and races won.
-- offline there are no other real players, so the legends are a fixed, seeded field
-- (the same for everyone, every time) and the player is ranked among them.
local composer = require("composer")
local league = require("lua.modules.offlineLeague")
local racerProfiles = require("lua.modules.racerProfiles")
local M = {}

M.SIZE = 50
M.SCORE = "score"
M.RACES = "races"

local LEGEND_SEED = 1988
local TOP_SCORE, SCORE_FALLOFF = 26000, 0.958
local TOP_WINS, WINS_FALLOFF = 14000, 0.952

-- below the named legends the rest of the playerbase is modelled as a smooth power
-- law: the 50th legend's value sits at rank SIZE and a value of 1 sits at the last
-- active player. players at 0 are tied just after them.
local ACTIVE_PLAYERS = { score = 1250000, wins = 1600000 }

local legends

local function buildLegends()
  local random = league.newRandom(LEGEND_SEED)
  local used = {}
  local list = {}
  for i = 1, M.SIZE do
    local name
    repeat
      name = league.randomName(random)
    until not used[name]
    used[name] = true
    list[i] = {
      username = name,
      score = math.floor(TOP_SCORE * SCORE_FALLOFF ^ (i - 1) * (0.97 + random() * 0.06)),
      -- a legend's races-won rank is near, not equal to, their score rank
      wins = math.floor(TOP_WINS * WINS_FALLOFF ^ (i - 1 + random(-4, 4)) * (0.95 + random() * 0.1))
    }
  end
  return list
end

local function getLegends()
  if not legends then
    legends = buildLegends()
  end
  return legends
end

function M.playerValues()
  local stats = racerProfiles.playerStats()
  return { score = league.getRating(), wins = stats.wins or 0 }
end

local function simulatedRank(value, floorValue, field)
  local active = ACTIVE_PLAYERS[field]
  if value <= 0 then
    return active + 1
  end
  if value >= floorValue then
    return M.SIZE + 1
  end
  -- rank = SIZE * (floorValue / value) ^ k, with k chosen so value 1 maps to active
  local k = math.log(active / M.SIZE) / math.log(floorValue)
  local rank = math.floor(M.SIZE * (floorValue / value) ^ k + 0.5)
  return math.max(M.SIZE + 1, math.min(active, rank))
end

function M.formatRank(rank)
  local text = tostring(math.floor(rank))
  local formatted
  repeat
    formatted = text
    text = text:gsub("^(%d+)(%d%d%d)", "%1,%2")
  until text == formatted
  return text
end

-- returns rows sorted for that board: { rank, username, value, isPlayer }, the top
-- M.SIZE plus, when the player is lower down, the player's own row at the end.
function M.board(kind)
  local field = kind == M.RACES and "wins" or "score"
  local playerInfo = composer.database.getPlayerInformation() or {}
  local own = M.playerValues()
  local rows = {}
  for _, legend in ipairs(getLegends()) do
    rows[#rows + 1] = { username = legend.username, value = legend[field], rating = legend.score }
  end
  table.sort(rows, function(a, b)
    return a.value > b.value
  end)
  local playerRow = {
    username = tostring(playerInfo.username or "You"),
    value = own[field],
    rating = own.score,
    isPlayer = true
  }
  -- ties go to the player: they earned it
  local rank = 1
  for _, row in ipairs(rows) do
    if row.value > playerRow.value then
      rank = rank + 1
    end
  end
  table.insert(rows, rank, playerRow)
  for i, row in ipairs(rows) do
    row.rank = i
  end
  if rank > M.SIZE then
    -- below the legends: place the player in the simulated playerbase
    rank = simulatedRank(playerRow.value, rows[M.SIZE].value, field)
    playerRow.rank = rank
  end
  local shown = {}
  for i = 1, math.min(M.SIZE, #rows) do
    shown[i] = rows[i]
  end
  if rank > M.SIZE then
    shown[#shown + 1] = playerRow
  end
  return shown, rank
end

return M
