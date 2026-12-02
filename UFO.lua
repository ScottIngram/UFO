-- UFO.lua
-- addon lifecycle methods, coordination between submodules, etc.

-------------------------------------------------------------------------------
-- Module Loading
-------------------------------------------------------------------------------

---@class Ufo -- IntelliJ-EmmyLua annotation
---@field myTitle string Ufo.toc Title
---@field iconTexture string Ufo.toc IconTexture
---@field thatWasMeThatDidThatMacro boolean flag used to stop event handler responses to UFO actions related to macros
---@field droppedPlaceholderOntoActionBar boolean flag used to stop event handler responses to UFO actions related to drag and drop
---@field pickedUpBtn ButtonDef data for the UFO button on the mouse cursor
---@field germLock Event flag to lock out any simultaneous germ events
---@field hasShitCalmedTheFuckDown boolean all the loading sequences and initialization chaos is done and the Bliz APIs will provide reliable info (HA!)

---@type Ufo
local ADDON_NAME, Ufo = ...
Ufo.Wormhole() -- Lua voodoo magic that replaces the current Global namespace with the Ufo object
ufoType = "UFO_CORE"

Zebug.devMode = false

zebug = Zebug:new(Z_VOLUME_GLOBAL_OVERRIDE or Zebug.INFO) -- will be used by everyone in the Wormhole unless they override
local zebug = Zebug:new(Z_VOLUME_GLOBAL_OVERRIDE or Zebug.TRACE)

time = GetTimePreciseSec -- fuck whole second bullshit

-- Purely to satisfy my IDE
DB = Ufo.DB
L10N = Ufo.L10N
Zebug = Ufo.Zebug
Event = Ufo.Event

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------

local isUfoInitialized = false
local eventChaosPreviousCheckMoment = time()
local eventChaosDurationTolerance = 0.5

-------------------------------------------------------------------------------
-- Util funcs
-------------------------------------------------------------------------------

function isEventChaosChilledOut()
    print (string.format("%.4f <- time :-)", time()))
    local elapsed = time() - eventChaosPreviousCheckMoment
    eventChaosPreviousCheckMoment = time()
    return elapsed > eventChaosDurationTolerance
end

function calmTheFuckDown()
    Ufo.hasShitCalmedTheFuckDown = false
    C_Timer.After(1, function() Ufo.hasShitCalmedTheFuckDown = true end)
end

function forEveryButtonOnEveryFlyout(callback)
    ---@param flyoutDef FlyoutDef
    FlyoutDefsDb:forEachFlyoutDef(
            function(flyoutDef)
                zebug.trace:setMethodName("forEveryButtonOnEveryFlyout"):line(20, "flyout ID",flyoutDef.id)
                flyoutDef:forEachBtn(callback)
            end
    )
end

-------------------------------------------------------------------------------
-- Event Handlers
-------------------------------------------------------------------------------

local EventHandlers = { }

function EventHandlers:PLAYER_ENTERING_WORLD(eName, n, isInitialLogin, isReloadingUi)
    DB:initialize() -- wire up the DB immediately before Zebug starts asking

    zebug.info:mSkull():name("handler"):newEvent(Ufo, eName, n):run(function(event)
        initalizeAddonStuff(event)
    end)
end

local ASSISTED_COMBAT = "assistedcombat"
-- respond to the user dragging and dropping UFO proxies onto action bars.
-- We don't care about any other action bar events.
-- Germ:handleReceiveDrag() handles: spells/items/etc/UFOs onto UFOs already on the action bars
function EventHandlers:ACTIONBAR_SLOT_CHANGED(eName, n, btnSlotIndex)
    if not Ufo.hasShitCalmedTheFuckDown then return end

    -- ignore all Single Button Assist SPAM.  bugfix #72
    local _, _, subType = GetActionInfo(btnSlotIndex)
    if subType == ASSISTED_COMBAT then
        -- zebug.warn:event(eName):name("handler"):print("ignoring ASSISTED_COMBAT")
        return Throttler.RUN_IMMEDIATELY
    end

    if Ufo.germLock then
        local btnInSlot = BlizActionBarButtonHelper:get(btnSlotIndex, eName)
        zebug.info:event(Ufo.germLock):name("handler"):print("LOCKED - ignoring", eName, "caused by",btnInSlot)
        return
    end

    zebug.info:mSquare():name("handler"):newEvent(Ufo, eName, n):run(function(event)
        Ufo.germLock = event
        GermCommander:addOrRemoveSomeUfoDueToAnActionBarSlotChangedEvent(btnSlotIndex, event)
        Ufo.germLock = nil
    end, "btnSlotIndex", btnSlotIndex)
