local _, ns = ...

local W, H = 400, 440

local f = CreateFrame("Frame", "ForeverAIWindow", UIParent, "BackdropTemplate")
f:SetSize(W, H)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetBackdrop({
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
f:SetMovable(true)
f:SetClampedToScreen(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local p, _, rp, x, y = self:GetPoint()
	ns.db.pos = { p, rp, x, y }
end)
f:Hide()
tinsert(UISpecialFrames, f:GetName())
ns.window = f

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", 0, -14)
title:SetText("ForeverAI")

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)

local function Button(text, width, onClick)
	local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local new = Button("New chat", 76, function() ns.NewChat() end)
new:SetPoint("TOPLEFT", 12, -10)

local scroll = CreateFrame("ScrollFrame", "ForeverAIScroll", f, "ScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -62)
scroll:SetPoint("BOTTOMRIGHT", -32, 66)

local content = CreateFrame("Frame", nil, scroll)
content:SetSize(W - 52, 1)
scroll:SetScrollChild(content)
content:SetHyperlinksEnabled(true)
content:SetScript("OnHyperlinkClick", function(_, link, text, button) SetItemRef(link, text, button) end)
content:SetScript("OnHyperlinkEnter", function(self, link)
	GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
	pcall(GameTooltip.SetHyperlink, GameTooltip, link)
	GameTooltip:Show()
end)
content:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)

local status = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
status:SetPoint("BOTTOMLEFT", 16, 44)
status:SetPoint("BOTTOMRIGHT", -16, 44)
status:SetJustifyH("LEFT")
status:SetWordWrap(false)

local input = CreateFrame("EditBox", "ForeverAIInput", f, "InputBoxTemplate")
input:SetHeight(22)
input:SetPoint("BOTTOMLEFT", 22, 14)
input:SetPoint("BOTTOMRIGHT", -94, 14)
input:SetAutoFocus(false)
input:SetMaxLetters(0)
input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
input:SetScript("OnEnterPressed", function()
	if not ns.Waiting() then ns.Submit() end
end)
ns.input = input

-------------------------------------------------------------------------------
--  Spec and content, used for the gear verdicts
-------------------------------------------------------------------------------

local specButton = Button("", 200, function(self)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return ns.Print("Use /fai spec 1-4, /fai spec auto or /fai pvp.") end
	MenuUtil.CreateContextMenu(self, function(_, root)
		root:CreateTitle("Judge gear for")
		root:CreateRadio("Automatic (from talents)", function() return not ns.Me().spec end, function() ns.SetSpec(nil) end)
		for i, s in ipairs(ns.Specs()) do
			root:CreateRadio(s.name .. " - " .. s.role, function() return ns.Me().spec == i end, function() ns.SetSpec(i) end)
		end
		root:CreateDivider()
		root:CreateRadio("Raids and dungeons", function() return not ns.Me().pvp end, function() ns.SetPvp(nil) end)
		root:CreateRadio("PvP", function() return ns.Me().pvp end, function() ns.SetPvp(true) end)
	end)
end)
specButton:SetPoint("TOP", 0, -34)
function ns.UpdateSpec()
	local ok, spec = pcall(ns.Spec)
	specButton:SetText((ok and spec and spec.name or "Spec") .. (ns.Me().pvp and ", PvP" or ""))
end

-------------------------------------------------------------------------------
--  Sending: the addon selects the question, the player presses Ctrl+C
-------------------------------------------------------------------------------

local copy = CreateFrame("Frame", nil, f, "BackdropTemplate")
copy:SetPoint("BOTTOMLEFT", 8, 8)
copy:SetPoint("BOTTOMRIGHT", -8, 8)
copy:SetHeight(58)
copy:SetFrameLevel(f:GetFrameLevel() + 20)
copy:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
copy:SetBackdropColor(0.05, 0.15, 0.08, 1)
copy:EnableMouse(true)
copy:Hide()
local hint = copy:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
hint:SetPoint("TOP", 0, -8)
hint:SetText("Press Ctrl+C to send")

-- The text is long and unreadable, so it sits in a tiny clipped box.
local clip = CreateFrame("ScrollFrame", nil, copy)
clip:SetSize(40, 6)
clip:SetPoint("BOTTOMLEFT", 8, 8)
local box = CreateFrame("EditBox", nil, clip)
box:SetMultiLine(true)
box:SetAutoFocus(false)
box:SetMaxLetters(0)
box:SetFontObject("GameFontHighlightSmall")
box:SetSize(4000, 6)
box:SetAlpha(0)
clip:SetScrollChild(box)

local payload
local function Select()
	box:SetFocus()
	box:HighlightText()
end
box:SetScript("OnTextChanged", function(self, user)
	if user and payload then self:SetText(payload) Select() end
end)
box:SetScript("OnEscapePressed", function() ns.CancelSend() end)
box:SetScript("OnEditFocusLost", function()
	if payload then hint:SetText("Click here, then press Ctrl+C") end
end)
box:SetScript("OnEditFocusGained", function() hint:SetText("Press Ctrl+C to send") end)
box:SetScript("OnKeyDown", function(_, key)
	if key == "C" and IsControlKeyDown() and payload then
		-- The game copies after this handler.
		C_Timer.After(0.2, function()
			if payload then ns.HideCopy() ns.Sent() end
		end)
	end
end)
copy:SetScript("OnMouseDown", Select)

function ns.ShowCopy(text)
	payload = text
	box:SetText(text)
	copy:Show()
	Select()
end
function ns.HideCopy()
	payload = nil
	box:SetText("")
	box:ClearFocus()
	copy:Hide()
end

local cancel = CreateFrame("Button", nil, copy, "UIPanelButtonTemplate")
cancel:SetSize(80, 20)
cancel:SetPoint("BOTTOMRIGHT", -6, 5)
cancel:SetText("Cancel")
cancel:SetScript("OnClick", function() ns.CancelSend() end)

local reload = CreateFrame("Button", nil, copy, "UIPanelButtonTemplate")
reload:SetSize(130, 20)
reload:SetPoint("RIGHT", cancel, "LEFT", -6, 0)
reload:SetText("Reload instead")
reload:SetScript("OnClick", function() ns.SendByReload() end)

-- The same button sends a question or, while one is open, looks again.
local send = Button("Send", 74, function() ns.Submit() end)
send:SetPoint("BOTTOMRIGHT", -12, 14)

-------------------------------------------------------------------------------
--  Linking items: shift-click, or drop the item on the window
-------------------------------------------------------------------------------

local function Insert(link)
	if issecretvalue and issecretvalue(link) then return end
	if type(link) ~= "string" or not f:IsVisible() then return end
	local focus = GetCurrentKeyBoardFocus()
	if focus and focus ~= input then return end   -- the link went to the chat or a search box
	input:Insert(link .. " ")
	input:SetFocus()
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
	hooksecurefunc(ChatFrameUtil, "InsertLink", Insert)
elseif ChatEdit_InsertLink then
	hooksecurefunc("ChatEdit_InsertLink", Insert)
end

local function Drop()
	local kind, _, link = GetCursorInfo()
	if kind == "item" and link then
		ClearCursor()
		input:Insert(link .. " ")
		input:SetFocus()
	end
end
for _, frame in ipairs({ f, input }) do
	frame:SetScript("OnReceiveDrag", Drop)
	frame:HookScript("OnMouseUp", Drop)
end

-------------------------------------------------------------------------------
--  Chat text
-------------------------------------------------------------------------------

-- Gemini's answer is text from outside: every | is escaped first, so it cannot
-- contain game codes. Then bold, headings, bullets and item links are put in.
local function Pretty(s)
	s = s:gsub("|", "||"):gsub("\r", "")
	s = s:gsub("%[([^%]\n]+)%]%(item:(%d+)%)", function(name, id)
		id = tonumber(id)
		if id >= 2 ^ 31 or not ns.Call(C_Item.GetItemInfoInstant, id) then return name end
		local _, _, quality = ns.Call(C_Item.GetItemInfo, id)
		local c = quality and ITEM_QUALITY_COLORS[quality]
		return format("%s|Hitem:%d|h[%s]|h|r", c and c.hex or "|cff71d5ff", id, name)
	end)
	s = s:gsub("%*%*([^\n]-)%*%*", "|cffffd100%1|r")
	s = ("\n" .. s):gsub("\n#+%s*([^\n]+)", "\n|cffffd100%1|r"):gsub("\n([ \t]*)[%*%-][ \t]+", "\n%1• ")
	return s:sub(2)
end
ns.Pretty = Pretty

local WELCOME = "Ask anything about your character.\n\n"
	.. "Shift-click an item or drag it here to ask about it. Your stats, talents, gear, professions, gold and quest log are sent along. Open your bank once so it is known too.\n\nTry: which Sunken Temple quests am I missing? What drops for me in ZF? Best enchants for me? What is my rotation? How do I get more dps? Onyxia attunement?\n\n"
	.. "Type, press Enter, then press Ctrl+C: that copies the question for the helper program, which asks Gemini. No reload needed.\n\n"
	.. "|cff909090Verdicts are calculated with data from ForeverDB.net (https://foreverdb.net), game build "
	.. tostring(ns.gfMeta and ns.gfMeta.build) .. ".|r"

local lines = {}

function ns.Refresh()
	if not (ns.db and f:IsShown()) then return end
	local chat = ns.Chat()
	local y, lastTop = 0, 0
	local function put(i, text)
		local fs = lines[i]
		if not fs then
			fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			fs:SetJustifyH("LEFT")
			fs:SetWidth(W - 56)
			fs:SetSpacing(2)
			lines[i] = fs
		end
		fs:SetText(text)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", 0, -y)
		fs:Show()
		lastTop = y
		y = y + fs:GetStringHeight() + 10
	end
	if #chat == 0 then put(1, WELCOME) end
	for i, m in ipairs(chat) do
		if m.who == "user" then
			put(i, "|cff71d5ffYou:|r " .. m.text)
		elseif m.who == "model" then
			put(i, "|cff40ff80Gemini:|r " .. Pretty(m.text))
		else
			put(i, "|cffff6060" .. m.text:gsub("|", "||") .. "|r")
		end
	end
	for i = math.max(#chat, 1) + 1, #lines do lines[i]:Hide() end
	content:SetHeight(math.max(y, 1))
	-- The newest message starts at the top, or the chat ends at the bottom.
	C_Timer.After(0, function()
		scroll:SetVerticalScroll(math.max(0, math.min(lastTop, scroll:GetVerticalScrollRange())))
	end)
end
f:SetScript("OnShow", function()
	ns.UpdateSpec()
	ns.Refresh()
end)

function ns.Status(text) status:SetText(text or "") end
function ns.UpdateButton() send:SetText(ns.Waiting() and "Check" or "Send") end
function ns.Toggle() f:SetShown(not f:IsShown()) end

function ns.RestorePosition()
	local p = ns.db.pos
	if p then
		f:ClearAllPoints()
		f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	end
end
