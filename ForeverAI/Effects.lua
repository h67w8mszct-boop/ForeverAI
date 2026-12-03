local _, ns = ...

-- Turns procs, on-use effects, extra attacks, set bonuses and the like into
-- rough average points on the scale of the stat weights (1 = one point of the
-- spec's main stat). Works on the English texts of the game.
--
-- Assumptions for a raid boss fight; every estimate names the one it used:
local DPS = 1.4          -- points for 1 damage per second (MythicSim, Fury: 1 Strength = 0.71 DPS)
local TOTAL = 11         -- points for 1% more total damage
local ABILITY = 0.2      -- share of the damage one ability does
local ARMOR = 0.12       -- points for 1 armor less on the target, for physical damage
local RAGE, ENERGY = 8, 6 -- damage that 1 rage / 1 energy turns into
local PPM = 1            -- procs per minute when no chance is given
local COOLDOWN = 120     -- seconds between uses when none is given
local SWING = 0.6        -- what is left of a white hit's listed damage after armor, misses and glancing, with crits

local KEYS = { { "all stats", 4, 3, 5, 6, 7 }, { "all attributes", 4, 3, 5, 6, 7 }, { "strength", 4 }, { "agility", 3 },
	{ "stamina", 7 }, { "intellect", 5 }, { "spirit", 6 }, { "ranged attack power", 39 }, { "attack power", 38 },
	{ "spell power", 45 }, { "spell damage", 45 }, { "damage and healing done by magical spells and effects", 45 }, { "damage and healing", 45 },
	{ "healing done", 41 }, { "critical strike rating", 32 }, { "critical strike", 32 }, { "critical hit", 32 }, { "crit rating", 32 },
	{ "attack speed", 36 }, { "casting speed", 36 }, { "haste rating", 36 }, { "haste", 36 }, { "chance to hit", 31 }, { "hit rating", 31 }, { "spell hit chance", 31 }, { "hit chance", 31 },
	{ "expertise", 37 }, { "defense", 12 }, { "chance to dodge", 13 }, { "dodge", 13 }, { "chance to parry", 14 }, { "parry", 14 },
	{ "chance to block", 15 }, { "block value", 48 } }
local PERCENT = { [31] = 10, [32] = 14, [36] = 10, [37] = 10, [13] = 12, [14] = 15, [15] = 5 }   -- rating for 1%

-- Worth nothing for a damage spec in a raid
local IDLE = { "resistance", "resist ", "run speed", "movement speed", "mount", "swim", "breath", "stealth", "invisib", "detect", "fear", "stun",
	"immobiliz", "root", "disarm", "silence", "interrupt", "absorb", "restores? %d+ health", "restores? %d+ to %d+ health", "heals? ", "health regen", "health every",
	"health per", "maximum health", "shield", "block", "fishing", "herbalism", "mining", "skinning", "durability", "threat", "aggro", "pickpocket", "lockpick",
	"slow", "movement", "snare", "knock", "sleep", "polymorph", "dispel", "poison effect", "immun", "reflect", "damage taken", "falling", "parachute", "summon.-mount",
	"attack power by %d+ for", "time between .-attacks", "time between their", "their attack power", "attack power of", "casting time of", "target'?s? attack power",
	"underwater", "water walk", "levitat", "teleport", "hearth", "experience", "gold", "disguise", "transform", "size", "companion", "light", "armor by", "%+%d+ armor", "pick pocket", "distract", "fade ", "blind ", "duration of your .-scream", "cooking", "potions have", "protects", "charm", "sanctuary", "returns you", "power word", "weakened soul", "health gained", "shadow flame", "armor is increased", "increased armor", "bonus armor", "reputation", "friendly with" }

local function Duration(s)
	local n = s:match("for ([%d%.]+) sec") or s:match("lasts ([%d%.]+) sec") or s:match("over ([%d%.]+) sec") or s:match("next ([%d%.]+) sec") or s:match("within ([%d%.]+) sec")
	if n then return tonumber(n) end
	n = s:match("for ([%d%.]+) min") or s:match("lasts ([%d%.]+) min")
	return n and n * 60 or 0
end

-- Damage one activation does, with damage over time added up
local function Damage(s)
	local sum = 0
	local function take(pattern, f)
		s = s:gsub(pattern, function(...)
			sum = sum + f(...)
			return "#"
		end)
	end
	take("(%d+) ?%a* damage every ([%d%.]+) sec for ([%d%.]+) sec", function(n, e, d) return n * d / e end)
	take("(%d+) ?%a* damage every ([%d%.]+) sec", function(n, e) return n * 10 / e end)
	take("(%d+) to (%d+) ?%a* damage", function(a, b) return (a + b) / 2 end)
	take("(%d+) to (%d+) ?%a* ?%a* damage", function(a, b) return (a + b) / 2 end)
	take("(%d+) %a+ or %a+ damage", function(n) return n + 0 end)
	take("(%d+) to (%d+) life", function(a, b) return (a + b) / 2 end)
	take("(%d+) additional damage", function(n) return n + 0 end)
	take("(%d+) %a+ damage", function(n) return n + 0 end)
	take("(%d+) damage", function(n) return n + 0 end)
	take("steals? (%d+) life", function(n) return n + 0 end)
	take("loses (%d+) health", function(n) return n * 10 end)
	return sum
end

-- Average damage of one main hand swing that really lands on a boss
local function Swing(ranged)
	local lo, hi
	if ranged then
		local _, a, b = ns.Call(UnitRangedDamage, "player")
		lo, hi = a, b
	else
		lo, hi = ns.Call(UnitDamage, "player")
	end
	if type(lo) == "number" and type(hi) == "number" and hi > 0 then return (lo + hi) / 2 * SWING end
	return 250 * SWING
end

-- text: one effect. always: a set bonus, whose plain stats count as well (an item's own are in its stats already).
-- Returns nil (nothing beyond plain stats) or { line, stats, pts, up, why }:
-- up is the share of the fight, nil when it depends on a condition; unknown: could not be turned into numbers.
function ns.Effect(text, always)
	local low = text:lower():gsub("(%d),(%d%d%d)", "%1%2")
	local use, hit = low:find("^use:"), low:find("^chance on hit")
	if not (always or use or hit or low:find("^equip:")) then return nil end
	local spec = ns.Spec()
	local tank, heal, pvp = spec.role == "Tank", spec.role == "Healer", ns.Me().pvp
	local caster = spec.role == "Caster DPS" or heal
	local ranged = spec.role == "Ranged DPS"
	local fx = { line = text, stats = {}, pts = 0 }

	local chance = tonumber(low:match("proc chance: ([%d%.]+)%%") or low:match("([%d%.]+)%% chance") or low:match("chance of ([%d%.]+)%%"))
	local cd = (tonumber(low:match("([%d%.]+) min[%a%.]* cooldown")) or 0) * 60 + (tonumber(low:match("([%d%.]+) sec[%a%.]* cooldown")) or 0)
	if low:find("once every ([%d%.]+) min") then cd = 60 * low:match("once every ([%d%.]+) min") end
	if low:find("once every ([%d%.]+) sec") then cd = low:match("once every ([%d%.]+) sec") + 0 end
	if cd == 0 then cd = (tonumber(low:match("([%d%.]+)m cooldown")) or 0) * 60 + (tonumber(low:match("([%d%.]+)s cooldown")) or 0) end
	low = low:gsub("%b()", " ")

	-- The first sentence, and later ones that are not just "twice as much against ..."
	local main = ""
	for s in (low:gsub("%.%s", ".\1") .. "\1"):gmatch("(.-)\1") do
		if main == "" or not (s:find("times") or s:find("twice") or s:find("increased damage to") or s:find("will affect") or s:find("only occur")
			or s:find("additional damage to") or s:find("up to %d+ targets") or s:find("while affected, the") or s:find("stacks") or s:find("against")) then
			main = main .. " " .. s
		end
	end
	low = strtrim(main)
	-- "30 Attack Power, and 36 more against Dragonkin": only the part that always works
	local sure = low:match("^(.-%d.-),? and [^,]-against ") or low:match("^(.-%d.-),? doubled against ")
	if sure then low = sure end

	-- "while", "below" in a trigger such as "when you deal damage" is fine; these are real conditions:
	local cond = low:find("while ") or low:find(" below ") or low:find("against ") or low:find(" versus ") or low:find("when fighting") or low:find("when attacking") or low:find("at night")
	local struck = low:find("when struck") or low:find("struck in combat") or low:find("struck by") or low:find("hits you") or low:find("when hit") or low:find("strikes you") or low:find("strike you ") or low:find("attackers?") or low:find("attacks you")
		or low:find("when you block") or low:find("when you dodge") or low:find("when you parry") or low:find("after dodging") or low:find("damages you")
	local trigger = hit or struck or low:find("chance") and (low:find("chance on") or low:find("a chance") or low:find("chance when") or chance) or low:find(" when ") or low:find(" after ")
		or low:find("each time") or low:find("upon ") or low:find("^equip: when") or low:find("^when ")
	if low:find("your chance to") and not chance and not low:find("chance on") and not low:find(" when ") then trigger = hit or struck end
	local dur = Duration(low)
	local timed = use or (trigger and true) or false
	-- Plain spell power in its long form
	if not timed and not cond and low:find("done by .-by up to") or low:find("healing done by up to") and not timed then
		if not always then
			if not low:find("done to ") then return nil end
		else
			local n = low:match("damage done by up to (%d+)") or low:match("by up to (%d+)")
			local school = low:match("done by (%a+) spells")
			local id = ({ holy = 84, fire = 85, nature = 86, frost = 87, shadow = 88, arcane = 89 })[school or ""] or 45
			fx.stats[id], fx.up, fx.why = tonumber(n), 1, "always active"
			return fx
		end
	end
	local versus = low:match("damage done to .- by up to (%d+)") or low:match("done by your spells and effects by up to (%d+) when")
	if versus then
		fx.stats[45], fx.why = tonumber(versus), "only under its condition"
		return fx
	end
	local skill = low:match("increased [%a%- ]+ %+(%d+)")
	if skill and (low:find("mining") or low:find("skinning") or low:find("herbalism") or low:find("fishing") or low:find("lockpicking")) then return nil end
	if skill and not low:find("defense") and not low:find("increased %a* ?power") then
		-- Weapon skill: counted like 0.1% hit per point
		fx.stats[31], fx.why = tonumber(skill), "only with that kind of weapon, counts each skill point like 0.1% hit"
		return fx
	end

	-- Values while active ------------------------------------------------------
	local rest = low
	for _, k in ipairs(KEYS) do
		local n, pct = rest:match("([%d%.]*%d)(%%?) " .. k[1])
		if not n then n, pct = rest:match("([%d%.]*%d)(%%?) additional " .. k[1]) end
		if not n then n, pct = rest:match(k[1] .. "[^%d;]-by [^%d;]-([%d%.]*%d)(%%?)") end
		if not n then n, pct = rest:match(k[1] .. " %+([%d%.]*%d)(%%?)") end
		if not n then n, pct = rest:match("([%d%.]*%d)(%%?) increased " .. k[1]) end
		local foe = rest:find("against you") or rest:find("target'?s? [%a ]*" .. k[1]) or rest:find("their " .. k[1]) or rest:find("enem[%a' ]+" .. k[1]) or rest:find("reduces? [%a' ]*" .. k[1])
			or rest:find("lowers? [%a' ]*" .. k[1]) or rest:find("slows? [%a' ]*" .. k[1])
		if n and not foe then
			for i = 2, #k do
				local f = pct == "" and 1 or PERCENT[k[i]]
				if f then fx.stats[k[i]] = (fx.stats[k[i]] or 0) + n * f end
			end
		end
		rest = rest:gsub(k[1], "#")
	end
	-- Attacks that cannot be dodged or parried count like expertise
	local sure2 = low:match("to be dodged or parried by ([%d%.]+)%%") or low:match("to be dodged by ([%d%.]+)%%")
	if sure2 and not caster then
		fx.stats[13], fx.stats[14], fx.stats[37] = nil, nil, sure2 * 10
		if not always then always = true end
	end
	-- "2% crit with all Shock spells": only a part of the damage
	if (fx.stats[31] or fx.stats[32]) and (low:find("with your ") or low:find("with all ") or low:find("of your ") or low:find("on your ")) then
		for k, v in pairs(fx.stats) do fx.stats[k] = v * ABILITY end
		fx.assume, always = "assumes the ability is about a fifth of your damage", true
	end
	local plain = next(fx.stats) ~= nil
	local found = plain
	local during, burst = 0, 0   -- points while active, damage per activation

	-- "your Bloodthirst by 5%" / "damage dealt by 2%"
	local more = low:match("increas%a+ [%a ]-damage [%a ]-by ([%d%.]+)%%") or low:match("([%d%.]+)%% increased damage") or low:match("([%d%.]+)%% more damage") or low:match("pet'?s? [%a ]*damage by ([%d%.]+)%%")
		or low:match("damage [%a ]*increased by ([%d%.]+)%%") or low:match("damage of your [%a%s,'%-]- by ([%d%.]+)%%") or low:match("damage done by your [%a%s,'%-]- by ([%d%.]+)%%")
		or low:match("damage dealt by your [%a%s,'%-]- by ([%d%.]+)%%") or low:match("damage caused by your [%a%s,'%-]- by ([%d%.]+)%%")
	if more and not low:find("damage taken") and not low:find("damage reduc") and not heal then
		local one = low:find("on your ") or low:find("pet") or low:find("of your ") or low:find("by your ") or low:find("increases your %a+ ?%a* damage") or low:find("your [%a%s,'%-]+ damage")
		during, found = during + more * TOTAL * (one and ABILITY or 1), true
		fx.assume = one and "assumes the ability is about a fifth of your damage" or nil
	end
	-- Armor taken off the target
	local shred = low:match("armor [%a ]-by ([%d]+)") or low:match("armor, lowering it by (%d+)") or low:match("ignores? (%d+) .-armor") or low:match("ignore (%d+) of") or low:match("armor [%a ]-(%d+) for")
	if shred and (low:find("target") or low:find("enem") or low:find("ignore") or low:find("puncture")) and not caster then
		during, found = during + shred * ARMOR, true
		if dur == 0 then dur = 30 end
	end
	-- Weapon damage on every hit
	local flat = low:match("%+(%d+) weapon damage") or low:match("weapon damage by (%d+)") or low:match("increas%a+ [hy]%a+ damage by (%d+)") or low:match("increases? physical damage [%a ]-by (%d+)")
	if flat and not caster then
		during, found = during + flat * (spec.style == "dw" and 1.1 or 0.8) * 0.7 * DPS, true
	end
	-- One activation
	local _, swings = low:gsub("extra attack", "")
	if swings == 0 then _, swings = low:gsub("additional attack", "") end
	if swings == 0 then _, swings = low:gsub("extra swing", "") end
	if swings > 0 then
		local n = tonumber(low:match("(%d+) extra attack") or low:match("(%d+) additional attack")) or (low:find("two extra") and 2) or 1
		burst, found = burst + n * Swing(ranged), true
		fx.assume = "uses your weapon's current damage"
	elseif not low:find("damage taken") and not low:find("absorb") and not low:find("heals wielder") and not heal then
		local d = Damage((low:gsub("damage by ", " ")))
		-- Damage added to every attack, always or for the duration of a use
		local each = (low:find("attacks deal") or low:find("attacks with this weapon deal") or low:find("to your melee attacks") or low:find("harmful spell casts sear") or low:find("damaging %a+ deal")
			or low:find("each melee attack") or low:find("attacks explode") or low:find("to your attacks")) and not low:find("chance")
		if d > 0 and each then
			during, found = during + d * (ranged and 0.7 or caster and 0.45 or spec.style == "dw" and 1.1 or 0.6) * DPS, true
			if low:find("damaging %a+ deal") then during = during * ABILITY end
			if not use then timed, trigger = false, nil end
		elseif d > 0 then burst, found = burst + d, true end
	end
	if not (use or hit or timed or always) and not cond and burst == 0 and during == 0 and plain then return nil end   -- plain stats, counted with the item
	-- Cheaper abilities: one use every 6 seconds
	local less, kind = low:match("%-(%d+) (%a+) cost")
	if not less then less, kind = low:match("requires (%d+) less (%a+)") end
	if not less then
		kind, less = low:match("(%a+) cost of [%a%s,%(%)']- by (%d+)")
		if less and low:find("by " .. less .. "%%") then less = nil end
	end
	if less and (kind == "rage" or kind == "energy") then
		during, found = during + less / 6 * (kind == "rage" and RAGE or ENERGY) * DPS * (chance and chance / 100 or 1), true
		fx.assume, timed, chance, always = "assumes one cheaper ability every 6 sec", false, nil, true
	end
	local rage, energy = low:match("(%d+) rage"), low:match("(%d+) energy")
	if less then rage, energy = nil, nil end
	if rage or energy then burst, found = burst + (rage or 0) * RAGE + (energy or 0) * ENERGY, true end
	local mana = low:match("(%d+) mana per 5") or low:match("(%d+) mana every 5")
	if mana then
		if always then fx.stats[43] = mana + 0 elseif not use and not timed then return nil end
		found = true
	else
		mana = low:match("restores? (%d+) mana") or low:match("restores? %d+ to (%d+) mana") or low:match("(%d+) mana")
		if mana and not low:find("reduc") then
			found, fx.mana = true, tonumber(mana)
		end
	end

	if not found then
		if not (tank or heal or pvp) then
			for _, w in ipairs(IDLE) do
				if low:find(w) then fx.up, fx.idle, fx.why = 0, true, "no effect on raid damage" return fx end
			end
		end
		if low == "equip:" or low == "use:" then return nil end
		fx.unknown = true
		return fx
	end

	-- How often ----------------------------------------------------------------
	local rate = ranged and 0.7 or caster and 0.45 or spec.style == "dw" and 1.1 or 0.6
	local procs
	if cond then
		-- Full value while the condition holds
		if timed and not use then burst = burst * (chance and rate * chance / 100 or PPM / 60) end
		fx.pts = during + (timed and burst or burst / COOLDOWN) * DPS
		fx.why = "only under its condition"
		return fx
	elseif use then
		local every = cd > 0 and cd or COOLDOWN
		fx.why = cd > 0 and "used on cooldown" or "no cooldown shown, assumes 2 min"
		fx.up, procs = math.min(1, dur / every), 1 / every
	elseif not timed then
		fx.up, fx.why = 1, "always active"
		procs = 0
		if burst > 0 then procs = PPM / 60 fx.why = "assumes 1 proc per minute" end
	else
		if struck then
			if pvp then fx.why, fx.pts = "only when you get hit", during return fx end
			procs = tank and 0.5 * (chance or 5) / 100 or 0
			fx.why = tank and "assumes a boss hit every 2 sec" or "damage specs and healers rarely get hit in raids"
		elseif chance then
			local each = low:find("critical") and 0.25 or 1
			procs = rate * each * chance / 100
			fx.why = format("assumes %.1f attacks or casts per sec", rate)
		else
			procs, fx.why = PPM / 60, "assumes " .. PPM .. " proc per minute"
		end
		if cd > 0 then procs = procs / (1 + procs * cd) end
		fx.up = 1 - math.exp(-procs * dur)
		if during > 0 and dur == 0 then fx.up = math.min(1, procs * 10) end
	end
	if fx.mana then fx.stats[43] = (fx.stats[43] or 0) + fx.mana * procs * 5 / math.max(fx.up, 1e-9) end
	fx.pts = during * fx.up + burst * procs * DPS
	if fx.assume then fx.why = fx.why .. ", " .. fx.assume end
	return fx
end

-- Points of an effect; up: the share of the time (for a condition: 1 = always fulfilled)
function ns.EffectWorth(fx, w, up)
	if fx.unknown then return 0 end
	local s = 0
	for k, v in pairs(fx.stats) do s = s + v * (w[k] or 0) end
	return s * up + fx.pts
end

-------------------------------------------------------------------------------
--  Sets (Data from ForeverDB.net)
-------------------------------------------------------------------------------

local setOf, bonuses, setName, size
local function LoadSets()
	if setOf then return end
	setOf, bonuses, setName, size = {}, {}, {}, {}
	for _, s in ipairs(ns.gearSets and ns.gearSets.sets or {}) do
		setName[s[1]], size[s[1]] = s[2], #s[7] / 3
		for i = 1, #s[7], 3 do setOf[s[7][i]] = setOf[s[7][i]] or s[1] end
	end
end

function ns.SetOf(id) LoadSets() return setOf[id] end
function ns.SetName(set) return setName[set], size[set] end

-- { { pieces, effect } } for the spec and content of the moment
function ns.SetBonuses(set)
	LoadSets()
	local key = set .. ns.Spec().name .. tostring(ns.Me().pvp)
	if not bonuses[key] then
		local out = {}
		for _, b in ipairs(ns.gearSetBonus and ns.gearSetBonus[set] or {}) do
			local ok, fx = pcall(ns.Effect, b[2], true)
			out[#out + 1] = { b[1], ok and fx or { line = b[2], stats = {}, pts = 0, unknown = true } }
		end
		bonuses[key] = out
	end
	return bonuses[key]
end
