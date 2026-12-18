-- daily challenges offline: three a day (one from each pool in awards.json), picked
-- from the date so they stay put for the whole day. replies use the server's
-- message format so the achievements overlay and todaysChallenges work unchanged.
local composer = require("composer")
local tcpFormat = require("lua.network.tcpMessageFormat")
local M = {}

local STATE_KEY = "dailyChallenges"
local POOLS = { 1, 2, 3 }
-- the challenge day (consecutiveLogins in awards.json): play a few Quick Play races
-- each day for that day's reward. missing a day starts again from day 1.
M.LOGIN_ID = 1000
local LOGIN_REPEAT_FROM = 36

-- challenge id -> what it counts. goals come from awards.json.
local METRIC = {
  [2] = "wins",
  [3] = "wins",
  [4] = "kills",
  [5] = "deaths",
  [6] = "games",
  [7] = "purchases",
  [8] = "rating",
  [9] = "streak",
  [10] = "teamKills",
  [11] = "games",
  [12] = "kills",
  [13] = "deaths",
  [14] = "friendGames",
  [15] = "friendGames",
  [16] = "friendWins",
  [17] = "kills",
  [18] = "deaths",
  [19] = "streak",
  [20] = "rating"
}

local function today()
  return os.date("%Y-%m-%d")
end

function M.secondsLeft()
  local now = os.time()
  local t = os.date("*t", now)
  local midnight = os.time({ year = t.year, month = t.month, day = t.day + 1, hour = 0, min = 0, sec = 0 })
  return math.max(60, midnight - now)
end

local function challenge(id)
  return composer.awards.getDailyChallenge(id)
end

local function goal(id)
  local entry = challenge(id)
  return entry and tonumber(entry.goal) or 1
end

local function daySeed(day)
  local seed = 0
  for i = 1, #day do
    seed = (seed * 31 + day:byte(i)) % 2147483647
  end
  return seed
end

