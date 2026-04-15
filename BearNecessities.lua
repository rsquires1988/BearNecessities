-- =============================================================
-- Bear Necessities
-- A small bundle of druid (and form-class) quality-of-life features:
--   1. Flight path cancel-form button (formerly Shed Before Boarding)
--   2. Safe flight form cancel via keybind (mana-checked)
--   3. Pre-combat relic auto-restore
-- =============================================================

local addonName = "BearNecessities"

-- This addon is druid-only. We still gate at PLAYER_LOGIN so that if it
-- somehow loads on a non-druid character it just bows out cleanly.
local _, playerClass = UnitClass("player")
local function IsDruid()
    return playerClass == "DRUID"
end

-- Bindings.xml provides the display label via this global. The binding
-- name contains a space, so we have to use _G[] syntax instead of a
-- plain global assignment.
BINDING_HEADER_BN = "Bear Necessities"
_G["BINDING_NAME_CLICK BNFlyButton:LeftButton"] = "Cancel Flight Form (safe)"

-- Print helper
local function bnPrint(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff9cd6de" .. addonName .. "|r " .. msg)
end


-- =============================================================
-- FEATURE 1: Flight path cancel-form button
-- (Originally Shed Before Boarding)
-- =============================================================

local flightPathFrame = CreateFrame("Frame", addonName .. "FlightPathFrame")

-- Druid forms that block flight path usage
local formSpellNames = {
    ["Bear Form"] = true,
    ["Dire Bear Form"] = true,
    ["Aquatic Form"] = true,
    ["Cat Form"] = true,
    ["Travel Form"] = true,
    ["Moonkin Form"] = true,
    ["Tree of Life"] = true,
    ["Flight Form"] = true,
    ["Swift Flight Form"] = true,
}

-- Fallback index-to-spell mapping used only if GetShapeshiftFormInfo fails.
-- Druid form indices are dynamic across talent configurations; the dynamic
-- spellID lookup via GetShapeshiftFormInfo is the primary path.
local druidFormIndexToSpell = {
    [1] = "Bear Form",
    [2] = "Aquatic Form",
    [3] = "Cat Form",
    [4] = "Travel Form",
    [5] = "Moonkin Form",
    [6] = "Flight Form",
}

-- Dark overlay that greys out the taxi map while a form is active
local fpOverlay = CreateFrame("Frame", addonName .. "Overlay", UIParent)
fpOverlay:Hide()
fpOverlay.texture = fpOverlay:CreateTexture(nil, "OVERLAY")
fpOverlay.texture:SetAllPoints()
fpOverlay.texture:SetColorTexture(0, 0, 0, 0.7)

fpOverlay.waitingText = fpOverlay:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
fpOverlay.waitingText:SetPoint("CENTER", fpOverlay, "CENTER", 0, 0)
fpOverlay.waitingText:SetText("Waiting for GCD...")
fpOverlay.waitingText:Hide()

-- Secure cancel-form button shown over the taxi map
local fpCancelButton = CreateFrame(
    "Button",
    addonName .. "CancelButton",
    UIParent,
    "SecureActionButtonTemplate,UIPanelButtonTemplate"
)
fpCancelButton:SetSize(140, 32)
fpCancelButton:SetText("Cancel Form")
fpCancelButton:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
fpCancelButton:Hide()

local fpWaitingForFormDrop = false
local fpPendingUpdate = false

local function fpGetCurrentFormIndex()
    local idx = GetShapeshiftForm()
    if not idx or idx == 0 then return nil end
    return idx
end

local function fpIsInForm()
    return fpGetCurrentFormIndex() ~= nil
end

local function fpGetFormSpellName()
    local formIndex = fpGetCurrentFormIndex()
    if not formIndex then return nil end

    -- Primary: dynamic resolution via GetShapeshiftFormInfo -> spellID -> name
    local _, _, _, spellID = GetShapeshiftFormInfo(formIndex)
    if spellID then
        local spellName = GetSpellInfo(spellID)
        if spellName and formSpellNames[spellName] then
            return spellName
        end
    end

    -- Fallback: static druid table
    if druidFormIndexToSpell[formIndex] then
        return druidFormIndexToSpell[formIndex]
    end

    bnPrint("Unknown form index " .. formIndex
        .. " (spellID: " .. tostring(spellID) .. ") - please report.")
    return nil
end

local function fpUpdateButtonVisibility(waitForGCD)
    -- If we just clicked, wait for the form to actually drop before re-evaluating
    if fpWaitingForFormDrop then
        if not fpIsInForm() then
            fpWaitingForFormDrop = false
        else
            return
        end
    end

    if fpPendingUpdate then return end

    if TaxiFrame and TaxiFrame:IsShown() and fpGetCurrentFormIndex() and not InCombatLockdown() then
        fpPendingUpdate = true

        local spellName = fpGetFormSpellName()

        -- Clear any prior secure attributes
        fpCancelButton:SetAttribute("type", nil)
        fpCancelButton:SetAttribute("spell", nil)
        fpCancelButton:SetAttribute("macrotext", nil)

        if spellName then
            -- Re-casting the same form spell toggles it off
            fpCancelButton:SetAttribute("type", "spell")
            fpCancelButton:SetAttribute("spell", spellName)
        else
            fpPendingUpdate = false
            return
        end

        -- Anchor overlay to the actual taxi map texture if present
        local mapFrame = TaxiRouteMap or TaxiFrame
        fpOverlay:SetParent(mapFrame)
        fpOverlay:SetAllPoints(mapFrame)
        fpOverlay:SetFrameStrata("TOOLTIP")
        fpOverlay:Show()

        fpCancelButton:ClearAllPoints()
        fpCancelButton:SetPoint("CENTER", mapFrame, "CENTER", 0, 0)
        fpCancelButton:SetFrameStrata("TOOLTIP")
        fpCancelButton:SetFrameLevel(fpOverlay:GetFrameLevel() + 10)

        if waitForGCD then
            fpOverlay.waitingText:Show()
            C_Timer.After(1.5, function()
                fpPendingUpdate = false
                if TaxiFrame and TaxiFrame:IsShown() and fpIsInForm() and not InCombatLockdown() then
                    fpOverlay.waitingText:Hide()
                    fpCancelButton:Show()
                else
                    if not InCombatLockdown() then
                        fpOverlay.waitingText:Hide()
                        fpOverlay:Hide()
                        fpCancelButton:Hide()
                    end
                end
            end)
        else
            fpPendingUpdate = false
            fpCancelButton:Show()
        end
    else
        fpPendingUpdate = false
        if not InCombatLockdown() then
            fpOverlay.waitingText:Hide()
            fpOverlay:Hide()
            fpCancelButton:Hide()
        end
    end
end

fpCancelButton:HookScript("PostClick", function()
    if not InCombatLockdown() then
        fpWaitingForFormDrop = true
        C_Timer.After(0.1, function()
            fpOverlay.waitingText:Hide()
            fpOverlay:Hide()
            fpCancelButton:Hide()
        end)
    end
end)


-- =============================================================
-- FEATURE 2: Safe flight form cancel via keybind
-- =============================================================
--
-- A hidden secure button bound directly via Bindings.xml using the
-- "CLICK BNFlyButton:LeftButton" binding name. PreClick mana-checks
-- before allowing /cancelform, so you don't accidentally drop flight
-- form mid-air with no mana to recover.

local bnFlyButton = CreateFrame(
    "Button",
    "BNFlyButton",
    UIParent,
    "ActionButtonTemplate,SecureActionButtonTemplate"
)
bnFlyButton:Hide()
bnFlyButton:RegisterForClicks("AnyDown")
bnFlyButton:SetAttribute("pressAndHoldAction", "1")
bnFlyButton:SetAttribute("type1", "macro")
bnFlyButton:SetAttribute("macrotext1", "/cancelform")

bnFlyButton:SetScript("PreClick", function(self)
    -- Default: allow cancel
    self:SetAttribute("macrotext1", "/cancelform")

    -- If we're not airborne, no mana check needed
    if not IsFlying() then
        return
    end

    -- Mana check: Cat Form (spell ID 768) is the cheapest shift target
    local manaCost = 0
    if GetSpellPowerCost then
        local costTable = GetSpellPowerCost(768)
        if costTable then
            for _, entry in ipairs(costTable) do
                if entry.type == 0 then  -- Enum.PowerType.Mana
                    manaCost = entry.cost
                    break
                end
            end
        end
    end
    if manaCost == 0 then manaCost = 580 end  -- safe fallback

    if UnitPower("player", 0) < manaCost then
        self:SetAttribute("macrotext1", "")
        bnPrint("Not enough mana to shift! Staying in flight form.")
        return
    end
end)


-- =============================================================
-- FEATURE 3: Pre-combat relic auto-restore
-- =============================================================
--
-- On combat start, snapshot whatever's in the ranged slot (slot 18 -- where
-- druid relics live in TBC). On combat end, restore it if it changed during
-- the fight. This pairs perfectly with [mod:alt] relic swap macros: you can
-- swap freely mid-combat and your "main" relic comes back automatically when
-- the fight ends.

