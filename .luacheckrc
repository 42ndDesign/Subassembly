-- luacheck config for Subassembly (WoW client Lua 5.1)
std = "lua51"
max_line_length = false
exclude_files = { "Libs", ".addon-ci", ".lua", ".luarocks", "lua_modules" }

-- Globals the addon defines: saved variables, slash commands, key bindings
-- (Bindings.xml), the public API table, global functions and named frames.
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
  "C_AddOns", "C_Item", "C_Spell", "C_Timer", "CreateFrame", "GameTooltip",
  "UIParent", "Settings", "GetTime", "InCombatLockdown", "UnitClass", "wipe",
  "LibStub", "BackdropTemplateMixin", "GetItemInfo", "GetItemIcon",
}
