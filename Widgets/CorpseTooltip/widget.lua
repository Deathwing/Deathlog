--[[
Copyright 2023-2025 Yazpad (Aaron Ma) - original author
Copyright 2023-2026 Deathwing - current author
The Deathlog AddOn is distributed under the terms of the GNU General Public License (or the Lesser GPL).
This file is part of Deathlog.

The Deathlog AddOn is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

The Deathlog AddOn is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with the Deathlog AddOn. If not, see <http://www.gnu.org/licenses/>.
--]]
local loaded_ctt = false
local widget_name = "Corpse Tooltip"

local timer_handle = nil

local function enabled()
	local settings = deathlog_settings and deathlog_settings[widget_name]
	return settings and settings.enable_ctt
end

-- Keep punctuation around the localized player name literal.
local prefix, suffix = CORPSE_TOOLTIP:gsub("%%1%$s", "%%s"):match("^(.-)%%s(.*)$")
local function showCorpse()
	timer_handle = nil
	if not enabled() or not GameTooltip:IsShown() then return end
	local text = GameTooltipTextLeft1:GetText()
	if Deathlog_isSecret(text) or type(text) ~= "string" then return end
	if text:sub(1, #prefix) ~= prefix or text:sub(#text - #suffix + 1) ~= suffix then return end
	local name = text:sub(#prefix + 1, #text - #suffix)
	local entry
	if Deathlog_IS_FOREVER then
		entry = Deathlog_findEntryByName(name)
	else
		local realm = Deathlog_realmKey()
		local index = deathlog_data_map[realm]
		if index and deathlog_data[realm] then entry = deathlog_data[realm][index[name]] end
	end
	if entry then
		Deathlog_setTooltipFromEntry(entry)
		GameTooltip:Show()
	end
end

local function checkForEntryAndSetTooltip()
	if not enabled() then return end
	if timer_handle then timer_handle:Cancel() end
	timer_handle = C_Timer.NewTimer(0.1, showCorpse)
end

function Deathlog_activateCorpseTooltip()
	if loaded_ctt or not prefix or not enabled() then return end
	GameTooltip:HookScript("OnTooltipCleared", checkForEntryAndSetTooltip)
	GameTooltip:HookScript("OnShow", checkForEntryAndSetTooltip)
	loaded_ctt = true
end

local event_handler = CreateFrame("frame")
event_handler:RegisterEvent("PLAYER_ENTERING_WORLD")
event_handler:SetScript("OnEvent", Deathlog_activateCorpseTooltip)

local defaults = {
	["enable_ctt"] = true,
}

local function applyDefaults(_defaults, force)
	if deathlog_settings[widget_name] == nil then
		deathlog_settings[widget_name] = {}
	end
	for k, v in pairs(_defaults) do
		if deathlog_settings[widget_name][k] == nil or force then
			deathlog_settings[widget_name][k] = v
		end
	end
end

local options = {}
local optionsframe = nil
function Deathlog_CTTWidget_applySettings()
	applyDefaults(defaults)

	if deathlog_settings[widget_name]["enable_ctt"] then
		Deathlog_activateCorpseTooltip()
	end

	if optionsframe == nil then
		LibStub("AceConfig-3.0"):RegisterOptionsTable(widget_name, options)
		optionsframe = LibStub("AceConfigDialog-3.0"):AddToBlizOptions(widget_name, widget_name, "Deathlog")
	end
end

local function forceReset()
	applyDefaults(defaults, true)
	Deathlog_CTTWidget_applySettings()
end

options = {
	name = widget_name,
	type = "group",
	args = {
		enable_ctt = {
			type = "toggle",
			name = "Show corpse tooltip on hover.",
			desc = "Shows player death information on hover over a corpse.",
			width = 1.6,
			order = 1,
			get = function()
				return deathlog_settings[widget_name]["enable_ctt"]
			end,
			set = function()
				deathlog_settings[widget_name]["enable_ctt"] = not deathlog_settings[widget_name]["enable_ctt"]
				Deathlog_CTTWidget_applySettings()
			end,
		},
	},
}
