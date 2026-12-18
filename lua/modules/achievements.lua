-- achievements offline: stands in for the old server. progress is kept in the save
-- database and answered in the server's message format, so the achievements
-- overlay and the claim flow in communicationModule work as they did online.
local composer = require("composer")
local tcpFormat = require("lua.network.tcpMessageFormat")
local M = {}

local STATE_KEY = "achievements"
local DROPDOWN_GAP = 4700

-- achievement id (awards.json) -> the counter that drives it. the goals in
-- awards.json were reworded for this build so every one of them can be done
-- offline, alone; keep the two in step when changing either.
local TRACKED = {
  [1] = "kills",
  [2] = "deaths",
  [3] = "suicides",
  [6] = "games",
  [11] = "items",
  [12] = "teamKills",
  [14] = "powerups",
  [19] = "nemesisGames",
  [20] = "dailySweeps",
  [27] = "wins",
  [28] = "games",
  [33] = "skins",
  [34] = "avatars",
  [35] = "friendGames",
  [36] = "spins",
  [37] = "leaderKills",
  [38] = "winStreaks",
  [39] = "bestRating",
  [40] = "pacifistWins",
  [41] = "flawlessWins",
  [42] = "bestLoginDay",
  [43] = "rampages",
  [44] = "ouches",
  [45] = "zeusGames",
  [46] = "practiceGames",
  [47] = "setTrials",
  [48] = "lightningDeaths",
  [49] = "clanJoined",
  [50] = "clanGames",
  [51] = "teamGames",
  [52] = "bladeKills",
  [53] = "bladeDeaths",
  [54] = "trapKills"
}

local RAMPAGE_KILLS = 8
local OUCH_DEATHS = 10
local ZEUS_KILLS = 3
local NEMESIS_KILLS = 5
local STREAK_WINS = 5

local flushTimer

local function db()
  return composer.database
end

local function steps(id)
  local config = composer.awards.getConfig()
  local entry = config and config.achievements and config.achievements[tostring(id)]
  return entry and entry.steps or nil
end

local function countOwned(low, high)
  local count = 0
  for key in pairs(db().getItems() or {}) do
    local n = tonumber(key)
    if n and n >= low and n <= high then
      count = count + 1
    end
  end
  return count
end

-- values that come from elsewhere in the save rather than from our own counters
local function derivedValue(name, counters)
  if name == "items" then
    return countOwned(100, 99999)
  elseif name == "skins" then
    return countOwned(200, 299)
  elseif name == "avatars" then
    -- the starting avatar (101) is owned without being saved as an item
    local starter = (db().getItems() or {})["101"] and 0 or 1
    return countOwned(100, 199) + starter
  elseif name == "bestRating" then
    local ok, rating = pcall(function()
      return require("lua.modules.offlineLeague").getRating()
    end)
    return math.max(counters.bestRating or 0, ok and tonumber(rating) or 0)
  elseif name == "bestLoginDay" then
    return tonumber(db().getValue("bestLoginDay")) or 0
  elseif name == "clanJoined" then
    local ok, inClan = pcall(function()
      return require("lua.modules.clanSimulation").inClan()
    end)
    if (counters.clanJoined or 0) > 0 or (ok and inClan) then
      return 1
    end
    return 0
  end
  return counters[name] or 0
end

local function valueFor(id, state)
  return derivedValue(TRACKED[id], state.counters)
end

local function claimedLevel(id, state)
  return tonumber(state.levels[tostring(id)]) or 0
end

-- the stage the player is working on, or nil when every stage is claimed
local function currentStage(id, state)
  local list = steps(id)
  if not list then
    return nil, nil
  end
  local level = claimedLevel(id, state)
  if level >= #list then
    return nil, list
  end
  return level + 1, list
end

local function stageComplete(id, state)
  local stage, list = currentStage(id, state)
  return stage ~= nil and valueFor(id, state) >= list[stage].max, stage
end

