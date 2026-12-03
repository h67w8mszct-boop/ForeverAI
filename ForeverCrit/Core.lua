local ADDON, ns = ...

-- WoW Forever runs on the Midnight engine. Addons get no combat log, and the
-- amounts of UNIT_COMBAT (the event behind the numbers on the unit portraits)
-- are secret: they can be shown but not compared or stored. Two things are
-- still readable:
--
--  * UNIT_COMBAT tells that a hit landed on a unit and whether it was a crit.
--  * C_DamageMeter, the game's own damage meter, gives the player's damage
--    per spell as plain numbers once combat is over.
--
-- So ForeverCrit counts hits and casts during a fight and reads the meter a
-- few seconds after it. What a spell gained on the meter since the previous
-- reading is the size of one hit whenever that spell landed exactly once in
-- between. Three rules decide that:
--
--  1. As many hits on the target as spells that gained damage: every spell
--     landed once.
--  2. A spell cast exactly once (no channel, no damage over time, no second
--     enemy hit in the frame of the cast): its gain is that one hit.
--  3. Auto attack: every other spell that gained damage was cast by the
--     player, and exactly one hit landed outside the frames of those casts.
--
-- Rule 1 is certain as long as all damage went to the current target. Rules 2
-- and 3 can be fooled (a spell that hits twice per cast, a swing landing in
-- the frame of a cast), so a wrong record can be removed in the list with a
-- shift-click.
--
-- Whether the hit was a crit comes from the UNIT_COMBAT flags of the frame
-- the spell landed in. If those disagree (Heroic Strike reports an empty hit
-- for the swing it replaces next to the real one), the hit only counts as a
-- crit when it is at least 1.5 times the best normal hit on record, and is
-- dropped otherwise.

local PREFIX = "|cffff8040ForeverCrit|r: "

local WINDOW = 3            -- seconds a cast waits for its hit (projectile travel)
local SETTLE = 3            -- seconds after combat before the meter is read
local RETRY = 2             -- seconds between attempts while the meter is still secret
local MAX_TRIES = 5
local MAX_EVENTS = 600      -- hits or casts between two readings; beyond that the stretch is dropped
local CRIT_RATIO = 1.5
local AUTO_ATTACK = 6603

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-------------------------------------------------------------------------------
--  Record notice
-------------------------------------------------------------------------------

local splash = CreateFrame("Frame", nil, UIParent)
splash:SetSize(600, 40)
splash:SetPoint("CENTER", 0, 250)
splash:Hide()
splash.text = splash:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
splash.text:SetPoint("CENTER")

local fade = splash:CreateAnimationGroup()
local alpha = fade:CreateAnimation("Alpha")
alpha:SetFromAlpha(1)
alpha:SetToAlpha(0)
alpha:SetStartDelay(2.5)
alpha:SetDuration(1)
fade:SetScript("OnFinished", function() splash:Hide() end)

local function Splash(text, r, g, b)
	splash.text:SetText(text)
	splash.text:SetTextColor(r, g, b)
	fade:Stop()
	splash:Show()
	fade:Play()
end

-------------------------------------------------------------------------------
--  Records
-------------------------------------------------------------------------------

local LABEL = {
	damage = { hit = "hit", crit = "crit" },
	healing = { hit = "heal", crit = "heal crit" },
}

-- Every spell keeps its best normal hit and its best crit, by spell name, so
-- a new rank competes with the old one. Only crit records get the splash.
function ns.Record(kind, spell, amount, who, crit)
	local name = C_Spell.GetSpellName(spell)
	if not (ns.db and name) then return end
	local entry = ns.db[kind][name]
	if not entry then
		entry = {}
		ns.db[kind][name] = entry
	end
	local slot = crit and "crit" or "hit"
	local old = entry[slot]
	if old and old.amount >= amount then return end
	entry[slot] = { amount = amount, spell = spell, target = who, time = time() }

	local label = format("New %s record: %s %d", LABEL[kind][slot], name, amount)
	local msg = label
	if who then msg = msg .. " on " .. who end
	if old then msg = msg .. format(" (was %d)", old.amount) end
	ns.Print(msg .. ".")
	if crit and kind == "healing" then
		Splash(label, 0.3, 1, 0.3)
	elseif crit then
		Splash(label, 1, 0.55, 0.1)
	end
	ns.RefreshWindow()
	ns.RefreshBroker()
