-- LFG Filters: role and class filters for the Looking For Group browser.
-- A row of icons above the results. Click icons to pick them:
--   roles   : players listed for any picked role
--   classes : players of any picked class
--   both    : players who match a picked role and a picked class
-- Nothing picked means no filter. The picks apply to players listed on their
-- own; groups are shown or hidden as a whole with the Groups checkbox. Your own
-- listing always shows.
--
-- Blizzard's search and its results are never changed: after Blizzard fills the
-- list, it is filled again with the results that pass. With no filter set, the
-- list is left alone.
--
-- During battlegrounds and some fights the game hides listings from addons, so
-- nothing can be filtered. The bar then says "Paused", and the picks apply again
-- as soon as the listings can be read.

local ADDON_NAME = ...

local ICON, GAP = 18, 3
local ROLES = {
    { key = "tank",   name = TANK,    atlas = "groupfinder-icon-role-micro-tank" },
    { key = "healer", name = HEALER,  atlas = "groupfinder-icon-role-micro-heal" },
    { key = "dps",    name = DAMAGER, atlas = "groupfinder-icon-role-micro-dps" },
}

local db
local browse                 -- LFGBrowseFrame
local bar, countText, emptyText, clearButton, groupsCheck, pausedArea
local PAUSED_TEXT = "The game hides listings from addons during battlegrounds and some fights, so every result is shown. Your picks apply again afterwards."
local iconButtons = {}

-------------------------------------------------------------------------------
--  Which results pass
-------------------------------------------------------------------------------
-- The game can hide listing data from addons (see the top of this file).
-- True when this table and everything directly in it can be read.
local function IsReadable(t)
    if type(t) ~= "table" or issecretvalue(t) then return false end
    if canaccesstable and not canaccesstable(t) then return false end
    for _, v in pairs(t) do
        if issecretvalue(v) then return false end
    end
    return true
end

local function IsFiltering()
    return next(db.roles) ~= nil or next(db.classes) ~= nil or db.hideGroups
end

local function PlayerPasses(player)
    if next(db.classes) and not db.classes[player.classFilename] then return false end
    if next(db.roles) then
        for role in pairs(db.roles) do
            if player.lfgRoles[role] then return true end
        end
        return false
    end
    return true
end