local function status(id, state)
  local stage, list = currentStage(id, state)
  local level = claimedLevel(id, state)
  if not list then
    return { l = 0, p = 0, c = 0 }
  end
  if not stage then
    return { l = #list, p = 1, c = 1 }
  end
  local step = list[stage]
  local value = valueFor(id, state)
  local progress
  if value >= step.max then
    progress = 1
  else
    local low = step.min or 0
    local span = step.max - low
    progress = span > 0 and math.max(0, math.min(0.99, (value - low) / span)) or 0
  end
  return { l = level, p = progress, c = 0 }
end

local function save(state)
  db().setTable(STATE_KEY, state)
end

local function load()
  local state = db().getTable(STATE_KEY)
  if type(state) == "table" and type(state.counters) == "table" then
    state.levels = type(state.levels) == "table" and state.levels or {}
    state.notified = type(state.notified) == "table" and state.notified or {}
    return state
  end
  -- first run: start from the race totals the league profile already keeps, and
  -- treat stages that are already done as seen so nobody gets a pile of dropdowns.
  state = { counters = {}, levels = {}, notified = {} }
  local ok, stats = pcall(function()
    return require("lua.modules.racerProfiles").playerStats()
  end)
  if ok and type(stats) == "table" then
    for _, name in ipairs({ "games", "wins", "kills", "deaths", "suicides" }) do
      state.counters[name] = tonumber(stats[name]) or 0
    end
  end
  for id in pairs(TRACKED) do
    local list = steps(id)
    if list then
      local value = valueFor(id, state)
      local seen = 0
      for i = 1, #list do
        if value >= list[i].max then
          seen = i
        end
      end
      state.notified[tostring(id)] = seen
    end
  end
  save(state)
  return state
end

function M.isTracked(id)
  return TRACKED[tonumber(id)] ~= nil
end

function M.add(name, amount)
  local state = load()
  state.counters[name] = (state.counters[name] or 0) + (amount or 1)
  save(state)
end

local function today()
  return os.date("%Y-%m-%d")
end

-- info: place, kills, deaths, suicides, powerups, lightningKills, bladeKills,
-- trapKills, lightningDeaths, bladeDeaths, leaderKills, mostKillsOnOne, practice,
-- lan, team, teamWin, clan, ratingDelta (daily challenges get the same info)
function M.recordRace(info)
  local state = load()
  local c = state.counters
  local function add(name, amount)
    amount = amount or 1
    if amount > 0 then
      c[name] = (c[name] or 0) + amount
    end
  end
  local day = today()
  if state.lastPlayDay ~= day then
    state.lastPlayDay = day
    add("daysPlayed")
  end
  pcall(require("lua.modules.dailyChallenges").recordRace, info)
  if info.practice then
    -- practice races pay nothing, so they only count toward their own goal
    add("practiceGames")
    save(state)
    return
  end
  local kills = info.kills or 0
  local deaths = (info.deaths or 0) + (info.suicides or 0)
  local won = info.place == 1
  add("games")
  add("kills", kills)
  add("deaths", info.deaths or 0)
  add("suicides", info.suicides or 0)
  add("powerups", info.powerups or 0)
  add("leaderKills", info.leaderKills or 0)
  add("bladeKills", info.bladeKills or 0)
  add("trapKills", info.trapKills or 0)
  add("lightningDeaths", info.lightningDeaths or 0)
  add("bladeDeaths", info.bladeDeaths or 0)
  if info.lan or info.team then
    add("friendGames")
    add("teamKills", kills)
  end
  if info.team then
    add("teamGames")
  end
  if info.clan then
    add("clanGames")
  end
  if won then
    add("wins")
    if (info.powerups or 0) == 0 then
      add("pacifistWins")
    end
    if deaths == 0 then
      add("flawlessWins")
    end
    state.streak = (state.streak or 0) + 1
    if state.streak == STREAK_WINS then
      add("winStreaks")
    end
  else
    state.streak = 0
  end
  if kills >= RAMPAGE_KILLS then
    add("rampages")
  end
  if deaths >= OUCH_DEATHS then
    add("ouches")
  end
  if (info.lightningKills or 0) >= ZEUS_KILLS then
    add("zeusGames")
  end
  if (info.mostKillsOnOne or 0) >= NEMESIS_KILLS then
    add("nemesisGames")
  end
  local ok, rating = pcall(function()
    return require("lua.modules.offlineLeague").getRating()
  end)
  if ok and tonumber(rating) then
    c.bestRating = math.max(c.bestRating or 0, tonumber(rating))
  end
  save(state)
end

function M.claimableCount()
  local state = load()
  local count = 0
  for id in pairs(TRACKED) do
    if stageComplete(id, state) then
      count = count + 1
    end
  end
  return count
end

-- the reply to getAchievementList
function M.listMessage()
  local state = load()
  local list = {}
  for id in pairs(TRACKED) do
    if steps(id) then
      list[tostring(id)] = status(id, state)
    end
  end
  return { m = tcpFormat.getAchievementList(), a = list }
end

-- the reply to claimAchievement. communicationModule pays out s (coins) and b
-- (an item) when it handles the reply, so nothing is paid here.
function M.claimMessage(id)
  id = tonumber(id)
  local state = load()
  if not id or not TRACKED[id] then
    return { m = tcpFormat.claimAchievement(), r = 44 }
  end
  local complete, stage = stageComplete(id, state)
  if not complete then
    return { m = tcpFormat.claimAchievement(), r = 44 }
  end
  local step = steps(id)[stage]
  state.levels[tostring(id)] = stage
  local key = tostring(id)
  state.notified[key] = math.max(tonumber(state.notified[key]) or 0, stage)
  save(state)
  local reply = { m = tcpFormat.claimAchievement(), i = id, a = status(id, state) }
  if step.softCurrencyReward and step.softCurrencyReward > 0 then
    reply.s = step.softCurrencyReward
  end
  if step.itemAwarded then
    reply.b = step.itemAwarded
  end
  return reply
end

-- show a dropdown for each stage finished since the last look, one at a time, and
-- only while the main menu is up (the dropdown opens the achievements overlay).
function M.flushNotifications(onShown)
  if flushTimer then
    return
  end
  local function showNext()
    flushTimer = nil
    if composer.getSceneName("current") ~= "lua.scenes.mainMenu" or composer.onboarding.isActive == true then
      return
    end
    local daily = require("lua.modules.dailyChallenges")
    local dailyId = daily.takeNotification()
    if dailyId then
      require("lua.modules.dropdownHelper").showAchivement({ 0, 0, dailyId })
      composer.data.dailyToClaim = daily.claimableCount()
      if onShown then
        onShown()
      end
      flushTimer = timer.performWithDelay(DROPDOWN_GAP, showNext)
      return
    end
    local state = load()
    local ids = {}
    for id in pairs(TRACKED) do
      ids[#ids + 1] = id
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local complete, stage = stageComplete(id, state)
      local key = tostring(id)
      if complete and (tonumber(state.notified[key]) or 0) < stage then
        state.notified[key] = stage
        save(state)
        require("lua.modules.dropdownHelper").showAchivement({ 0, 1, id, stage })
        composer.data.achievementToClaim = M.claimableCount()
        if onShown then
          onShown()
        end
        flushTimer = timer.performWithDelay(DROPDOWN_GAP, showNext)
        return
      end
    end
  end
  flushTimer = timer.performWithDelay(800, showNext)
end

return M