end

EventHandlers.ACTIONBAR_SLOT_CHANGED = Throttler:throttleAndNoQueue(0.125, "Ufo:ACTIONBAR_SLOT_CHANGED", EventHandlers.ACTIONBAR_SLOT_CHANGED)

function EventHandlers:ACTIVE_TALENT_GROUP_CHANGED(eName, n, unreliableSpecId)
    if not Ufo.hasShitCalmedTheFuckDown then return end

    zebug.info:mCircle():name("handler"):newEvent(Ufo, eName, n):run(function(event)
        local hasChanged = not Spec:hasCurrentSpecBeenApplied()
        zebug.info:name("handler"):event(event):print("An event reports a spec change.  Provided specId", unreliableSpecId, "previously applied spec was",Spec:getAppliedSpec(), "spec is now", Spec:getSpecId(), "hasChanged",hasChanged)
        if hasChanged then
            zebug.info:name("handler"):event(event):print("Applying...")
            GermCommander:changeSpec(event)
        else
            zebug.info:name("handler"):event(event):print("Erroneous or duplicate event.  Ignoring.  KTHXBAI!")
        end
    end)

    Spec:flagCurrentSpecAsHasBeenApplied()
end

function EventHandlers:SPELLS_CHANGED(eventName, n)
    -- this event fires when (according to wowpedia):
    -- spells in the spellbook change in any way.
    -- Can be trivial (e.g.: icon changes only),
    -- or substantial (e.g.: learning or unlearning spells/skills).
    -- Huh, maybe instead I should use LEARNED_SPELL_IN_TAB, UPDATE_SHAPESHIFT_FORM, PET_BAR_UPDATE, maybe talent related... oh ffs, nvm.
    if not Ufo.hasShitCalmedTheFuckDown then return end
    zebug.info:mCircle():name("handler"):newEvent(Ufo, eventName, n):run(function(event)
        GermCommander:notifyAllGermsWithSpellsThatKnownSpellsChanged(event)
    end)
end

-- sometimes SPELLS_CHANGED fires off only once.  Sometimes multiple times.
-- Sometimes before the API accurately reports if the (un)learned spell is actually (un)known.
-- So, yet again, fuck you very, VERY hard, Bliz.
-- Can't risk ignoring / throttling the spam of events.
EventHandlers.SPELLS_CHANGED = Throttler:throttle(1.5, "Ufo:SPELLS_CHANGED", EventHandlers.SPELLS_CHANGED)

--[[
function EventHandlers:EDIT_MODE_LAYOUTS_UPDATED(eName, n, layoutInfo, reconcileLayouts)
    zebug.info:mCircle():name("handler"):newEvent(Ufo, eName, n):run(function(event)
        --GermCommander:changeSpec(event)
        zebug:dumpy("layoutInfo",layoutInfo)
    end)
end
]]

-- TODO when action bars change direction update their UFOs to match.
EventRegistry:RegisterCallback("EditMode.Exit", function()
    zebug.info:mark(Mark.INFO):name("handler"):newEvent(Ufo, "EditMode.Exit"):run(function(event)
    end)
end, "UFO")


function EventHandlers:UPDATE_MACROS(eName, n)
    if not Ufo.hasShitCalmedTheFuckDown then return end

    zebug.info:mCircle():name("handler"):newEvent(Ufo, eName, n):run(function(event)
        UfoProxy:syncMyId()

        if Ufo.thatWasMeThatDidThatMacro then
            -- the event was caused by an action of this addon and as such we shall ignore it
            zebug.trace:newEvent(Ufo, eName, n):name("handler"):print("ignoring internally triggered event that was caused by", Ufo.thatWasMeThatDidThatMacro)
            Ufo.thatWasMeThatDidThatMacro = nil
            return
        else
            MacroShitShow:analyzeMacroUpdate(event)
        end
    end)
end