local bnPreCombatRelic = nil

local function bnCurrentRelicName()
    local link = GetInventoryItemLink("player", 18)
    if not link then return nil end
    return link:match("%[(.-)%]")
end

local function bnOnCombatStart()
    bnPreCombatRelic = bnCurrentRelicName()
end

local function bnOnCombatEnd()
    if not bnPreCombatRelic then return end
    local current = bnCurrentRelicName()
    if current ~= bnPreCombatRelic then
        EquipItemByName(bnPreCombatRelic)
    end
    bnPreCombatRelic = nil
end


-- =============================================================
-- Event dispatcher
-- =============================================================

local mainFrame = CreateFrame("Frame", addonName .. "MainFrame")
mainFrame:RegisterEvent("PLAYER_LOGIN")
mainFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
mainFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
mainFrame:RegisterEvent("TAXIMAP_OPENED")
mainFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")

mainFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        -- Non-druids don't need any of this; bow out cleanly.
        if not IsDruid() then
            self:UnregisterAllEvents()
            return
        end

        -- Hook TaxiFrame OnHide for the flight path button feature
        if TaxiFrame then
            TaxiFrame:HookScript("OnHide", function()
                fpWaitingForFormDrop = false
                fpPendingUpdate = false
                if not InCombatLockdown() then
                    fpOverlay.waitingText:Hide()
                    fpOverlay:Hide()
                    fpCancelButton:Hide()
                end
            end)
        end

        bnPrint("loaded")

    elseif event == "PLAYER_REGEN_DISABLED" then
        bnOnCombatStart()

    elseif event == "PLAYER_REGEN_ENABLED" then
        bnOnCombatEnd()

    elseif event == "TAXIMAP_OPENED" then
        -- Opening map while already in form: no GCD wait needed
        fpUpdateButtonVisibility(false)

    elseif event == "UPDATE_SHAPESHIFT_FORM" then
        if TaxiFrame and TaxiFrame:IsShown() then
            if not fpIsInForm() then
                -- Player dropped form -- hide UI
                fpWaitingForFormDrop = false
                fpPendingUpdate = false
                if not InCombatLockdown() then
                    fpOverlay.waitingText:Hide()
                    fpOverlay:Hide()
                    fpCancelButton:Hide()
                end
            elseif not fpCancelButton:IsShown() and not fpPendingUpdate then
                -- Shifted into a form while map is open -- wait for GCD
                fpUpdateButtonVisibility(true)
            end
        end
    end
end)
