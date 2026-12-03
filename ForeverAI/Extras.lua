local _, ns = ...

-- Everything beside gear verdicts and quests: talents, enchants, rotation,
-- consumables, professions, loot tables, raids, reputation, gold and the bank.
-- Data from ForeverDB.net. A short part goes with every question; the long
-- lists only when the question is about them, so that answers stay fast.

local Call = ns.Call
local Open = ns.NotSecret

-- Only this class's rotation cards are kept. The file sets a global, which would
-- get in the way of the ForeverDB addon's own.
local _, CLASS = UnitClass("player")
local cards = ForeverDB_Rotations and ForeverDB_Rotations[CLASS]
ForeverDB_Rotations = nil
do
	local keep = {}
	for k, p in pairs(ns.coachData and ns.coachData.profiles or {}) do
		if p.class == CLASS then keep[k] = p end
	end
	ns.coachData = keep
	-- Parts of the data files nothing here reads, and other classes' lists
	for _, k in ipairs({ "recipeInfo", "qfInfer", "qfItemSrc", "qfPoi", "qfArea", "qcItem", "qcDuring", "qgTitles", "talentLayout", "rotationsInfo" }) do ns[k] = nil end
	if ns.talentTrees then ns.talentTrees = { [CLASS] = ns.talentTrees[CLASS] } end
	if ns.gfEnh then ns.gfEnh = { [CLASS] = ns.gfEnh[CLASS] } end
	for _, d in pairs(ns.dungeons or {}) do d.loot = nil end
end

local function Level() return Call(UnitLevel, "player") or 60 end
local function Horde() return Call(UnitFactionGroup, "player") == "Horde" end

local function Money(c)
	c = tonumber(c) or 0
	if c >= 10000 then return format("%dg %ds", math.floor(c / 10000), math.floor(c / 100) % 100) end
	return c >= 100 and format("%ds %dc", math.floor(c / 100), c % 100) or c .. "c"
end
ns.Money = Money

local function Owned(id)
	local n = Call(C_Item and C_Item.GetItemCount, id, true)
	return type(n) == "number" and n or 0
end

local function ItemName(id)
	local d = ns.dgItems and ns.dgItems[id]
	return ns.ItemName(id) or d and strsplit("|", d) or ns.names and ns.names[id] or Call(C_Item.GetItemInfo, id)
end
local function Link(id) return format("[%s](item:%d)", ItemName(id) or "item " .. id, id) end

-------------------------------------------------------------------------------
--  Always sent: talents, missing enchants, professions, gold
-------------------------------------------------------------------------------