function EventHandlers:BAG_UPDATE_DELAYED(eName, n, id)
    if not Ufo.hasShitCalmedTheFuckDown then return end
    -- only care about events that affect the player
    zebug.info:mDiamond():name("handler"):newEvent(Ufo, eName, n):run(function(event)
        zebug.info:owner(event):print("goodies come, goodies go.")
        GermCommander:notifyAllGermsWithItemsThatInventoryChanged(event)
    end)
end

-- an absolute shitstorm of UNIT_INVENTORY_CHANGED and BAG_UPDATE vomit happens during the loading screen, so throttle this motherfucker
-- and then in 06/02/2025 I worked on this bug:
-- bugfix #39: GetItemCount is unreliable feculence during BAG_UPDATE. compensate for Bliz API bullshit.
-- and as a result I tried using UNIT_INVENTORY_CHANGED instead, which was a mistake.  Let's go with BAG_UPDATE_DELAYED which I only just learned about
--EventHandlers.BAG_UPDATE = Throttler:throttleAndNoQueue(1, "Ufo:BAG_UPDATE", EventHandlers.BAG_UPDATE_DELAYED)

--[[
function EventHandlers:UPDATE_VEHICLE_ACTIONBAR(eName, n)
    if not Ufo.hasShitCalmedTheFuckDown then return end
    --if isInCombatLockdownQuiet("Ignoring event UPDATE_VEHICLE_ACTIONBAR because it") then return end
    local event = Event:new("Ufo", eName, n)
    zebug.info:mSquare():name(eName):newEvent(Ufo, eName, n):run(function(event)
        GermCommander:handleEventPetChanged(event)
    end)
end
]]

function EventHandlers:UPDATE_BINDINGS(eName, n)
    if not Ufo.hasShitCalmedTheFuckDown then return end
    zebug.trace:newEvent(Ufo, eName, n):print("bound!")
    --if isInCombatLockdownQuiet("Ignoring event UPDATE_BINDINGS because it") then return end
    --GermCommander:updateAll()
end

function EventHandlers:PLAYER_LOGIN(eName, n)
    zebug.trace:mMoon():newEvent(Ufo, eName, n):print("Welcome!")
end

---@param eName string "CURSOR_CHANGED"
---@param eCount number how many CURSOR_CHANGED events have happened
---@param newCursorType number see Enum.UICursorType
---@param oldCursorType number see Enum.UICursorType
---@param oldCursorVirtualID any who the fuck knows
function EventHandlers:CURSOR_CHANGED(eName, eCount, isCursorEmpty, newCursorType, oldCursorType, oldCursorVirtualID)
    --print("EventHandlers:CURSOR_CHANGED... isCursorEmpty",isCursorEmpty, "eName", eName, "eventCounter", eCount, "newCursorType",newCursorType, "oldCursorType",oldCursorType, "oldCursorVirtualID",oldCursorVirtualID )
    eCount = eCount or "NO-EVENT-COUNTER"

--[[
    if not isCursorEmpty then
        local e = Event:new(self, eName, eCount, zebug.INFO)
        local b = ButtonDef:getFromCursor(e)
        zebug.warn:event(e):owner(b):print("isUsable",b:isUsable(e))
    end
]]

    zebug.trace
        :name("handler")
        :newEvent(Ufo, eName, eCount)
        :run(function(event)
            GermCommander:forEachActiveGerm(Germ.maybeRegisterForClicksDependingOnCursorIsEmpty, event)
            Cursor:clearCache(event)
            UfoProxy:delayedAsyncDeleteProxyIfNotOnCursor(event)
            --Placeholder:doNotLetUserDragMe(event) -- this is more trouble than it's worth.
        end)
end

local spellNames = {}

function EventHandlers:SPELL_UPDATE_COOLDOWN(eName, n, spellId, baseSpellID, category, startRecoveryCategory)
    if not Ufo.hasShitCalmedTheFuckDown then return end
    local name = "UnKnOwN"
    if spellId then
        if not spellNames[spellId] then
            local spellInfo = C_Spell.GetSpellInfo(spellId)
            if spellInfo and spellInfo.name then
                spellNames[spellId] = spellInfo.name
            end
        end
        name = spellNames[spellId]
    end

    zebug.info:mark(Mark.DPS):name("SPELL_UPDATE_COOLDOWN"):newEvent(Ufo, eName, n):run(function(event)
        zebug.info:name("SPELL_UPDATE_COOLDOWN"):event(event):print("spellID", spellId, "spell name", name)
        GermCommander:forEachActiveGermWithSpells(Germ.render, event)
    end, name)
