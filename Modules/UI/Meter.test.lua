dofile("setupTests.lua")

describe("Meter", function()
    local ns, frame

    local function visibleRows()
        return WowMock.FindAll(function(f)
            return f._parent == frame and f._kind == "StatusBar" and f._shown
        end)
    end

    local function rowTexts(row)
        local texts = {}
        for _, f in ipairs(WowMock.frames) do
            if f._parent == row and f._kind == "FontString" then texts[#texts + 1] = f._text end
        end
        return texts -- the percentage was created before the name
    end

    -- the line under the title bar: the mob's name, or what is going on when there is no list
    local function messageText() return frame.header._text end

    local function setup()
        WowMock.group = { size = 3 }
        WowMock.AddUnit("player", "Me", "MAGE", "DAMAGER")
        WowMock.AddUnit("party1", "Tank", "WARRIOR", "TANK")
        WowMock.AddUnit("party2", "Healer", "PRIEST", "HEALER")
    end

    local function target()
        WowMock.AddUnit("target", "Boss", "WARRIOR", nil, { hostile = true })
        WowMock.threat.player = { false, 1, 85, 70, 5000 }
        WowMock.threat.party1 = { true, 3, 100, 100, 6000 }
        WowMock.threat.party2 = { false, 0, 20, 15, 1000 }
    end

    before_each(function()
        dofile("test/WowApiMock.lua") -- some tests remove API functions: start from a complete game
        WowMock.Reset()
        ns = LoadAddon()
    end)

    local function start(charDB)
        setup()
        StartAddon(ns, nil, charDB or { locked = true })
        frame = _G.AggreaoMeterFrame
    end

    it("is created on entering; with nothing going on it says so, with no made-up players", function()
        start()
        assert.is_not_nil(frame)
        assert.is_true(frame:IsShown())
        assert.are.equal(0, #visibleRows())
        assert.are.equal("Not in combat", messageText())
    end)

    it("in combat it says what is missing: a target, or aggro data", function()
        start()
        WowMock.inCombat = true
        FireEvent("PLAYER_REGEN_DISABLED")
        ns.Meter_Update()
        assert.are.equal("No target", messageText())
        WowMock.AddUnit("target", "Boss", "WARRIOR", nil, { hostile = true })
        ns.Meter_Update()
        assert.are.equal("No aggro data", messageText())
    end)

    it("with a list, that line is the mob's name", function()
        start()
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal("Boss", messageText())
    end)

    it("your own bar says Me, not your name; the others keep theirs", function()
        start()
        WowMock.AddUnit("player", "Lechuck", "MAGE", "DAMAGER")
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        local names = {}
        for i, row in ipairs(visibleRows()) do names[i] = row.name._text end
        assert.are.same({ "Tank", "Me", "Healer" }, names)
    end)

    describe("title bar", function()
        it("has the addon's name as title, a padlock and a close button", function()
            start()
            assert.are.equal("Aggreao!!", frame.barText._text)
            assert.is_not_nil(frame.lock)
            assert.is_not_nil(frame.close)
        end)

        it("the padlock locks and unlocks, changing its picture and the setting", function()
            start({})
            assert.are.same({ "Interface\\Buttons\\LockButton-Unlocked-Up" }, frame.lock._set.SetNormalTexture)
            frame.lock:Click()
            assert.is_true(ns.char.locked)
            assert.are.same({ "Interface\\Buttons\\LockButton-Locked-Up" }, frame.lock._set.SetNormalTexture)
            frame.lock:Click()
            assert.is_false(ns.char.locked)
            assert.are.same({ "Interface\\Buttons\\LockButton-Unlocked-Up" }, frame.lock._set.SetNormalTexture)
        end)

        it("/aggreao lock changes the padlock too", function()
            start({})
            SlashCmdList.AGGREAO("lock")
            assert.are.same({ "Interface\\Buttons\\LockButton-Locked-Up" }, frame.lock._set.SetNormalTexture)
        end)

        it("the padlock keeps the preferences checkbox in sync", function()
            start({})
            ns.Prefs_Toggle()
            local lockCheck = WowMock.FindAll(function(f) return f._kind == "CheckButton" and f._parent == _G.AggreaoPreferencesFrame end)[3]
            assert.is_false(lockCheck:GetChecked())
            frame.lock:Click()
            assert.is_true(lockCheck:GetChecked())
        end)

        it("the close button hides the window for good, and says how to bring it back", function()
            start({})
            frame.close:Click()
            assert.is_false(ns.char.enabled)
            assert.is_false(frame:IsShown())
            assert.matches("toggle", WowMock.printed[#WowMock.printed])
            SlashCmdList.AGGREAO("toggle")
            assert.is_true(frame:IsShown())
        end)
    end)

    describe("click-through in combat", function()
        it("out of combat the window, the padlock and the close button take the mouse", function()
            start()
            assert.is_true(frame:IsMouseEnabled())
            assert.is_true(frame.lock:IsMouseEnabled())
            assert.is_true(frame.close:IsMouseEnabled())
        end)

        it("in combat none of them does, so clicks go through to the game", function()
            start()
            WowMock.inCombat = true
            FireEvent("PLAYER_REGEN_DISABLED")
            ns.Meter_Update()
            assert.is_false(frame:IsMouseEnabled())
            assert.is_false(frame.lock:IsMouseEnabled())
            assert.is_false(frame.close:IsMouseEnabled())
        end)

        it("leaving combat gives the mouse back", function()
            start()
            WowMock.inCombat = true
            ns.Meter_Update()
            WowMock.inCombat = false
            FireEvent("PLAYER_REGEN_ENABLED")
            ns.Meter_Update()
            assert.is_true(frame:IsMouseEnabled())
            assert.is_true(frame.lock:IsMouseEnabled())
        end)
    end)

    describe("fast alert", function()
        local function driver()
            return WowMock.Find(function(f) return f._events and f._events.PLAYER_TARGET_CHANGED end)
        end

        before_each(function()
            start()
            WowMock.inCombat = true
            target()
            WowMock.threat.player = { false, 1, 50, 40, 3000 }
            FireEvent("PLAYER_TARGET_CHANGED")
        end)

        it("sounds within 0.1 s of your threat reaching the threshold, without waiting for the redraw", function()
            WowMock.threat.player = { false, 1, 90, 80, 5800 }
            driver()._scripts.OnUpdate(driver(), 0.1)
            assert.are.equal(1, #WowMock.sounds)
        end)

        it("does not sound again for the redraw that follows", function()
            WowMock.threat.player = { false, 1, 90, 80, 5800 }
            driver()._scripts.OnUpdate(driver(), 0.1)
            driver()._scripts.OnUpdate(driver(), 0.2)
            assert.are.equal(1, #WowMock.sounds)
        end)

        it("turns the border red at once, and back when you drop", function()
            WowMock.threat.player = { false, 1, 90, 80, 5800 }
            driver()._scripts.OnUpdate(driver(), 0.1)
            assert.are.same({ 1, 0.1, 0.1, 1 }, frame._set.SetBackdropBorderColor)
            WowMock.threat.player = { false, 1, 30, 30, 500 }
            driver()._scripts.OnUpdate(driver(), 0.1)
            assert.are.same({ 0.3, 0.3, 0.3, 1 }, frame._set.SetBackdropBorderColor)
        end)

        it("does nothing out of combat, with no valid target, or with the alerts off", function()
            WowMock.threat.player = { false, 1, 90, 80, 5800 }
            WowMock.inCombat = false
            driver()._scripts.OnUpdate(driver(), 0.1)
            WowMock.inCombat = true
            WowMock.units.target.dead = true
            driver()._scripts.OnUpdate(driver(), 0.1)
            WowMock.units.target.dead = false
            ns.char.alertSound, ns.char.alertFlash = false, false
            driver()._scripts.OnUpdate(driver(), 0.1)
            assert.are.equal(0, #WowMock.sounds)
        end)

        it("without the threat API there is nothing to check quickly", function()
            _G.UnitDetailedThreatSituation = nil
            driver()._scripts.OnUpdate(driver(), 0.1)
            assert.are.equal(0, #WowMock.sounds)
        end)

        it("a threat event redraws after 0.05 s, not 0.25", function()
            WowMock.threat.player = { false, 1, 60, 50, 4000 }
            FireEvent("UNIT_THREAT_LIST_UPDATE")
            driver()._scripts.OnUpdate(driver(), 0.06)
            local rows = WowMock.FindAll(function(f) return f._parent == frame and f._kind == "StatusBar" and f._shown end)
            local texts = {}
            for _, f in ipairs(WowMock.frames) do
                if f._parent == rows[2] and f._kind == "FontString" then texts[#texts + 1] = f._text end
            end
            assert.are.same({ "60%", "Me" }, texts)
        end)
    end)

    describe("other mobs in combat", function()
        local function lines()
            return WowMock.FindAll(function(f) return f._parent == frame and f.mob ~= nil and f._shown end)
        end

        local function otherMob(token, name, guid, attackedBy)
            WowMock.AddUnit(token, name, "WARRIOR", nil, { hostile = true, npc = true, inCombat = true, guid = guid })
            WowMock.units[token .. "target"] = attackedBy
        end

        it("on by default: the section shows in combat", function()
            start({ enemyListMode = "never" })
            WowMock.inCombat = true
            target()
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            FireEvent("PLAYER_TARGET_CHANGED")
            assert.are.equal(1, #lines())
        end)

        it("off: no section even in combat", function()
            start({ enemyListMode = "never", otherMobs = false })
            WowMock.inCombat = true
            target()
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            FireEvent("PLAYER_TARGET_CHANGED")
            assert.are.equal(0, #lines())
        end)

        it("on: one line per other mob under the list, with its name and whom it attacks", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            target()
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            otherMob("nameplate2", "Boar", "G2", WowMock.units.party2)
            FireEvent("PLAYER_TARGET_CHANGED")
            local list = lines()
            assert.are.equal(2, #list)
            local mobs = { list[1].mob._text, list[2].mob._text }
            table.sort(mobs)
            assert.are.same({ "Boar", "Wolf" }, mobs)
            assert.matches("Tank", list[1].who._text .. list[2].who._text)
            assert.is_true(frame.othersHeader:IsShown())
        end)

        it("a tank gets the shield next to the name, a pet the paw, and nobody else an icon", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            WowMock.AddUnit("pet", "Porky", "HUNTER", "NONE", { pet = true })
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1) -- the tank
            otherMob("nameplate2", "Boar", "G2", WowMock.units.party2) -- the healer
            otherMob("nameplate3", "Bat", "G3", WowMock.units.pet)
            ns.Meter_Update()
            local byMob = {}
            for _, l in ipairs(lines()) do byMob[l.mob._text] = l.who._text end
            assert.matches("PORTRAITROLES:12:12:0:0:64:64:0:19:22:41", byMob.Wolf)
            assert.is_nil(byMob.Boar:find("|T", 1, true))
            assert.matches("Pet%.png", byMob.Bat)
            assert.is_nil(byMob.Bat:find("PORTRAITROLES", 1, true))
        end)

        it("alone, the pet holding the mob has the paw (it is your tank)", function()
            WowMock.group = nil
            WowMock.AddUnit("player", "Me", "HUNTER", "NONE")
            WowMock.AddUnit("pet", "Porky", "HUNTER", "NONE", { pet = true })
            StartAddon(ns, nil, { locked = true, otherMobs = true, enemyListMode = "never" })
            frame = _G.AggreaoMeterFrame
            WowMock.inCombat = true
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.pet)
            ns.Meter_Update()
            assert.matches("Pet%.png", lines()[1].who._text)
        end)

        it("with the role icons off, no icons in the section either", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true, showRoles = false })
            WowMock.inCombat = true
            WowMock.AddUnit("pet", "Porky", "HUNTER", "NONE", { pet = true })
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            otherMob("nameplate2", "Bat", "G2", WowMock.units.pet)
            ns.Meter_Update()
            for _, l in ipairs(lines()) do assert.is_nil(l.who._text:find("|T", 1, true)) end
        end)

        it("an attacker whose name is hidden (Forever, Retail) is shown as it is: no color, icon or text added", function()
            local SECRET = "\0secret"
            _G.issecretvalue = function(v) return v == SECRET end
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            WowMock.AddUnit("party3", SECRET, SECRET, SECRET)
            WowMock.threat["player@nameplate1"] = { false, 1, 64, 50, 500 }
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party3)
            ns.Meter_Update()
            local line = lines()[1]
            assert.are.equal(SECRET, line.who._text)
            assert.are.same({ 1, 1, 1 }, line.who._set.SetTextColor)
            assert.are.equal(90, line.who:GetWidth())
            _G.issecretvalue = nil
        end)

        it("a line that showed a hidden name and then a plain one measures its text without error", function()
            local SECRET = "\0secret"
            _G.issecretvalue = function(v) return v == SECRET end
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            WowMock.AddUnit("party3", SECRET, SECRET, SECRET)
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party3)
            ns.Meter_Update() -- the line shows the hidden name
            WowMock.units.nameplate1target = nil -- ... and now the mob has nobody: "-"
            assert.has_no.errors(function() ns.Meter_Update() end)
            assert.matches("^%-$", lines()[1].who._text)
            assert.is_true(lines()[1].who:GetWidth() > 0)
            _G.issecretvalue = nil
        end)

        it("your target is not repeated in the section", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            target() -- WowMock.units.target, guid "target"
            WowMock.units.nameplate1 = WowMock.units.target -- the same mob, as a nameplate
            otherMob("nameplate2", "Boar", "G2", WowMock.units.party2)
            FireEvent("PLAYER_TARGET_CHANGED")
            assert.are.equal(1, #lines())
        end)

        it("a mob attacking you is highlighted and its attacker is you", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            target()
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.player)
            otherMob("nameplate2", "Boar", "G2", WowMock.units.party1)
            FireEvent("PLAYER_TARGET_CHANGED")
            local list = lines()
            table.sort(list, function(a, b) return a.mob._text < b.mob._text end)
            assert.is_false(list[1].bg:IsShown()) -- Boar
            assert.is_true(list[2].bg:IsShown()) -- Wolf, attacking me
            assert.matches("|cffff2626YOU|r$", list[2].who._text) -- YOU in red, not my name
            assert.is_nil(list[2].who._text:find("Me", 1, true))
            assert.matches("Tank", list[1].who._text) -- the others by name
        end)

        it("also shows with no target, and makes the window taller", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            ns.Meter_Update()
            local before = frame:GetHeight()
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            ns.Meter_Update()
            assert.are.equal(1, #lines())
            assert.is_true(frame:GetHeight() > before)
            assert.are.equal("No target", messageText())
        end)

        it("out of combat the section is empty", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            ns.Meter_Update()
            assert.are.equal(0, #lines())
            assert.is_false(frame.othersHeader:IsShown())
        end)

        it("when the mobs go away the lines and the label go away", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            otherMob("nameplate1", "Wolf", "G1", WowMock.units.party1)
            ns.Meter_Update()
            assert.are.equal(1, #lines())
            WowMock.units.nameplate1.inCombat = false
            ns.Meter_Update()
            assert.are.equal(0, #lines())
            assert.is_false(frame.othersHeader:IsShown())
        end)

        it("at most 4 lines", function()
            start({ enemyListMode = "never", locked = true, otherMobs = true })
            WowMock.inCombat = true
            for i = 1, 7 do otherMob("nameplate" .. i, "M" .. i, "G" .. i, WowMock.units.party1) end
            ns.Meter_Update()
            assert.are.equal(4, #lines())
        end)
    end)

    describe("hide when not in combat", function()
        it("off (default): out of combat the window stays, with its message", function()
            start()
            assert.is_true(frame:IsShown())
        end)

        it("on and locked: hidden out of combat, shown in combat", function()
            start({ locked = true, hideOutOfCombat = true })
            assert.is_false(frame:IsShown())
            WowMock.inCombat = true
            target()
            FireEvent("PLAYER_TARGET_CHANGED")
            assert.is_true(frame:IsShown())
            WowMock.inCombat = false
            ns.Meter_Update()
            assert.is_false(frame:IsShown())
        end)

        it("on, locked or not: hidden out of combat", function()
            start({ hideOutOfCombat = true }) -- unlocked, the default
            assert.is_false(frame:IsShown())
        end)

        it("while the preferences are open it stays, so it can be placed; closing them hides it again", function()
            start({ hideOutOfCombat = true })
            ns.Prefs_Toggle()
            assert.is_true(frame:IsShown())
            assert.are.equal("Not in combat", messageText())
            ns.Prefs_Toggle()
            assert.is_false(frame:IsShown())
        end)

        it("leaving combat hides it on the next refresh", function()
            start({ locked = true, hideOutOfCombat = true })
            WowMock.inCombat = true
            target()
            FireEvent("PLAYER_TARGET_CHANGED")
            WowMock.inCombat = false
            FireEvent("PLAYER_REGEN_ENABLED")
            local driver = WowMock.Find(function(f) return f._events and f._events.PLAYER_REGEN_ENABLED end)
            driver._scripts.OnUpdate(driver, 0.2)
            assert.is_false(frame:IsShown())
        end)
    end)

    it("targeting a hostile mob lists its threat, the tank first", function()
        start()
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.is_true(frame:IsShown())
        local rows = visibleRows()
        assert.are.equal(3, #rows)
        assert.are.same({ "100%", "Tank" }, rowTexts(rows[1]))
        assert.are.same({ "85%", "Me" }, rowTexts(rows[2]))
        assert.are.same({ "20%", "Healer" }, rowTexts(rows[3]))
    end)

    it("rows use the class color and the bar's fill follows the percentage (capped at 100)", function()
        start()
        target()
        WowMock.threat.player = { false, 1, 130, 130, 9000 }
        FireEvent("PLAYER_TARGET_CHANGED")
        local rows = visibleRows()
        assert.are.same({ 0.78, 0.61, 0.43, 0.9 }, rows[1]._set.SetStatusBarColor)
        assert.are.same({ 100 }, rows[2]._set.SetValue) -- 130 % pulls the aggro: full bar
        assert.are.same({ 20 }, rows[3]._set.SetValue)
    end)

    it("role icons: the icon of each role, hidden when unknown or turned off", function()
        start()
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        local rows = visibleRows()
        local function icon(row)
            return WowMock.Find(function(f) return f._parent == row and f._kind == "Texture" and f._set.SetTexCoord end)
        end
        assert.is_true(icon(rows[1]):IsShown())
        assert.are.equal(0, icon(rows[1])._set.SetTexCoord[1]) -- tank
        assert.are.near(20 / 64, icon(rows[3])._set.SetTexCoord[1], 0.0001) -- healer
        ns.char.showRoles = false
        ns.Meter_Update()
        assert.is_false(icon(rows[1]):IsShown())
    end)

    it("a pet gets a paw print instead of a role icon, and a player's row keeps its role icon", function()
        WowMock.AddUnit("player", "Me", "HUNTER", "DAMAGER")
        WowMock.AddUnit("pet", "Porky", "HUNTER", "NONE")
        StartAddon(ns, nil, { locked = true })
        frame = _G.AggreaoMeterFrame
        WowMock.AddUnit("target", "Boss", "WARRIOR", nil, { hostile = true })
        WowMock.threat.pet = { true, 3, 100, 100, 6000 }
        WowMock.threat.player = { false, 1, 70, 60, 3000 }
        FireEvent("PLAYER_TARGET_CHANGED")
        local rows = visibleRows()
        local function icon(row)
            return WowMock.Find(function(f) return f._parent == row and f._kind == "Texture" and f._set.SetTexCoord end)
        end
        assert.are.same({ "Porky" }, { rowTexts(rows[1])[2] })
        assert.is_true(icon(rows[1]):IsShown())
        assert.matches("Icons\\Pet%.png$", icon(rows[1])._set.SetTexture[1])
        assert.are.same({ 0, 1, 0, 1 }, icon(rows[1])._set.SetTexCoord)
        assert.matches("PORTRAITROLES$", icon(rows[2])._set.SetTexture[1])
        ns.char.showRoles = false -- the paw goes with the role icons
        ns.Meter_Update()
        assert.is_false(icon(rows[1]):IsShown())
    end)

    it("shows only as many rows as asked, keeping the player's own", function()
        start()
        target()
        ns.char.rows = 3
        WowMock.AddUnit("party3", "P3", "MAGE", "DAMAGER")
        WowMock.AddUnit("party4", "P4", "MAGE", "DAMAGER")
        WowMock.group = { size = 5 }
        WowMock.threat.party3 = { false, 0, 60, 50, 3000 }
        WowMock.threat.party4 = { false, 0, 50, 40, 2000 }
        WowMock.threat.player = { false, 0, 10, 10, 100 }
        FireEvent("PLAYER_TARGET_CHANGED")
        local rows = visibleRows()
        assert.are.equal(3, #rows)
        assert.are.same({ "10%", "Me" }, rowTexts(rows[3]))
    end)

    it("the list goes away when the target is not hostile, dead, or gone", function()
        start()
        WowMock.inCombat = true
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal(3, #visibleRows())
        WowMock.units.target.dead = true
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal(0, #visibleRows())
        assert.are.equal("No target", messageText())
        WowMock.units.target.dead = false
        WowMock.units.target.hostile = false
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal(0, #visibleRows())
        WowMock.units.target = nil
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal(0, #visibleRows())
    end)

    it("a target nobody has threat on has no rows", function()
        start()
        WowMock.AddUnit("target", "Boss", "WARRIOR", nil, { hostile = true })
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal(0, #visibleRows())
        assert.are.equal("Not in combat", messageText())
    end)

    it("'Show the aggro window' off hides it for good", function()
        start({ locked = true, enabled = false })
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.is_false(frame:IsShown())
    end)

    it("threat events redraw on the next tick, not each", function()
        start()
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        WowMock.threat.player = { false, 1, 95, 90, 5900 }
        FireEvent("UNIT_THREAT_LIST_UPDATE")
        assert.are.same({ "85%", "Me" }, rowTexts(visibleRows()[2])) -- not yet
        local driver = WowMock.Find(function(f) return f._events and f._events.UNIT_THREAT_LIST_UPDATE end)
        driver._scripts.OnUpdate(driver, 0.01)
        assert.are.same({ "85%", "Me" }, rowTexts(visibleRows()[2]))
        driver._scripts.OnUpdate(driver, 0.2)
        assert.are.same({ "95%", "Me" }, rowTexts(visibleRows()[2]))
    end)

    it("without events it still refreshes every quarter second", function()
        start()
        target()
        FireEvent("PLAYER_TARGET_CHANGED")
        WowMock.threat.player = { false, 1, 70, 60, 5000 }
        local driver = WowMock.Find(function(f) return f._events and f._events.PLAYER_TARGET_CHANGED end)
        driver._scripts.OnUpdate(driver, 0.3)
        assert.are.same({ "70%", "Me" }, rowTexts(visibleRows()[2]))
    end)

    it("the border turns red close to taking the aggro, and back", function()
        start()
        target()
        WowMock.threat.player = { false, 1, 90, 80, 5800 }
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.same({ 1, 0.1, 0.1, 1 }, frame._set.SetBackdropBorderColor)
        WowMock.threat.player = { false, 1, 30, 30, 500 }
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.same({ 0.3, 0.3, 0.3, 1 }, frame._set.SetBackdropBorderColor)
        ns.char.alertFlash = false
        WowMock.threat.player = { false, 1, 90, 80, 5800 }
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.same({ 0.3, 0.3, 0.3, 1 }, frame._set.SetBackdropBorderColor)
    end)

    it("the sound plays when the target is first targeted already close to the aggro", function()
        start()
        target()
        WowMock.threat.player = { false, 1, 90, 80, 5800 }
        FireEvent("PLAYER_TARGET_CHANGED")
        assert.are.equal(1, #WowMock.sounds)
    end)

    describe("position and settings", function()
        it("dragging saves where it was left; reset forgets it", function()
            start({})
            frame._points = { { "TOPLEFT", UIParent, "TOPLEFT", 40, -60 } }
            frame._scripts.OnDragStop(frame)
            assert.are.same({ point = "TOPLEFT", relPoint = "TOPLEFT", x = 40, y = -60 }, ns.char.window)
            ns.Meter_ResetPosition()
            assert.is_nil(ns.char.window)
        end)

        it("restores the saved position, scale and background opacity", function()
            start({ window = { point = "TOP", relPoint = "TOP", x = 5, y = -7 }, scale = 1.2, opacity = 0.4 })
            local point = frame:GetPoint(1)
            assert.are.equal("TOP", point)
            assert.are.equal(1.2, frame:GetScale())
            assert.are.same({ 0, 0, 0, 0.4 }, frame._set.SetBackdropColor)
        end)

        it("locked, dragging doesn't start a move; unlocked it does", function()
            start({ locked = true })
            local moved = false
            frame.StartMoving = function() moved = true end
            frame._scripts.OnDragStart(frame)
            assert.is_false(moved)
            ns.char.locked = false
            frame._scripts.OnDragStart(frame)
            assert.is_true(moved)
        end)

        it("right-click opens the preferences", function()
            start()
            frame._scripts.OnMouseUp(frame, "LeftButton")
            assert.is_false(ns.Prefs_IsShown())
            frame._scripts.OnMouseUp(frame, "RightButton")
            assert.is_true(_G.AggreaoPreferencesFrame:IsShown())
        end)

        it("/aggreao toggle, lock, unlock, reset", function()
            start({})
            SlashCmdList.AGGREAO("toggle")
            assert.is_false(frame:IsShown())
            SlashCmdList.AGGREAO("toggle")
            assert.is_true(frame:IsShown())
            SlashCmdList.AGGREAO("lock")
            assert.is_true(ns.char.locked)
            SlashCmdList.AGGREAO("unlock")
            assert.is_false(ns.char.locked)
            ns.char.window = { point = "TOP", relPoint = "TOP", x = 1, y = 1 }
            SlashCmdList.AGGREAO("reset")
            assert.is_nil(ns.char.window)
        end)
    end)
end)
