local ADDON, ns = ...

-- How a question travels (addons have no internet access):
--  1. Send selects the question and the character data, the player copies it
--     with Ctrl+C. (Or a reload writes it to the saved variables file.)
--  2. The helper program sees it, asks Gemini and writes the answer to
--     ForeverAI\Answer.lua and to ForeverAI_Answer<n>\Answer.lua.
--  3. Those are 100 load-on-demand addons. The game reads each from disk once
--     per reload, so every look at the answer uses up the next one.

local SLOTS = 100
local LOOK = { 2, 4, 6, 8, 10, 12, 14, 17, 20, 24, 29, 36, 45, 60, 80 }   -- seconds after sending
local KEEP, HISTORY = 40, 7                         -- messages kept / sent along

local SYSTEM = [[You are a World of Warcraft: Forever expert for gear, quests, rotations, enchants, professions and raids helping a player inside the game. WoW Forever is its own version of the game (level cap 60): items, stats and talents can differ from Classic and retail.
The data block holds the player's real current character and real item tooltips. Trust it over your own memory.

GEAR VERDICTS
The CALCULATED VERDICTS were worked out from exact stats with stat weights for this spec. Use their winner and do not redo the maths. Never show scores, weights or percentages of improvement (how often an effect is active is fine), and never mention "calculated verdicts" or "weights".
- The player only wants to know what is better for the spec's job in raids: damage for DPS specs, healing for healers, tanking for tanks. For DPS specs never bring up Stamina, health, armor, survivability, soloing or leveling, neither as a reason nor as a downside.
- If a verdict says close or too close to call, say plainly that it is close and what decides it.
- If it says SOURCES DISAGREE, do not name a sure winner: say it is a toss-up for this spec, what each source favours and which stat decides it.
- The verdicts already count the hit cap. When hit changes, say the total hit before and after and whether the cap is reached. Below the cap hit is one of the strongest stats per point for dual wielding; past it, it is worth roughly half. The verdict still decides, because the amount matters. If a verdict mentions that one simulation prefers the other item, keep the winner and add that in one short line.
- If there is a CAUTION or a NOTE, tell the player what is uncertain or not possible. 
- COUNTED: procs, on-use effects, extra attacks and set bonuses are already in the verdict as rough averages. Mention the ones that matter with "about" and the assumption in a few words. The "worth about N" values may be told to the player.
- CONDITION: say how often it must apply for its item to win, judge from the text whether that is realistic for this player in a raid, and pick a side.
- NOT IN NUMBERS: estimate from the text and the player's class whether the effect reaches the amount given, say it is your estimate, and pick a side. Never leave an effect out.
- When a swap breaks or completes a set bonus, always say so.
- If there is no verdict for an item, compare the tooltips yourself and say you are less sure.
- For feral druids: the cat weights are a rough estimate.

ANSWER FORMAT for gear questions
1. **Winner is better for your <spec> <class>.** One sentence with the main reason.
2. **Stats**: one line per item with the stats that matter for the job.
3. **Why it wins**: 2 or 3 short bullets tied to how this spec plays. Only state game mechanics you are sure of.
4. **Do this**: one line telling what to equip, keep or sell.
For "what should I get" questions: name the best few items from UPGRADES TO GET with their source, the easiest first, and say when a source is Classic data or unconfirmed. Suggest OTHER IDEAS only when they clearly fit.

QUESTS
- QUEST LOG is the player's real quest log right now. Use it for any question about their quests.
- QUESTS FOR <place> lists what the database knows there, with the player's real state: in the log, done, missing, or which quests come first. "Missing" means not done and not in the log. Answer "which am I missing" from it: first those to turn in, then those to pick up now with giver and coordinates, then those that need others first, naming the first quest to do and where. Do not list done quests unless asked.
- If the place the player means has no such list, say which dungeon or zone name to ask about. The database can miss quests, so do not claim it is complete.
- For "which reward": use the verdicts, damage only, as for gear. If no reward is better than the worn gear, say so and take the one that sells best if known.
- Do not use the gear answer format for quest questions: short bullets. Up to 300 words when listing quests. Say when something is Classic data.

OTHER DATA (some parts are only there when the question is about them)
- TALENTS TAKEN and ROTATION / SIMULATED PRIORITY: answer rotation questions from them, adapted to the talents taken. Skip abilities marked not learned, but say it when one is worth learning. If the two lists differ, the simulated priority decides for single target. Without such a list say that you are less sure.
- TALENTS NOT FULL: for "which talent next" judge from the texts for raid damage (or the spec's job) and say it is your judgement, as no build list is in the data.
- SLOTS WITHOUT AN ENCHANT: only mention it when asked about enchants, improving or damage. Name the best enchant with a known source that is not already on the item; say what a better one is when its source is unknown.
- BEST CONSUMABLES: keep their order. Say which ones the player already owns.
- LOOT, REPUTATION GEAR, GEAR IN THE BANK: best first, with the boss and the drop chance, or the standing needed and the price against the player's GOLD. If something in the bank is better than what is worn and the question is about gear, say "take it out of your bank".
- PROFESSION RECIPES: prefer what the player owns the materials for.
- RAIDS: boss names without tips mean that nobody has published anything yet; never invent tactics or loot.
- Never show damage percentages here either. Use short lists.

Never invent quests, items, stats or sources. If something is not in the data and you are not sure it exists in Forever, say so.
Write items that appear in the data exactly as [Name](item:ID). No tables. Usually under 200 words. Answer in the language of the question.]]

local waitingSince, acknowledged, looks
local slot = 0      -- the answer addon loaded last

function ns.Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff40ff80ForeverAI|r: " .. msg) end

function ns.Me()
	local key = UnitGUID("player")
	ns.db.chars[key] = ns.db.chars[key] or { chat = {} }
	return ns.db.chars[key]
end

local Me = ns.Me

function ns.Chat() return Me().chat end
function ns.Waiting() return waitingSince ~= nil end

function ns.SetSpec(i)
	Me().spec = i
	ns.UpdateSpec()
end
function ns.SetPvp(on)
	Me().pvp = on
	ns.UpdateSpec()
end

local function Add(who, text, sent)
	local chat = ns.Chat()
	chat[#chat + 1] = { who = who, text = text, sent = sent }
	while #chat > KEEP do tremove(chat, 1) end
end

local function Encode(s)
	return (s:gsub("[^%w ,.:()/+=*<>#!?&@_%-]", function(c) return format("%%%02X", c:byte()) end))
end

local function Stop(text)
	waitingSince = nil
	ns.Status(text)
	ns.UpdateButton()
	ns.Refresh()
end

function ns.NewChat()
	local me = Me()
	me.chat, me.pending = {}, nil
	ns.db.out = nil
	ns.HideCopy()
	Stop()
end

-- Puts the question back into the input box.
local function Undo()
	local chat = ns.Chat()
	if chat[#chat] and chat[#chat].who == "user" and ns.input:GetText() == "" then
		ns.input:SetText(tremove(chat).text)
	end
end

function ns.CancelSend()
	ns.HideCopy()
	Undo()
	Me().pending, ns.db.out = nil, nil
	Stop()
	ns.input:SetFocus()
end

function ns.SendByReload()
	if InCombatLockdown() then return ns.Status("No reload in combat. Use Ctrl+C.") end
	ReloadUI()
end

function ns.Submit()
	if ns.Waiting() then return ns.Check() end
	local text = strtrim(ns.input:GetText())
	if text == "" then return end

	-- Linked items travel with their full tooltip.
	local linked, links, seen = {}, {}, {}
	for link in text:gmatch("|Hitem:.-|h.-|h") do
		if not seen[link] then
			seen[link] = true
			linked[#linked + 1] = ns.DescribeLink(link)
		end
	end
	-- The whole link, colour included, so it equals the game's own.
	for link in text:gmatch("|c[^|]*|Hitem:.-|h.-|h|r") do links[#links + 1] = link end
	local sent = ns.Plain(text)
	if #linked > 0 then sent = sent .. "\n\nLINKED ITEMS:\n" .. table.concat(linked, "\n") end

	local before
	for _, m in ipairs(ns.Chat()) do if m.who == "user" then before = m.text end end

	local id = time() .. "-" .. math.random(100000, 999999)
	local parts = { "ForeverAI2", id, tostring(time()), tostring(slot), Encode(SYSTEM .. "\n\n=== DATA ===\n" .. ns.Describe(text, links, before)) }
	Add("user", text, sent)
	local chat = ns.Chat()
	for i = math.max(1, #chat - HISTORY + 1), #chat do
		local m = chat[i]
		-- A conversation has to start with the player; error notes stay here.
		if m.who == "user" or (m.who == "model" and #parts > 5) then
			parts[#parts + 1] = (m.who == "user" and "u" or "m") .. Encode(m.sent or m.text)
		end
	end
	parts[#parts + 1] = "end"
	ns.db.out = table.concat(parts, ";")
	Me().pending = id
	ns.input:SetText("")
	ns.Refresh()
	ns.ShowCopy(ns.db.out)
end

-- Looks at the answer file loaded last. Returns true when the wait is over.
local function Take()
	local a, me = ForeverAIAnswer, Me()
	if not (a and me.pending and a.id == me.pending) then return false end
	if a.working then
		acknowledged = true
		return false
	end
	me.pending, ns.db.out = nil, nil
	if a.ok then
		Add("model", a.text)
		Stop("Answered by " .. tostring(a.model))
	else
		Undo()
		Add("error", a.text)
		Stop()
	end
	if not ns.window:IsShown() then ns.Print("Your answer is here. Click the minimap button.") end
	return true
end

-- Loads the next answer addon and looks. Returns true when the wait is over.
local function Next()
	if slot >= SLOTS then
		ns.Status("Press Check: it reloads once and shows the answer.")
		return true
	end
	slot = slot + 1
	local load = C_AddOns and C_AddOns.LoadAddOn or LoadAddOn
	local ok, loaded, reason = pcall(load, "ForeverAI_Answer" .. slot)
	if Take() then return true end
	if not (ok and loaded) then
		ns.Status("Wait a few seconds, then press Check to reload.")
		ns.Print("Could not load ForeverAI_Answer" .. slot .. " (" .. tostring(reason or loaded)
			.. "). Run ForeverAI\\Install.bat, then restart the game once and keep those addons enabled.")
		slot = SLOTS
		return true
	end
end

local function Look(mine)
	if waitingSince ~= mine or not Me().pending then return end
	if InCombatLockdown() then
		ns.Status("Waiting for the end of combat...")
		return C_Timer.After(2, function() Look(mine) end)
	end
	if Next() then return end
	looks = looks + 1
	if not acknowledged and looks >= 5 then
		ns.Status("No helper found. Run ForeverAI\\Install.bat, then press Check.")
	elseif looks < #LOOK then
		ns.Status(acknowledged and "Gemini is thinking..." or "Waiting for the helper...")
		C_Timer.After(LOOK[looks + 1] - LOOK[looks], function() Look(mine) end)
	else
		ns.Status("Gemini is slow. Press Check, or New chat to give up.")
	end
end

local function Wait()
	waitingSince, acknowledged, looks = GetTime() + math.random(), nil, 0
	local mine = waitingSince
	ns.Status("Waiting for the helper...")
	ns.UpdateButton()
	C_Timer.After(LOOK[1], function() Look(mine) end)
end

-- Called after Ctrl+C
function ns.Sent()
	Wait()
	ns.Refresh()
end

-- The button while waiting: look now, or reload when the answer addons are used up.
function ns.Check()
	if InCombatLockdown() then return ns.Status("In combat. Press Check after the fight.") end
	if slot >= SLOTS then return ReloadUI() end
	if not Next() then ns.Status(acknowledged and "Not ready yet, Gemini is thinking..." or "No sign of the helper yet. Is it installed and running?") end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
	ForeverAIDB = ForeverAIDB or {}
	ns.db = ForeverAIDB
	ns.db.chars = ns.db.chars or {}
	ns.db.minimap = ns.db.minimap or {}
	ns.RestorePosition()
	ns.UpdateSpec()

	local version = ns.Call(C_AddOns and C_AddOns.GetAddOnMetadata, ADDON, "Version")
	if version then
		if ns.db.version and ns.db.version ~= version then ns.Print("now version " .. version .. ".") end
		ns.db.version = version
	end

	local icon = LibStub("LibDBIcon-1.0")
	icon:Register(ADDON, LibStub("LibDataBroker-1.1"):NewDataObject(ADDON, {
		type = "launcher",
		icon = "Interface\\Icons\\INV_Misc_Book_09",
		OnClick = function() ns.Toggle() end,
		OnTooltipShow = function(t)
			t:AddLine("ForeverAI")
			t:AddLine("Click: ask Gemini", 0.7, 0.7, 0.7)
			t:AddLine("Drag: move around the minimap", 0.7, 0.7, 0.7)
		end,
	}), ns.db.minimap)

	if Me().pending then
		ns.window:Show()
		if not Take() then Wait() end
	end
end)

SLASH_FOREVERAI1 = "/fai"
SLASH_FOREVERAI2 = "/foreverai"
SlashCmdList.FOREVERAI = function(msg)
	local spec = strtrim(msg or ""):lower():match("^spec%s+(%w+)")
	if spec then
		ns.SetSpec(ns.Specs()[tonumber(spec) or 0] and tonumber(spec) or nil)
		ns.Print("Judging gear for " .. ns.Spec().name)
	elseif strtrim(msg or ""):lower() == "pvp" then
		ns.SetPvp(not Me().pvp or nil)
		ns.Print(Me().pvp and "Judging gear for PvP" or "Judging gear for raids and dungeons")
	else
		ns.Toggle()
	end
end