end

EventHandlers.SPELL_UPDATE_COOLDOWN = Throttler:throttleAndNoQueue(0.1, "Ufo:SPELL_UPDATE_COOLDOWN", EventHandlers.SPELL_UPDATE_COOLDOWN)
EventHandlers.SPELL_UPDATE_USABLE = EventHandlers.SPELL_UPDATE_COOLDOWN
EventHandlers.SPELL_UPDATE_CHARGES = EventHandlers.SPELL_UPDATE_COOLDOWN

-------------------------------------------------------------------------------
-- Event related methods - TODO: use these?
-------------------------------------------------------------------------------

-- support dynamically (de)activating DEBUG output in real time for individual events
Ufo.getDebugVolumeForEventName = UfoMixIn.getDebugVolumeForEventName

function Ufo:setEventVolume(eventName, volume)
    Config.opts.devTool.eventVolume[eventName] = volume or nil
end

-- set a semaphore so other code can decide to respond to the resulting UPDATE_MACROS event
-- TODO: if set during a Zebug:runEvent() AND the provided event arg is the same one being used by runEvent() then it will auto-erase it at the end of runEvent() ... todo: move to Zebug?
function Ufo:setEventSemaphore(semaphoreName, event)
    self.semaphores = self.semaphores or {}
    self.semaphores[semaphoreName] = event
end

function Ufo:isThereAnEventSemaphore(semaphoreName)
    if not self.semaphores then return end
    return self.semaphores[semaphoreName]
end

function Ufo:setEventSemaphore(semaphoreName, event)
    if not self.semaphores then return end
    self.semaphores[semaphoreName] = event
end

-------------------------------------------------------------------------------
-- Handlers for ADDON_LOADED of Other Addons
-------------------------------------------------------------------------------

local HandlersForAddonLoadedEvents = {}

function HandlersForAddonLoadedEvents:Blizzard_PlayerSpells(name)
    --v11 Bliz moved the spell book into its own internal, load-on-demand addon
    zebug.trace:name("listener"):print("Heard addon load: Blizzard_PlayerSpells")
    Catalog:createToggleButton(Bliz.PlayerSpellsFrame)
end

function HandlersForAddonLoadedEvents:Blizzard_Collections(name)
    zebug.trace:name("listener"):print("Heard addon load: Blizzard_Collections")
    Catalog:createToggleButton(Bliz.CollectionsJournal)
end

function HandlersForAddonLoadedEvents:Blizzard_MacroUI(name)
    zebug.trace:name("listener"):print("Heard addon load: Blizzard_MacroUI")
    Catalog:createToggleButton(Bliz.MacroFrame)
    MacroShitShow:init()
end

local n = 0

function HandlersForAddonLoadedEvents:Blizzard_ProfessionsBook()
    zebug.trace:name("listener"):print("Heard addon load: Blizzard_ProfessionsBook")
    local frame = Bliz.ProfessionsBookFrame or Bliz.ProfessionsFrame
    if frame then
        Catalog:createToggleButton(frame)
        if n > 0 then
            zebug.warn:name("listener"):print("That's better.  Now I can put a [UFO] button on it.  KTHXBAI!")
        end
    else
        n = (n or 0) + 1
        zebug.warn:name("listener"):print("Heard addon load: Blizzard_ProfessionsBook... but they haven't actually initialized ProfessionsFrame yet.  Let's try that again, shall we? (SMFH)", n)
        C_Timer.After(1, HandlersForAddonLoadedEvents.Blizzard_ProfessionsBook)
    end
end

function HandlersForAddonLoadedEvents:UFO(name)
    zebug.trace:name("listener"):print("Heard addon load", name)
end

-------------------------------------------------------------------------------
-- Debugger tools
-------------------------------------------------------------------------------

