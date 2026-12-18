-- seasonal menu art, as in fun run 2
local composer = require("composer")
local M = {}

local SEASONS = {
  {
    name = "halloween",
    month = 10, firstDay = 1, lastDay = 31,
    background = "images/gui/common/bgMain_halloween.png",
    blurredBackground = "images/gui/common/bgMain_halloween_blur.png"
  },
  {
    name = "christmas",
    month = 12, firstDay = 1, lastDay = 31,
    background = "images/gui/common/bgMain_winter.png",
    blurredBackground = "images/gui/common/bgMain_winter_blur.png"
  },
  {
    name = "valentine",
    month = 2, firstDay = 7, lastDay = 15,
    background = "images/gui/common/bgMain_valentine.png",
    blurredBackground = "images/gui/common/bgMain_valentine_blur.png"
  }
}

local DEFAULT_BACKGROUND = "images/gui/common/bgBlur.png"
local DEFAULT_BLURRED_BACKGROUND = "images/gui/common/bgMain_blur.png"

function M.getActiveSeason(date)
  date = date or os.date("*t")
  for _, season in ipairs(SEASONS) do
    if date.month == season.month and date.day >= season.firstDay and date.day <= season.lastDay then
      return season
    end
  end
  return nil
end

function M.menuBackground()
  local season = M.getActiveSeason()
  return season and season.background or DEFAULT_BACKGROUND
end

function M.blurredBackground()
  local season = M.getActiveSeason()
  return season and season.blurredBackground or DEFAULT_BLURRED_BACKGROUND
end

-- the seasonal shop. the original switched seasonal items on from its server;
-- offline each item belongs to a season with a fixed window and can be bought
-- while it runs. promo is the main menu sale corner's art (images/gui/mainMenu).
local function easterSunday(year)
  -- anonymous gregorian algorithm
  local a = year % 19
  local b, c = math.floor(year / 100), year % 100
  local d, e = math.floor(b / 4), b % 4
  local f = math.floor((b + 8) / 25)
  local g = math.floor((b - f + 1) / 3)
  local h = (19 * a + b - d - g + 15) % 30
  local i, k = math.floor(c / 4), c % 4
  local l = (32 + 2 * e + 2 * i - h - k) % 7
  local m = math.floor((a + 11 * h + 22 * l) / 451)
  local month = math.floor((h + l - 7 * m + 114) / 31)
  local day = (h + l - 7 * m + 114) % 31 + 1
  return os.time({ year = year, month = month, day = day, hour = 12 })
end

local DAY = 24 * 60 * 60

local function window(year, month, firstDay, lastMonth, lastDay)
  local first = os.time({ year = year, month = month, day = firstDay, hour = 0, min = 0, sec = 0 })
  local last = os.time({ year = year, month = lastMonth, day = lastDay, hour = 23, min = 59, sec = 59 })
  return first, last
end

local SHOP_SEASONS = {
  { name = "christmas", promo = "4", range = function(y) return window(y, 12, 1, 12, 31) end,
    items = { 227, 229, 231, 232, 235, 323, 376, 613, 719, 759, 1612 } },
  { name = "football", promo = "1", range = function(y) return window(y, 1, 25, 2, 14) end,
    items = { 329, 330, 530, 616, 724 } },
  { name = "valentine", promo = "2", range = function(y) return window(y, 2, 7, 2, 15) end,
    items = { 332, 333, 723 } },
  { name = "stpatrick", promo = "5", range = function(y) return window(y, 3, 10, 3, 17) end,
    items = {} },
  { name = "easter", promo = nil, range = function(y)
      local sunday = easterSunday(y)
      local first = os.date("*t", sunday - 7 * DAY)
      local last = os.date("*t", sunday + 7 * DAY)
      return window(y, first.month, first.day, last.month, last.day)
    end,
    items = { 345, 621, 735 } },
  { name = "halloween", promo = "6", range = function(y) return window(y, 10, 1, 10, 31) end,
    items = { 359, 431, 456, 637, 745, 2107 } }
}

local itemSeason = {}
for _, season in ipairs(SHOP_SEASONS) do
  for _, itemId in ipairs(season.items) do
    itemSeason[itemId] = season
  end
end

-- seconds left in the season, or nil when it is not running
local function secondsLeft(season, now)
  now = now or os.time()
  local year = tonumber(os.date("%Y", now))
  local first, last = season.range(year)
  if now >= first and now <= last then
    return last - now
  end
  return nil
end

function M.itemSeasonName(itemId)
  local season = itemSeason[tonumber(itemId)]
  return season and season.name or nil
end

-- true and the seconds left when the item's season is running
function M.isItemInSeason(itemId, now)
  local season = itemSeason[tonumber(itemId)]
  if not season then
    return false
  end
  local left = secondsLeft(season, now)
  return left ~= nil, left
end

-- the running shop season with promo art, for the main menu sale corner
function M.activePromoSeason(now)
  for _, season in ipairs(SHOP_SEASONS) do
    local left = secondsLeft(season, now)
    if left and season.promo then
      return season, left
    end
  end
  return nil
end

composer.seasonal = M
return M