local function Ranks()
	local config = Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
	local out, any = {}, false
	for i, tree in ipairs(ns.talentTrees and ns.talentTrees[CLASS] or {}) do
		out[i] = { name = tree.name }
		for _, t in ipairs(tree.talents) do
			local node = config and Call(C_Traits and C_Traits.GetNodeInfo, config, t[5])
			local rank = node and (Open(node.activeRank) or Open(node.currentRank))
			if rank then any = true end
			out[i][#out[i] + 1] = { name = t[1], row = t[2], max = t[4], entry = t[6], rank = rank or 0 }
		end
	end
	return any and out or nil, config
end

local function Talents(ranks)
	if not ranks then return "TALENTS: the single talents could not be read." end
	local out = {}
	for _, tree in ipairs(ranks) do
		local t = {}
		for _, x in ipairs(tree) do
			if x.rank > 0 then t[#t + 1] = format("%s %d/%d", x.name, x.rank, x.max) end
		end
		if #t > 0 then out[#out + 1] = tree.name .. ": " .. table.concat(t, ", ") end
	end
	return "TALENTS TAKEN: " .. (#out > 0 and table.concat(out, ". ") or "none") .. "."
end

local ENCHANT = { { 1, "Head", "head" }, { 2, "Neck", "neck" }, { 3, "Shoulder", "shoulder" }, { 15, "Back", "back" },
	{ 5, "Chest", "chest" }, { 9, "Wrist", "wrist" }, { 10, "Hands", "hands" }, { 7, "Legs", "legs" }, { 8, "Feet", "feet" },
	{ 16, "Main hand" }, { 17, "Off hand" }, { 18, "Ranged" } }
local KIND = { INVTYPE_2HWEAPON = "w2h", INVTYPE_WEAPON = "w1h", INVTYPE_WEAPONMAINHAND = "w1h", INVTYPE_WEAPONOFFHAND = "w1h",
	INVTYPE_SHIELD = "shield", INVTYPE_HOLDABLE = "held", INVTYPE_RANGED = "rng", INVTYPE_RANGEDRIGHT = "rng" }

-- { { slot name, list of { enchant, level }, already enchanted } }
local function Enchants()
	local _, index = ns.Spec()
	if CLASS == "DRUID" and index == 4 then index = 2 end
	local row = ((ns.gfEnh and ns.gfEnh[CLASS] or "") .. "\n"):match("E\t" .. index .. "\traid\t([^\n]*)") or ""
	local best, out = {}, {}
	for key, list in row:gmatch("(%w+)=([^;]*)") do best[key] = list end
	for _, s in ipairs(ENCHANT) do
		local link = Call(GetInventoryItemLink, "player", s[1])
		local key = link and (s[3] or KIND[select(4, Call(C_Item.GetItemInfoInstant, link)) or ""])
		if key and best[key] then
			local list = {}
			for enh, lv in best[key]:gmatch("(%w+)%.(%w+)") do
				if tonumber(lv, 36) <= Level() then list[#list + 1] = enh end
			end
			local id = link:match("item:%d+:(%d*)")
			if #list > 0 then out[#out + 1] = { s[2], list, id ~= nil and id ~= "" and id ~= "0" } end
		end
	end
	return out
end

local function Professions()
	local out, S = {}, C_SkillInfo or {}
	local known = { ["First Aid"] = true }
	for name in pairs(ns.recipes or {}) do known[name] = true end
	for i = 1, Call(S.GetNumSkillLines or GetNumSkillLines) or 0 do
		local name, rank
		if S.GetSkillLineInfo then
			local d = Call(S.GetSkillLineInfo, i)
			if d and not Open(d.isHeader) then name, rank = Open(d.name), Open(d.rank) end
		else
			local n, header, _, r = Call(GetSkillLineInfo, i)
			if not header then name, rank = n, r end
		end
		if name and known[name] and rank then out[#out + 1] = { name, rank } out[name] = rank end
	end
	if #out == 0 and GetProfessions then   -- the list is empty while its headings are folded
		for _, p in pairs({ Call(GetProfessions) }) do
			local name, _, rank = Call(GetProfessionInfo, p)
			if name and known[name] and rank then out[#out + 1] = { name, rank } out[name] = rank end
		end
	end
	return out
end

-------------------------------------------------------------------------------
--  The bank, remembered when the player opens it
-------------------------------------------------------------------------------

local function BankBags()
	local E, list = Enum and Enum.BagIndex or {}, {}
	for i = 1, 8 do list[#list + 1] = E["CharacterBankTab_" .. i] end
	if #list == 0 then list = { -1, 5, 6, 7, 8, 9, 10 } end
	return list
end

local open = false
local function ReadBank()
	if not open or not ns.db then return end
	local items, any = {}, false
	for _, bag in ipairs(BankBags()) do
		for slot = 1, Call(C_Container and C_Container.GetContainerNumSlots, bag) or 0 do
			any = true
			local link = Call(C_Container.GetContainerItemLink, bag, slot)
			if link and ns.IsGear(link) and #items < 80 then items[#items + 1] = link end
		end
	end
	if any then ns.Me().bank = items end
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "BAG_UPDATE_DELAYED" }) do pcall(f.RegisterEvent, f, e) end
f:SetScript("OnEvent", function(_, e)
	if e == "BANKFRAME_OPENED" then open = true end
	if e == "BANKFRAME_CLOSED" then open = false else ReadBank() end
end)

local function Bank()
	local items = ns.Me().bank
	if not items then return "\nBANK: not known yet. The player has to open the bank once." end
	local out, rest = {}, 0
	for _, link in ipairs(items) do
		local r, text = ns.Rate(link)
		if r and r > -0.04 then out[#out + 1] = { r, "- " .. ns.Plain(link) .. ": " .. text } else rest = rest + 1 end
	end
	table.sort(out, function(a, b) return a[1] > b[1] or a[1] == b[1] and a[2] < b[2] end)
	local s = { format("\nGEAR IN THE BANK (as of the last bank visit; %d worse or unusable items left out):", rest) }
	for i = 1, math.min(#out, 10) do s[#s + 1] = out[i][2] end
	return #out > 0 and table.concat(s, "\n") or s[1] .. " none is as good as the worn gear"
end

-------------------------------------------------------------------------------
--  Lists sent when the question is about them
-------------------------------------------------------------------------------

local function EnchantList()
	local out = { "\nBEST ENCHANTS per slot usable now, best first (ForeverDB, raid list for this spec; what is on the item now is in its tooltip under WORN GEAR):" }
	for _, e in ipairs(Enchants()) do
		local t = {}
		for i = 1, math.min(#e[2], 3) do
			local name, what, from = strsplit("|", ns.gfEnhInfo and ns.gfEnhInfo[e[2][i]] or "")
			if name ~= "" then t[#t + 1] = format("%s = %s (%s)", name, what or "?", from or "source unknown") end
		end
		out[#out + 1] = format("- %s (%s): %s", e[1], e[3] and "has an enchant" or "NO ENCHANT", table.concat(t, " | "))
	end
	return table.concat(out, "\n")
end

local function SpecName() return (ns.Spec().name:lower():gsub("[%(%)]", "")) end

-- The coach's profile and level bracket for this spec
local function Coach()
	local name, best = SpecName(), nil
	if name:find("cat") then return nil end   -- the Feral profile is for bears
	for _, p in pairs(ns.coachData or {}) do
		if name:find(p.specName:lower(), 1, true) or p.specName:lower():find(name, 1, true) then best = p end
	end
	local level, b = Level(), nil
	for _, x in ipairs(best and best.brackets or {}) do
		if x.levels[1] <= level and (not b or x.levels[1] >= b.levels[1]) and not (b and b.levels[1] == x.levels[1]) then b = x end
	end
	return b
end

local function Known(step)
	local api = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell
	if not (api and step.ids) then return true end
	local answer
	for _, id in ipairs(step.ids) do
		local k = Call(api, id)
		if k then return true end
		if k == false then answer = false end
	end
	return answer == nil
end

local function Rotation()
	local out, name, card = {}, SpecName(), nil
	for _, s in ipairs(cards and cards.specs or {}) do
		local n = s.name:lower():gsub("[%(%)]", "")
		if not s.alt and (n == name or (name == "feral bear" and n == "feral combat")) then
			for _, c in ipairs(s.cards) do if c.level <= Level() then card = c end end
		end
	end
	if card then
		for _, part in ipairs({ { "single", "SINGLE TARGET" }, { "aoe", "SEVERAL TARGETS" } }) do
			out[#out + 1] = format("\nROTATION, %s, in order of priority (ForeverDB, %s, level %d card):", part[2],
				card.src == "sim" and "from its DPS simulator" or "from the class guide, not simulated", card.level)
			for i, step in ipairs(card[part[1]] or {}) do
				if (step.lv or 0) <= Level() then
					out[#out + 1] = format("%d. %s%s%s", i, step.a, Known(step) and "" or " (NOT LEARNED by the player)", step.n and step.n ~= "" and ": " .. step.n or "")
				end
			end
		end
		if card.tip then out[#out + 1] = "Tip: " .. card.tip end
	end
	local b = Coach()
	if b and b.priority then
		out[#out + 1] = format("\nSIMULATED PRIORITY for levels %d-%d (the order the simulator casts in):", b.levels[1], b.levels[2])
		for i, p in ipairs(b.priority) do
			out[#out + 1] = format("%d. %s%s: %s%s", i, p.name, Known(p) and "" or " (NOT LEARNED)",
				(p.why or p.when or ""):gsub("; worth [%d.]+%% of your DPS", ""), p.min_power and format(" (from %d power)", p.min_power) or "")
		end
		local cd = {}
		for _, c in ipairs(b.cooldowns or {}) do cd[#cd + 1] = c.name .. " " .. (c.use or ""):gsub("_", " ") end
		if #cd > 0 then out[#out + 1] = "Cooldowns: " .. table.concat(cd, ", ") end
		if b.sim and b.sim.limits then out[#out + 1] = "The simulator leaves out: " .. table.concat(b.sim.limits, "; ") end
	end
	return #out > 0 and table.concat(out, "\n") or "\nROTATION: no data for this spec."
end

local function TalentChoices(ranks, config)
	if not ranks then return "" end
	local _, index = ns.Spec()
	local tree = ranks[math.min(index, 3)]
	if CLASS == "DRUID" and index == 4 then tree = ranks[2] end
	local free = Call(UnitLevel, "player") and math.max(0, Level() - 9) or 0
	for _, t in ipairs(ranks) do for _, x in ipairs(t) do free = free - x.rank end end
	local out = { format("\nTALENTS NOT FULL in the %s tree (about %d points not spent; a row needs 5 points per row above it):", tree.name, math.max(0, free)) }
	for _, x in ipairs(tree) do
		if x.rank < x.max then
			local e = Call(C_Traits and C_Traits.GetEntryInfo, config, x.entry)
			local d = e and e.definitionID and Call(C_Traits.GetDefinitionInfo, e.definitionID)
			local text = d and d.spellID and Call(C_Spell and C_Spell.GetSpellDescription, d.spellID)
			out[#out + 1] = format("- row %d: %s %d/%d%s", x.row + 1, x.name, x.rank, x.max, text and text ~= "" and ": " .. ns.Plain(text):gsub("%s+", " "):sub(1, 220) or "")
		end
	end
	return table.concat(out, "\n")
end

local MAKER = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring", "Herbalism", "Mining", "Skinning", "Cooking", "First Aid" }
local WANT = {
	melee = { "Strength", "Agility", "Attack power", "Critical strike" },
	ranged = { "Agility", "Attack power", "Critical strike" },
	caster = { "Spell damage", "Intellect", "Mana regeneration", "Fire spell damage", "Frost spell damage", "Shadow spell damage", "Nature spell damage" },
	healer = { "Mana regeneration", "Intellect", "Spirit", "Maximum mana" },
	tank = { "Stamina", "Armor", "Maximum health", "Strength", "Agility" },
}

local function Consumables()
	local out, role, from = {}, ns.Spec().role, {}
	for _, c in ipairs(ns.consumables or {}) do from[c[1]] = c[5] end
	local b = Coach()
	if b and b.prepull then
		out[#out + 1] = "\nBEST CONSUMABLES AND BUFFS by simulation, strongest first:"
		for _, p in ipairs(b.prepull) do
			out[#out + 1] = p.kind == "buff" and format("- %s (party buff from a %s)", p.name, p.from or "?")
				or format("- [%s](item:%d), owned %d%s", p.name, p.id, Owned(p.id), (from[p.id] or 0) > Level() and ", only usable from level " .. from[p.id] or "")
		end
	end
	local want = {}
	for _, w in ipairs(WANT[role == "Healer" and "healer" or role == "Tank" and "tank" or role == "Caster DPS" and "caster"
		or role == "Ranged DPS" and (CLASS == "HUNTER" and "ranged" or "caster") or "melee"]) do want[w] = true end
	local best = {}
	for _, c in ipairs(ns.consumables or {}) do
		local effect = c[4]:gsub("^Well Fed: ", "")
		local ok = (want[effect] and (c[3] == "elixir" or c[3] == "potion" or c[3] == "scroll" or (c[3] == "food" and c[4]:find("^Well Fed")))) or c[3] == "flask"
		if ok and c[5] <= Level() and c[9] ~= 1 then
			local key = c[3] .. (c[3] == "flask" and c[2] or "/" .. effect)
			local o = best[key]
			if not o or c[5] > o[5] or c[5] == o[5] and c[6] > o[6] then best[key] = c end
		end
	end
	local lines = {}
	for _, c in pairs(best) do
		lines[#lines + 1] = format("- %s: [%s](item:%d), %s%s, owned %d%s", c[3], c[2], c[1], c[3] == "flask" and "flask" or c[4],
			MAKER[c[7]] and ", made with " .. MAKER[c[7]] or "", Owned(c[1]), c[3] == "flask" and "; " .. ns.DescribeLink("|Hitem:" .. c[1] .. "|h[" .. c[2] .. "]|h"):sub(1, 260) or "")
	end
	table.sort(lines)
	out[#out + 1] = "\nCONSUMABLES usable now, the highest of each kind (ForeverDB; which ones stack is not in the data):"
	out[#out + 1] = table.concat(lines, "\n")
	return table.concat(out, "\n")
end

local function Reagents(s)
	local t = {}
	for id, n in (s or ""):gmatch("(%d+):(%d+)") do
		t[#t + 1] = format("%s x%s (owned %d)", ItemName(tonumber(id)) or id, n, Owned(tonumber(id)))
	end
	return table.concat(t, ", ")
end

local function Learn(s)
	local id = (s or ""):match("^i(%d+)")
	return id and "recipe " .. (ItemName(tonumber(id)) or "item " .. id) or s == "a" and "learned automatically" or s == "t" and "trainer" or "source unknown"
end

local function Recipe(prof, r)
	return format("- %s %d: %s; needs %s; learned from: %s", prof, r[3], (r[7] or 0) > 0 and format("[%s](item:%d)", r[2], r[7]) or r[2], Reagents(r[9]), Learn(r[10]))
end

local function Recipes(flat)
	local hits = {}
	for prof, list in pairs(ns.recipes or {}) do
		for _, r in ipairs(list) do
			local t = ns.Flat(r[2])
			if #t >= 9 and flat:find(t, 1, true) then hits[#hits + 1] = { #t, Recipe(prof, r) } end
		end
	end
	table.sort(hits, function(a, b) return a[1] > b[1] or a[1] == b[1] and a[2] < b[2] end)
	local out = {}
	for i = 1, math.min(#hits, 5) do out[i] = hits[i][2] end
	return #out > 0 and "\nRECIPES named in the question:\n" .. table.concat(out, "\n") or nil
end

local function SkillUp(profs)
	local out = {}
	for _, p in ipairs(profs) do
		local now, next_ = {}, {}
		for _, r in ipairs(ns.recipes and ns.recipes[p[1]] or {}) do
			if r[3] <= 0 then   -- skill unknown
			elseif r[3] <= p[2] and r[6] > p[2] then now[#now + 1] = r elseif r[3] > p[2] and r[3] <= p[2] + 25 then next_[#next_ + 1] = r end
		end
		table.sort(now, function(a, b) return a[4] > b[4] or a[4] == b[4] and a[1] < b[1] end)
		table.sort(next_, function(a, b) return a[3] < b[3] or a[3] == b[3] and a[1] < b[1] end)
		if #now + #next_ > 0 then out[#out + 1] = format("\n%s %d, recipes that still give skill (surest first; whether the player knows them is not in the data):", p[1], p[2]) end
		for i = 1, math.min(#now, 8) do
			out[#out + 1] = Recipe(p[1], now[i]) .. (now[i][4] > p[2] and "; orange" or now[i][5] > p[2] and "; yellow" or "; green")
		end
		for i = 1, math.min(#next_, 4) do out[#out + 1] = Recipe(p[1], next_[i]) .. "; not yet, skill too low" end
	end
	return #out > 0 and table.concat(out, "\n") or "\nPROFESSION RECIPES: none for the player's professions."
end

local function Rows(list, max, title)
	table.sort(list, function(a, b) return a[1] > b[1] or a[1] == b[1] and a[2] < b[2] end)
	local out = { title }
	for i = 1, math.min(#list, max) do out[#out + 1] = list[i][2] end
	if #list == 0 then out[2] = "none" end
	if #list > max then out[#out + 1] = format("- and %d more, not listed", #list - max) end
	return table.concat(out, "\n")
end

local function Loot(id)
	local inst
	for _, i in ipairs(ns.lootDB and ns.lootDB.inst or {}) do if i.id == id then inst = i end end
	if not inst then return nil end
	local best, worse, seen, where = {}, 0, {}, {}
	for _, boss in ipairs(inst.bosses or {}) do
		for item, pct in (boss.loot or ""):gmatch("(%d+):([%d.]+):%a") do
			item = tonumber(item)
			where[item] = (where[item] and where[item] .. ", " or "") .. (boss.name or "other enemies") .. (tonumber(pct) > 0 and " about " .. pct .. "%" or "")
		end
	end
	for _, boss in ipairs(inst.bosses or {}) do
		for item, src, hidden in (boss.loot or ""):gmatch("(%d+):[%d.]+:(%a):?(%d*)") do
			item = tonumber(item)
			local key = item
			local link = "|Hitem:" .. item .. "|h[" .. (ItemName(item) or "item " .. item) .. "]|h"
			if not seen[key] and hidden ~= "1" and ns.IsGear(item) then
				seen[key] = true
				local r, text, stats = ns.Rate(link)
				if r and r > -0.04 then
					best[#best + 1] = { r, format("- %s from %s: %s; %s%s", Link(item), where[item],
						stats ~= "" and stats or "see the effect", text, src == "c" and "; Classic data" or "") }
				else
					worse = worse + 1
				end
			end
		end
	end
	if #best == 0 then return format("\nLOOT IN %s: nothing in the database beats the worn gear (%d pieces checked).", inst.name, worse) end
	return Rows(best, 16, format("\nLOOT IN %s that is better than or close to the worn gear, best first (%d other pieces are worse, unusable or have a random bonus):", inst.name, worse))
end

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- The player's standing with a faction: number 1-8, text
local function Standing(id)
	local d = Call(C_Reputation and C_Reputation.GetFactionDataByID, id)
	local r = d and Open(d.reaction)
	if not r then return nil end
	local now, top = Open(d.currentStanding), Open(d.nextReactionThreshold)
	return r, (STANDING[r] or r) .. (now and top and top > now and format(", %d to the next", top - now) or "")
end
function ns.StandingText(id)
	local r, t = Standing(tonumber(id))
	return r and "player is " .. t
end

local function Reputation(flat)
	local all, items, one = {}, {}, nil
	local side = Horde() and "H" or "A"
	local list = {}
	for _, v in ipairs(ns.lootDB and ns.lootDB.vend or {}) do
		if v.kind == "faction" and (not v.side or v.side == side) then
			list[#list + 1] = v
			if flat:find(ns.Flat(v.name), 1, true) then one = v end
		end
	end
	for _, v in ipairs(list) do
		local r, t = Standing(v.faction)
		all[#all + 1] = v.name .. ": " .. (t or "not met yet")
		if not one or one == v then
			for item, need, price in (v.items or ""):gmatch("(%d+):(%d+):(%d+)") do
				item, need = tonumber(item), tonumber(need)
				if ns.IsGear(item) then
					local ratio, text = ns.Rate("|Hitem:" .. item .. "|h[" .. (ItemName(item) or "item " .. item) .. "]|h")
					if ratio and ratio >= (one and -2 or 0.04) then
						items[#items + 1] = { ratio, format("- %s from %s, needs %s%s%s: %s", Link(item), v.name, STANDING[need] or need,
							r and (r >= need and " (REACHED)" or " (not reached)") or "", tonumber(price) > 0 and ", costs " .. Money(price) or "", text) }
					end
				end
			end
		end
	end
	return "\nREPUTATION: " .. table.concat(all, "; ") .. "\n" .. Rows(items, 14, "\nREPUTATION GEAR, best first:")
end

local function Raid(flat)
	local C, out = ns.raidCover, {}
	if not C then return nil end
	local one
	for _, r in ipairs(C.raids or {}) do
		for _, m in ipairs(r.match or {}) do if flat:find(ns.Flat((m:gsub("^The ", ""))), 1, true) then one = r end end
		if flat:find(" " .. r.key, 1, true) then one = r end
	end
	out[1] = format("\nFOREVER'S FIRST RAIDS (ForeverDB, open %s):", C.opens or "?")
	local role = ns.Spec().role
	role = role == "Tank" and "tank" or role == "Healer" and "healer" or "dps"
	for _, r in ipairs(C.raids or {}) do
		local names = {}
		for _, b in ipairs(r.bosses or {}) do names[#names + 1] = b.n end
		out[#out + 1] = format("- %s: %d players, level %d, %d tanks / %d healers / %d damage, %s lockout. Bosses: %s%s", r.n, r.size, r.lv,
			r.roles.tank, r.roles.healer, r.roles.dps, r.lockout or "?", table.concat(names, ", "), r.bossSrc and " (" .. r.bossSrc .. ")" or "")
		if r == one or (#C.raids > 0 and r.attune and not one) then
			local a = r.attune
			if a then
				out[#out + 1] = format("  Attunement: %s Owned: %s. (When a later step is done or in the log, the untracked steps before it are done.)", a.note or a.n, Owned(a.item) > 0 and "YES" or "no")
				for i, s in ipairs((a.chains[Horde() and "horde" or "alliance"] or {}).steps or {}) do
					local st = {}
					for _, q in ipairs(s.q or {}) do st[#st + 1] = ns.QuestState(q) end
					out[#out + 1] = format("  step %d: %s (%s)%s", i, s.n, s.where or "?", #st > 0 and ": " .. table.concat(st, "; ") or ": not tracked")
				end
			end
		end
		if r == one then
			for _, b in ipairs(r.bosses or {}) do
				for _, tip in ipairs(b.tips and b.tips[role] or {}) do out[#out + 1] = "  " .. b.n .. ": " .. tip .. (b.lab == "classic" and " (Classic data)" or "") end
			end
			for _, p in ipairs(r.prep or {}) do out[#out + 1] = "  Prepare: " .. p.t .. " (" .. (p.src or "?") .. ")" end
		end
	end
	if not one then for _, p in ipairs(C.prep or {}) do out[#out + 1] = "Prepare: " .. p.t .. " (" .. (p.src or "?") .. ")" end end
	return table.concat(out, "\n")
end

-------------------------------------------------------------------------------
--  What the question is about
-------------------------------------------------------------------------------

-- Beginnings of words
local TOPIC = {
	enchant = { "enchan", "enchen", "armor kit", "arcanum", "counterweight", "scope" },
	rotation = { "rotat", "priorit", "opener", "aoe", "spell", "abilit", "press", "cooldown", "cast", "how to play", "how do i play" },
	talents = { "talent", "respec", "spec ", "points" },
	consumables = { "consum", "elixir", "flask", "food", "potion", "buff", "scroll" },
	craft = { "profession", "craft", "recipe", "skill up", "skillup", "reagent", "mats", "how do i make", "how to make", "alchemy", "blacksmith", "engineering", "leatherwork", "tailoring", "cooking", "first aid" },
	loot = { "drop", "loot", "farm", "boss", "bis", "gear", "item", "upgrade", "worth", "get from", "for me" },
	rep = { "reput", "rep ", "reps ", "faction", "exalted", "revered", "honored", "friendly with" },
	raid = { "raid", "attun", "barrow", "hyjal", "onyxia", "ony " },
	dps = { "more dps", "more damage", "increase my", "improve", "my dps", "better dps", "dps low", "low dps" },
}

local function Topics(flat)
	local out, any = {}, false
	for name, words in pairs(TOPIC) do
		for _, w in ipairs(words) do
			if flat:find(" " .. w, 1, true) then out[name], any = true, true end
		end
	end
	return out, any
end

-- before: the player's previous question, for follow-ups like "and for my boots?"
function ns.DescribeExtras(text, before)
	local out = {}
	local function add(fn, ...)
		local ok, s = pcall(fn, ...)
		if ok then
			if s and s ~= "" then out[#out + 1] = s end
		else
			ns.Print("A part of the data failed: " .. tostring(s))
		end
	end
	local okT, ranks, config = pcall(Ranks)
	if not okT then ranks = nil end
	add(Talents, ranks)
	local okP, profs = pcall(Professions)
	profs = okP and profs or {}
	add(function()
		local t = {}
		for _, p in ipairs(profs) do t[#t + 1] = p[1] .. " " .. p[2] end
		local money = Call(GetMoney)
		return "PROFESSIONS: " .. (#t > 0 and table.concat(t, ", ") or "none or unreadable") .. ". GOLD: " .. (money and Money(money) or "unknown") .. "."
	end)
	add(function()
		local t = {}
		for _, e in ipairs(Enchants()) do if not e[3] then t[#t + 1] = e[1] end end
		return "SLOTS WITHOUT AN ENCHANT that could have one: " .. (#t > 0 and table.concat(t, ", ") or "none") .. "."
	end)
	add(Bank)

	local flat = ns.Flat(ns.Plain(text))
	local t, any = Topics(flat)
	local places = ns.FindDungeons(flat)
	if not any and #places == 0 and before and #flat < 70 then
		flat = ns.Flat(ns.Plain(before)) .. flat
		t = Topics(flat)
		places = ns.FindDungeons(flat)
	end
	if t.enchant or t.dps then add(EnchantList) end
	if t.rotation or t.dps then add(Rotation) end
	if t.talents then add(TalentChoices, ranks, config) end
	if t.consumables or t.dps or (t.raid and not flat:find("attun", 1, true)) then add(Consumables) end
	add(Recipes, flat)
	if t.craft then add(SkillUp, profs) end
	if t.loot then for i = 1, math.min(#places, 2) do add(Loot, places[i]) end end
	if t.rep then add(Reputation, flat) end
	if t.raid then add(Raid, flat) end
	return table.concat(out, "\n")
end