local function pick(day)
  local config = composer.awards.getConfig()
  local byPool = {}
  for key, entry in pairs(config.dailyChallenges.challenges) do
    local id = tonumber(key)
    if id and METRIC[id] and not entry.hidden then
      local pool = tonumber(entry.pool) or 1
      byPool[pool] = byPool[pool] or {}
      table.insert(byPool[pool], id)
    end
  end
  local seed = daySeed(day)
  local ids = {}
  for _, pool in ipairs(POOLS) do
    local list = byPool[pool]
    if list and #list > 0 then
      table.sort(list)
      ids[#ids + 1] = list[(seed + pool * 7919) % #list + 1]
    end
  end
  return ids
end

local function save(state)
  composer.database.setTable(STATE_KEY, state)
end

local function loginEntry(loginDay)
  local days = composer.awards.getConfig().consecutiveLogins or {}
  local last = 0
  for key in pairs(days) do
    last = math.max(last, tonumber(key) or 0)
  end
  local index = loginDay
  if index > last and last >= LOGIN_REPEAT_FROM then
    index = LOGIN_REPEAT_FROM + (loginDay - LOGIN_REPEAT_FROM) % (last - LOGIN_REPEAT_FROM + 1)
  end
  return days[tostring(index)] or { max = 1, softCurrencyReward = 10 }
end

local function loginDone(state)
  return state.loginDay and (tonumber(state.counts and state.counts.quickPlays) or 0) >= (loginEntry(state.loginDay).max or 1)
end

local function load()
  local state = composer.database.getTable(STATE_KEY)
  local day = today()
  if type(state) ~= "table" or state.day ~= day then
    local loginDay = 1
    if type(state) == "table" and state.day == os.date("%Y-%m-%d", os.time() - 86400) and loginDone(state) then
      loginDay = (tonumber(state.loginDay) or 0) + 1
    end
    state = { day = day, ids = pick(day), counts = {}, claimed = {}, notified = {}, streak = 0, loginDay = loginDay }
    save(state)
  end
  state.loginDay = tonumber(state.loginDay) or 1
  state.counts = state.counts or {}
  state.claimed = state.claimed or {}
  state.notified = state.notified or {}
  return state
end

local function count(state, id)
  if tonumber(id) == M.LOGIN_ID then
    return tonumber(state.counts.quickPlays) or 0
  end
  return tonumber(state.counts[METRIC[tonumber(id)]]) or 0
end

local function allIds(state)
  local ids = { M.LOGIN_ID }
  for _, id in ipairs(state.ids) do
    ids[#ids + 1] = id
  end
  return ids
end

local function complete(state, id)
  if tonumber(id) == M.LOGIN_ID then
    return loginDone(state)
  end
  return count(state, id) >= goal(id)
end

local function isToday(state, id)
  for _, todayId in ipairs(allIds(state)) do
    if todayId == tonumber(id) then
      return true
    end
  end
  return false
end

-- info as for achievements.recordRace, plus ratingDelta and teamWin
function M.recordRace(info)
  if info.practice then
    return
  end
  local state = load()
  local c = state.counts
  local function add(name, amount)
    amount = amount or 1
    if amount > 0 then
      c[name] = (c[name] or 0) + amount
    end
  end
  add("games")
  if info.quickPlay then
    add("quickPlays")
  end
  add("kills", info.kills or 0)
  add("deaths", (info.deaths or 0) + (info.suicides or 0))
  add("rating", tonumber(info.ratingDelta) or 0)
  if info.lan or info.team then
    add("friendGames")
    add("teamKills", info.kills or 0)
    if info.teamWin or (info.lan and info.place == 1) then
      add("friendWins")
    end
  end
  if info.place == 1 then
    add("wins")
    state.streak = (state.streak or 0) + 1
    c.streak = math.max(c.streak or 0, state.streak)
  else
    state.streak = 0
  end
  save(state)
end

function M.add(name, amount)
  local state = load()
  state.counts[name] = (state.counts[name] or 0) + (amount or 1)
  save(state)
end

function M.claimableCount()
  local state = load()
  local n = 0
  for _, id in ipairs(allIds(state)) do
    if complete(state, id) and not state.claimed[tostring(id)] then
      n = n + 1
    end
  end
  return n
end

function M.canClaim(id)
  id = tonumber(id)
  local state = load()
  return isToday(state, id) and complete(state, id) and not state.claimed[tostring(id)]
end

-- the challenge day as a daily challenge entry, for the overlays
function M.loginChallenge()
  local state = load()
  local entry = loginEntry(state.loginDay)
  local races = entry.max or 1
  local challenge = {
    id = M.LOGIN_ID,
    pool = 0,
    title = composer.localized.get("Day") .. " " .. state.loginDay,
    text = "Play " .. races .. " Quick Play race" .. (races == 1 and "" or "s"),
    image = "1",
    goal = races,
    softCurrencyReward = entry.softCurrencyReward,
    spinReward = entry.spinReward,
    gemReward = entry.gemReward
  }
  if entry.giftReward then
    -- shown with the item icon: a mystery item from the shop
    challenge.itemAwarded = true
    challenge.text = challenge.text .. " (gift)"
  elseif entry.gemReward and not entry.softCurrencyReward and not entry.spinReward then
    challenge.text = challenge.text .. " (" .. entry.gemReward .. " gems)"
  elseif entry.gemReward then
    challenge.text = challenge.text .. " (+" .. entry.gemReward .. " gems)"
  end
  return challenge
end

-- hands out the challenge day's own rewards; returns coins and an item for the
-- caller to show. (other challenges pay a spin, which the caller runs.)
local function payLogin(state)
  local entry = loginEntry(state.loginDay)
  local coins, item = 0, nil
  if entry.softCurrencyReward then
    coins = entry.softCurrencyReward
  end
  local gems = tonumber(entry.gemReward) or 0
  local special = composer.awards.getConfig().specialConsecutiveLogins or {}
  if special[tostring(state.loginDay)] then
    gems = gems + (tonumber(special[tostring(state.loginDay)].gemReward) or 0)
  end
  if gems > 0 then
    composer.database.increaseGems(gems)
  end
  if (tonumber(entry.spinReward) or 0) >= 2 then
    -- the wheel pays one spin; a second one comes back as the free spin
    composer.database.setValue("lastFreeSpin", 0)
  end
  if entry.giftReward then
    item = require("lua.modules.dailySpin").pickMysteryItem()
    if item then
      composer.database.addItem(item)
    else
      coins = coins + 500
    end
  end
  local best = tonumber(composer.database.getValue("bestLoginDay")) or 0
  if state.loginDay > best then
    composer.database.setValue("bestLoginDay", state.loginDay)
  end
  return coins, item
end

-- marks the challenge claimed. returns true, coins, item (coins and item only for
-- the challenge day; the caller pays coins and shows the item)
function M.claim(id)
  id = tonumber(id)
  local state = load()
  if not (isToday(state, id) and complete(state, id)) or state.claimed[tostring(id)] then
    return false
  end
  state.claimed[tostring(id)] = true
  state.notified[tostring(id)] = true
  save(state)
  local coins, item = 0, nil
  if id == M.LOGIN_ID then
    coins, item = payLogin(state)
  end
  local all = true
  for _, todayId in ipairs(state.ids) do
    if not state.claimed[tostring(todayId)] then
      all = false
    end
  end
  if all and id ~= M.LOGIN_ID then
    require("lua.modules.achievements").add("dailySweeps")
  end
  return true, coins, item
end

-- { [id] = { p = progress (capped at the goal), c = claimed } } and seconds left
function M.today()
  local state = load()
  local list = {}
  for _, id in ipairs(allIds(state)) do
    local target = id == M.LOGIN_ID and (loginEntry(state.loginDay).max or 1) or goal(id)
    list[tostring(id)] = {
      p = math.min(count(state, id), target),
      c = state.claimed[tostring(id)] and 1 or 0
    }
  end
  return list, M.secondsLeft()
end

function M.listMessage()
  local list, timeLeft = M.today()
  return { m = tcpFormat.getDailyChallenge(), a = list, t = timeLeft }
end

-- the next finished challenge nobody has been told about, marked as told
function M.takeNotification()
  local state = load()
  for _, id in ipairs(allIds(state)) do
    local key = tostring(id)
    if complete(state, id) and not state.claimed[key] and not state.notified[key] then
      state.notified[key] = true
      save(state)
      return id
    end
  end
  return nil
end

return M
