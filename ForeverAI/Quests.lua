local _, ns = ...

-- The quest log, and for questions about quests also what is done, what can be
-- picked up and what is missing first. Quest data: ForeverDB.net (Data\Quest*.lua,
-- Data\Dungeons.lua), partly from CMaNGOS classic-db.

local Call = ns.Call
local MAX_DUNGEON, MAX_ZONE, MAX_NAMED = 45, 25, 5
local TRIVIAL = 9          -- quests this many levels below the player are left out of zone lists

-- What players call them. "dm" is Dire Maul from level 45, Deadmines below.
local SHORT = { rfc = 389, wc = 43, vc = 36, sfk = 33, bfd = 48, stocks = 34, gnomer = 90, rfk = 47, rfd = 129, sm = 189,
	ulda = 70, zf = 209, mara = 349, st = 109, brd = 230, lbrs = 229, ubrs = 229, brs = 229, scholo = 289, strat = 329,
	ony = 249, onyxia = 249, naxx = 533, mc = 409, zg = 309, bwl = 469, aq20 = 509, aq40 = 531 }
local QUEST_WORDS = { "quest", "quête", "quete", "misi", "aufgabe", "attun", "pick up", "turn in", "hand in" }

local function F(t, id) return { strsplit("|", t and t[id] or "") } end
local function Has(s) return s ~= nil and s ~= "" end
local function Ids(s)
	local o = {}
	for id in (s or ""):gmatch("%d+") do o[#o + 1] = tonumber(id) end
	return o
end
local function Bit(mask, n) return math.floor(mask / 2 ^ (n - 1)) % 2 == 1 end

-------------------------------------------------------------------------------
--  The database: one quest from its three lists
-------------------------------------------------------------------------------

local function Spot(code)
	code = code and code:match("^%w+")
	local v = code and tonumber(code, 36)
	if not v then return nil end
	local map = Call(C_Map and C_Map.GetMapInfo, math.floor(v / 1e6))
	return map and map.name and format("%s %.0f, %.0f", map.name, math.floor(v / 1e3) % 1e3 / 10, v % 1e3 / 10)
end

-- "n1443" -> "Fel'Zerul (Stonard...)"; seen: where players met them
local function Who(code, seen)
	local kind, id = (code or ""):match("^([noi])(%d+)")
	id = tonumber(id)
	local name, spot
	if kind == "n" then
		local c = F(ns.qcNpc, id)
		name = ns.qfNpcNames and ns.qfNpcNames[id] or c[1]
		spot = Spot(ns.qfNpcSpots and ns.qfNpcSpots[id]) or Spot(c[2])
	elseif kind == "o" then
		local c = F(ns.qcObj, id)
		name, spot = c[1], Spot(c[2])
	elseif kind == "i" then
		name = "the item " .. (ns.qfItems and ns.qfItems[id] or id)
	end
	spot = Spot(seen) or spot
	if not Has(name) then return spot and "someone or something at " .. spot or nil end
	return name .. (spot and " (" .. spot .. ")" or "")
end

local cache = {}
local function Quest(id)
	if cache[id] ~= nil then return cache[id] or nil end
	local f, c = F(ns.qfQuests, id), F(ns.qcQuests, id)
	local title = Has(f[1]) and f[1] or c[1]
	if not Has(title) then
		cache[id] = false
		return nil
	end
	local races = tonumber(c[6]) or 0
	local side = Has(f[11]) and f[11] or Has(c[4]) and c[4] or (races == 178 or races == 690) and "h" or (races == 77 or races == 333 or races == 1101) and "a" or ""
	local num = function(v) v = tonumber(v) return v and v > 0 and v or nil end
	local q = {
		id = id, title = title, level = num(f[2]) or num(c[2]), side = side,
		min = num(f[12]) or num(c[3]) or num(f[3]),
		classes = num(c[5]) or num(f[13]) or 0, races = races,
		text = f[4], all = Ids(c[7]), one = Ids(c[8]), group = tonumber(c[9]) or 0,
		starts = Has(f[5]) and f[5] or c[10], ends = Has(f[6]) and f[6] or c[11],
		flags = c[14] or "", forever = Has(f[1]) or (tonumber(f[7]) or 0) > 0,
	}
	local before = num(f[9])
	if before then
		local known = false
		for _, p in ipairs(q.all) do known = known or p == before end
		for _, p in ipairs(q.one) do known = known or p == before end
		if not known then q.all[#q.all + 1] = before end
	end
	cache[id] = q
	return q
end

-- nil when the game doesn't say
local function Done(id)
	local done = Call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, id)
	if not done then
		for _, twin in ipairs(Ids(ns.qfTwin and tostring(ns.qfTwin[id] or ""))) do
			done = Call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, twin) or done
		end
	end
	return done
