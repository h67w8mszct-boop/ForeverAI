local ADDON, ns = ...

-- Minimap button on LibDataBroker and LibDBIcon, like ForeverBuff: button
-- collectors such as Leatrix Plus only leave LibDBIcon buttons alone.

local DBIcon = LibStub("LibDBIcon-1.0")

local launcher = LibStub("LibDataBroker-1.1"):NewDataObject(ADDON, {
	type = "data source",
	label = "Record",
	text = ADDON,
	icon = "Interface\\Icons\\Ability_CriticalStrike",
	OnClick = function()
		ns.ToggleWindow()
	end,
	OnTooltipShow = function(tooltip)
		tooltip:AddLine("ForeverCrit")
		tooltip:AddLine("Click: show records", 0.7, 0.7, 0.7)
		tooltip:AddLine("Drag: move around the minimap", 0.7, 0.7, 0.7)
	end,
})

-- LibDBIcon keeps position and visibility in the table it is handed, so this
-- waits for the saved variables.
function ns.InitMinimap()
	DBIcon:Register(ADDON, launcher, ns.db.minimap)
	ns.RefreshBroker()
end

-- Broker displays such as data bars show the newest record. Without any the
-- text stays the addon's name.
function ns.RefreshBroker()
	local name, rec, crit
	for _, kind in ipairs({ "damage", "healing" }) do
		for spell, entry in pairs(ns.db[kind]) do
			for _, slot in ipairs({ "hit", "crit" }) do
				local r = entry[slot]
				if r and (not rec or r.time > rec.time) then
					name, rec, crit = spell, r, slot == "crit"
				end
			end
		end
	end
	launcher.text = rec and format(crit and "%s %d crit" or "%s %d", name, rec.amount) or ADDON
end