-- The results to show, as { id, index, divider }, or nil if the game is hiding
-- their data. The second value is how many there were.
local function CollectResults()
    local results = browse.results
    if not IsReadable(results) then return nil end
    local shown = {}
    for index, id in ipairs(results) do
        local info = C_LFGList.GetSearchResultInfo(id)
        if info then
            if not IsReadable(info) then return nil end
            local passes, divider
            if info.hasSelf then
                passes = true
            elseif info.numMembers > 1 then
                divider = LFGVanillaBrowseDividerType.CategoryGroup
                passes = not db.hideGroups
            else
                divider = LFGVanillaBrowseDividerType.CategorySolo
                passes = true
                if next(db.roles) or next(db.classes) then
                    local player = C_LFGList.GetSearchResultPlayerInfo(id, 1)
                    if player and not (IsReadable(player) and IsReadable(player.lfgRoles)) then return nil end
                    passes = player ~= nil and PlayerPasses(player)
                end
            end
            if passes then
                shown[#shown + 1] = { id = id, index = index, divider = divider }
            end
        end
    end
    return shown, #results
end

-------------------------------------------------------------------------------
--  Filling the list
-------------------------------------------------------------------------------
-- The sections (Players, Groups) the user has collapsed.
local function CollapsedSections()
    local collapsed = {}
    local provider = browse.ScrollBox:GetDataProvider()
    if provider then
        for _, node in ipairs(provider:GetChildrenNodes()) do
            local divider = node:GetData().dividerType
            if divider and node:IsCollapsed() then collapsed[divider] = true end
        end
    end
    return collapsed
end

-- Same layout as Blizzard's LFGBrowseMixin:UpdateResults.
local function FillList(shown)
    local collapsed = CollapsedSections()
    local provider = CreateTreeDataProvider()
    local section, sectionType
    for _, result in ipairs(shown) do
        if LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES
            and result.divider and result.divider ~= sectionType then
            sectionType = result.divider
            section = provider:Insert({ dividerType = sectionType })
        end
        if section then
            section:Insert({ index = result.index, resultID = result.id, category = result.divider })
        else
            provider:Insert({ index = result.index, resultID = result.id })
        end
    end
    for _, node in ipairs(provider:GetChildrenNodes()) do
        if collapsed[node:GetData().dividerType or 0] then node:SetCollapsed(true) end
    end
    browse.selectionBehavior:ClearSelections()
    browse.ScrollBox:SetDataProvider(provider, ScrollBoxConstants.RetainScrollPosition)
end

-- fromClick: a filter was changed. Otherwise Blizzard has just filled the list,
-- which is already right when nothing is filtered.
local function Refresh(fromClick)
    countText:SetText("")
    emptyText:Hide()
    pausedArea:Hide()
    if browse.searching or browse.searchFailed or browse.totalResults == 0 then return end

    local filtering = IsFiltering()
    if not filtering and not fromClick then return end

    local shown, total = CollectResults()
    if not shown then
        if filtering then
            countText:SetText("|cffff9933Paused|r")
            pausedArea:Show()
        end
        return
    end
    FillList(shown)
    if filtering then
        countText:SetFormattedText("%d / %d", #shown, total)
        emptyText:SetShown(#shown == 0)
    end
end

-------------------------------------------------------------------------------
--  The filter bar
-------------------------------------------------------------------------------
local function PaintBar()
    for _, button in ipairs(iconButtons) do
        local picked = button.picks[button.key]
        local dimmed = next(button.picks) ~= nil and not picked
        button.icon:SetDesaturated(dimmed)
        button.icon:SetAlpha(dimmed and 0.4 or 1)
        button.mark:SetShown(picked == true)
    end
    groupsCheck:SetChecked(not db.hideGroups)
    clearButton:SetShown(IsFiltering())
end

local function FiltersChanged()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    PaintBar()
    Refresh(true)
end

local function ShowTooltip(owner, title, text)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(text, nil, nil, nil, true)
    GameTooltip:Show()
end

-- picks: the saved set this icon switches its key in.
local function AddIcon(x, picks, key, name, atlas)
    local button = CreateFrame("Button", nil, bar)
    button:SetSize(ICON, ICON)
    button:SetPoint("LEFT", x, 0)
    button.picks, button.key = picks, key

    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetAtlas(atlas)

    button.mark = button:CreateTexture(nil, "OVERLAY")
    button.mark:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 1, 1)
    button.mark:SetPoint("BOTTOMRIGHT", -1, -1)
    button.mark:SetColorTexture(1, 0.82, 0)

    button:SetScript("OnClick", function()
        picks[key] = not picks[key] or nil
        FiltersChanged()
    end)
    button:SetScript("OnEnter", function(self)
        ShowTooltip(self, name, pausedArea:IsShown() and PAUSED_TEXT
            or "Click to filter players. You can pick more than one.")
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    iconButtons[#iconButtons + 1] = button
    return x + ICON + GAP
end

-- The bar fills the empty strip between the dropdowns and the first result.
local function CreateBar()
    bar = CreateFrame("Frame", nil, browse)
    bar:SetPoint("TOPLEFT", 12, -80)
    bar:SetPoint("TOPRIGHT", -12, -80)
    bar:SetHeight(20)
    bar:SetFrameLevel(browse:GetFrameLevel() + 10)

    local x = 0
    for _, role in ipairs(ROLES) do
        x = AddIcon(x, db.roles, role.key, role.name, role.atlas)
    end
    x = x + 10
    for _, class in ipairs(CLASS_SORT_ORDER) do
        x = AddIcon(x, db.classes, class, LOCALIZED_CLASS_NAMES_MALE[class] or class,
            "groupfinder-icon-class-" .. class:lower())
    end
    x = x + 8

    groupsCheck = CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate")
    groupsCheck:SetSize(20, 20)
    groupsCheck:SetPoint("LEFT", x, 0)
    local label = groupsCheck:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    label:SetPoint("LEFT", groupsCheck, "RIGHT", 0, 0)
    label:SetText("Groups")
    groupsCheck:SetHitRectInsets(0, -label:GetStringWidth(), 0, 0)
    groupsCheck:SetScript("OnClick", function(self)
        db.hideGroups = not self:GetChecked()
        FiltersChanged()
    end)
    groupsCheck:SetScript("OnEnter", function(self)
        ShowTooltip(self, "Show groups", "Role and class filters only apply to players listed on their own. Untick to hide groups.")
    end)
    groupsCheck:SetScript("OnLeave", GameTooltip_Hide)

    clearButton = CreateFrame("Button", nil, bar)
    clearButton:SetSize(14, 14)
    clearButton:SetPoint("RIGHT")
    clearButton:SetNormalAtlas("common-search-clearbutton")
    clearButton:SetScript("OnClick", function()
        wipe(db.roles)
        wipe(db.classes)
        db.hideGroups = false
        GameTooltip:Hide()
        FiltersChanged()
    end)
    clearButton:SetScript("OnEnter", function(self)
        ShowTooltip(self, "Clear filters", "Show every result again.")
    end)
    clearButton:SetScript("OnLeave", GameTooltip_Hide)

    countText = bar:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    countText:SetPoint("RIGHT", clearButton, "LEFT", -4, 0)

    -- Shown over the word "Paused": explains it, and waits for the game to
    -- stop hiding listings. The timer lets the game finish first.
    pausedArea = CreateFrame("Frame", nil, bar)
    pausedArea:SetAllPoints(countText)
    pausedArea:EnableMouse(true)
    pausedArea:Hide()
    pausedArea:SetScript("OnEnter", function(self)
        ShowTooltip(self, "Filters paused", PAUSED_TEXT)
    end)
    pausedArea:SetScript("OnLeave", GameTooltip_Hide)
    pausedArea:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    pausedArea:SetScript("OnEvent", function(self, _, _, state)
        if state ~= Enum.AddOnRestrictionState.Inactive then return end
        C_Timer.After(0, function()
            if self:IsVisible() then Refresh(true) end
        end)
    end)

    emptyText = bar:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("TOP", bar, "BOTTOM", 0, -40)
    emptyText:SetText("No listings match your filters.")
    emptyText:Hide()
end

-------------------------------------------------------------------------------
--  Startup
-------------------------------------------------------------------------------
-- EllesmereUI's Group Finder, when turned on, covers this window with a list of
-- its own that these filters cannot reach.
local function IsReplacedByEllesmere()
    local modules = EllesmereUI and EllesmereUI._ModuleNS
    local groupFinder = modules and modules.EllesmereUIGroupFinder
    return groupFinder and groupFinder.Enabled and groupFinder.Enabled() or false
end

local function Setup()
    browse = LFGBrowseFrame
    if not browse or IsReplacedByEllesmere() then return end
    CreateBar()
    PaintBar()
    hooksecurefunc(browse, "UpdateResults", function() Refresh(false) end)
end

EventUtil.ContinueOnAddOnLoaded(ADDON_NAME, function()
    LFGFiltersDB = LFGFiltersDB or {}
    db = LFGFiltersDB
    db.roles = db.roles or {}
    db.classes = db.classes or {}
    db.hideGroups = db.hideGroups or false
    -- Blizzard loads the window the first time it is needed.
    EventUtil.ContinueOnAddOnLoaded("Blizzard_GroupFinder_VanillaStyle", Setup)
end)
