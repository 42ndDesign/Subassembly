-- luacheck config for Subassembly (WoW client Lua 5.1)
std = "lua51"
max_line_length = false
-- Libs: bundled third-party libraries (LibStub, CallbackHandler, LibDataBroker, LibDBIcon).
exclude_files = { "Libs", "annotations", ".addon-ci", ".lua", ".luarocks", "lua_modules" }

ignore = {
  -- Shadowing and redefining locals (e.g. a loop's `local unit` inside a handler with a `unit`
  -- argument): style, not bugs, and renaming them is churn.
  "411", "421", "422", "431", "432",
  -- Unused implicit `self` in `function page:Refresh()` style methods.
  "212/self",
  -- Empty if branch: Queue.NextAction's "its window is already open" branch is deliberate.
  "542",
}

-- UITabs.lua: the shopping row's `src = src .. " · tool"` runs after row.src:SetText(src), so
-- the value is never shown (luacheck 311). Left as is; see the CI notes.
files["UITabs.lua"] = { ignore = { "311" } }

-- Globals the addon defines: saved variables, slash commands, key bindings (Bindings.xml and
-- Core.lua), the public API table, global functions and named frames.
globals = {
  "SubassemblyDB",
  "SubassemblyCharDB",
  "SlashCmdList",
  "SLASH_SUBASSEMBLY1",
  "SLASH_SUBASSEMBLY2",
  "BINDING_HEADER_SUBASSEMBLY",
  "BINDING_NAME_SUBASSEMBLY_TOGGLE",
  "BINDING_NAME_SUBASSEMBLY_CRAFTLOG",
  "Subassembly",
  "Subassembly_OnAddonCompartmentClick",
  "Subassembly_Toggle",
  "Subassembly_ToggleCraftLog",
  "SubassemblyFrame",
  "SubassemblyCraftLogFrame",
  "SubassemblyCraftButton",
  "SubassemblyProfessionsButton",
  "SubassemblyAddRecipeButton",
}

-- WoW API and other addons' globals the addon reads. An unlisted global fails
-- CI, which is how a typo like UnitIsDeadOrGost gets caught: add each new API
-- call here as you start using it.
read_globals = {
  "ATTACHMENTS_MAX_RECEIVE", "ATTACHMENTS_MAX_SEND", "Auctionator", "AuctionHouseFrame",
  "BackdropTemplateMixin", "BankFrame", "BuyMerchantItem", "C_AddOns", "C_AuctionHouse",
  "C_Container", "C_Item", "C_MerchantFrame", "C_Spell", "C_Timer", "C_TradeSkillUI", "C_Traits",
  "CHARACTERNAME_SURNAME_SEPARATOR", "ClearCursor", "ClickSendMailItemButton", "Countinghouse",
  "CreateFrame", "date", "Enum", "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll",
  "FauxScrollFrame_Update", "ForeverCore", "ForeverProfiteer", "ForeverProfiteerFrame", "GameTooltip", "GameTooltip_Hide", "GetAddOnMetadata",
  "GetBindingKey", "GetContainerNumFreeSlots", "GetContainerNumSlots", "GetCursorInfo", "GetCursorPosition",
  "GetCVarBool", "geterrorhandler", "GetInboxHeaderInfo", "GetInboxItem", "GetInboxItemLink",
  "GetInboxNumItems", "GetItemIcon", "GetItemInfo", "GetMerchantItemID", "GetMerchantItemInfo",
  "GetMerchantItemLink", "GetMerchantItemMaxStack", "GetMerchantNumItems", "GetMoney",
  "GetNumSkillLines", "GetProfessionInfo", "GetProfessions", "GetSendMailItem", "GetSkillLineInfo",
  "GetSpellInfo", "GetTime", "hooksecurefunc", "InCombatLockdown", "InterfaceOptions_AddCategory",
  "InterfaceOptionsFrame_OpenToCategory", "IsPlayerSpell", "issecretvalue", "IsShiftKeyDown",
  "ItemRefTooltip", "LibStub", "MailFrame", "MailFrameTab2", "MerchantFrame", "NUM_BAG_SLOTS",
  "NUM_BANKBAGSLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS", "PickupContainerItem", "ProfessionsFrame",
  "SendMail", "SendMailFrame", "SendMailNameEditBox", "SendMailSubjectEditBox", "Settings",
  "SkillUpForever", "SplitContainerItem", "strtrim", "Syndicator", "TakeInboxItem", "time",
  "tinsert", "TooltipDataProcessor", "TradeSkillFrame", "TSM_API", "UIParent", "UISpecialFrames",
  "UnitCastingInfo", "UnitGUID", "UnitName", "wipe",
  -- `local unpack = unpack or table.unpack` (5.1 has no table.unpack; the fallback is for lupa)
  table = { fields = { "unpack" } },
}

-- addon-ci's smoke test runs tests/smoke_setup.lua with the fake client as `AddonCI`.
-- It also sets client constants the fake lacks, so it may define globals.
files["tests/smoke_setup.lua"] = { globals = { "AddonCI" }, allow_defined_top = true }
