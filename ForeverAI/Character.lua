local _, ns = ...

-- Collects what Gemini gets to know: class, level, talents, stats, worn gear,
-- gear in the bags and, with GearQuest Forever installed, its upgrade list.
-- The character's name is never included.

local function Secret(v) return issecretvalue and issecretvalue(v) or false end

-- Calls an API that may be missing, fail, or return secret values (then nil).
local function Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local r = { pcall(fn, ...) }
	if not r[1] then return nil end
	for i = 2, 10 do
		if Secret(r[i]) then return nil end
	end
	return unpack(r, 2, 10)
end
ns.Call = Call
function ns.NotSecret(v) if not Secret(v) then return v end end

-- Game text with colour codes, textures and links -> plain text.
-- Item links become [Name](item:123).
function ns.Plain(s)
	s = s:gsub("|Hitem:(%d+).-|h%[?(.-)%]?|h", "[%2](item:%1)")
	s = s:gsub("|H.-|h(.-)|h", "%1")
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "")
	s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|n", " "):gsub("||", "|")
	return s
end

-- "^<" drops "<Made by ...>", so crafters' names stay out as well.
local SKIP = { "^<", "^Sell Price", "^Durability", "^\"", "^%s*$" }

local function Useful(line)
	for _, p in ipairs(SKIP) do
		if line:find(p) then return false end
	end
	return true
end

