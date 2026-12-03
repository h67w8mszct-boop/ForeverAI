local _, ns = ...

-- Works out gear verdicts, so that Gemini only has to explain them.
-- Item stats, stat weights, slot lists and sources: Data from ForeverDB.net
-- (https://foreverdb.net), see Data\LICENSE.txt.
--
-- An item here: { id, name, link, inv (inventory type number), class, sub, req, stats = { [stat] = n }, dps, armor }

local Call = ns.Call

local STAT = { [4] = "Strength", [3] = "Agility", [7] = "Stamina", [5] = "Intellect", [6] = "Spirit",
	[38] = "Attack Power", [39] = "Ranged Attack Power", [32] = "Crit Rating", [31] = "Hit Rating",
	[36] = "Haste Rating", [37] = "Expertise Rating", [45] = "Spell Power", [42] = "Spell Damage",
	[41] = "Healing", [43] = "Mana per 5 sec", [47] = "Spell Penetration", [12] = "Defense Rating",
	[13] = "Dodge Rating", [14] = "Parry Rating", [15] = "Block Rating", [48] = "Block Value",
	[84] = "Holy Damage", [85] = "Fire Damage", [86] = "Nature Damage", [87] = "Frost Damage",
	[88] = "Shadow Damage", [89] = "Arcane Damage" }
local ORDER = { 4, 3, 7, 5, 6, 38, 39, 32, 31, 36, 37, 45, 42, 41, 43, 47, 12, 13, 14, 15, 48, 84, 85, 86, 87, 88, 89 }

-- GetItemStats names without ITEM_MOD_ and _SHORT.
local API = { STRENGTH = 4, AGILITY = 3, STAMINA = 7, INTELLECT = 5, SPIRIT = 6, ATTACK_POWER = 38,
	RANGED_ATTACK_POWER = 39, CRIT_RATING = 32, HIT_RATING = 31, HASTE_RATING = 36, EXPERTISE_RATING = 37,
	SPELL_POWER = 45, SPELLPOWER = 45, SPELL_DAMAGE_DONE = 42, SPELL_HEALING_DONE = 41, MANA_REGENERATION = 43,
	POWER_REGEN0 = 43, SPELL_PENETRATION = 47, DEFENSE_SKILL_RATING = 12, DODGE_RATING = 13, PARRY_RATING = 14,
	BLOCK_RATING = 15, BLOCK_VALUE = 48, HOLY_SPELL_POWER = 84, FIRE_SPELL_POWER = 85, NATURE_SPELL_POWER = 86,
	FROST_SPELL_POWER = 87, SHADOW_SPELL_POWER = 88, ARCANE_SPELL_POWER = 89 }

local INV = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5,
	INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10,
	INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12, INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15,
	INVTYPE_CLOAK = 16, INVTYPE_2HWEAPON = 17, INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22,
	INVTYPE_HOLDABLE = 23, INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26, INVTYPE_RELIC = 28 }
-- Inventory type -> equipment slot(s)
local WORN = { [1] = { 1 }, [2] = { 2 }, [3] = { 3 }, [5] = { 5 }, [6] = { 6 }, [7] = { 7 }, [8] = { 8 }, [9] = { 9 },
	[10] = { 10 }, [11] = { 11, 12 }, [12] = { 13, 14 }, [15] = { 18 }, [16] = { 15 }, [25] = { 18 }, [26] = { 18 }, [28] = { 18 } }
local SLOTNAME = { "Head", "Neck", "Shoulder", "", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "Finger", "Finger",
	"Trinket", "Trinket", "Back", "Main hand", "Off hand", "Ranged/relic" }
local RANGED = { [15] = true, [25] = true, [26] = true }
local OFFHAND = { [14] = true, [22] = true, [23] = true }

-------------------------------------------------------------------------------
--  Items
-------------------------------------------------------------------------------

local function FromData(id)
	local line = ns.gear and ns.gear[id]
	if not line then return nil end
	local inv, class, sub, req, stats, dps, armor = line:match("^(%-?%d*);(%-?%d*);(%-?%d*);(%-?%d*);([^;]*);([%d.]*);([%d.]*)")
	if not inv then return nil end
	inv = tonumber(inv)
	local it = { id = id, inv = inv == 20 and 5 or inv, class = tonumber(class), sub = tonumber(sub),
		req = tonumber(req) or 0, stats = {}, dps = (tonumber(dps) or 0) / 10, armor = tonumber(armor) or 0 }
	for k, v in stats:gmatch("(%d+):(%-?[%d.]+)") do it.stats[tonumber(k)] = tonumber(v) end
	return it
end

