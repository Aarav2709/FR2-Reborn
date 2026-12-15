-- free coins & gems: opened by tapping the coin/gem counter in the shop. every pack
-- is free (there is no real store), it just tops the balance up.
local composer = require("composer")
local screen = require("lua.modules.screen")
local scene = composer.newScene()
local clean, cleanEnter, overlayEndedData

local DESIGN_W, DESIGN_H = 480, 320
local WINDOW_W, WINDOW_H = 276, 253

local COIN_PACKS = { 1000, 10000, 100000 }
local GEM_PACKS = { 50, 500, 5000 }

local function shortAmount(value)
  if value >= 1000 and value % 1000 == 0 then
    return (value / 1000) .. "K"
  end
  return tostring(value)
end

function scene:create(event)
  local sceneGroup = self.view
  local box = screen.designBox(DESIGN_W, DESIGN_H)
  local s = box.scale
  local buttons = {}
  local moneyLabel, gemLabel

  local WHITE = { 1, 1, 1 }

  local function newText(textParams)
    textParams.size = (textParams.size or 14) * s
    -- composer.newText defaults to black, so every label here asks for white
    textParams.color = textParams.color or WHITE
    local text = composer.newText(textParams)
    text.baseScale = 1 / s
    if textParams.maxWidth and text.width > 0 then
      text.baseScale = text.baseScale * math.min(1, textParams.maxWidth / (text.width / s))
    end
    text.xScale, text.yScale = text.baseScale, text.baseScale
    return text
  end

  local function newDesignGroup()
    local group = display.newGroup()
    group.xScale, group.yScale = s, s
    group.x, group.y = box.left, box.top
    return group
  end

  local backgroundImage = display.newImageRect(sceneGroup, "images/gui/common/black.png", screen.width + 4, screen.height + 4)
  backgroundImage.x, backgroundImage.y = screen.centerX, screen.centerY

  local designGroup = newDesignGroup()
  sceneGroup:insert(designGroup)
  local dropdownGroup = display.newGroup()
  designGroup:insert(dropdownGroup)
  local wx, wy = DESIGN_W * 0.5, box.T

  local backgroundWindow = display.newImageRect(dropdownGroup, "images/gui/market/popup/window.png", WINDOW_W, WINDOW_H)
  backgroundWindow.anchorY = 0
  backgroundWindow.x, backgroundWindow.y = wx, wy

  -- same counter as the shop, so the top-up is visible straight away
  local currencyGroup = newDesignGroup()
  sceneGroup:insert(currencyGroup)
  local counter = display.newImageRect(currencyGroup, "images/gui/market/currentCoins.png", 70, 81)
  counter.anchorX, counter.anchorY = 0, 0
  counter.x, counter.y = box.SR - 80, box.T

  local function refreshCounter()
    display.remove(moneyLabel)
    display.remove(gemLabel)
    moneyLabel = newText({ string = composer.database.getMoney(), size = 14, x = counter.x + 24, y = counter.y + 69, ax = 0, maxWidth = 42 })
    gemLabel = newText({ string = composer.database.getGems(), size = 14, x = counter.x + 24, y = counter.y + 41, ax = 0, maxWidth = 42 })
    currencyGroup:insert(moneyLabel)
    currencyGroup:insert(gemLabel)
  end
  refreshCounter()

  local title = newText({ string = composer.localized.get("Free coins & gems"), x = wx, y = wy + 65, size = 20, maxWidth = 190 })
  dropdownGroup:insert(title)

  local function pulse(label)
    if label and label.removeSelf then
      local base = label.baseScale or 1
      transition.to(label, { time = 100, xScale = base * 1.25, yScale = base * 1.25 })
      transition.to(label, { time = 100, delay = 150, xScale = base, yScale = base })
    end
  end

  local function claim(currency, amount)
    if currency == "coins" then
      composer.database.increaseMoney(amount)
    else
      composer.database.increaseGems(amount)
    end
    require("lua.modules.saveData").backup()
    composer.audio.play("coins_end")
    refreshCounter()
    pulse(currency == "coins" and moneyLabel or gemLabel)
    -- marketplace treats this like a local purchase: it re-reads the balance
    overlayEndedData = { localPurchase = true }
  end

  local function addPackRow(image, packs, currency, y)
    local spacing = 80
    local startX = wx - spacing
    for i, amount in ipairs(packs) do
      local button = composer.newButton({
        image = image,
        onRelease = function()
          claim(currency, amount)
        end,
        text = { string = "+" .. shortAmount(amount), x = 0, y = 10, size = 14 },
        width = 77,
        height = 50,
        x = startX + (i - 1) * spacing,
        y = y
      })
      dropdownGroup:insert(button)
      buttons[#buttons + 1] = button
    end
  end
  addPackRow("images/gui/market/popup/buttonCoins.png", COIN_PACKS, "coins", wy + 125)
  addPackRow("images/gui/market/popup/buttonGems.png", GEM_PACKS, "gems", wy + 185)

  local btnExit = composer.newButton({
    image = "images/gui/common/buttonClosePopupBrown.png",
    onRelease = function()
      composer.hideOverlay()
    end,
    width = 43,
    height = 38,
    x = wx + 120,
    y = wy + 84
  })
  dropdownGroup:insert(btnExit)

  local function escapeTouchEvent(touchEvent)
    if touchEvent.phase == "ended" then
      composer.hideOverlay()
    end
    return true
  end

  local function blockTouchEvent()
    return true
  end

  backgroundImage:addEventListener("touch", escapeTouchEvent)
  backgroundWindow:addEventListener("touch", blockTouchEvent)

  function clean()
    for _, button in ipairs(buttons) do
      display.remove(button)
    end
    buttons = {}
    display.remove(btnExit)
    backgroundImage:removeEventListener("touch", escapeTouchEvent)
    backgroundWindow:removeEventListener("touch", blockTouchEvent)
  end

  composer.bouncer.down(dropdownGroup)
end

function scene:show(event)
  if event.phase == "will" then
    return
  end
  local androidLogic = require("lua.modules.androidBackButton")

  function cleanEnter()
    androidLogic.isOverlay(false)
  end

  androidLogic.isOverlay(true)
end

function scene:hide(event)
  local phase = event.phase
  if phase == "will" then
    if cleanEnter then
      cleanEnter()
    end
  elseif phase == "did" and event.parent and event.parent.overlayEnded then
    event.parent:overlayEnded(overlayEndedData)
    overlayEndedData = nil
  end
end

function scene:destroy(event)
  if clean then
    clean()
  end
end

scene:addEventListener("create", scene)
scene:addEventListener("show", scene)
scene:addEventListener("hide", scene)
scene:addEventListener("destroy", scene)
return scene
