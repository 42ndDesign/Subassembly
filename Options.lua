-- The options panel (Esc > Options > AddOns > Subassembly, or /sub options).
local _, ns = ...
local W = ns.W

local category

local CHECKS = {
  { "useBank", "Use items in your bank", "Plan with what's in your bank and offer to move it to your bags." },
  { "useAltInventory", "Use items on your other characters", "Count materials your alts hold (needs BagBrother/Bagnon or Syndicator) and list what to mail." },
  { "useAltRecipes", "Let alts craft steps they know", "Steps only an alt knows are planned for that alt. Off: only this character's recipes count." },
  { "useSkillUp", "Read recipes from SkillUpForever", "Fills in recipes for professions you haven't opened yet, and alts it has seen. Your own scans always win." },
  { "autoContinue", "Auto-continue crafting", "Start the next batch in the same profession when one finishes. Turns off by itself if the game blocks it." },
  { "vendorAutoBuy", "Buy planned vendor reagents automatically", "When you open a vendor that sells planned reagents, buy them without a click." },
  { "autoQuote", "Live-quote the shopping list when the AH opens", "Walks the real listings for each item and quantity." },
  { "autoOpen", "Open with the profession window and Auction House", "Only when you have plans." },
  { "dock", "Dock beside the profession window and Auction House", "Off: the window stays where you drag it." },
}

local function build()
  local panel = CreateFrame("Frame")
  panel.name = "Subassembly"
  local title = W.Text(panel, "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("Subassembly " .. (ns.VERSION or ""))
  local sub = W.Text(panel, "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  sub:SetText("Plan deep crafts at today's lowest AH prices, decide what to make or buy, and queue it.")

  local y = -64
  local boxes = {}
  for _, c in ipairs(CHECKS) do
    local box = W.Check(panel, c[2], c[3])
    box:SetPoint("TOPLEFT", 16, y)
    box:SetScript("OnClick", function(self)
      ns.settings[c[1]] = self:GetChecked() and true or false
      if c[1] == "useSkillUp" and ns.settings.useSkillUp then ns.ImportSkillUp() end
      ns.Fire("SUB_SETTINGS_CHANGED")
      if c[1] == "dock" then ns.Dock() end
    end)
    boxes[c[1]] = box
    y = y - 28
  end

  -- price source order: first available is used
  y = y - 8
  local pl = W.Text(panel, "GameFontNormal")
  pl:SetPoint("TOPLEFT", 16, y)
  pl:SetText("Price source (lowest listing from your last scan)")
  y = y - 22
  local srcButtons = {}
  local x = 16
  for _, name in ipairs({ "Auctionator", "TSM", "Countinghouse" }) do
    local b = W.Button(panel, name, 120, 22)
    b:SetPoint("TOPLEFT", x, y)
    x = x + 126
    b:SetScript("OnClick", function()
      local order = { name }
      for _, n in ipairs(ns.settings.priceSources) do if n ~= name then order[#order + 1] = n end end
      ns.settings.priceSources = order
      ns.Fire("SUB_SETTINGS_CHANGED")
      panel:Refresh()
    end)
    srcButtons[name] = b
  end
  local active = W.Text(panel, "GameFontHighlightSmall")
  active:SetPoint("TOPLEFT", 16, y - 28)
  active:SetWidth(560)

  y = y - 60
  local ol = W.Text(panel, "GameFontNormal")
  ol:SetPoint("TOPLEFT", 16, y)
  ol:SetText("How Craft Next opens a profession")
  local spell = W.Check(panel, "Cast the profession spell (recommended)",
    "A secure cast from your key press. Works with Craft Next's key binding and button, not /sub next.")
  spell:SetPoint("TOPLEFT", 16, y - 20)
  local api = W.Check(panel, "Use C_TradeSkillUI.OpenTradeSkill",
    "Try this if the spell doesn't open a window on your client. Also what /sub next uses.")
  api:SetPoint("TOPLEFT", 16, y - 46)
  spell:SetScript("OnClick", function() ns.settings.openMode = "spell"; panel:Refresh() end)
  api:SetScript("OnClick", function() ns.settings.openMode = "api"; panel:Refresh() end)

  local assistBox = W.Check(panel, "Assist mode: find the recipe, I press Create All",
    "Use this if crafting through Craft Next stops Blizzard's own Create button working (taint) on your client.")
  assistBox:SetPoint("TOPLEFT", 16, y - 78)
  assistBox:SetScript("OnClick", function(self)
    ns.settings.craftMode = self:GetChecked() and "assist" or "direct"
    ns.Fire("SUB_SETTINGS_CHANGED")
  end)

  local scan = W.Button(panel, "Re-read SkillUpForever recipes", 220, 22)
  scan:SetPoint("TOPLEFT", 16, y - 112)
  scan:SetScript("OnClick", function()
    local n = ns.ImportSkillUp()
    ns.Print(ns.SkillUpAPI() and (n .. " recipe entries added.") or "SkillUpForever isn't installed.")
  end)

  function panel:Refresh()
    for key, box in pairs(boxes) do box:SetChecked(ns.settings[key] and true or false) end
    for name, b in pairs(srcButtons) do
      local available = ns.PriceProviders[name] and select(2, pcall(ns.PriceProviders[name].Available))
      b:SetText((ns.settings.priceSources[1] == name and "> " or "") .. name)
      b:SetEnabled(available and true or false)
    end
    local src = ns.ActivePriceSource()
    active:SetText(src and ("Using: " .. src) or "|cffff5050No price addon found. Install Auctionator (or TSM / Countinghouse) and scan the AH.|r")
    spell:SetChecked(ns.settings.openMode ~= "api")
    api:SetChecked(ns.settings.openMode == "api")
    assistBox:SetChecked(ns.settings.craftMode == "assist")
    scan:SetEnabled(ns.SkillUpAPI() ~= nil)
  end
  panel:SetScript("OnShow", panel.Refresh)

  if Settings and Settings.RegisterCanvasLayoutCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, "Subassembly")
    Settings.RegisterAddOnCategory(category)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
    category = panel
  end
end

ns.On("SUB_LOADED", build)

function ns.OpenOptions()
  if Settings and Settings.OpenToCategory and category and category.GetID then
    Settings.OpenToCategory(category:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory and category then
    InterfaceOptionsFrame_OpenToCategory(category)
    InterfaceOptionsFrame_OpenToCategory(category)
  end
end