-- Tooltip data -> "line; line; line" (without line one, the name).
local function TooltipText(data)
	if not (data and data.lines) then return "" end
	local out = {}
	for i = 2, #data.lines do
		local l, r = data.lines[i].leftText, data.lines[i].rightText
		if not Secret(l) and l then
			local t = ns.Plain(l)
			if not Secret(r) and r and r ~= "" then t = t .. " " .. ns.Plain(r) end
			if Useful(t) then out[#out + 1] = t end
		end
	end
	return table.concat(out, "; ")
end

local TI = C_TooltipInfo or {}

-- One tooltip is needed many times per question.
local tips = {}
function ns.ForgetTips()
	tips = {}
	ns.ForgetItems()
end

function ns.DescribeLink(link)
	if not tips[link] then tips[link] = ns.ReadLink(link) end
	return tips[link]
end

function ns.ReadLink(link)
	local text = TooltipText(Call(TI.GetHyperlink, link:match("|H(.-)|h") or link))
	return ns.Plain(link) .. ": " .. (text ~= "" and text or "no stats available")
end

local SLOTS = {
	{ 1, "Head" }, { 2, "Neck" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" },
	{ 9, "Wrist" }, { 10, "Hands" }, { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" },
	{ 11, "Finger 1" }, { 12, "Finger 2" }, { 13, "Trinket 1" }, { 14, "Trinket 2" },
	{ 16, "Main hand" }, { 17, "Off hand" }, { 18, "Ranged/relic" },
}

-- { { name, points } } in the order of the talent trees
function ns.TalentTrees()
	local configID = Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
	local config = configID and Call(C_Traits and C_Traits.GetConfigInfo, configID)
	local out = {}
	for _, treeID in ipairs(config and config.treeIDs or {}) do
		local groups, names = {}, {}
		for _, d in ipairs(Call(C_Traits.GetGroupDisplayInfoByTreeID, treeID) or {}) do
			groups[#groups + 1] = d.groupID
			names[d.groupID] = d.displayName
		end
		if #groups > 0 then
			for _, g in ipairs(Call(C_Traits.GetGroupCurrencyInfo, configID, groups) or {}) do
				local c = g.currencyInfos and g.currencyInfos[1]
				local spent = c and c.spent or 0
				if names[g.traitNodeGroupID] and not Secret(spent) then
					out[#out + 1] = { name = names[g.traitNodeGroupID], points = spent }
				end
			end
		end
	end
	return out
end

local function Talents()
	local out = {}
	for _, t in ipairs(ns.TalentTrees()) do out[#out + 1] = t.name .. " " .. t.points end
	return #out > 0 and table.concat(out, ", ") or "unknown"
end

local function Stats()
	local out = {}
	local function add(label, v, fmt)
		if type(v) == "number" then out[#out + 1] = label .. " " .. format(fmt or "%d", fmt and v or math.floor(v + 0.5)) end
	end
	local PCT = "%.2f%%"
	for i, name in ipairs({ "Strength", "Agility", "Stamina", "Intellect", "Spirit" }) do
		local _, total = Call(UnitStat, "player", i)
		add(name, total)
	end
	add("Health", (Call(UnitHealthMax, "player")))
	if Call(UnitPowerType, "player") == 0 then add("Mana", (Call(UnitPowerMax, "player", 0))) end
	local _, armor = Call(UnitResistance, "player", 0)
	add("Armor", armor)
	local b, p, n = Call(UnitAttackPower, "player")
	if b then add("Attack power", b + (p or 0) + (n or 0)) end
	b, p, n = Call(UnitRangedAttackPower, "player")
	if b then add("Ranged attack power", b + (p or 0) + (n or 0)) end
	add("Melee crit", (Call(GetCritChance)), PCT)
	add("Ranged crit", (Call(GetRangedCritChance)), PCT)
	local dmg, crit
	for school = 2, 7 do
		local d, c = (Call(GetSpellBonusDamage, school)), (Call(GetSpellCritChance, school))
		if d then dmg = math.max(dmg or 0, d) end
		if c then crit = math.max(crit or 0, c) end
	end
	add("Spell damage (best school)", dmg)
	add("Healing bonus", (Call(GetSpellBonusHealing)))
	add("Spell crit (best school)", crit, PCT)
	add("Dodge", (Call(GetDodgeChance)), PCT)
	add("Parry", (Call(GetParryChance)), PCT)
	add("Block", (Call(GetBlockChance)), PCT)
	return table.concat(out, ", ")
end

local NOT_GEAR = {
	[""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_NON_EQUIP = true, INVTYPE_BAG = true,
	INVTYPE_AMMO = true, INVTYPE_QUIVER = true, INVTYPE_BODY = true, INVTYPE_TABARD = true,
}

function ns.IsGear(link)
	local equip = select(4, Call(C_Item.GetItemInfoInstant, link))
	return equip ~= nil and not NOT_GEAR[equip]
end

-- Links of up to 25 pieces of gear in the bags
local function BagGear()
	local out = {}
	for bag = 0, 4 do
		for slot = 1, (Call(C_Container and C_Container.GetContainerNumSlots, bag) or 0) do
			local link = Call(C_Container.GetContainerItemLink, bag, slot)
			local equip = link and select(4, Call(C_Item.GetItemInfoInstant, link))
			if equip and not NOT_GEAR[equip] then
				out[#out + 1] = link
				if #out >= 25 then return out end
			end
		end
	end
	return out
end

-- GearQuest Forever (a separate addon) knows Forever's items, where they come
-- from and how they rank for this class, spec, level and faction.
local GQ_SLOTS = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs",
	"Feet", "Finger", "Trinket", "MainHand", "SecondaryHand", "Ranged" }

local function Upgrades(out)
	local D = _G.GearQuest and _G.GearQuest.Data
	if not (D and D.GetTopUpgradesForSlot) then return end
	pcall(D.EnsureClassLoaded, D, (select(2, UnitClass("player"))))
	local found = {}
	for _, slot in ipairs(GQ_SLOTS) do
		local ok, list = pcall(D.GetTopUpgradesForSlot, D, slot, 2)
		for i = 1, math.min(ok and type(list) == "table" and #list or 0, 2) do
			local line = Call(function()
				local e = list[i]
				local audit = D:GetForeverAudit(e.itemId)
				local tip = {}
				for t in ((audit and audit.tip or "") .. "\n"):gmatch("(.-)\n") do
					if Useful(t) then tip[#tip + 1] = t end
				end
				if e.suffixRange then tip[#tip + 1] = "random roll " .. tostring(e.suffixRange) end
				return format("- %s: [%s](item:%d): %s | Source: %s%s", slot,
					D:GetEntryDisplayName(e) or "?", e.itemId, table.concat(tip, "; "),
					ns.Plain(tostring(e.instructions or e.sourceType or "unknown")):sub(1, 220),
					e.zone and (" (" .. tostring(e.zone) .. ")") or "")
			end)
			if line then found[#found + 1] = line end
		end
	end
	if #found == 0 then return end
	out[#out + 1] = "\nOTHER IDEAS from the GearQuest addon. Its ranking is sometimes wrong, so treat these as unchecked ideas only:"
	for _, line in ipairs(found) do out[#out + 1] = line end
end

-- text: the question as typed, links: the items linked in it, before: the previous question
function ns.Describe(text, links, before)
	ns.ForgetTips()
	local out, bags, have = {}, BagGear(), {}
	local spec, _, picked, guess = ns.Spec()
	local _, faction = Call(UnitFactionGroup, "player")
	out[#out + 1] = format("CHARACTER: level %s %s %s, %s. Talent points: %s.",
		tostring(Call(UnitLevel, "player") or "?"), tostring(Call(UnitRace, "player") or "?"),
		tostring(Call(UnitClass, "player") or "?"), tostring(faction or "?"), Talents())
	if spec then
		out[#out + 1] = format("SPEC used for the verdicts: %s (%s)%s. Content: %s.", spec.name, spec.role,
			picked and ", chosen by the player" or guess and ", a guess because no talents could be read" or ", from the talents",
			ns.Me().pvp and "PvP" or "group content (raids and dungeons)")
	end
	out[#out + 1] = "STATS (current buffs included): " .. Stats()
	local now, cap, white, label = ns.Hit()
	if cap then
		out[#out + 1] = format("HIT: %s now. Cap for %s: %d%%%s. 10 hit rating = 1%%.%s", now and format("%.1f%%", now) or "unknown", label, cap,
			white and format("; white hits when dual wielding keep gaining up to %d%%, at roughly half the value", white) or "; more than that is wasted",
			now and (now >= cap and " The cap is REACHED." or format(" %.1f%% missing to the cap.", cap - now)) or "")
	end
	out[#out + 1] = "\nWORN GEAR:"
	for _, s in ipairs(SLOTS) do
		local link = Call(GetInventoryItemLink, "player", s[1])
		if link then
			local text = TooltipText(Call(TI.GetInventoryItem, "player", s[1]))
			out[#out + 1] = s[2] .. ": " .. (text ~= "" and (ns.Plain(link) .. ": " .. text) or ns.DescribeLink(link))
		else
			out[#out + 1] = s[2] .. ": empty"
		end
	end
	out[#out + 1] = "\nGEAR IN BAGS:"
	for _, link in ipairs(bags) do out[#out + 1] = "- " .. ns.DescribeLink(link) end
	if #bags == 0 then out[#out + 1] = "none" end

	-- Items typed by name: the player's own copy when there is one, else the database's.
	local asked, known = {}, {}
	for _, link in ipairs(bags) do have[link:match("item:(%d+)")] = link end
	for _, s in ipairs(SLOTS) do
		local link = Call(GetInventoryItemLink, "player", s[1])
		if link then have[link:match("item:(%d+)")] = link end
	end
	for _, link in ipairs(links) do
		asked[#asked + 1] = link
		known[link:match("item:(%d+)")] = true
	end
	local named = {}
	local typed = text:gsub("|c.-|Hitem:.-|h.-|h|r", " "):gsub("|Hitem:.-|h.-|h", " ")
	for _, link in ipairs(ns.Call(ns.FindNamed, typed) or {}) do
		local id = link:match("item:(%d+)")
		if not known[id] then
			known[id] = true
			asked[#asked + 1] = have[id] or link
			if not have[id] then
				named[#named + 1] = "- " .. ns.DescribeLink(link) .. " | Database stats: " .. ns.DataStats(link)
			end
		end
	end
	-- The quest log; rewards of quests named in the question are judged like linked items.
	local okQ, quests, rewards = pcall(ns.DescribeQuests, text, before)
	if okQ then
		for _, link in ipairs(rewards) do
			local id = link:match("item:(%d+)")
			local equip = select(4, Call(C_Item.GetItemInfoInstant, tonumber(id)))
			if not known[id] and equip and not NOT_GEAR[equip] then
				known[id] = true
				asked[#asked + 1] = have[id] or link
				named[#named + 1] = "- (quest reward) " .. ns.DescribeLink(link) .. " | Database stats: " .. ns.DataStats(link)
			end
		end
	else
		ns.Print("Quest log failed: " .. tostring(quests))
	end
	if #named > 0 then
		out[#out + 1] = "\nITEMS the player may mean (matched by name, ignore the ones that do not fit the question; a random \"of the ...\" bonus is unknown unless the item is linked):"
		for _, line in ipairs(named) do out[#out + 1] = line end
	end
	if spec then
		for _, part in ipairs({ { ns.Verdicts, asked, bags }, { ns.Finder } }) do
			local ok, s = pcall(part[1], part[2], part[3])
			if ok then out[#out + 1] = s else ns.Print("Calculation failed: " .. tostring(s)) end
		end
	end
	Upgrades(out)
	if okQ then out[#out + 1] = quests end
	local okE, extras = pcall(ns.DescribeExtras, text, before)
	if okE then out[#out + 1] = "\n" .. extras else ns.Print("Extra data failed: " .. tostring(extras)) end
	return table.concat(out, "\n")
end
