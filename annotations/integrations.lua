---@meta _
-- Type stubs for the optional addons Subassembly reads, for the LuaLS type check (.luarc.json).
-- Not loaded in game: the TOC doesn't list this file, and .pkgmeta leaves it out of the package.
--
-- Only the parts Subassembly calls, copied from each addon's own source; check there when one of
-- them changes its API. Every global is nilable because the addon may not be installed, so a
-- call has to sit behind the feature checks the code already does.
--
-- Syndicator, TSM_API and Countinghouse have no stubs yet (their source wasn't available to check
-- against) and are listed in .luarc.json's "diagnostics.globals" instead.

-- Auctionator ---------------------------------------------------------------------------------
-- Checked against Auctionator 359, Source/API/v1/*.lua and Source_ModernAH/API/v1/.
-- Every call takes a caller ID string first; a bad argument raises an error (hence the pcalls).

---@class Auctionator.Search.SearchTerm
---@field searchString string
---@field categoryKey string?
---@field isExact boolean?
---@field minLevel number?
---@field maxLevel number?
---@field minPrice number?
---@field maxPrice number?
---@field minItemLevel number?
---@field maxItemLevel number?
---@field minCraftedLevel number?
---@field maxCraftedLevel number?
---@field quality number?
---@field tier number?
---@field expansion string?
---@field quantity number?

---@class AuctionatorAPIv1
local AuctionatorAPIv1 = {}

--- Copper, or nil when the item was never seen or Auctionator's database isn't loaded.
---@param callerID string
---@param itemID number
---@return number? copper
function AuctionatorAPIv1.GetAuctionPriceByItemID(callerID, itemID) end

--- Days since the item was last seen on the AH; nil past 21 days or when never seen.
---@param callerID string
---@param itemID number
---@return number? days
function AuctionatorAPIv1.GetAuctionAgeByItemID(callerID, itemID) end

---@param callerID string
---@param term Auctionator.Search.SearchTerm
---@return string searchString
function AuctionatorAPIv1.ConvertToSearchString(callerID, term) end

--- Replaces a list of the same name; searches it at once when the AH is open.
---@param callerID string
---@param name string
---@param searchStrings string[]
function AuctionatorAPIv1.CreateShoppingList(callerID, name, searchStrings) end

--- Errors unless the AH is open.
---@param callerID string
---@param searchTerms string[]
function AuctionatorAPIv1.MultiSearchExact(callerID, searchTerms) end

--- Errors unless the AH is open.
---@param callerID string
---@param searchTerms Auctionator.Search.SearchTerm[]
function AuctionatorAPIv1.MultiSearchAdvanced(callerID, searchTerms) end

--- The callback runs, with no arguments, after each scan's prices are processed.
---@param callerID string
---@param callback fun()
function AuctionatorAPIv1.RegisterForDBUpdate(callerID, callback) end

-- Internals, not public API: CraftLog's price-history backfill reads them because Auctionator has
-- no history call. Checked against Source/Database/Mixin.lua and Source/Constants/Main.lua; they
-- can change in any Auctionator release, so the code checks every step.

---@class AuctionatorPriceEntry
---@field h table<string|number, number>? highest low buyout per day since SCAN_DAY_0
---@field l table<string|number, number>? lowest low buyout per day since SCAN_DAY_0

---@class AuctionatorDatabase
---@field db table<string, AuctionatorPriceEntry>? keyed by tostring(itemID) for plain items

---@class AuctionatorConstants
---@field SCAN_DAY_0 number time() of day 0 of the history

---@class AuctionatorGlobal
---@field API { v1: AuctionatorAPIv1 }
---@field Database AuctionatorDatabase? internal
---@field Constants AuctionatorConstants? internal

---@type AuctionatorGlobal?
Auctionator = nil

-- SkillUpForever ------------------------------------------------------------------------------
-- Checked against SkillUpForever 1.23.2 (API version 1, minor 19), Core/API.lua. Calls answer
-- nil plus a reason when they can't: "loading" before its saved data loads, "none" when there is
-- nothing, "invalid" for a bad argument.

---@alias SkillUpAPIReason "loading"|"none"|"invalid"

---@class SkillUpAPIItemCount
---@field itemID number
---@field quantity number

---@class SkillUpAPIRecipeDetails
---@field skillLineID number
---@field output SkillUpAPIItemCount|false false for a recipe that makes no item
---@field reagents SkillUpAPIItemCount[]

---@class SkillUpForeverAPI
---@field version number
---@field minor number
local SkillUpForeverAPI = {}

--- Recipe IDs it has data for, sorted; all professions when skillLineID is nil.
---@param skillLineID number?
---@return number[]? recipeIDs
---@return SkillUpAPIReason? reason
function SkillUpForeverAPI.Recipes(skillLineID) end

---@param recipeID number
---@return SkillUpAPIRecipeDetails? recipe
---@return SkillUpAPIReason? reason
function SkillUpForeverAPI.Recipe(recipeID) end

--- Keys of the characters it has seen, sorted.
---@return string[]? characterKeys
---@return SkillUpAPIReason? reason
function SkillUpForeverAPI.Characters() end

---@param characterKey string
---@param recipeID number
---@return boolean? knows
---@return SkillUpAPIReason? reason
function SkillUpForeverAPI.Knows(characterKey, recipeID) end

---@class SkillUpForeverGlobal
---@field API SkillUpForeverAPI

---@type SkillUpForeverGlobal?
SkillUpForever = nil

-- ForeverCore ---------------------------------------------------------------------------------
-- Checked against ForeverCore 1.18.11, Core/Character.lua and Expose.lua (core minor 3+).

---@class ForeverCoreProfessionTabs
---@field ShowNative fun()? hands the profession window back to the client's own page
---@field Selected fun(): string? the add-on page shown in the window, nil for the client's own

---@class ForeverCoreGlobal
---@field minor number?
---@field ProfessionTabs ForeverCoreProfessionTabs? UI/ProfessionTabs.lua (checked against 1.18.x)
local ForeverCoreGlobal = {}

--- "Name-NormalizedRealm" on a named realm, "Name Surname-ServerID" on a Forever realm; nil until
--- the client knows the character, so ask again later.
---@return string?
function ForeverCoreGlobal.CharacterKey() end

---@type ForeverCoreGlobal?
ForeverCore = nil

-- Forever Profiteer ---------------------------------------------------------------------------
-- Internals, not public API: the add-on's own namespace, which it leaves global for debugging.
-- Checked against Forever Profiteer 0.9.1 (Pricing/Market.lua, UI/BuyList.lua,
-- Scanning/AuctionScan.lua, Core/Init.lua). Only Profiteer.lua calls these, after checking each.

---@class ForeverProfiteerMarket
local ForeverProfiteerMarket = {}

--- The newest price known, or nil. neutral: the Blackwater AH instead of the faction's.
---@param itemID number
---@param neutral boolean?
---@return number? copper
---@return number? quantity 0 when a newer scan found none listed
---@return number? ageSeconds
---@return string? source
function ForeverProfiteerMarket.Current(itemID, neutral) end

---@class ForeverProfiteerItem
---@field id number?
---@field vendor number? bought at a merchant for this much, not at the AH

---@class ForeverProfiteerList
---@field name string
---@field items ForeverProfiteerItem[]

---@class ForeverProfiteerBuyList
local ForeverProfiteerBuyList = {}

---@return ForeverProfiteerList[]
function ForeverProfiteerBuyList:Lists() end

---@return ForeverProfiteerList
function ForeverProfiteerBuyList:Current() end

---@param index number
function ForeverProfiteerBuyList:Select(index) end

--- Makes a list and selects it.
---@param name string
function ForeverProfiteerBuyList:NewList(name) end

--- Empties the selected list.
function ForeverProfiteerBuyList:Clear() end

--- Adds to the selected list, on top of the quantity it already has.
---@param itemID number
---@param quantity number
---@param maxPrice number?
---@param quiet boolean?
function ForeverProfiteerBuyList:Add(itemID, quantity, maxPrice, quiet) end

--- How many still to buy.
---@param item ForeverProfiteerItem
---@return number
function ForeverProfiteerBuyList:Need(item) end

--- Searches the selected list in its own window; only says so in chat when the AH isn't open.
function ForeverProfiteerBuyList:SearchAll() end

-- UI/AHSearch.lua
---@class ForeverProfiteerSearch
---@field listIds number[]? the items of a list search, until something else is searched
---@field queryLabel string? the list's name in quotes, for a list search
local ForeverProfiteerSearch = {}

--- What the cheapest `quantity` listed cost and how many that found, or nil with none loaded.
---@param itemID number
---@param quantity number
---@return number? copper
---@return number? found
function ForeverProfiteerSearch.CommodityCost(itemID, quantity) end

--- Cuts a quantity to the player's buy limits (gold, bag space).
---@param itemID number
---@param quantity number
---@param tiers { each: number, qty: number }[]
---@return number
function ForeverProfiteerSearch.LimitQty(itemID, quantity, tiers) end

-- UI/MainWindow.lua
---@class ForeverProfiteerMainWindow
local ForeverProfiteerMainWindow = {}

--- Builds its window the first time it's opened.
function ForeverProfiteerMainWindow:Create() end

--- Sizes a panel to its note; the Buy panel's last step each time it's drawn.
---@param panel Frame
function ForeverProfiteerMainWindow.FitNote(panel, note, top, least) end

---@type Frame?
ForeverProfiteerFrame = nil

---@class ForeverProfiteerGlobal
---@field AHSearch ForeverProfiteerSearch
---@field MainWindow ForeverProfiteerMainWindow
---@field db table? its saved variables, once loaded
---@field Market ForeverProfiteerMarket
---@field BuyList ForeverProfiteerBuyList
---@field Scan { open: boolean? }
local ForeverProfiteerGlobal = {}

--- Listens to one of its messages; "SCAN_DONE" fires when its AH scan ends.
---@param message string
---@param callback fun(message: string, ...)
function ForeverProfiteerGlobal:On(message, callback) end

---@type ForeverProfiteerGlobal?
ForeverProfiteer = nil
