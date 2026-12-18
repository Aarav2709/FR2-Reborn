-- shop sales offline. the original server picked the discounted items and the main
-- menu promo; here a few items go on sale each day (picked once and kept for the
-- day) and the promo corner shows the running season's art, or the sale badge.
-- the results go where the server's did: composer.database.salesItem / promoSale.
local composer = require("composer")
local seasonal = require("lua.modules.seasonalModule")
local M = {}

local STATE_KEY = "shopSales"
local SALE_COUNT = 4
local DISCOUNTS = { 25, 30, 40, 50 }
local MAX_PRICE = 100000
local SALE_PROMO = "3"
local CATEGORIES = { "characters", "skins", "hats", "facewear", "necks", "trails", "feet", "backwear" }
-- items that are earned, locked or not really for sale
local EXCLUDED_FLAGS = { "seasonal", "achievementPrize", "spinningPrize", "weeklyPrice", "dev", "clanReward",
  "master", "preOwned", "mustOwn" }

local function today()
  return os.date("%Y-%m-%d")
end

local function secondsUntilMidnight()
  local now = os.time()
  local t = os.date("*t", now)
  return math.max(60, os.time({ year = t.year, month = t.month, day = t.day + 1, hour = 0, min = 0, sec = 0 }) - now)
end

local function seededRandom(day)
  local seed = 0
  for i = 1, #day do
    seed = (seed * 131 + day:byte(i)) % 2147483647
  end
  return function(n)
    seed = (seed * 16807) % 2147483647
    return seed % n + 1
  end
end

local function eligible(category, key, item, owned)
  if type(item) ~= "table" or owned[tostring(key)] then
    return false
  end
  for _, flag in ipairs(EXCLUDED_FLAGS) do
    if item[flag] then
      return false
    end
  end
  local price = tonumber(item.price) or 0
  if price <= 0 or price >= MAX_PRICE then
    return false
  end
  -- a skin can only be bought with its animal
  if category == "skins" and item.characterId and not owned[tostring(item.characterId)]
      and tostring(item.characterId) ~= "101" then
    return false
  end
  return true
end

local function salePrice(price, discount)
  local p = price * (100 - discount) / 100
  if price >= 100 then
    p = math.floor(p / 10) * 10
  else
    p = math.floor(p)
  end
  return math.max(1, p)
end

local function pick(day)
  local config = composer.storeConfig.getConfig and composer.storeConfig.getConfig()
  local owned = composer.database.getItems() or {}
  local random = seededRandom(day)
  local byCategory = {}
  for _, category in ipairs(CATEGORIES) do
    local list = {}
    for key, item in pairs(config and config[category] or {}) do
      if eligible(category, key, item, owned) then
        list[#list + 1] = tonumber(key)
      end
    end
    table.sort(list)
    if #list > 0 then
      byCategory[#byCategory + 1] = { name = category, keys = list }
    end
  end
  local picks = {}
  while #picks < SALE_COUNT and #byCategory > 0 do
    local bucket = table.remove(byCategory, random(#byCategory))
    local key = bucket.keys[random(#bucket.keys)]
    local item = config[bucket.name][tostring(key)]
    local discount = DISCOUNTS[random(#DISCOUNTS)]
    picks[#picks + 1] = { i = key, p = salePrice(tonumber(item.price), discount) }
  end
  return picks
end

local function load()
  local state = composer.database.getTable(STATE_KEY)
  local day = today()
  if type(state) ~= "table" or state.day ~= day or type(state.items) ~= "table" then
    state = { day = day, items = pick(day) }
    composer.database.setTable(STATE_KEY, state)
  end
  return state
end

-- fills in today's sales and the promo corner. call before the main menu or the
-- shop reads them.
function M.refresh()
  if not composer.config.offlineMode then
    return
  end
  if composer.onboarding and composer.onboarding.isActive == true then
    -- keep the shop tutorial on its usual first tab
    composer.database.salesItem = nil
    composer.database.promoSale = nil
    return
  end
  local state = load()
  local left = secondsUntilMidnight()
  local expires = system.getTimer() / 1000 + left
  local owned = composer.database.getItems() or {}
  local sales, unsold = {}, 0
  for _, sale in ipairs(state.items) do
    sales[#sales + 1] = { _id = "daily" .. sale.i, i = sale.i, p = sale.p, y = expires }
    if not owned[tostring(sale.i)] then
      unsold = unsold + 1
    end
  end
  composer.database.salesItem = sales
  local season, seasonLeft = seasonal.activePromoSeason()
  if season then
    composer.database.promoSale = { a = season.promo, b = seasonLeft }
  elseif unsold > 0 then
    composer.database.promoSale = { a = SALE_PROMO, b = left }
  else
    composer.database.promoSale = nil
  end
end

return M