end

-------------------------------------------------------------------------------
--  Debug capture
-------------------------------------------------------------------------------

-- Raw event log, since the rules below can only be checked against what the
-- game really sends. /fcrit debug starts and stops it; the lines reach the
-- saved variables file with the next /reload and stay there until the next
-- capture starts.
local CAPTURE_MAX = 5000
local capturing = false

local function Trace(...)
	if not capturing then return end
	local log = ns.db.debug
	if #log >= CAPTURE_MAX then return end
	log[#log + 1] = format("%.3f ", GetTime()) .. format(...)
end

-- One line per event: time, event, arguments. Cast events also get the spell
-- name.
local function Capture(event, ...)
	local log = ns.db.debug
	if #log >= CAPTURE_MAX then return end
	local parts = { format("%.3f", GetTime()), event }
	local spell
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if issecretvalue(v) then
			v = "SECRET"
		elseif type(v) == "number" and not spell and event ~= "UNIT_COMBAT" then
			spell = v
		end
		parts[#parts + 1] = tostring(v)
	end
	if spell then
		parts[#parts + 1] = "[" .. tostring(C_Spell.GetSpellName(spell)) .. "]"
	end
	log[#log + 1] = table.concat(parts, " ")
end

-------------------------------------------------------------------------------
--  Counting hits and casts
-------------------------------------------------------------------------------

local hits = {}             -- hits on the target since the last reading: { t = time, crit = bool }
local casts = {}            -- own casts since the last reading: { t = time, name = , spell = }
local channeled = {}        -- [spell name] = true for channels
local spread = {}           -- [time] = true: an enemy other than the target was hit in that frame
local spoiled = false       -- the stretch cannot be evaluated (secret flags, too many events)
local lastEvent = 0         -- time of the newest hit or cast

-- The game sends no UNIT_COMBAT for the blow that kills a unit, so every
-- death of the target stands for one hit nobody saw.
local kills = 0             -- deaths of the target since the last reading
local unsure = false        -- hits may have gone uncounted (target swapped mid-fight, death unreadable)
local hadTarget = false
local targetDead = false    -- the current target's death is already counted (or it was a corpse)

local function ResetCounts()
	hits, casts, channeled, spread, spoiled = {}, {}, {}, {}, false
	kills, unsure = 0, false
end

-- v, or fallback where the game keeps v secret.
local function Plain(v, fallback)
	if issecretvalue(v) then return fallback end
	return v
end

-- Counts the target's death once.
local function CheckTarget()
	if targetDead or not Plain(UnitExists("target"), false) then return end
	local dead = Plain(UnitIsDead("target"), nil)
	Trace("TARGET dead=%s", tostring(dead))
	if dead == nil then
		unsure = true
	elseif dead then
		targetDead = true
		kills = kills + 1
		-- A one-hit kill may never put the player in combat, so no
		-- end-of-fight event follows; read the meter anyway.
		if not InCombatLockdown() and ns.ScheduleReading then ns.ScheduleReading() end
	end
end

local function OnTargetChanged()
	-- Leaving a living target mid-fight: its later hits and death go unseen.
	if InCombatLockdown() and hadTarget and not targetDead then unsure = true end
	hadTarget = Plain(UnitExists("target"), false) == true
	targetDead = hadTarget and Plain(UnitIsDead("target"), false) == true
end

local function OnCombat(unit, action, flag)
	if issecretvalue(unit) or issecretvalue(action) or issecretvalue(flag) then
		spoiled = true
		return
	end
	if action ~= "WOUND" or type(unit) ~= "string" then return end
	if unit == "target" then
		if Plain(UnitCanAttack("player", "target"), true) then
			lastEvent = GetTime()
			-- A one-hit kill may never put the player in combat, so no
			-- end-of-fight event follows; read the meter anyway.
			if not InCombatLockdown() and ns.ScheduleReading then ns.ScheduleReading() end
			if #hits >= MAX_EVENTS then
				spoiled = true
			else
				hits[#hits + 1] = { t = GetTime(), crit = (flag == "CRITICAL") }
			end
		end
	elseif unit:find("^nameplate") then
		-- The target's own nameplate repeats the target's hits; any other
		-- enemy plate shows that damage went somewhere else too.
		if Plain(UnitIsUnit(unit, "target"), true) == false
			and Plain(UnitCanAttack("player", unit), false) then
			spread[GetTime()] = true
		end
	end
end

local function OnCast(spell)
	local name = C_Spell.GetSpellName(spell)
	if not name then return end
	if #casts >= MAX_EVENTS then
		spoiled = true
		return
	end
	lastEvent = GetTime()
	casts[#casts + 1] = { t = lastEvent, name = name, spell = spell }
end

-------------------------------------------------------------------------------
--  Reading the damage meter
-------------------------------------------------------------------------------

-- The player's damage per spell name over everything the meter holds:
-- { [name] = { id = spellID, total = amount } }, plus the sum. Errors out
-- (caught by ReadMeter) while the game still keeps the numbers secret.
local function ReadMeterRaw()
	local guid = UnitGUID("player")
	if not guid or issecretvalue(guid) then error("no guid") end
	local src = C_DamageMeter.GetCombatSessionSourceFromType(
		Enum.DamageMeterSessionType.Overall, Enum.DamageMeterType.DamageDone, guid)
	if type(src) ~= "table" or issecretvalue(src) then error("no data") end
	local list = src.combatSpells
	if type(list) ~= "table" or issecretvalue(list) then error("no spells") end

	local spells, sum = {}, 0
	for _, s in ipairs(list) do
		local id, amount = s.spellID, s.totalAmount
		if issecretvalue(id) or issecretvalue(amount) then error("secret") end
		local details = s.combatSpellDetails
		local pet = type(details) == "table" and Plain(details.isPet, false) == true
		local name = (not pet) and type(id) == "number" and C_Spell.GetSpellName(id)
		if name and type(amount) == "number" then
			local e = spells[name]
			if e then
				e.total = e.total + amount
			else
				spells[name] = { id = id, total = amount }
			end
			sum = sum + amount
		end
	end
	return spells, sum
end

local function ReadMeter()
	if not (C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType
		and Enum.DamageMeterSessionType and Enum.DamageMeterType) then
		return
	end
	local ok, spells, sum = pcall(ReadMeterRaw)
	if ok then return spells, sum end
	Trace("METER unreadable: %s", tostring(spells))
end

-------------------------------------------------------------------------------
--  Evaluating a stretch
-------------------------------------------------------------------------------

-- Whether the spell deals its damage over time: its meter gain is then the sum
-- of the ticks, not a hit. Read from the spell text (English client).
local function Periodic(spell)
	local desc = C_Spell.GetSpellDescription(spell)
	if type(desc) ~= "string" then return false end
	return desc:find("over %d") ~= nil or desc:find("every %d") ~= nil
		or desc:find("per sec", 1, true) ~= nil
end

-- true or false if all hits of the list agree on being a crit, nil if they
-- disagree or the list is empty.
local function Agreed(list)
	local crit
	for i, h in ipairs(list) do
		if i == 1 then
			crit = h.crit
		elseif h.crit ~= crit then
			return nil
		end
	end
	return crit
end

-- Whether a hit nobody saw the flag of was a crit: true, false, or nil for
-- "cannot tell". A weapon swing above the weapon's top damage must be a crit
-- and counts as a normal hit otherwise. Any other spell counts as a crit when
-- it is far above its best normal hit on record.
local function Guess(name, amount)
	if name == C_Spell.GetSpellName(AUTO_ATTACK) then
		local _, top = UnitDamage("player")
		if type(top) == "number" and not issecretvalue(top) and top > 0 then
			return amount > top
		end
		return nil
	end
	local entry = ns.db.damage[name]
	local best = entry and entry.hit and entry.hit.amount
	if best and amount >= CRIT_RATIO * best then return true end
	return nil
end

-- Records gain as one hit of the spell. list holds the hits of the frame the
-- spell landed in; it may only be empty if the hit can have been a killing
-- blow (unseen).
local function Settle(name, gain, list, rule, unseen)
	if #list == 0 and not unseen then
		Trace("  %s %d: rule %d, no hit seen, dropped", name, gain.amount, rule)
		return
	end
	local crit = Agreed(list)
	if crit == nil then
		crit = Guess(name, gain.amount)
		if crit == nil then
			Trace("  %s %d: rule %d, crit unclear, dropped", name, gain.amount, rule)
			return
		end
		Trace("  %s %d: rule %d, flag guessed", name, gain.amount, rule)
	end
	Trace("  %s %d: rule %d, %s", name, gain.amount, rule, crit and "crit" or "hit")
	ns.Record("damage", gain.id, gain.amount, nil, crit)
end

local base                  -- meter reading the next one is compared against

local function Evaluate(prev, spells, H, C, chan, far, K, vague)
	-- What every spell gained since the previous reading.
	local gains, count = {}, 0
	for name, s in pairs(spells) do
		local d = s.total - (prev[name] and prev[name].total or 0)
		if d < 0 then return end  -- the meter was reset in between
		if d >= 1 then
			gains[name] = { id = s.id, amount = math.floor(d + 0.5) }
			count = count + 1
		end
	end
	if count == 0 then
		Trace("EVALUATE nothing gained on the meter")
		return
	end

	-- Casts of spells that gained damage, and the frames they happened in.
	local castCount, castTimes, castSpell, castFrame = {}, {}, {}, {}
	local scattered = false   -- a cast went along with a hit on a second enemy
	local tainted = {}
	for _, c in ipairs(C) do
		if far[c.t] then
			scattered = true
			tainted[c.name] = true
		end
		if gains[c.name] then
			castCount[c.name] = (castCount[c.name] or 0) + 1
			castTimes[c.name] = castTimes[c.name] or {}
			table.insert(castTimes[c.name], c.t)
			castSpell[c.name] = c.spell
			castFrame[c.t] = true
		end
	end

	local loose = {}          -- hits outside the frames of those casts
	for _, h in ipairs(H) do
		if not castFrame[h.t] then loose[#loose + 1] = h end
	end

	-- Hits in the frames the spell was cast in; for a spell with travel time,
	-- the hits of the seconds after its casts.
	local function HitsOf(name)
		local out = {}
		local times = castTimes[name]
		if not times then return out end
		for _, h in ipairs(H) do
			for _, t in ipairs(times) do
				if h.t == t then out[#out + 1] = h break end
			end
		end
		if #out > 0 then return out end
		for _, h in ipairs(H) do
			for _, t in ipairs(times) do
				if h.t > t and h.t - t <= WINDOW then out[#out + 1] = h break end
			end
		end
		return out
	end

	Trace("EVALUATE hits=%d kills=%d spells=%d loose=%d scattered=%s unsure=%s",
		#H, K, count, #loose, tostring(scattered), tostring(vague))
	for name, g in pairs(gains) do
		Trace("  gain %s (%d) %d casts=%d", name, g.id, g.amount, castCount[name] or 0)
	end

	-- Rule 1: as many hits (seen ones plus killing blows) as spells, so every
	-- spell landed once.
	if #H + K == count and not scattered and not vague then
		local all = Agreed(H)
		local castless = 0
		for name in pairs(gains) do
			if not castCount[name] then castless = castless + 1 end
		end
		for name, g in pairs(gains) do
			if K == 0 and all ~= nil then
				Settle(name, g, H, 1)
			elseif castCount[name] then
				Settle(name, g, HitsOf(name), 1, K > 0)
			elseif #loose == castless then
				Settle(name, g, loose, 1)       -- all of them were seen
			elseif castless == 1 then
				Settle(name, g, {}, 1, true)    -- this one was the killing blow
			else
				Trace("  %s %d: rule 1, crit unclear, dropped", name, g.amount)
			end
		end
		return
	end

	-- Rule 2: spells cast exactly once.
	for name, g in pairs(gains) do
		if castCount[name] == 1 and not chan[name] and not tainted[name]
			and not Periodic(castSpell[name]) then
			Settle(name, g, HitsOf(name), 2, K > 0)
		end
	end

	-- Rule 3: one hit outside all cast frames, and auto attack is the only
	-- spell without a cast.
	local auto = C_Spell.GetSpellName(AUTO_ATTACK)
	local g = auto and gains[auto]
	if g and #loose == 1 and K == 0 and not scattered and not vague then
		for name in pairs(gains) do
			if name ~= auto and not castCount[name] then return end
		end
		Settle(auto, g, loose, 3)
	end
end

-- Reads the meter, evaluates what happened since the previous reading and
-- starts the next stretch. While the numbers are still secret it tries again
-- a few times; a new fight cancels it (ticket).
local ticket = 0

-- Returns whether the meter could be read.
local function Reading()
	local spells, sum = ReadMeter()
	if not spells then return false end

	local prev = base
	base = { spells = spells, sum = sum }
	local H, C, chan, far, bad, K, vague = hits, casts, channeled, spread, spoiled, kills, unsure
	ResetCounts()
	Trace("READING hits=%d kills=%d unsure=%s spoiled=%s first=%s sum=%s was=%s", #H, K, tostring(vague),
		tostring(bad), tostring(prev == nil), tostring(sum), tostring(prev and prev.sum))
	if not prev or bad or sum < prev.sum or #H + K == 0 then return true end
	local ok, err = pcall(Evaluate, prev.spells, spells, H, C, chan, far, K, vague)
	if not ok then Trace("EVALUATE error: %s", tostring(err)) end
	return true
end

local function Harvest(mine, try)
	if mine ~= ticket or not ns.db then return end
	if InCombatLockdown() then return end  -- the end of that fight comes back here
	CheckTarget()
	if not Reading() and try < MAX_TRIES then
		C_Timer.After(RETRY, function() Harvest(mine, try + 1) end)
	end
end

local function Schedule(delay)
	ticket = ticket + 1
	local mine = ticket
	C_Timer.After(delay, function() Harvest(mine, 1) end)
end

function ns.ScheduleReading()
	Schedule(SETTLE)
end

-------------------------------------------------------------------------------
--  Records from the combat log
-------------------------------------------------------------------------------

-- The combat log file the game writes while /combatlog is on holds every
-- single hit. The ForeverCrit helper (a program outside the game) reads it
-- and writes the best hits to Records.lua, which the game loads at login and
-- /reload as ForeverCritLog:
--   [player GUID] = { since = , asof = , spells = { { name, tick, hit, crit } } }
-- The log is the authority: records the addon worked out itself in the time
-- the log covers (since..asof) are dropped in its favour.
local SLOTS = { "hit", "crit" }

local function MergeLog()
	local guid = UnitGUID("player")
	if type(ForeverCritLog) ~= "table" or not guid or issecretvalue(guid) then return end
	local mine = ForeverCritLog[guid]
	if type(mine) ~= "table" or type(mine.spells) ~= "table" then return end
	local since, asof = mine.since or 0, mine.asof or 0
	local db = ns.db.damage

	for name, entry in pairs(db) do
		for _, slot in ipairs(SLOTS) do
			local r = entry[slot]
			if r and (r.log or (r.time >= since and r.time <= asof)) then entry[slot] = nil end
		end
	end
	for name, entry in pairs(db) do
		if not entry.hit and not entry.crit then db[name] = nil end
	end

	local resetAt = ns.db.resetAt or 0
	local removed = ns.db.removed or {}
	for _, s in ipairs(mine.spells) do
		for _, slot in ipairs(SLOTS) do
			local r = s[slot]
			if type(r) == "table" and type(r.amount) == "number" and type(r.id) == "number" then
				local key = (C_Spell.GetSpellName(r.id) or s.name) .. (s.tick and " (tick)" or "")
				local when = r.time or 0
				if when > resetAt and when > (removed[key] or 0) then
					local entry = db[key]
					if not entry then
						entry = {}
						db[key] = entry
					end
					local old = entry[slot]
					if not old or old.amount < r.amount then
						entry[slot] = { amount = r.amount, spell = r.id, target = r.target, time = when, log = true }
					end
				end
			end
		end
	end
end

-- Keeps the game's combat log file running; the helper lives on it.
local function StartLogging()
	if type(LoggingCombat) ~= "function" then return end
	local ok, on = pcall(LoggingCombat)
	if ok and not on then pcall(LoggingCombat, true) end
end

-------------------------------------------------------------------------------
--  Events and slash command
-------------------------------------------------------------------------------

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("UNIT_COMBAT")
f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
f:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
f:RegisterUnitEvent("UNIT_HEALTH", "target")
f:RegisterEvent("PLAYER_TARGET_CHANGED")

local function ToggleCapture()
	capturing = not capturing
	if capturing then
		ns.db.debug = {}
		ns.Print("Debug capture started. Fight, then type /fcrit debug again.")
	else
		ns.Print(format("Debug capture stopped, %d lines. /reload writes them to "
			.. "WTF\\...\\SavedVariables\\ForeverCrit.lua.", #ns.db.debug))
	end
end

SLASH_FOREVERCRIT1 = "/fcrit"
SLASH_FOREVERCRIT2 = "/forevercrit"
SlashCmdList.FOREVERCRIT = function(msg)
	msg = strtrim(msg or ""):lower()
	if msg == "" then
		ns.ToggleWindow()
	elseif msg == "reset" then
		wipe(ns.db.damage)
		wipe(ns.db.healing)
		ns.db.resetAt = time()  -- older hits from the combat log stay out too
		ns.db.removed = nil
		ns.RefreshWindow()
		ns.RefreshBroker()
		ns.Print("All records cleared.")
	elseif msg == "debug" then
		ToggleCapture()
	else
		ns.Print("/fcrit shows your records, /fcrit reset clears them, "
			.. "/fcrit debug records raw events for a bug report.")
	end
end

f:SetScript("OnEvent", function(self, event, ...)
	local a1, a2, a3 = ...
	if capturing then Capture(event, ...) end
	if event == "UNIT_COMBAT" then
		OnCombat(a1, a2, a3)
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if not issecretvalue(a3) then OnCast(a3) end
	elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
		if not issecretvalue(a3) then
			local name = C_Spell.GetSpellName(a3)
			if name then channeled[name] = true end
		end
	elseif event == "PLAYER_REGEN_DISABLED" then
		ticket = ticket + 1  -- a pending reading waits for the end of this fight
	elseif event == "UNIT_HEALTH" then
		CheckTarget()
	elseif event == "PLAYER_TARGET_CHANGED" then
		OnTargetChanged()
	elseif event == "PLAYER_REGEN_ENABLED" then
		CheckTarget()
		Schedule(SETTLE)
	elseif event == "PLAYER_ENTERING_WORLD" then
		StartLogging()
		Schedule(SETTLE)  -- first reading to compare against
	elseif event == "PLAYER_LOGIN" then
		local ok, err = pcall(MergeLog)
		if not ok then ns.Print("Could not read the combat log records: " .. tostring(err)) end
		ns.RefreshWindow()
		ns.RefreshBroker()
	elseif event == "ADDON_LOADED" and a1 == ADDON then
		ForeverCritDB = ForeverCritDB or {}
		ns.db = ForeverCritDB
		ns.db.damage = ns.db.damage or {}      -- [spell name] = { hit = record, crit = record }
		ns.db.healing = ns.db.healing or {}
		ns.db.minimap = ns.db.minimap or {}    -- LibDBIcon's own record
		-- ns.db.debug, the last capture, stays until the next one starts.
		ns.InitMinimap()
		self:UnregisterEvent("ADDON_LOADED")
	end
end)