end

local function ForMe(q)
	local faction = Call(UnitFactionGroup, "player")
	if q.side == "h" and faction == "Alliance" or q.side == "a" and faction == "Horde" then return false end
	local _, _, class = Call(UnitClass, "player")
	if q.classes > 0 and class and not Bit(q.classes, class) then return false end
	local _, _, race = Call(UnitRace, "player")
	local wide = { [0] = 1, [178] = 1, [77] = 1, [255] = 1, [690] = 1, [333] = 1, [1101] = 1, [1023] = 1 }
	if not wide[q.races] and race and race <= 8 and not Bit(q.races, race) then return false end
	return true
end

-------------------------------------------------------------------------------
--  The quest log
-------------------------------------------------------------------------------

-- { [quest] = "complete" | "failed" | "in progress" }, and the lines for Gemini
local function Log()
	local L, have, out, header = C_QuestLog or {}, {}, {}, nil
	local n = Call(L.GetNumQuestLogEntries)
	if not n then return have, nil end
	for i = 1, n do
		local e = Call(L.GetInfo, i)
		local id = e and ns.NotSecret(e.questID)
		local title = e and ns.NotSecret(e.title)
		if e and ns.NotSecret(e.isHeader) then
			header = title
		elseif id and id > 0 and title and not ns.NotSecret(e.isHidden) then
			local state = Call(L.IsFailed, id) and "failed" or Call(L.IsComplete, id) and "complete" or "in progress"
			have[id] = state
			local parts = {}
			for _, o in ipairs(Call(L.GetQuestObjectives, id) or {}) do
				local t = ns.NotSecret(o.text)
				if t and t ~= "" then parts[#parts + 1] = ns.Plain(t) .. (ns.NotSecret(o.finished) and " (done)" or "") end
			end
			local s = format("- %s (quest %d, level %s, %s): %s", ns.Plain(title), id, tostring(ns.NotSecret(e.level) or "?"), header or "?",
				state == "complete" and "COMPLETE, ready to turn in" or state == "failed" and "FAILED" or "in progress")
			local q = state == "complete" and Quest(id)
			local to = q and Who(q.ends, ((ns.qfSeen or {})[id] or {}).e)
			if to then s = s .. " to " .. to end
			if state ~= "complete" and #parts > 0 then s = s .. "; " .. table.concat(parts, "; ") end
			out[#out + 1] = s
		end
	end
	return have, out
end

-------------------------------------------------------------------------------
--  Where a quest stands for this player
-------------------------------------------------------------------------------

-- The earliest quests still to do before this one, deepest first
local function Missing(q, have, list, seen)
	if seen[q.id] or #list >= 12 then return end
	seen[q.id] = true
	local function need(id)
		local p = Quest(id)
		if p and not seen[id] and not Done(id) and (have[id] or ForMe(p)) then
			Missing(p, have, list, seen)
			list[#list + 1] = p
		end
	end
	for _, id in ipairs(q.all) do need(id) end
	if #q.one > 0 then
		local pick
		for _, id in ipairs(q.one) do
			if Done(id) then return end
			local p = Quest(id)
			if p and ForMe(p) and (not pick or have[id]) then pick = id end
		end
		if pick then need(pick) end
	end
end

-- -> order (1 in the log, 2 available, 3 needs others first, 4 level, 5 locked, 6 done), text
local function Status(q, have)
	if have[q.id] then return 1, "IN THE QUEST LOG, " .. have[q.id] end
	local done = Done(q.id)
	if done then return 6, "DONE" end
	if done == nil then return 3, "NOT KNOWN whether it is done" end
	for _, other in ipairs(q.group > 0 and ns.qcExcl and Ids(ns.qcExcl[q.group]) or {}) do
		if other ~= q.id and (have[other] or Done(other)) then
			local o = Quest(other)
			return 5, "NOT AVAILABLE, the player chose " .. (o and o.title or "another quest") .. " instead"
		end
	end
	local list = {}
	Missing(q, have, list, {})
	local level = Call(UnitLevel, "player") or 60
	if #list > 0 then
		local t, first = {}, list[1]
		local i = 1
		while list[i] do
			local p, n = list[i], 1
			while list[i + n] and list[i + n].title == p.title and not have[list[i + n].id] do n = n + 1 end
			t[#t + 1] = p.title .. (have[p.id] and " (in the log)" or "") .. (n > 1 and " (" .. n .. " parts)" or "")
			i = i + n
		end
		local from = not have[first.id] and Who(first.starts, ((ns.qfSeen or {})[first.id] or {}).s)
		return 3, "MISSING, first do: " .. table.concat(t, " > ") .. (from and "; the first one is given by " .. from or "")
			.. (first.min and first.min > level and " from level " .. first.min or "")
	end
	if q.min and q.min > level then return 4, "MISSING, available from level " .. q.min end
	return 2, "MISSING, CAN BE PICKED UP NOW"
end

-- For the attunement steps in Extras.lua
function ns.QuestState(id)
	if Call(C_QuestLog and C_QuestLog.IsOnQuest, id) then return "in the quest log" end
	local done = Done(id)
	return done and "DONE" or done == false and "not done" or "not known"
end

local function Items(s, gear)
	local out = {}
	for id in (s or ""):gmatch("(%d+)[:%d]*") do
		local name = ns.qgItems and ns.qgItems[tonumber(id)]
		if name then out[#out + 1] = gear and format("|Hitem:%s|h[%s]|h", id, (strsplit("|", name))) or format("[%s](item:%s)", (strsplit("|", name)), id) end
	end
	return out
end

-- What the player gets and what they choose from; some quests differ by class
local function Rewards(id, gear)
	local g = F(ns.qgQuests, id)
	local get, choose = g[8], g[9]
	local _, class = Call(UnitClass, "player")
	local a, b = (";" .. (g[17] or "")):match(";" .. (class or "?") .. "=([^/;]*)/?([^;]*)")
	if a then get, choose = a, b end
	return Items(get, gear), Items(choose, gear), g
end

local function Line(q, have, full)
	local order, status = Status(q, have)
	local s = format("- %s (quest %d, level %s): %s", q.title, q.id, tostring(q.level or "?"), status)
	if order == 6 and not full then return order, s end
	local seen = (ns.qfSeen or {})[q.id] or {}
	local from, to = Who(q.starts, seen.s), Who(q.ends, seen.e)
	if from and order ~= 1 then s = s .. "; given by " .. from end
	if to and (full or order == 1) then s = s .. "; turn in to " .. to end
	if full and Has(q.text) then s = s .. "; goal: " .. q.text end
	local get, choose, g = Rewards(q.id)
	if #get > 0 then s = s .. (#get > 1 and #choose == 0 and "; rewards (all or one of them, the database is unclear): " or "; gives ") .. table.concat(get, ", ") end
	if #choose > 0 then s = s .. "; choose one of " .. table.concat(choose, ", ") end
	if full and Has(g[7]) then s = s .. "; about " .. (g[7]:match("^%d+") or "?") .. " xp" end
	if q.flags:find("d") then s = s .. "; dungeon" elseif q.flags:find("r") then s = s .. "; raid" elseif q.flags:find("g") then s = s .. "; group" end
	if not q.forever then s = s .. "; Classic data, not yet seen in Forever" end
	return order, s
end

local function List(title, ids, have, max, zone)
	local rows, seen, done = {}, {}, 0
	local level = Call(UnitLevel, "player") or 60
	for _, id in ipairs(ids) do
		local q = not seen[id] and Quest(id)
		seen[id] = true
		if q and (have[id] or ForMe(q)) and not (ns.qfRemoved and ns.qfRemoved[id]) and not (ns.qcGone and ns.qcGone[id] and not q.forever) then
			local order, s = Line(q, have)
			local skip = zone and not have[id] and ((q.level or 0) < level - TRIVIAL or order >= 4 or q.flags:find("[pe]"))
			if order == 6 then done = done + 1 end
			if not skip then rows[#rows + 1] = { order, q.level or 0, s, id } end
		end
	end
	table.sort(rows, function(a, b)
		if a[1] ~= b[1] then return a[1] < b[1] end
		if a[2] ~= b[2] then return a[2] > b[2] end
		return a[4] < b[4]
	end)
	local out = { format("\nQUESTS FOR %s (%s%d done in total):", title,
		zone and "only quests worth doing at this level that are not done; " or "quests of other factions and classes left out; ", done) }
	for i = 1, math.min(#rows, max) do out[#out + 1] = rows[i][3] end
	if #rows > max then out[#out + 1] = format("- and %d more, not listed", #rows - max) end
	if #rows == 0 then out[#out + 1] = "none in the database" end
	return table.concat(out, "\n")
end

-------------------------------------------------------------------------------
--  What the question is about
-------------------------------------------------------------------------------

local function Flat(s) return " " .. s:lower():gsub("[’']", ""):gsub("[%p%s]+", " ") .. " " end

ns.Flat = Flat

-- -> list of instance numbers
local function FindDungeons(flat)
	local out, seen = {}, {}
	local function add(id)
		if ns.dungeons and ns.dungeons[id] and not seen[id] then
			seen[id] = true
			out[#out + 1] = id
		end
	end
	for id, d in pairs(ns.dungeons or {}) do
		if flat:find(Flat((d.n:gsub("^The ", ""))), 1, true) then add(id) end
	end
	for word in flat:gmatch("%w+") do
		if word == "dm" then add((Call(UnitLevel, "player") or 60) >= 45 and 429 or 36) else add(SHORT[word]) end
	end
	table.sort(out)
	return out
end

ns.FindDungeons = FindDungeons

local function Zones()
	local out = {}
	for _, t in ipairs({ ns.qfByMap or {}, ns.qcByMap or {} }) do
		for map in pairs(t) do
			local info = Call(C_Map and C_Map.GetMapInfo, map)
			if info and info.name then out[map] = info.name end
		end
	end
	return out
end

local function ZoneQuests(map)
	local ids = Ids(ns.qfByMap and ns.qfByMap[map])
	for _, id in ipairs(Ids(ns.qcByMap and ns.qcByMap[map])) do ids[#ids + 1] = id end
	return ids
end

-- The dungeon lists leave out most class quests, so quests whose goal names the
-- dungeon are added.
local function Mentions(name, ids)
	name = Flat((name:gsub("^The ", "")))
	local texts = {}
	for i, t in ipairs(ns.qgS or {}) do if Flat(t):find(name, 1, true) then texts[i] = true end end
	for id, row in pairs(ns.qgQuests or {}) do
		local goal = row:match("^[^|]*|[^|]*|(%d+)")
		if goal and texts[tonumber(goal)] then ids[#ids + 1] = id end
	end
	return ids
end

-- Quests whose whole title is in the question, the longest titles first
local function FindQuests(flat, have, about)
	local hits, seen = {}, {}
	local function look(id)
		if seen[id] then return end
		seen[id] = true
		local q = Quest(id)
		if not q then return end
		local t = Flat(q.title)
		local words = select(2, t:gsub("%w+", ""))
		if (words >= 3 or have[id] and #t >= 7 or about and (words == 2 or #t >= 9)) and flat:find(t, 1, true) and (have[id] or ForMe(q)) then
			hits[#hits + 1] = { q = q, t = t }
		end
	end
	for id in pairs(have) do look(id) end
	for id in pairs(ns.qfQuests or {}) do look(id) end
	for id in pairs(ns.qcQuests or {}) do look(id) end
	table.sort(hits, function(a, b)
		if #a.t ~= #b.t then return #a.t > #b.t end
		return a.q.id < b.q.id
	end)
	local out = {}
	for _, h in ipairs(hits) do
		local inside = false
		for _, o in ipairs(out) do inside = inside or (o.t ~= h.t and o.t:find(h.t, 1, true)) end
		if not inside and #out < MAX_NAMED then out[#out + 1] = h end
	end
	for i, h in ipairs(out) do out[i] = h.q end
	return out
end

-- text: the question, before: the player's previous question (for "and which are missing?")
-- -> the text for Gemini, links of the rewards of the quests named in the question
function ns.DescribeQuests(text, before)
	local have, log = Log()
	local out, rewards = {}, {}
	local n = log and #log or 0
	out[1] = format("\nQUEST LOG (%s):", log and n .. " quests" or "could not be read")
	for _, line in ipairs(log or {}) do out[#out + 1] = line end

	local plain = ns.Plain(text)
	local flat, about = Flat(plain), false
	for _, w in ipairs(QUEST_WORDS) do about = about or plain:lower():find(w, 1, true) ~= nil end
	local old = before and ns.Plain(before)
	local oldFlat, oldAbout = old and Flat(old), false
	for _, w in ipairs(old and QUEST_WORDS or {}) do oldAbout = oldAbout or old:lower():find(w, 1, true) ~= nil end

	local named = FindQuests(flat, have, about)
	if #named > 0 then
		out[#out + 1] = "\nQUESTS NAMED in the question (ignore the ones that do not fit):"
		for _, q in ipairs(named) do
			local _, s = Line(q, have, true)
			out[#out + 1] = s
			local get, choose = Rewards(q.id, true)
			for _, t in ipairs({ choose, get }) do
				for _, link in ipairs(t) do if #rewards < 8 then rewards[#rewards + 1] = link end end
			end
		end
	end
	local dungeons = FindDungeons(flat)
	if not (about or oldAbout or #dungeons > 0) then return table.concat(out, "\n"), rewards end
	local names, zones = Zones(), {}
	local function zonesIn(s)
		for map, name in pairs(names) do if s:find(Flat(name), 1, true) then zones[#zones + 1] = map end end
		table.sort(zones)
	end
	zonesIn(flat)
	if #dungeons == 0 and #zones == 0 and #named == 0 and oldFlat then
		dungeons = FindDungeons(oldFlat)
		zonesIn(oldFlat)
	end
	for i = 1, math.min(#dungeons, 2) do
		local d, c = ns.dungeons[dungeons[i]], ns.dgClassic and ns.dgClassic[dungeons[i]] or {}
		out[#out + 1] = List(d.n, Mentions(d.n, Ids((d.q or "") .. " " .. (c.q or ""))), have, MAX_DUNGEON)
	end
	for i = 1, math.min(#zones, 2) do out[#out + 1] = List(names[zones[i]], ZoneQuests(zones[i]), have, MAX_ZONE, true) end
	if #dungeons == 0 and #zones == 0 and #named == 0 then
		local map = Call(C_Map and C_Map.GetBestMapForUnit, "player")
		if map and names[map] then out[#out + 1] = List(names[map] .. ", where the player is now", ZoneQuests(map), have, MAX_ZONE, true) end
	end
	return table.concat(out, "\n"), rewards
end
