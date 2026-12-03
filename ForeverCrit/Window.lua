local ADDON, ns = ...

-- Record list: one row per spell with its best normal hit and best crit,
-- damage first, then healing. Target, rank and date sit in the tooltip.

local W, H = 400, 440
local ROW_H = 28
local ICON_SIZE = 22
local COL_W = 64

local KINDS = { "damage" }  -- healing is not tracked since the release
local KIND_LABEL = { damage = "Damage", healing = "Healing" }

local f = CreateFrame("Frame", "ForeverCritWindow", UIParent, "BackdropTemplate")
f:SetSize(W, H)
f:SetPoint("CENTER")
f:SetFrameStrata("DIALOG")
f:SetBackdrop({
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
f:SetMovable(true)
f:SetClampedToScreen(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
f:Hide()
tinsert(UISpecialFrames, f:GetName())

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", 0, -14)
title:SetText("ForeverCrit")

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)

local scroll = CreateFrame("ScrollFrame", "ForeverCritWindowScroll", f, "ScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -42)
scroll:SetPoint("BOTTOMRIGHT", -30, 46)

-- The complete records come from the combat log through Records.lua, which
-- the game only reads at login and on a reload.
local update = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
update:SetSize(110, 22)
update:SetPoint("BOTTOM", 0, 14)
update:SetText("Update")
update:SetScript("OnClick", function() ReloadUI() end)
update:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:AddLine("Update")
	GameTooltip:AddLine("Reloads the interface to bring in every hit from the combat log.", 0.8, 0.8, 0.8, true)
	GameTooltip:Show()
end)
update:SetScript("OnLeave", GameTooltip_Hide)

local content = CreateFrame("Frame", nil, scroll)
content:SetSize(W - 46, 1)
scroll:SetScrollChild(content)

local function Best(entry)
	return math.max(entry.hit and entry.hit.amount or 0, entry.crit and entry.crit.amount or 0)
end

local function Items()
	local out = {}
	for _, kind in ipairs(KINDS) do
		out[#out + 1] = { header = KIND_LABEL[kind] }
		local list = {}
		for name, entry in pairs(ns.db[kind]) do
			list[#list + 1] = { name = name, entry = entry, best = Best(entry) }
		end
		table.sort(list, function(a, b) return a.best > b.best end)
		if #list == 0 then out[#out + 1] = { empty = true } end
		for _, item in ipairs(list) do out[#out + 1] = item end
	end
	return out
end

local function AddRecordLine(label, rec)
	if not rec then return end
	local parts = {}
	local rank = C_Spell.GetSpellSubtext(rec.spell)
	if rank and rank ~= "" then parts[#parts + 1] = rank end
	if rec.target then parts[#parts + 1] = rec.target end
	parts[#parts + 1] = date("%d.%m.%Y", rec.time)
	GameTooltip:AddDoubleLine(label .. " " .. rec.amount, table.concat(parts, ", "), 1, 1, 1, 0.7, 0.7, 0.7)
end

local rows = {}

local function GetRow(i)
	if rows[i] then return rows[i] end

	local row = CreateFrame("Frame", nil, content)
	row:SetSize(content:GetWidth(), ROW_H)
	row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
	row:EnableMouse(true)
	row:SetScript("OnEnter", function(self)
		local e = self.item and self.item.entry
		if not e then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetSpellByID((e.crit or e.hit).spell)
		GameTooltip:AddLine(" ")
		AddRecordLine("Normal", e.hit)
		AddRecordLine("Crit", e.crit)
		GameTooltip:AddLine("Shift-click: remove this spell's records", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	-- A record can be wrong (see Core.lua), so a spell can be taken out.
	row:SetScript("OnMouseUp", function(self)
		local item = self.item
		if not (item and item.entry and IsShiftKeyDown()) then return end
		ns.db.damage[item.name] = nil
		ns.db.removed = ns.db.removed or {}
		ns.db.removed[item.name] = time()  -- keeps older combat log hits out as well
		GameTooltip:Hide()
		ns.RefreshWindow()
		ns.RefreshBroker()
	end)

	-- Section title or the "None yet." note.
	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.label:SetPoint("LEFT")

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON_SIZE, ICON_SIZE)
	row.icon:SetPoint("LEFT")
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	row.crit = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	row.crit:SetPoint("RIGHT", -4, 0)
	row.crit:SetWidth(COL_W)
	row.crit:SetJustifyH("RIGHT")

	row.hit = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	row.hit:SetPoint("RIGHT", row.crit, "LEFT")
	row.hit:SetWidth(COL_W)
	row.hit:SetJustifyH("RIGHT")

	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
	row.name:SetPoint("RIGHT", row.hit, "LEFT", -8, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)

	rows[i] = row
	return row
end

local function Amount(rec)
	return rec and tostring(rec.amount) or "|cff808080-|r"
end

local function Refresh()
	if not f:IsShown() or not ns.db then return end

	local items = Items()
	for i, item in ipairs(items) do
		local row = GetRow(i)
		local e = item.entry
		row.item = item
		row.label:SetShown(e == nil)
		row.icon:SetShown(e ~= nil)
		row.name:SetShown(e ~= nil)
		row.hit:SetShown(not item.empty)
		row.crit:SetShown(not item.empty)
		if item.header then
			row.label:SetFontObject("GameFontNormal")
			row.label:SetText(item.header)
			row.hit:SetFontObject("GameFontNormalSmall")
			row.crit:SetFontObject("GameFontNormalSmall")
			row.hit:SetText("Normal")
			row.crit:SetText("Crit")
		elseif item.empty then
			row.label:SetFontObject("GameFontDisable")
			row.label:SetText("None yet.")
		else
			local rec = e.crit or e.hit
			row.icon:SetTexture(C_Spell.GetSpellTexture(rec.spell))
			local rank = C_Spell.GetSpellSubtext(rec.spell)
			rank = (rank and rank ~= "") and ("  |cff909090" .. rank .. "|r") or ""
			row.name:SetText(item.name .. rank)
			row.hit:SetFontObject("GameFontHighlightLarge")
			row.crit:SetFontObject("GameFontNormalLarge")
			row.hit:SetText(Amount(e.hit))
			row.crit:SetText(Amount(e.crit))
		end
		row:Show()
	end
	for i = #items + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(1, #items * ROW_H))
end

ns.RefreshWindow = Refresh
f:SetScript("OnShow", Refresh)

function ns.ToggleWindow()
	f:SetShown(not f:IsShown())
end

-- With EllesmereUI installed the window takes its look, unless third-party
-- skins are switched off there. Without it nothing here runs.
if EllesmereUI and EllesmereUI.RegisterSkin then
	EllesmereUI.RegisterSkin(ADDON, function(S)
		S.Shell(f)
		title:SetPoint("TOP", 0, -5)  -- into the shell's title strip
		S.CloseButton(close)
		S.ScrollBar(scroll.ScrollBar)
	end)
end
