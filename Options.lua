-- The options panel (Esc > Options > AddOns > Subassembly, or /sub options).
local _, ns = ...
local W = ns.W

local category

local CHECKS = {
  { "useBank", "Use items in your bank", "Plan with what's in your bank and offer to move it to your bags." },
  { "useAltInventory", "Use items on your other characters", "Count materials your alts hold (needs BagBrother/Bagnon or Syndicator) and list what to mail." },
  { "useAltRecipes", "Let alts craft steps they know", "Steps only an alt knows are planned for that alt, and your plans are shared by all your characters. Off: only this character's recipes count, and plans go back to being per character (this one keeps the shared plans)." },
  { "useSkillUp", "Read recipes from SkillUpForever", "Fills in recipes for professions you haven't opened yet, and alts it has seen. Your own scans always win." },
  { "vendorAutoBuy", "Buy planned vendor reagents automatically", "When you open a vendor that sells planned reagents, buy them without a click." },
  { "bankAutoGrab", "Take planned materials from the bank automatically", "When you open your bank, move what your plans need into your bags without a click." },
  { "mailAutoTake", "Take planned materials from the mail automatically", "When you open a mailbox, take what your plans need. Leaves everything else, COD letters and gold alone." },
  { "mailAutoSend", "Send alts their materials automatically", "When you open a mailbox, mail each alt the materials in your bags that its crafting steps need (after taking from the mail, if that's on too). Postage applies." },
  { "autoClearFinished", "Clear finished plans automatically", "Remove a plan as soon as its last item is made, instead of keeping it as done until you clear it from the plan menu." },
  { "autoQuote", "Live-quote the shopping list when the AH opens", "Walks the real listings for each item and quantity." },
  { "autoOpen", "Open with the profession window, Auction House, bank and mailbox", "Only when you have plans (at the bank or mailbox: only when a plan needs something there)." },
  { "dock", "Dock beside the profession window and Auction House", "Off: the window stays where you drag it." },
  { "tooltipLastCrafted", "Show \"Last crafted\" in item tooltips", "What each one cost in the last batch you crafted, with its reagents priced when you made it, and the date. From the craft log." },
  { "baseMaterialCost", "Show crafting costs from base materials", "For \"Last crafted\" in tooltips and the Craft Log. Off: a craft costs what its reagents cost to buy, even the parts you made yourself. On: parts you crafted count at what their own materials cost, through every tier, and tooltips add the AH price that breaks even after the 5% cut (deposit not included). Parts with no craft in the log count at their price." },
  { "minimapButton", "Show the minimap button", "Click it to open the planner, right-click for options. Drag it around the minimap. Button collectors and broker bars (Titan Panel, Bazooka...) pick it up too." },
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
      if c[1] == "minimapButton" then ns.SetMinimapButtonShown(ns.settings.minimapButton) end
      if c[1] == "autoClearFinished" and ns.settings.autoClearFinished then ns.ClearFinishedPlans() end
      if c[1] == "useAltRecipes" then ns.SetPlansShared(ns.settings.useAltRecipes) end
    end)
    boxes[c[1]] = box
    y = y - 26
  end

  -- price source order: first available is used
  y = y - 8
  local pl = W.Text(panel, "GameFontNormal")
  pl:SetPoint("TOPLEFT", 16, y)
  pl:SetText("Price source (lowest listing from your last scan)")
  y = y - 22
  local srcButtons = {}
  local x = 16
  for _, name in ipairs({ "Auctionator", "TSM", "Countinghouse", "Profiteer" }) do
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
  local scan = W.Button(panel, "Re-read SkillUpForever recipes", 220, 22)
  scan:SetPoint("TOPLEFT", 16, y)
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
    local target = ns.ListTarget()
    active:SetText(src and ("Using: " .. src .. (target and (". The shopping list goes to " .. target .. ".") or "")) or "|cffff5050No price addon found. Install Auctionator (or TSM / Countinghouse / Profiteer) and scan the AH.|r")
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