function dumpIfUnderMousePointer()
    Zebug.devMode = true
    XML_UI.UFO_DUM_DUM:safelySetSecEnvAttribute("DO_DEBUG", Zebug.devMode)
    local didOutput
    zebug.warn:mark(Mark.QUEST):newEvent(Ufo,"debug"):run(function(event)
        local foci  = GetMouseFoci()
        for i, frame in ipairs(foci) do
            if UfoMixIn:isA(frame) then
                didOutput = true
                local name = frame:GetName()
                zebug.warn:event(event):name("debug"):owner(frame):print("the mouse is pointing at",name)
                if frame.printDebugDetails then frame:printDebugDetails(event) end
            end
        end

        if not didOutput then
            zebug.warn:event(event):print("Point at a UFO first then issue this command.  Dev Mode now disabled.")
            Zebug.devMode = false
            XML_UI.UFO_DUM_DUM:safelySetSecEnvAttribute("DO_DEBUG", Zebug.devMode)
        end

        Config:redrawIfOpen()
    end)
end

-------------------------------------------------------------------------------
-- Config for Slash Commands aka "/ufo"
-------------------------------------------------------------------------------

local slashFuncs = {
    [L10N.SLASH_CMD_CONFIG] = {
        desc = L10N.SLASH_DESC_CONFIG,
        fnc = Config.toggle,
    },
    [L10N.SLASH_CMD_OPEN] = {
        desc = L10N.SLASH_DESC_OPEN,
        fnc = Catalog.open,
    },
    [L10N.SLASH_CMD_SNAPSHOT_SAVE] = {
        desc = L10N.SLASH_DESC_SNAPSHOT_SAVE,
        fnc = DB.snapshotSave,
    },
    [L10N.SLASH_CMD_SNAPSHOT_LOAD] = {
        desc = L10N.SLASH_DESC_SNAPSHOT_LOAD,
        fnc = DB.snapshotLoad,
    },
    debug = {
        desc = "examine the UFO under the mouse pointer",
        fnc = dumpIfUnderMousePointer,
    },
}

-------------------------------------------------------------------------------
-- Addon Lifecycle
-------------------------------------------------------------------------------

-- called by PLAYER_ENTERING_WORLD
function initalizeAddonStuff(event)
    if isUfoInitialized then return end

    Ufo.myTitle = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Title")
    Ufo.iconTexture = C_AddOns.GetAddOnMetadata(ADDON_NAME, "IconTexture")
    Ufo.version = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")
    Ufo.versionMsg = L10N.VERSION .. ": " .. Ufo.version

    Config:migrateToCurrentVersion()

    SecEnv:loadConfigOptions()
    XML_UI.UFO_DUM_DUM:safelySetSecEnvAttribute("DO_DEBUG", Zebug.devMode)

    MacroShitShow:init()
    UfoProxy:init()
    ThirdPartyAddonSupport:detectSupportedAddons()
    registerSlashCmd("ufo", slashFuncs)
    Catalog:definePopupDialogWindow()
    ButtonDef:registerToolTipRecorder()

    -- check to see if the usually on-demand Bliz windows have already been loaded (by some other addon)
    Catalog:createToggleButtonIfWeCan(Bliz.SpellBookFrame) -- support WoW v10
    Catalog:createToggleButtonIfWeCan(Bliz.PlayerSpellsFrame)
    Catalog:createToggleButtonIfWeCan(Bliz.CollectionsJournal)
    Catalog:createToggleButtonIfWeCan(Bliz.MacroFrame)
    Catalog:createToggleButtonIfWeCan(Bliz.ProfessionsBookFrame)

    IconPicker:init()

    GermCommander:initializeAllSlots(event)

    -- manually track spell casts and calculate their cooldowns to avoid relying on Bliz's bitchy sEcReT bullshit during combat
    forEveryButtonOnEveryFlyout(SpellCd.registerBtnDefIfSpell)
    SpellCd:startListeningForEvents()

    Config:bulkRegisterEventHandlersForDebugger(EventHandlers)
    ButtonOnFlyoutMenu:registerMyEventsForDebugger()
    Germ:registerMyEventsForDebugger()
    Config:initializeOptionsMenu()

    msgUserOrNot(L10N.LOADED, Ufo.versionMsg)

    -- flags to wait out the chaos happening when the UI first loads / reloads.
    isUfoInitialized = true
    calmTheFuckDown()
end

-------------------------------------------------------------------------------
-- OK, Go for it!
-------------------------------------------------------------------------------

BlizGlobalEventsListener:register(Ufo, EventHandlers, HandlersForAddonLoadedEvents)