-- The game's numbers for this very item, needed for random "of the ..." bonuses.
local function FromGame(link)
	local get = C_Item and C_Item.GetItemStats or GetItemStats
	local raw = Call(get, link)
	local stats, dps, armor, any = {}, nil, nil, false
	for k, v in pairs(type(raw) == "table" and raw or {}) do
		if type(v) == "number" and not (issecretvalue and issecretvalue(v)) then
			local id = API[(k:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""))]
			if id then
				stats[id], any = (stats[id] or 0) + v, true
			elseif k:find("DAMAGE_PER_SECOND") then dps = v
			elseif k == "RESISTANCE0_NAME" then armor = v end
		end
	end
	return stats, dps, armor, any
end

local function ReadItem(link)
	local id = tonumber(link:match("item:(%d+)"))
	if not id then return nil end
	local fields = {}
	for v in (link:match("item:([%-%d:]+)") .. ":"):gmatch("(%-?%d*):") do fields[#fields + 1] = tonumber(v) or 0 end
	local suffix = (fields[7] or 0) ~= 0
	local varies = suffix or (fields[13] or 0) ~= 0
	local it = FromData(id)
	if varies or not it then
		local stats, dps, armor, any = FromGame(link)
		if not it then
			local _, _, _, equip, _, class, sub = Call(C_Item.GetItemInfoInstant, link)
			if not INV[equip or ""] then return nil end
			it = { id = id, inv = INV[equip], class = class, sub = sub, stats = {}, dps = 0, armor = 0,
				req = select(5, Call(C_Item.GetItemInfo, link)) or 0 }
		end
		it.unread = suffix and not any and next(it.stats) == nil
		if any then it.stats = stats end
		it.dps, it.armor = dps or it.dps, armor or it.armor
	end
	it.link = link
	it.name = ns.Plain(link):match("%[(.-)%]%(item") or Call(C_Item.GetItemInfo, link) or ("item " .. id)
	return it
end

local items = {}
local function Item(link)
	if items[link] == nil then items[link] = ReadItem(link) or false end
	return items[link] or nil
end
function ns.ForgetItems() items = {} end

local function Worn(slot)
	local link = Call(GetInventoryItemLink, "player", slot)
	return link and Item(link)
end

local function Tag(it) return format("[%s](item:%d)", it.name or "?", it.id) end

local function Num(v) return (format("%.1f", v):gsub("%.0$", "")) end

local function StatText(it)
	local out = {}
	if it.dps > 0 then out[#out + 1] = Num(it.dps) .. " DPS" end
	if it.armor > 0 then out[#out + 1] = Num(it.armor) .. " Armor" end
	for _, k in ipairs(ORDER) do
		if it.stats[k] then out[#out + 1] = format("%s%s %s", it.stats[k] > 0 and "+" or "", Num(it.stats[k]), STAT[k]) end
	end
	return table.concat(out, ", ")
end

-------------------------------------------------------------------------------
--  Class, spec and weights
-------------------------------------------------------------------------------

local specs, pools
local function Load()
	if specs then return end
	specs, pools = {}, {}
	local _, class = UnitClass("player")
	for line in ((ns.gfClass and ns.gfClass[class] or "") .. "\n"):gmatch("(.-)\n") do
		local kind, a, b, c, d = strsplit("\t", line)
		if kind == "S" then
			specs[tonumber(a)] = { name = b, role = c, style = d, w = {} }
		elseif kind == "W" then
			local w = {}
			for k, v in c:gmatch("(%w+)=([%d.]+)") do w[tonumber(k) or k] = tonumber(v) end
			specs[tonumber(a)].w[b] = w
		elseif kind == "P" then
			pools[a] = b
		end
	end
	ns.gfClass = nil   -- the other classes' lists are not needed
	if class == "WARRIOR" and specs[2] then
		-- A second opinion for Fury: MythicSim's simulated values (mythicsim.com, client build 70707, level 60
		-- raid boss, below the hit cap). It gives no value for weapon damage, so that one is ForeverDB's.
		specs[2].sim = { [4] = 1, [3] = 0.82, [38] = 0.45, [32] = 1.05, [31] = 0.76, [36] = 0.96, [37] = 1.21, dps = specs[2].w.raid.dps }
	end
	if class == "DRUID" and specs[2] then
		-- ForeverDB's Feral weights are for bears. These cat weights are ForeverAI's own estimate.
		specs[2].name, specs[2].tree = "Feral (bear)", "Feral Combat"
		local function Cat(hit, sta, armor)
			return { [4] = 1, [3] = 0.9, [38] = 0.5, [31] = hit, [32] = 1.1, [37] = 0.8, [36] = 0.5, [7] = sta, armor = armor }
		end
		specs[4] = { name = "Feral (cat)", role = "Melee DPS", style = "any",
			w = { raid = Cat(1.4, 0.1), pvp = Cat(1.1, 0.9, 0.02) } }
	end
end

function ns.Specs() Load() return specs end

-- The spec picked in the window, else the tree with the most talent points.
function ns.Spec()
	Load()
	local pick = ns.Me().spec
	if pick and specs[pick] then return specs[pick], pick, true end
	local best, most = nil, 0
	for i, t in ipairs(ns.TalentTrees()) do
		if t.points > most then
			local index = specs[i] and i
			for k, s in ipairs(specs) do
				if t.name == (s.tree or s.name) then index = k end
			end
			best, most = index, t.points
		end
	end
	if best == 2 and specs[4] then best = 4 end
	if not best then
		for i = 1, 3 do
			if specs[i] and specs[i].role:find("DPS") then best = i break end
		end
	end
	return specs[best or 1], best or 1, false, most == 0
end

-- One answer only: how good the item is at the spec's job. Damage specs ignore Stamina and armor.
local function Weights(spec)
	local w = spec.w[ns.Me().pvp and "pvp" or "raid"]
	if ns.Me().pvp or not spec.role:find("DPS") then return w end
	local out = {}
	for k, v in pairs(w) do
		if k ~= 7 and k ~= "armor" then out[k] = v end
	end
	return out
end

local function OnlyDamage() return not ns.Me().pvp and ns.Spec().role:find("DPS") ~= nil end

-- Effects in the item's tooltip, see Effects.lua
local function Effects(it)
	if it.fx then return it.fx end
	local out = {}
	if it.link then
		for line in (ns.DescribeLink(it.link) .. "; "):gmatch("(.-); ") do
			line = line:gsub("^.-%(item:%d+%): ", "")
			local ok, fx = pcall(ns.Effect, line)
			if not ok then fx = line:find("^%a+: ") and { line = line, stats = {}, pts = 0, unknown = true } end
			if fx then out[#out + 1] = fx end
		end
	end
	it.fx = out
	return out
end

local function Score(it, w, role, off)
	local s = it.armor * (w.armor or 0)
	for k, v in pairs(it.stats) do s = s + v * (w[k] or 0) end
	-- A ranged spec's damage comes from the ranged weapon, everyone else's from the hands.
	if w.dps and (role == "Ranged DPS") == (RANGED[it.inv] or false) then s = s + it.dps * w.dps * (off and 0.5 or 1) end
	for _, fx in ipairs(Effects(it)) do
		if fx.up then s = s + ns.EffectWorth(fx, w, fx.up) end
	end
	return s
end

-------------------------------------------------------------------------------
--  Hit cap. Forever: 10 hit rating = 1%. Never missing a raid boss takes 8%
--  (melee and ranged), 17% (spells) or 27% (white hits when dual wielding);
--  5%, 4% and 24% against players of your level. Source: foreverdb.net/stats.
-------------------------------------------------------------------------------

local BEYOND = 0.55   -- worth of hit past 8% when dual wielding ("a little over half", conquestcapped.com)

-- current hit % (nil when the game hides it), cap, second cap when dual wielding, what it is for
function ns.Hit()
	local spec, pvp = ns.Spec(), ns.Me().pvp
	local id, mod, cap, label
	if spec.role == "Healer" then return nil end
	if spec.role == "Caster DPS" then
		id, mod, cap, label = CR_HIT_SPELL or 8, GetSpellHitModifier, pvp and 4 or 17, "spells"
	elseif spec.role == "Ranged DPS" then
		id, mod, cap, label = CR_HIT_RANGED or 7, GetRangedHitModifier, pvp and 5 or 8, "ranged attacks"
	else
		id, mod, cap, label = CR_HIT_MELEE or 6, GetHitModifier, pvp and 5 or 8, "melee abilities"
	end
	local rating, other = Call(GetCombatRatingBonus, id), Call(mod)
	local now = type(rating) == "number" and rating + (type(other) == "number" and other or 0) or nil
	local oh = Worn(17)
	local dual = label == "melee abilities" and (spec.style == "dw" or (oh and oh.class == 2))
	return now, cap, dual and (pvp and 24 or 27) or nil, label
end

local function HitRating(list)
	local n = 0
	for _, it in ipairs(list) do n = n + (it.stats[31] or 0) end
	return n
end

-- What "rating" adds to a character with "base" % hit, in points that fully count.
local function UsefulHit(base, rating)
	local _, cap, white = ns.Hit()
	local function worth(h)
		return math.min(h, cap) + (white and BEYOND * math.max(0, math.min(h, white) - cap) or 0)
	end
	return 10 * (worth(base + rating / 10) - worth(base))
end

-- Set bonuses with these numbers of pieces: list of { set, pieces needed, effect }
local function Active(count)
	local out = {}
	for set, n in pairs(count) do
		for _, b in ipairs(ns.SetBonuses(set)) do
			if n >= b[1] then out[#out + 1] = { set, b[1], b[2] } end
		end
	end
	return out
end

local function Add(count, list)
	local out = {}
	for k, v in pairs(count) do out[k] = v end
	for _, it in ipairs(list) do
		local set = ns.SetOf(it.id)
		if set then out[set] = (out[set] or 0) + 1 end
	end
	return out
end

-- Points and hit rating of the active set bonuses
local function SetWorth(count, w)
	local s, hit = 0, 0
	for _, b in ipairs(Active(count)) do
		local fx = b[3]
		if fx.up then
			s = s + ns.EffectWorth(fx, w, fx.up)
			if fx.up == 1 then hit = hit + (fx.stats[31] or 0) end
		end
	end
	return s, hit
end

-- The character without the worn items that would be replaced:
-- { hit = hit % (nil when hidden), count = { [set] = pieces } }
local function Base(old)
	local gone, rest = {}, {}
	for _, it in ipairs(old) do gone[it.id] = (gone[it.id] or 0) + 1 end
	for slot = 1, 18 do
		local it = slot ~= 4 and Worn(slot)
		if it then
			if (gone[it.id] or 0) > 0 then gone[it.id] = gone[it.id] - 1 else rest[#rest + 1] = it end
		end
	end
	local base = { count = Add({}, rest) }
	local now, cap = ns.Hit()
	if now and cap then
		local _, with = SetWorth(Add(base.count, old), {})
		local _, without = SetWorth(base.count, {})
		base.hit = now - (HitRating(old) + with - without) / 10
	end
	return base
end

-- Hit rating these items bring, set bonuses included
local function HitWith(list, base)
	local _, with = SetWorth(Add(base.count, list), {})
	local _, without = SetWorth(base.count, {})
	return HitRating(list) + with - without
end

local function Sum(list, w, role, off, base)
	local s = 0
	for i, it in ipairs(list) do s = s + Score(it, w, role, off or i == 2) end
	s = s + SetWorth(Add(base.count, list), w) - SetWorth(base.count, w)
	local rating = HitWith(list, base)
	if base.hit and rating ~= 0 and w[31] then s = s + w[31] * (UsefulHit(base.hit, rating) - rating) end
	return s
end

local function Ratio(new, old)
	local top = math.max(math.abs(new), math.abs(old))
	return top > 0 and (new - old) / top or nil
end

local function Word(r)
	if not r then return "CANNOT BE JUDGED BY STATS" end
	if r >= 0.12 then return "CLEARLY BETTER" end
	if r >= 0.04 then return "SLIGHTLY BETTER (close)" end
	if r > -0.04 then return "TOO CLOSE TO CALL" end
	if r > -0.12 then return "SLIGHTLY WORSE (close)" end
	return "CLEARLY WORSE"
end

-- worn: the worn items either of them would replace
local function Words(a, b, off, worn)
	local spec, base = ns.Spec(), Base(worn)
	local function ratio(w) return Ratio(Sum(a, w, spec.role, off, base), Sum(b, w, spec.role, off, base)) end
	local job = ns.Me().pvp and "PvP" or spec.role == "Tank" and "Tanking" or spec.role == "Healer" and "Healing" or "DPS"
	local r = ratio(Weights(spec))
	local text = job .. ": " .. Word(r)
	local sim = spec.sim and not ns.Me().pvp and ratio(spec.sim)
	if r and sim and ((r >= 0.04 and sim <= -0.04) or (r <= -0.04 and sim >= 0.04)) then
		-- Below the cap ForeverDB decides: 1% hit should be worth about as much as 1% crit there and costs less
		-- rating, which fits its weights and not the simulation. Otherwise it stays open.
		local now, cap = ns.Hit()
		if now and now < cap then
			text = text .. " (one simulation, MythicSim, rates hit lower and prefers the other item)"
		else
			text = format("%s: SOURCES DISAGREE (ForeverDB stat weights say %s, the MythicSim simulation says %s)", job, Word(r), Word(sim))
		end
	end
	local ha, hb = HitWith(a, base), HitWith(b, base)
	local now, cap = ns.Hit()
	if ha ~= hb and cap then
		text = text .. (base.hit and format(". Total hit %.1f%% with it, %.1f%% with the other, cap %d%%", base.hit + ha / 10, base.hit + hb / 10, cap)
			or ". Hit could not be read, so the cap is NOT considered")
	end
	return text
end

local function Change(a, b)
	local out = {}
	local function total(list, k)
		local n = 0
		for _, it in ipairs(list) do n = n + (type(k) == "string" and it[k] or it.stats[k] or 0) end
		return n
	end
	local function add(k, label)
		local d = total(a, k) - total(b, k)
		if math.abs(d) >= 0.05 then out[#out + 1] = (d > 0 and "+" or "") .. Num(d) .. " " .. label end
	end
	if #a == 1 and #b == 1 then add("dps", "weapon DPS") end
	local damage = OnlyDamage()
	if not damage then add("armor", "Armor") end
	for _, k in ipairs(ORDER) do
		if not (damage and k == 7) then add(k, STAT[k]) end
	end
	return #out > 0 and table.concat(out, ", ") or "no difference in stats"
end

-- Effects that were estimated, how often a conditional one must be active to
-- decide the comparison, and what is left out. a instead of b, worn: see Words.
local function Caveat(a, b, off, worn)
	local out = {}
	local spec = ns.Spec()
	local w, base = Weights(spec), Base(worn)
	local lead = Sum(a, w, spec.role, off, base) - Sum(b, w, spec.role, off, base)
	local main = 1
	for _, k in ipairs({ 4, 3, 45, 41, 7 }) do
		if (w[k] or 0) >= 1 then main = k break end
	end
	main = STAT[main] or "main stat points"

	-- side 1: the effect belongs to a, side 2: to b
	local function tell(fx, side, what)
		what = what .. " \"" .. fx.line .. "\""
		local behind = side == 1 and -lead or lead
		if fx.idle then
			out[#out + 1] = what .. ": no effect on raid damage, counted as nothing"
		elseif fx.up then
			local worth = ns.EffectWorth(fx, w, fx.up)
			out[#out + 1] = format("COUNTED: %s is worth about %s %s on average (%s)", what, Num(worth), main, fx.why)
		elseif fx.unknown then
			out[#out + 1] = format("NOT IN NUMBERS: %s. %s", what, behind <= 0 and "Its side does not need it to win"
				or format("Its side wins only if this is worth more than about %d %s, judge that", math.ceil(behind), main))
		else
			local full = ns.EffectWorth(fx, w, 1)
			out[#out + 1] = format("CONDITION, not in the verdict: %s, worth about %s %s while it applies (%s); %s", what, Num(full), main, fx.why,
				full <= 0 and "no value for this spec" or behind <= 0 and "its side is not behind even without it"
				or full <= behind and "its side stays behind even if it always applies"
				or format("its side wins if it applies more than about %d%% of the fight", math.ceil(100 * behind / full)))
		end
	end

	for side, list in ipairs({ a, b }) do
		for _, it in ipairs(list) do
			if it.unread then out[#out + 1] = "CAUTION: " .. Tag(it) .. " has a random bonus that could not be read" end
			for _, fx in ipairs(Effects(it)) do tell(fx, side, Tag(it)) end
		end
	end

	-- Set bonuses only one side has, and the next one within reach
	local ca, cb = Add(base.count, a), Add(base.count, b)
	local function has(count, set, need) return (count[set] or 0) >= need end
	for side, pair in ipairs({ { ca, cb }, { cb, ca } }) do
		for _, x in ipairs(Active(pair[1])) do
			if not has(pair[2], x[1], x[2]) then
				tell(x[3], side, format("set bonus %s (%d pieces), only with %s,", ns.SetName(x[1]), x[2],
					side == 1 and "the first item" or "the second item"))
			end
		end
	end
	for side, list in ipairs({ a, b }) do
		for _, it in ipairs(list) do
			local set = ns.SetOf(it.id)
			local n = set and (side == 1 and ca or cb)[set] or 0
			for _, x in ipairs(set and ns.SetBonuses(set) or {}) do
				if x[1] > n then
					out[#out + 1] = format("%s is part of %s: %d piece(s) worn with it, the next bonus needs %d: \"%s\"", Tag(it), ns.SetName(set), n, x[1], x[2].line)
					break
				end
			end
		end
	end
	return #out > 0 and (" " .. table.concat(out, ". ") .. ".") or ""
end

-------------------------------------------------------------------------------
--  Verdicts
-------------------------------------------------------------------------------

-- Says why the player cannot use the item now, or nil.
local function Blocked(it)
	local _, class = UnitClass("player")
	local level = Call(UnitLevel, "player") or 1
	local p = ns.prof and ns.prof[class]
	local from
	if p and it.class == 2 and it.sub ~= 20 then from = p.weapon[it.sub] or false end
	if p and it.class == 4 and (it.sub or 0) >= 1 and it.sub <= 6 and it.inv ~= 16 then from = p.armor[it.sub] or false end
	if from == false then return "this class cannot use this armor or weapon type" end
	from = math.max(from or 0, it.req or 0)
	if from > level then return "usable from level " .. from end
end

-- What an item would replace: list of { slot, worn items, off hand? }, or a reason why not.
local function Against(it)
	local spec = ns.Spec()
	local slots = WORN[it.inv]
	if slots then
		local pick, low
		for _, s in ipairs(slots) do
			local old = Worn(s)
			local v = old and Score(old, Weights(spec), spec.role) or -1e9
			if not low or v < low then pick, low = { s, { old } }, v end
		end
		return { pick }
	end
	local mh, oh = Worn(16), Worn(17)
	local two = mh and mh.inv == 17
	if it.inv == 17 then
		local old = {}
		if mh then old[1] = mh end
		if oh then old[#old + 1] = oh end
		return { { 16, old } }
	end
	if two then return nil, "the worn weapon is a two-hander, so this only makes sense as a one-hander plus off-hand pair" end
	if it.inv == 14 or it.inv == 23 then
		if oh and oh.inv ~= it.inv then return nil, "a different kind of off-hand is worn, so it is a question of playstyle (block/tanking against damage)" end
		return { { 17, { oh } } }
	end
	local out = {}
	if it.inv ~= 22 then out[1] = { 16, { mh } } end
	if it.inv ~= 21 and spec.style == "dw" and (not oh or oh.class == 2) then out[#out + 1] = { 17, { oh }, true } end
	if #out == 0 then return nil, "this spec does not normally use a weapon in the off-hand" end
	return out
end

local function IsWorn(link)
	for s = 1, 18 do
		local worn = s ~= 4 and Call(GetInventoryItemLink, "player", s)
		if worn and worn:match("item:[%-%d:]+") == link:match("item:[%-%d:]+") then return true end
	end
end

local function Verdict(it, out)
	local blocked = Blocked(it)
	local note = blocked and (" NOTE: " .. blocked .. ".") or ""
	if it.inv == 17 and ns.Spec().style ~= "2h" and ns.Spec().style ~= "any" then
		note = note .. " NOTE: " .. ns.Spec().name .. " normally does not use a two-hander."
	end
	local list, why = Against(it)
	if not list then
		out[#out + 1] = format("- %s: no calculated verdict, %s.%s", Tag(it), why, note)
		return
	end
	for _, a in ipairs(list) do
		local old = a[2]
		if #old == 0 then
			out[#out + 1] = format("- %s: the %s slot is empty, so it is an upgrade if usable.%s", Tag(it), SLOTNAME[a[1]], note)
		else
			local names = {}
			for _, o in ipairs(old) do names[#names + 1] = Tag(o) end
			out[#out + 1] = format("- %s instead of worn %s (%s): %s. Change: %s.%s%s", Tag(it), table.concat(names, " + "),
				SLOTNAME[a[1]], Words({ it }, old, a[3], old), Change({ it }, old), Caveat({ it }, old, a[3], old), note)
		end
	end
end

-- links: what the player asked about; bags: gear in the bags.
function ns.Verdicts(links, bags)
	local out, asked, ids = {}, {}, {}
	for _, link in ipairs(links) do
		local it = Item(link)
		if it then
			asked[#asked + 1], ids[link] = it, true
			if IsWorn(link) then out[#out + 1] = "- " .. Tag(it) .. " is worn right now." else Verdict(it, out) end
		end
	end
	-- Two asked items for the same slot, neither of them worn
	for i = 1, #asked do
		for j = i + 1, #asked do
			local a, b = asked[i], asked[j]
			if a.inv == b.inv and not IsWorn(a.link) and not IsWorn(b.link) then
				local list = Against(a)
				out[#out + 1] = format("- %s compared with %s: %s. Change: %s.%s", Tag(a), Tag(b),
					Words({ a }, { b }, nil, list and list[1][2] or {}), Change({ a }, { b }), Caveat({ a }, { b }, nil, list and list[1][2] or {}))
			end
		end
	end
	local bag = {}
	for _, link in ipairs(bags) do
		local it = not ids[link] and Item(link)
		if it then ids[link] = true; Verdict(it, bag) end
	end
	local s = ""
	if #out > 0 then s = "\nCALCULATED VERDICTS for the items in the question:\n" .. table.concat(out, "\n") end
	if #bag > 0 then s = s .. "\n\nCALCULATED VERDICTS for gear in the bags:\n" .. table.concat(bag, "\n") end
	return s
end

-------------------------------------------------------------------------------
--  ForeverDB's item list: names typed in the question, and upgrades to get
-------------------------------------------------------------------------------

local names
local function Words4(s)
	local out = {}
	for w in s:lower():gmatch("%w+") do
		if #w >= 4 then out[#out + 1] = w end
	end
	return out
end

-- Items the player typed by name instead of linking, also slightly wrong.
function ns.FindNamed(text)
	if not ns.gfItemText then return {} end
	if not names then
		names = {}
		for id, name in ns.gfItemText:gmatch("\n(%w+)|([^|\n]+)|") do names[#names + 1] = { tonumber(id, 36), name } end
	end
	local flat, typed = text:lower():gsub("[^%w]", ""), {}
	for _, w in ipairs(Words4(text)) do typed[w] = 0 end
	local hits = {}
	for _, n in ipairs(names) do
		local words, same, rare = Words4(n[2]), 0, nil
		for _, w in ipairs(words) do
			if typed[w] then
				same = same + 1
				typed[w] = typed[w] + 1
				if #w >= 8 then rare = w end
			end
		end
		local short = n[2]:lower():gsub("[^%w]", "")
		local whole = #short >= 8 and flat:find(short, 1, true)
		if whole or same > 0 then
			hits[#hits + 1] = { id = n[1], name = n[2], rare = rare, same = same, whole = whole, part = whole and 2 or same / #words }
		end
	end
	local out = {}
	for _, h in ipairs(hits) do
		if h.whole or (h.same >= 2 and h.part >= 0.6) or (h.rare and typed[h.rare] <= 2) then out[#out + 1] = h end
	end
	table.sort(out, function(a, b)
		if a.part ~= b.part then return a.part > b.part end
		if #a.name ~= #b.name then return #a.name > #b.name end
		return a.id < b.id
	end)
	local res = {}
	for i = 1, math.min(#out, 6) do res[i] = format("|Hitem:%d|h[%s]|h", out[i].id, out[i].name) end
	return res
end

function ns.DataStats(link)
	local it = FromData(tonumber(link:match("item:(%d+)")))
	return it and StatText(it) or ""
end

local SEEN = { s = "seen in Forever", c = "unconfirmed clue", f = "from the Forever game files", k = "Classic data, may differ in Forever" }

local function Source(s)
	local p = { strsplit("^", s) }
	local k, t = p[1], nil
	local function pct(v) v = tonumber(v) or 0 return v > 0 and format(" (%s%%)", v) or "" end
	if k == "q" then t = "Quest: " .. (p[3] ~= "" and p[3] or p[2]) .. ((tonumber(p[4]) or 0) > 0 and " (from level " .. p[4] .. ")" or "")
		return t .. ", " .. (SEEN[p[6]] or "?")
	elseif k == "V" then
		t = "Sold by " .. strsplit("^", ns.gfVendor and ns.gfVendor[tonumber(p[2])] or "a vendor")
		if (tonumber(p[3]) or 0) > 0 then t = t .. " for " .. ns.Money(p[3]) end
	elseif k == "v" then t = "Sold by " .. (p[3] or "a vendor")
	elseif k == "d" then
		local inst = strsplit("^", ns.gfInst and ns.gfInst[tonumber(p[2])] or "a dungeon")
		t = (p[3] ~= "" and p[3] .. ", " or "") .. inst .. pct(p[4])
	elseif k == "m" or k == "R" then t = (k == "R" and "Rare: " or "Drops from ") .. p[3] .. pct(p[4])
	elseif k == "c" then t = "Crafted: " .. p[2] .. " " .. p[3]
	elseif k == "w" then t = "World drop"
	elseif k == "o" then t = "Found in " .. p[2]
	elseif k == "x" then t = "Inside " .. p[3]
	elseif k == "p" then t = "PvP rank " .. p[2]
	elseif k == "r" then 
		local need = (tonumber(p[3]) or 0) + 1
		local mine = ns.StandingText(p[2])
		t = format("Reputation: %s, needs %s%s", p[4], ({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" })[need] or "?", mine and " (" .. mine .. ")" or "")
	else return nil end
	return t .. ", " .. (SEEN[p[#p]] or "?")
end

local function Record(id)
	local n, key = id, ""
	while n > 0 do
		local d = n % 36
		key = string.char(d < 10 and 48 + d or 87 + d) .. key
		n = (n - d) / 36
	end
	local a = ns.gfItemText:find("\n" .. key .. "|", 1, true)
	if not a then return nil end
	local line = ns.gfItemText:sub(a + 1, (ns.gfItemText:find("\n", a + 1, true) or 0) - 1)
	local _, name, groups, _, side, twin, _, srcs = strsplit("|", line)
	return { name = name, groups = groups or "", side = side or "", twin = tonumber(twin or ""), srcs = srcs or "" }
end

function ns.ItemName(id)
	local r = ns.gfItemText and Record(id)
	return r and r.name
end

-- One item against the worn gear: ratio (1 for an empty slot, nil when it can't
-- be used or judged), verdict in words, its stats
function ns.Rate(link)
	local it = Item(link)
	if not it or it.unread or IsWorn(link) then return nil end
	for s = 1, 18 do
		if s ~= 4 and Worn(s) and Worn(s).id == it.id then return nil end
	end
	local blocked = Blocked(it)
	local from = blocked and tonumber(blocked:match("usable from level (%d+)"))
	if blocked and not (from and from <= (Call(UnitLevel, "player") or 1) + 10) then return nil end
	local spec = ns.Spec()
	if it.inv == 17 and spec.style ~= "2h" and spec.style ~= "any" then return nil end
	local w, best, text = Weights(spec), nil, nil
	for _, a in ipairs(Against(it) or {}) do
		local new = Sum({ it }, w, spec.role, a[3], Base(a[2]))
		local r
		if #a[2] == 0 then r = new > 0 and 1 or nil else r = Ratio(new, Sum(a[2], w, spec.role, a[3], Base(a[2]))) end
		if r and (not best or r > best) then
			local names = {}
			for _, o in ipairs(a[2]) do names[#names + 1] = Tag(o) end
			best, text = r, #names == 0 and "the slot is empty" or Words({ it }, a[2], a[3], a[2]) .. ", instead of worn " .. table.concat(names, " + ")
		end
	end
	if not best then return nil end
	for _, fx in ipairs(Effects(it)) do
		if not fx.up and not fx.idle then text = text .. "; NOT COUNTED: \"" .. fx.line .. "\"" end
	end
	return best, text .. (from and "; usable from level " .. from or ""), StatText(it)
end

local POOLS = { { "head", 1 }, { "neck", 2 }, { "shoulder", 3 }, { "back", 15 }, { "chest", 5 }, { "wrist", 9 }, { "hands", 10 },
	{ "waist", 6 }, { "legs", 7 }, { "feet", 8 }, { "finger", 11 }, { "trinket", 13 }, { "2h", 16 }, { "mh", 16 }, { "oh", 17 }, { "ranged", 18 } }

-- Up to five better items per slot, best first, usable now or within two levels.
function ns.Finder()
	Load()
	if not (ns.gfItemText and next(pools)) then return "" end
	local spec, level = ns.Spec(), Call(UnitLevel, "player") or 1
	local w = Weights(spec)
	local side = Call(UnitFactionGroup, "player") == "Horde" and "h" or "a"
	local out, worn = {}, {}
	for s = 1, 18 do
		local link = s ~= 4 and Call(GetInventoryItemLink, "player", s)
		if link then worn[tonumber(link:match("item:(%d+)"))] = true end
	end
	for _, p in ipairs(POOLS) do
		local pool, slot = p[1], p[2]
		local off = pool == "oh"
		local skip = (pool == "2h" and (spec.style == "dw" or spec.style == "shield")) or ((pool == "mh" or off) and spec.style == "2h")
		local list, inSlot = {}, { Worn(slot) }
		local base = Base(inSlot)
		for key, lv in (skip and "" or pools[pool] or ""):gmatch("(%w+):(%w+)") do
			local id, from = tonumber(key, 36), tonumber(lv, 36)
			local it = from <= level + 2 and FromData(id)
			if it and not worn[id] and not (off and spec.style == "shield" and it.inv ~= 14)
				and not (off and spec.style == "dw" and it.class ~= 2) then
				it.from, it.score = from, Sum({ it }, w, spec.role, off, base)
				if it.score > 0 or pool == "trinket" then list[#list + 1] = it end
			end
		end
		local function best(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end
		table.sort(list, best)
		for i = 1, math.min(#list, pool == "trinket" and 60 or 15) do
			list[i].link = "|Hitem:" .. list[i].id .. "|h[x]|h"
			list[i].score = Sum({ list[i] }, w, spec.role, off, base)
		end
		table.sort(list, best)
		local n, hard = 0, 0
		for _, it in ipairs(list) do
			if it.score <= 0 then break end
			local base = it.inv == 17 and Against(it) or (not OFFHAND[it.inv] and WORN[it.inv] and Against(it)) or nil
			local old, pair = base and base[1][2] or { Worn(slot) }, false
			if not base and Worn(16) and Worn(16).inv == 17 then pair = true end
			if off and old[1] and (old[1].class == 2) ~= (it.class == 2) then pair = true end
			if not pair and #old > 0 and Sum({ it }, w, spec.role, off, Base(old)) < Sum(old, w, spec.role, off, Base(old)) * 1.04 then break end
			local r = Record(it.id)
			if r and r.side ~= "" and r.side ~= side then
				it.id = r.twin
				r = r.twin and Record(r.twin)
			end
			-- Without a known source nobody may be able to get it.
			if r and r.srcs ~= "" and it.id and not worn[it.id] then
				-- Raid and PvP rewards: one per slot, the rest is easier to get.
				local isHard = r.groups:find("^[rpe]*$") and r.groups:find("[rp]")
				if isHard then hard = hard + 1 end
				if not isHard or hard <= 1 then
					local src = {}
					for s in (r.srcs .. "~"):gmatch("(.-)~") do
						if #src < 2 and s ~= "" then src[#src + 1] = Source(s) end
					end
					it.name = r.name
					n = n + 1
					out[#out + 1] = format("- %s: %s %s%s. %s. Source: %s", pool == "2h" and "Two-hand" or SLOTNAME[slot], Tag(it), StatText(it),
						it.from > level and " (from level " .. it.from .. ")" or "",
						pair and "other weapon setup than worn, not compared" or #old == 0 and "slot is empty" or Words({ it }, old, off, old),
						#src > 0 and table.concat(src, " or ") or "unknown")
				end
			end
			if n >= 5 then break end
		end
	end
	if #out == 0 then return "" end
	return "\nUPGRADES TO GET (ForeverDB.net items, better than the worn gear by calculation, best first per slot; effects and set bonuses of the best ones are estimated in):\n"
		.. table.concat(out, "\n")
end
