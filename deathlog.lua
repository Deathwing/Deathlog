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
local addonName, addon = ...

-- API compatibility: Classic Era uses GetAddOnMetadata, TBC Anniversary uses C_AddOns.GetAddOnMetadata
local GetAddOnMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata

local SOURCE = DeathNotificationLib.SOURCE

local function initVariables()
	---@diagnostic disable: lowercase-global
	deathlog_settings = deathlog_settings or {}
	deathlog_data = deathlog_data or {}
	deathlog_data_map = deathlog_data_map or {}
	deathlog_watchlist_entries = deathlog_watchlist_entries or {}
	-- Prune stale blank/whitespace-only watch list keys that could be
	-- created by older versions; these rendered an empty, unremovable row.
	for _key, _val in pairs(deathlog_watchlist_entries) do
		local _trimmed = type(_key) == "string" and _key:gsub("%s+", "") or ""
		if type(_key) ~= "string" or _trimmed == "" then
			deathlog_watchlist_entries[_key] = nil
		end
	end
	deathlog_record_econ_stats = deathlog_record_econ_stats or {}
	deathlog_entry_counts = deathlog_entry_counts or {}
	-- Pre-realm flat counters are stale once counts are per realm; they get
	-- recomputed from deathlog_data on first load, so drop the old scalars.
	for k, v in pairs(deathlog_entry_counts) do
		if type(v) ~= "table" then
			deathlog_entry_counts[k] = nil
		end
	end
	deathlog_purged = deathlog_purged or {}
	deathlog_entry_origin = deathlog_entry_origin or {}
	deathlog_ignored_senders = deathlog_ignored_senders or {}
	deathlog_hidden_names = deathlog_hidden_names or {}
	deathlog_precomputed = deathlog_precomputed or {}
	deathlog_archive = deathlog_archive or {}
	deathlog_personal_data = deathlog_personal_data or {}
	deathlog_dev_data = deathlog_dev_data or {}
	deathlog_char_data = deathlog_char_data or {}
	deathlog_char_state = deathlog_char_state or {}
	---@diagnostic enable: lowercase-global
end
initVariables()

-- If these are still the globals at ADDON_LOADED, Deathlog.lua did not load (missing or too large to compile).
local load_time_settings, load_time_data = deathlog_settings, deathlog_data
local settings_load_failed = false

local function copySettings(src)
	local out = {}
	for k, v in pairs(src) do
		if type(v) == "table" then
			out[k] = copySettings(v)
		elseif type(v) ~= "function" then
			out[k] = v
		end
	end
	return out
end

local function saveSettingsBackup()
	local total = Deathlog_archiveTotal() + Deathlog_personalLogCount()
	local backup = deathlog_settings_backup
	if settings_load_failed and type(backup) == "table" then
		total = math.max(total, tonumber(backup.db_total) or 0)
	end
	deathlog_settings_backup = {
		settings = copySettings(deathlog_settings),
		db_total = total,
		saved_at = GetServerTime(),
	}
end

local function showLoadFailedWarning()
	DEFAULT_CHAT_FRAME:AddMessage(Deathlog_L.load_failed_chat)
	if StaticPopup_Show then
		StaticPopup_Show("DEATHLOG_LOAD_FAILED")
	end
end

if StaticPopupDialogs then
	StaticPopupDialogs["DEATHLOG_LOAD_FAILED"] = {
		text = Deathlog_L.load_failed_popup,
		button1 = OKAY,
		timeout = 0,
		whileDead = true,
		hideOnEscape = false,
		showAlert = true,
		preferredIndex = 3,
	}
end

local sync_options -- forward declaration; populated after options table
local deathlog_sync_options_registered = false
local deathlog_minimap_button_stub = nil

local function setMiniLogShown(show)
	if Deathlog_minilog_setShown == nil then
		return nil
	end

	local is_shown = Deathlog_minilog_setShown(show)
	return is_shown
end

local function toggleMiniLog()
	if Deathlog_minilog_toggle == nil then
		return nil
	end

	local is_shown = Deathlog_minilog_toggle()
	return is_shown
end

local function handleMiniLogCommand(arg)
	local action = string.match(string.lower(arg or ""), "^%s*(%S*)") or ""
	if action == "show" or action == "on" then
		setMiniLogShown(true)
	elseif action == "hide" or action == "off" then
		setMiniLogShown(false)
	else
		toggleMiniLog()
	end
end

--- Hidden names are only reachable from the log's context menu while an entry
--- is visible, and hiding removes the entry — so unhiding needs a command.
local function handleHiddenCommand(command, name)
	if command == "unhide" then
		if name == "" then
			DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog:|r usage: |cffffffff/dl unhide <name>|r")
			return
		end
		name = Deathlog_resolveHiddenName(name)
		if not Deathlog_isNameHidden(name) then
			DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog:|r |cffffffff" .. name .. "|r is not hidden.")
			return
		end
		Deathlog_unhideName(name)
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog:|r unhid |cffffffff" .. name
			.. "|r. Past entries return only if a peer re-syncs them.")
		return
	end

	local names = Deathlog_getHiddenNames()
	if #names == 0 then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog:|r no hidden names.")
		return
	end
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog hidden names|r (|cffffffff/dl unhide <name>|r)")
	for _, n in ipairs(names) do
		DEFAULT_CHAT_FRAME:AddMessage("  |cffff4040" .. n .. "|r")
	end
end

local deathlog_minimap_button = LibStub("LibDataBroker-1.1"):NewDataObject(addonName, {
	type = "data source",
	text = addonName,
	icon = "Interface\\TARGETINGFRAME\\UI-TargetingFrame-Skull",
	OnClick = function(self, btn)
		if btn == "LeftButton" then
			if IsControlKeyDown() then
				toggleMiniLog()
			elseif IsShiftKeyDown() then
				DeathlogResetMenuPosition()
			else
				DeathlogToggleMenu(deathlog_data, DeathlogDataCopy.PRECOMPUTED_GENERAL_STATS, DeathlogDataCopy.PRECOMPUTED_LOG_NORMAL_PARAMS)
			end
		else
			Deathlog_OpenSettings()
		end
	end,
	OnTooltipShow = function(tooltip)
		tooltip:AddLine(addonName)
		tooltip:AddLine(Deathlog_L.minimap_btn_left_click)
		tooltip:AddLine(Deathlog_L.minimap_btn_ctrl_click)
		tooltip:AddLine(Deathlog_L.minimap_btn_shift_click)
		tooltip:AddLine(Deathlog_L.minimap_btn_right_click .. GAMEOPTIONS_MENU)
	end,
})
local function initMinimapButton()
	deathlog_minimap_button_stub = LibStub("LibDBIcon-1.0", true)
	if deathlog_minimap_button_stub:IsRegistered(addonName) then
		return
	end
	if deathlog_settings.minimap == nil then
		deathlog_settings.minimap = {}
	end
	deathlog_minimap_button_stub:Register(addonName, deathlog_minimap_button, deathlog_settings.minimap)

	if deathlog_settings["show_minimap"] ~= nil and deathlog_settings["show_minimap"] == false then
		deathlog_minimap_button_stub:Hide(addonName)
	end
end

local function loadWidgets()
	-- Each widget's applySettings registers its own Blizzard settings subcategory
	-- (the "foldout" panels under Deathlog). Run each in its own pcall so a single
	-- widget erroring on a player's saved settings (bad font/theme/sound value)
	-- can't abort the whole chain and leave the remaining foldouts unregistered.
	local steps = {
		function() Deathlog_minilog_applySettings(true) end,
		Deathlog_CRTWidget_applySettings,
		Deathlog_CTTWidget_applySettings,
		Deathlog_HIWidget_applySettings,
		Deathlog_HWMWidget_applySettings,
		DeathNotificationLib.UpdateDeathAlert,
		Deathlog_ReportWidget_ApplySettings,
	}
	for _, step in ipairs(steps) do
		if type(step) == "function" then
			local ok, err = pcall(step)
			if not ok then
				print("|cffff5555Deathlog|r: a settings panel failed to load: " .. tostring(err))
			end
		end
	end
end

function Deathlog_EntryCounts()
	local realm = Deathlog_realmKey()
	if not realm then
		return nil
	end
	deathlog_entry_counts[realm] = deathlog_entry_counts[realm] or {}
	return deathlog_entry_counts[realm]
end

--- Initialize entry counters from existing data on first load.
--- Classifies legacy entries by inspecting available fields:
---   - Has both class_id and race_id → "self_death" (older clients only had addon-reported deaths with full data)
---   - Missing class_id or race_id → "blizzard" (Blizzard's HARDCORE_DEATHS channel reports lack these fields)
local function initEntryCounters()
	local counts = Deathlog_EntryCounts()
	if not counts or counts["initialized"] then
		return
	end

	local total = 0
	local self_death = 0
	local blizzard = 0
	for _, entry in pairs(deathlog_data[Deathlog_realmKey()] or {}) do
		total = total + 1
		if entry["class_id"] and entry["race_id"] then
			self_death = self_death + 1
		else
			blizzard = blizzard + 1
		end
	end

	counts[SOURCE.SELF_DEATH] = self_death
	counts[SOURCE.BLIZZARD] = blizzard
	counts["total"] = total
	counts["initialized"] = true
end

function Deathlog_LoadFromHardcore()
	if Hardcore_Settings and Hardcore_Settings["death_log_entries"] then
		print("Retrieving deathlog entries...")
		local c = 0
		local new_entries = 0
		if deathlog_data == nil or deathlog_data["legacy"] == nil then
			deathlog_data["legacy"] = {}
		end
		local local_deathlog_fletcher16 = Deathlog_fletcher16
		for _, v in ipairs(Hardcore_Settings["death_log_entries"]) do
			c = c + 1
			local checksum = local_deathlog_fletcher16(v["name"], v["guild"], v["level"], v["source_id"])
			local converted_date = DeathlogConvertStringDateUnix(v["date"])
			if converted_date then
				if deathlog_data["legacy"][checksum] == nil then
					new_entries = new_entries + 1
				end
				deathlog_data["legacy"][checksum] = {
					["class_id"] = v["class_id"],
					["guild"] = v["guild"],
					["date"] = converted_date,
					["map_pos"] = v["map_pos"],
					["source_id"] = v["source_id"],
					["name"] = v["name"],
					["race_id"] = v["race_id"],
					["level"] = v["level"],
					["map_id"] = v["map_id"],
					["instance_id"] = v["instance_id"],
					["played"] = v["played"],
					["last_words"] = v["last_words"],
				}
			else
				print("failed")
			end
		end
		print("Complete. New entries: " .. new_entries .. ". Scanned: " .. c)
	end
end

-- sync_options registered in handleEvent after loadWidgets() so it appears last in the sidebar

-- In-memory index: name_index[realmName][indexName(player_name)] = { [checksum] = true, ... }
-- Allows efficient lookup of ALL existing entries for a player name (not just the latest).
-- Built lazily on first access per realm, maintained on insert/remove.
local name_index = {}

local function indexName(name)
	return Deathlog_IS_FOREVER and type(name) == "string" and name:lower() or name
end

local function ensureNameIndex(realmName)
	if name_index[realmName] then return end
	name_index[realmName] = {}
	for checksum, entry in pairs(deathlog_data[realmName] or {}) do
		local n = indexName(entry["name"])
		if n then
			if not name_index[realmName][n] then
				name_index[realmName][n] = {}
			end
			name_index[realmName][n][checksum] = true
		end
	end
end

function Deathlog_forgetNameIndex(realmName, name, checksum)
	local by_name = name and name_index[realmName] and name_index[realmName][indexName(name)]
	if by_name then
		by_name[checksum] = nil
	end
end

--- The keys a realm's log may hold deaths of `name` under; stale keys are possible.
---@param realmName string
---@param name string
---@return table<string, boolean>
function Deathlog_checksumsForName(realmName, name)
	ensureNameIndex(realmName)
	return name_index[realmName][indexName(name)] or {}
end

--- The stored shared-log death of `name` within the dedup window of `date`, if any.
---@param name string
---@param date number
---@param level number
---@param probe table|nil  Forever: compare class and race as well as the name
---@return table|nil entry
---@return string|nil checksum
function Deathlog_findSharedDeath(name, date, level, probe)
	local realmName = Deathlog_realmKey()
	local entries = deathlog_data[realmName]
	if not entries then return nil end
	ensureNameIndex(realmName)
	for cs in pairs(name_index[realmName][indexName(name)] or {}) do
		local entry = entries[cs]
		if entry and not (probe and DeathNotificationLib.IsOtherPlayer(entry, probe)) then
			local window = DeathNotificationLib.GetDedupWindow(math.max(level, tonumber(entry["level"]) or 0))
			if math.abs(date - (tonumber(entry["date"]) or 0)) <= window then
				return entry, cs
			end
		end
	end
end

local function isDroppedKey(realm, cs, player_data)
	if deathlog_purged[realm] and deathlog_purged[realm][cs] then
		return true
	end

	local precomputed_purges = DeathlogDataCopy.PRECOMPUTED_PURGES
	if precomputed_purges and precomputed_purges[realm] and precomputed_purges[realm][cs] then
		return true
	end

	return Deathlog_isArchived(realm, cs, player_data["date"], player_data)
end

--- Returns true if player_data represents a known-fake (i.e. hunter feign-death bug) or purged death and should be suppressed.
--- Checks static and runtime purge lists, plus identical map_pos against all stored entries for the same player (a reliable fabrication signal).
local function deathlog_isFilteredEntry(player_data, upgrade)
	local realm = Deathlog_realmKey()

	if deathlog_hidden_names[player_data.name] then
		return true
	end

	local cs = DeathNotificationLib.EntryKey(player_data)
	if isDroppedKey(realm, cs, player_data) then
		return true
	end

	local new_pos = player_data["map_pos"]
	local pname = indexName(player_data["name"])
	if not upgrade and new_pos and pname and name_index[realm] and name_index[realm][pname] then
		for existing_cs, _ in pairs(name_index[realm][pname]) do
			local stored = deathlog_data[realm] and deathlog_data[realm][existing_cs]
			if stored and stored["map_pos"] == new_pos and not DeathNotificationLib.IsOtherPlayer(stored, player_data) then
				return true
			end
		end
	end

	return false
end

local deathAlertAllowed = setmetatable({}, { __mode = "k" })

--- Keep the newer death live when two deaths share a checksum. Archive the older one.
---@param realmName string
---@param checksum string
---@param player_data table
---@return boolean
local function makeRoomForEntry(realmName, checksum, player_data)
	local db = deathlog_data[realmName]
	local have = db[checksum]
	if type(have) ~= "table" or have == player_data then return true end
	local level = math.max(tonumber(have["level"]) or 0, tonumber(player_data["level"]) or 0)
	local d_have, d_new = tonumber(have["date"]) or 0, tonumber(player_data["date"]) or 0
	if not DeathNotificationLib.IsOtherPlayer(have, player_data) and math.abs(d_have - d_new) <= DeathNotificationLib.GetDedupWindow(level) then
		return true
	end
	if d_new < d_have then
		Deathlog_archiveRecord(realmName, checksum, player_data)
		return false
	end
	if not Deathlog_archiveRecord(realmName, checksum, have) then return false end
	db[checksum] = nil
	Deathlog_forgetEntryOrigin(realmName, checksum)
	Deathlog_forgetNameIndex(realmName, have["name"], checksum)
	return true
end

local function newEntry(_player_data, _checksum, num_peer_checks, in_guild, source)
	if source == SOURCE.LOCAL_SELF then
		Deathlog_addPersonalEntry(_player_data, _checksum)
		return
	end
	if Deathlog_isPersonalEntry(_player_data) then return end

	local realmName = Deathlog_realmKey()

	if deathlog_data[realmName] == nil then
		deathlog_data[realmName] = {}
	end

	if deathlog_data_map[realmName] == nil then
		deathlog_data_map[realmName] = {}
	end

	ensureNameIndex(realmName)

	local player_name = _player_data["name"]
	local current_time = _player_data["date"] or GetServerTime()

	-- Until the archived-key filter is built, a synced death could be an archived one.
	if source == SOURCE.SYNC and not Deathlog_archiveKeysReady() then return end

	-- Reject entries that should be filtered
	local upgrade = source == SOURCE.UPGRADE
	if deathlog_isFilteredEntry(_player_data, upgrade) then return end

	-- Drop live broadcasts from senders the user muted. Sync entries have no
	-- trustworthy sender, so they are never matched against this list. Match on
	-- the unforgeable chat GUID first, falling back to name.
	local broadcast = source == SOURCE.SELF_DEATH or source == SOURCE.PEER_BROADCAST
	if (broadcast or upgrade) and _checksum and DeathNotificationLib.GetEntryOrigin then
		local origin_sender, _, origin_guid = DeathNotificationLib.GetEntryOrigin(_checksum)
		if Deathlog_isSenderIgnored(origin_sender, origin_guid) then
			deathAlertAllowed[_player_data] = false
			return
		end
	end

	Deathlog_mirrorOwnDeath(_player_data, _checksum, source)

	-- Decide before a dedup merge changes the stored position used by the alert filter.
	local live = broadcast or source == SOURCE.BLIZZARD
	if live then
		deathAlertAllowed[_player_data] = true
	end

	-- Check ALL existing entries for this player name for near-duplicate deaths.
	-- The old approach only checked the single latest entry via deathlog_data_map,
	-- which missed duplicates when the latest entry was a different (newer) death.
	local replaced
	local indexed_name = indexName(player_name)
	local existing_checksums = name_index[realmName][indexed_name]
	if existing_checksums then
		for cs, _ in pairs(existing_checksums) do
			local entry = deathlog_data[realmName][cs]
			if entry then
				local effective_level = math.max(tonumber(_player_data["level"]) or 0, tonumber(entry["level"]) or 0)
				local time_diff = math.abs(current_time - (entry["date"] or 0))
				if time_diff <= DeathNotificationLib.GetDedupWindow(effective_level) and not DeathNotificationLib.IsOtherPlayer(entry, _player_data) then
					local existing_quality = DeathNotificationLib.EntryQuality(entry)
					local new_quality = DeathNotificationLib.EntryQuality(_player_data)

					if upgrade or new_quality > existing_quality then
						local merged = DeathNotificationLib.MergeEntries(_player_data, entry)
						if upgrade then
							-- Do not restore an outdoor position the victim's dungeon report just corrected.
							merged.map_id, merged.instance_id, merged.map_pos = _player_data.map_id, _player_data.instance_id, _player_data.map_pos
						end
						_player_data = merged
						replaced = entry
						deathlog_data[realmName][cs] = nil
						existing_checksums[cs] = nil
						Deathlog_forgetEntryOrigin(realmName, cs)
						break
					else
						-- Keep the existing key and attribute the live sender to it.
						local merged = DeathNotificationLib.MergeEntries(entry, _player_data)
						deathlog_data[realmName][cs] = merged
						Deathlog_recordEntryOrigin(realmName, cs, _checksum, source)
						Deathlog_minilog_replaceEntry(entry, merged)
						return
					end
				end
			else
				-- Stale index entry, clean up
				existing_checksums[cs] = nil
			end
		end
	end

	local modified_checksum = DeathNotificationLib.EntryKey(_player_data)

	if not makeRoomForEntry(realmName, modified_checksum, _player_data) then return end

	deathlog_data[realmName][modified_checksum] = _player_data

	-- Maintain name index
	if not existing_checksums then
		existing_checksums = {}
		name_index[realmName][indexed_name] = existing_checksums
	end
	existing_checksums[modified_checksum] = true

	Deathlog_recordEntryOrigin(realmName, modified_checksum, _checksum, source)

	if replaced then
		Deathlog_minilog_replaceEntry(replaced, _player_data)
		if upgrade then Deathlog_menuRefreshSearchResults() end
	elseif live then
		Deathlog_widget_minilog_createEntry(_player_data)
	end

	-- Forever uses the in-memory name index for queries and sync. Avoid saving
	-- the full name twice more in a name-to-checksum table.
	if not Deathlog_IS_FOREVER then
		deathlog_data_map[realmName][player_name] = modified_checksum
	end

	Deathlog_recordWatchlistDeath(_player_data, not replaced and (live or source == SOURCE.QUERY))

	if upgrade and replaced then return end
	source = source or SOURCE.UNKNOWN
	local counts = Deathlog_EntryCounts()
	if counts then
		counts[source] = (counts[source] or 0) + 1
		counts["total"] = (counts["total"] or 0) + 1
	end

	Deathlog_archiveNoteEntry()
end

--- One-time cleanup: scan existing deathlog_data for near-duplicate entries
--- (same player name, same level, date within getDedupWindow(level)) and merge
--- them, keeping the highest-quality entry.  Runs synchronously on login.
--- Marks completion in deathlog_settings so it only runs once.
local DEDUP_CLEANUP_VERSION = 1  -- bump to re-run cleanup after future fixes
-- Forever: once per region key, and again after the migration moves rows into it.
local FOREVER_DEDUP_VERSION = 1

---@return number removed
local function dedupRealm(realmName, entries)
	local total_removed = 0
	-- Build a local name → [{checksum, date, level, quality}] index
	local by_name = {}
	for cs, entry in pairs(entries) do
		local n = entry["name"]
		if n then
			if not by_name[n] then by_name[n] = {} end
			by_name[n][#by_name[n] + 1] = {
				cs = cs,
				date = tonumber(entry["date"]) or 0,
				level = tonumber(entry["level"]) or 0,
				quality = DeathNotificationLib.EntryQuality(entry),
				class = Deathlog_IS_FOREVER and entry["class_id"] or nil,
				race = Deathlog_IS_FOREVER and entry["race_id"] or nil,
			}
		end
	end

	-- For each name, detect and merge near-duplicates
	for player_name, entry_list in pairs(by_name) do
		if #entry_list > 1 then
			-- Sort by date ascending
			table.sort(entry_list, function(a, b) return a.date < b.date end)

			local i = 1
			while i <= #entry_list do
				local j = i + 1
				while j <= #entry_list do
					local effective_level = math.max(entry_list[i].level, entry_list[j].level)
					local time_diff = math.abs(entry_list[j].date - entry_list[i].date)
					local a, b = entry_list[i], entry_list[j]
					local same = (a.class == nil or b.class == nil or a.class == b.class)
						and (a.race == nil or b.race == nil or a.race == b.race)
					if time_diff <= DeathNotificationLib.GetDedupWindow(effective_level) and same then
						-- Near-duplicate: keep the higher quality entry, merge data
						local keep = entry_list[i]
						local remove = entry_list[j]
						if remove.quality > keep.quality then
							keep, remove = remove, keep
							entry_list[i] = keep
						end

						local keep_entry = entries[keep.cs]
						local remove_entry = entries[remove.cs]
						if keep_entry and remove_entry then
							local merged = DeathNotificationLib.MergeEntries(keep_entry, remove_entry)
							entries[keep.cs] = merged
							if Deathlog_IS_FOREVER then
								local origins = deathlog_entry_origin[realmName]
								if type(origins) == "table" then
									origins[keep.cs] = origins[keep.cs] or origins[remove.cs]
									origins[remove.cs] = nil
								end
							end
							entries[remove.cs] = nil
							keep.class, keep.race = keep.class or remove.class, keep.race or remove.race
							-- Update name_index if it exists
							if name_index[realmName] and name_index[realmName][indexName(player_name)] then
								name_index[realmName][indexName(player_name)][remove.cs] = nil
							end
							total_removed = total_removed + 1
						end
						table.remove(entry_list, j)
					else
						j = j + 1
					end
				end
				i = i + 1
			end
		end
	end
	return total_removed
end

local function deathlog_runDedupCleanup()
	local total_removed = 0

	if not (deathlog_settings["dedup_cleanup_version"] and deathlog_settings["dedup_cleanup_version"] >= DEDUP_CLEANUP_VERSION) then
		for realmName, entries in pairs(deathlog_data) do
			if type(entries) == "table" then
				total_removed = total_removed + dedupRealm(realmName, entries)
			end
		end
		deathlog_settings["dedup_cleanup_version"] = DEDUP_CLEANUP_VERSION
	end

	if Deathlog_IS_FOREVER and not settings_load_failed then
		local done = deathlog_settings["forever_dedup_version"]
		if type(done) ~= "table" then
			done = {}
			deathlog_settings["forever_dedup_version"] = done
		end
		for realmName, entries in pairs(deathlog_data) do
			if type(entries) == "table" and Deathlog_foreverKeyOf(realmName) == realmName and (tonumber(done[realmName]) or 0) < FOREVER_DEDUP_VERSION then
				total_removed = total_removed + dedupRealm(realmName, entries)
				done[realmName] = FOREVER_DEDUP_VERSION
			end
		end
	end

	if total_removed > 0 then
		print("|cFF00FF00[Deathlog]|r Database cleanup: removed " .. total_removed .. " duplicate entries.")
	end
end

local deathlog_initialized = false

local precompute_running = false

---@param keep (fun(entry: table): boolean)|nil
local function foreverEntries(entries, keep)
	local kept, scanned = {}, 0
	for key, entry in pairs(entries or {}) do
		scanned = scanned + 1
		if scanned % 32 == 0 then Deathlog_YieldCheck() end
		if not Deathlog_predatesForever(entry["date"]) and (not keep or keep(entry)) then
			kept[key] = entry
		end
	end
	return kept
end

-- On Forever only this region's deaths since launch count, so a copied Classic settings folder adds none; logs not yet moved to the region key still count.
local function localStatsData()
	local data = Deathlog_withPersonalLog(deathlog_data)
	if not Deathlog_IS_FOREVER then
		return data
	end
	local key = Deathlog_realmKey()
	local blank = Deathlog_foreverBlankTarget(key)
	local out = {}
	for realm, entries in pairs(data) do
		if realm ~= Deathlog_PERSONAL_LOG_KEY and Deathlog_foreverKeyOf(realm, blank) == key then
			out[realm] = foreverEntries(entries)
		end
	end
	out[Deathlog_PERSONAL_LOG_KEY] = foreverEntries(data[Deathlog_PERSONAL_LOG_KEY], function(entry)
		return Deathlog_foreverKeyOf(Deathlog_personalEntryRealm(entry), blank) == key
	end)
	return out
end

-- A correction can keep its timestamp. Include the fields used for statistics and heatmaps.
-- Both sums ignore table iteration order. The second catches two rows exchanging causes.
local function localCacheKey(version, data)
	local n, date_sum, sum, squares = 0, 0, 0, 0
	local mod = 67108859 -- below 2^26, so a squared row value stays exact in Lua 5.1
	local step = 65599
	local byte, number, floor = string.byte, tonumber, math.floor
	local fields = { "source_id", "level", "class_id", "race_id", "map_id", "instance_id" }
	for realm, entries in pairs(data) do
		local group, label = 0, tostring(realm)
		for i = 1, #label do group = (group * step + byte(label, i)) % mod end
		for _, entry in pairs(entries) do
			n = n + 1
			date_sum = date_sum + (number(entry.date) or 0)
			local value = group
			for i = 1, #fields do
				value = (value * step + (number(entry[fields[i]]) or 0)) % mod
			end
			if deathlog_hidden_names and deathlog_hidden_names[entry.name] then value = mod - 1 - value end
			if type(entry.map_pos) == "string" or type(entry.map_pos) == "table" then
				local x, y = Deathlog_parseMapPos(entry.map_pos)
				x, y = number(x), number(y)
				if x and y then
					-- The wire format stores four decimal places per coordinate.
					value = (value * step + floor(x * 10000 + 0.5)) % mod
					value = (value * step + floor(y * 10000 + 0.5)) % mod
				end
			end
			sum = sum + value
			squares = squares + (value * value) % mod
			-- The yield budget counts calls, so check eight cheap rows at a time.
			if n % 8 == 0 then Deathlog_YieldCheck() end
		end
	end
	local key = string.format("%s:%s:%d:%.0f:%.0f:%.0f", tostring(version), tostring(WOW_PROJECT_ID), n, date_sum, sum, squares)
	key = key .. ":" .. tostring(deathlog_settings["addonless_logging"] == true)
	if Deathlog_IS_FOREVER then
		return key .. ":" .. Deathlog_realmKey() .. ":" .. tostring((select(2, GetBuildInfo())))
	end
	return key
end

-- One heavy step per frame; results are cached in deathlog_precomputed under localCacheKey().
---@param force boolean rebuild the local statistics even when their cache key still matches
local function buildPrecomputeSteps(force)
	local version = GetAddOnMetadata("Deathlog", "Version")
	local has_shipped_stats, has_shipped_heatmaps = Deathlog_HasShippedStats(), Deathlog_HasShippedHeatmaps()
	local precompute_steps = {}
	local local_data, cache_key
	if not (has_shipped_stats and has_shipped_heatmaps) then
		local_data = localStatsData()
		cache_key = localCacheKey(version, local_data)
	end

	-- Calculations yield across frames. Leave the last complete cache in place until all steps finish.
	local pending = {}
	if has_shipped_stats then
		deathlog_precomputed.PRECOMPUTED_GENERAL_STATS = nil
		deathlog_precomputed.PRECOMPUTED_LOG_NORMAL_PARAMS = nil
		deathlog_precomputed.PRECOMPUTED_LOG_NORMAL_PARAMS_BY_CAUSE = nil
		deathlog_precomputed.PRECOMPUTED_KAPLAN_MEIER = nil
		deathlog_precomputed.PRECOMPUTED_KAPLAN_MEIER_BY_CAUSE = nil
		deathlog_precomputed.PRECOMPUTED_MOST_DEADLY_BY_ZONE = nil
		deathlog_precomputed.PRECOMPUTED_CAUSE_STATS = nil
		deathlog_precomputed.PRECOMPUTED_PURGES = nil
	else
		local stats_key = cache_key .. ":ranks2"
		if force or not (stats_key == deathlog_precomputed.DD_VERSION and deathlog_precomputed.PRECOMPUTED_GENERAL_STATS and deathlog_precomputed.PRECOMPUTED_LOG_NORMAL_PARAMS and deathlog_precomputed.PRECOMPUTED_LOG_NORMAL_PARAMS_BY_CAUSE and deathlog_precomputed.PRECOMPUTED_KAPLAN_MEIER and deathlog_precomputed.PRECOMPUTED_KAPLAN_MEIER_BY_CAUSE and deathlog_precomputed.PRECOMPUTED_MOST_DEADLY_BY_ZONE and deathlog_precomputed.PRECOMPUTED_CAUSE_STATS and deathlog_precomputed.PRECOMPUTED_PURGES) then
			pending.DD_VERSION = stats_key
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_GENERAL_STATS = Deathlog_calculate_statistics(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_LOG_NORMAL_PARAMS = Deathlog_calculateLogNormalParameters(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_LOG_NORMAL_PARAMS_BY_CAUSE = Deathlog_calculateLogNormalParametersByCause(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_KAPLAN_MEIER = Deathlog_calculateKaplanMeier(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_KAPLAN_MEIER_BY_CAUSE = Deathlog_calculateKaplanMeierByCause(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_MOST_DEADLY_BY_ZONE = Deathlog_calculateMostDeadlyByZone(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_CAUSE_STATS = Deathlog_calculateCauseStats(local_data) end
			precompute_steps[#precompute_steps + 1] = function() pending.PRECOMPUTED_PURGES = Deathlog_calculatePurges(deathlog_data) end
		end
	end

	if has_shipped_heatmaps then
		deathlog_precomputed.HEATMAP_INTENSITY = nil
		deathlog_precomputed.HEATMAP_INTENSITY_BY_CAUSE = nil
		deathlog_precomputed.HEATMAP_CREATURE_SUBSET = nil
	else
		if force or not (cache_key == deathlog_precomputed.DNLD_VERSION and deathlog_precomputed.HEATMAP_INTENSITY and deathlog_precomputed.HEATMAP_INTENSITY_BY_CAUSE and deathlog_precomputed.HEATMAP_CREATURE_SUBSET) then
			-- Shared by the three heatmap steps.
			local heatmap_skull_locs
			precompute_steps[#precompute_steps + 1] = function()
				heatmap_skull_locs = Deathlog_calculateSkullLocs(local_data)
				pending.DNLD_VERSION = cache_key
			end
			precompute_steps[#precompute_steps + 1] = function() pending.HEATMAP_INTENSITY = Deathlog_calculateHeatmapIntensity(heatmap_skull_locs) end
			precompute_steps[#precompute_steps + 1] = function() pending.HEATMAP_INTENSITY_BY_CAUSE = Deathlog_calculateHeatmapIntensityByCause(heatmap_skull_locs) end
			precompute_steps[#precompute_steps + 1] = function() pending.HEATMAP_CREATURE_SUBSET = Deathlog_calculateHeatmapCreatureSubset(heatmap_skull_locs) end
		end
	end

	if not (has_shipped_stats and has_shipped_heatmaps) then
		precompute_steps[#precompute_steps + 1] = function()
			for field, result in pairs(pending) do deathlog_precomputed[field] = result end
			if not has_shipped_stats then
				DeathlogDataCopy.PRECOMPUTED_GENERAL_STATS = deathlog_precomputed.PRECOMPUTED_GENERAL_STATS
				DeathlogDataCopy.PRECOMPUTED_LOG_NORMAL_PARAMS = deathlog_precomputed.PRECOMPUTED_LOG_NORMAL_PARAMS
				DeathlogDataCopy.PRECOMPUTED_LOG_NORMAL_PARAMS_BY_CAUSE = deathlog_precomputed.PRECOMPUTED_LOG_NORMAL_PARAMS_BY_CAUSE
				DeathlogDataCopy.PRECOMPUTED_KAPLAN_MEIER = deathlog_precomputed.PRECOMPUTED_KAPLAN_MEIER
				DeathlogDataCopy.PRECOMPUTED_KAPLAN_MEIER_BY_CAUSE = deathlog_precomputed.PRECOMPUTED_KAPLAN_MEIER_BY_CAUSE
				DeathlogDataCopy.PRECOMPUTED_MOST_DEADLY_BY_ZONE = deathlog_precomputed.PRECOMPUTED_MOST_DEADLY_BY_ZONE
				DeathlogDataCopy.PRECOMPUTED_CAUSE_STATS = deathlog_precomputed.PRECOMPUTED_CAUSE_STATS
				DeathlogDataCopy.PRECOMPUTED_PURGES = deathlog_precomputed.PRECOMPUTED_PURGES
			end
			if not has_shipped_heatmaps then
				DeathNotificationLibDataCopy.HEATMAP_INTENSITY = deathlog_precomputed.HEATMAP_INTENSITY
				DeathNotificationLibDataCopy.HEATMAP_INTENSITY_BY_CAUSE = deathlog_precomputed.HEATMAP_INTENSITY_BY_CAUSE
				DeathNotificationLibDataCopy.HEATMAP_CREATURE_SUBSET = deathlog_precomputed.HEATMAP_CREATURE_SUBSET
			end
		end
	end

	return precompute_steps
end

---@param force boolean
---@param done fun(success: boolean) runs after the last step, or after a step errored
local function runPrecompute(force, done)
	-- Checking a large local log can also take several frames.
	precompute_running = true
	local co = coroutine.create(function()
		local steps = buildPrecomputeSteps(force)
		for i = 1, #steps do
			steps[i]()
		end
		return #steps
	end)

	local function resumePrecompute()
		if Deathlog_SetYieldActive then Deathlog_SetYieldActive(true) end
		local ok, result = coroutine.resume(co)
		if Deathlog_SetYieldActive then Deathlog_SetYieldActive(false) end

		if not ok then
			-- Still finalize, on a fresh frame: widgets cope with a missing table.
			precompute_running = false
			geterrorhandler()(result)
			C_Timer.After(0, function() done(false) end)
			return
		end

		if coroutine.status(co) == "dead" then
			precompute_running = false
			-- Bundled data requires no local work and can finish immediately.
			if result == 0 then
				done(true)
			else
				C_Timer.After(0, function() done(true) end)
			end
		else
			C_Timer.After(0, resumePrecompute)
		end
	end

	resumePrecompute()
end

local function realmTables(realmName)
	deathlog_data[realmName] = deathlog_data[realmName] or {}
	deathlog_data_map[realmName] = deathlog_data_map[realmName] or {}
	deathlog_purged[realmName] = deathlog_purged[realmName] or {}
	return deathlog_data[realmName], deathlog_data_map[realmName]
end

local function hardcoreDatabase()
	return realmTables(Deathlog_realmKey())
end

local function handleEvent(self, event, ...)
	if event == "ADDON_LOADED" then
		local loaded_addon = ...
		if loaded_addon == addonName then
			local backup = deathlog_settings_backup
			settings_load_failed = deathlog_settings == load_time_settings and deathlog_data == load_time_data
				and type(backup) == "table" and type(backup.settings) == "table" and (tonumber(backup.db_total) or 0) > 0
			initVariables()
			if settings_load_failed then
				for k, v in pairs(copySettings(backup.settings)) do
					deathlog_settings[k] = v
				end
			end
			-- Left by the removed archive reminder, also in older backups.
			deathlog_settings["archive_shared_upto"] = nil
			deathlog_settings["archive_cta_last_shown"] = nil
			-- Older options panels saved true without the player choosing it.
			if deathlog_settings["legacy_messages_reset"] == nil then
				deathlog_settings["legacy_messages"] = nil
				deathlog_settings["legacy_messages_reset"] = 1
			end
			-- "" waits for PLAYER_ENTERING_WORLD, where the region of the key is settled.
			if Deathlog_IS_FOREVER and not settings_load_failed then
				Deathlog_migrateForeverRealms()
			end
			Deathlog_collapsePersonalDuplicates()
			Deathlog_archiveOnLoad(settings_load_failed)
			self:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "PLAYER_LOGOUT" then
		saveSettingsBackup()
	elseif event == "PLAYER_ENTERING_WORLD" then
		if deathlog_initialized then return end
		deathlog_initialized = true
		initMinimapButton()
		Deathlog_settleRealmKey()
		if Deathlog_IS_FOREVER and not settings_load_failed then
			local moved, rewritten = Deathlog_migrateForeverRealms(Deathlog_realmKey())
			if moved > 0 or rewritten then
				Deathlog_collapsePersonalDuplicates()
				Deathlog_archiveOnLoad(false)
			end
		end
		Deathlog_archiveBuildKeys()
		if settings_load_failed then
			C_Timer.After(5, showLoadFailedWarning)
		end

		deathlog_settings["wow_project_id"] = WOW_PROJECT_ID
		-- A copied PTR archive must stay marked even if opened on live.
		if Deathlog_isTestClient() then
			deathlog_settings["is_ptr"] = true
		end

		-- Deathlog owns the death alert UI. Other addons also attach to DNL with
		-- their own settings table (e.g. Deathmap Live Tracker, for addonless
		-- logging); without an explicit priority the owner was decided by
		-- pairs() order, and when the other addon won, the DeathAlert panel
		-- read and wrote a table that is never saved, so every alert setting
		-- reset on /reload.
		deathlog_settings["death_alert_priority"] = 10
		deathlog_settings["DeathAlert"] = deathlog_settings["DeathAlert"] or {}
		deathlog_settings["DeathAlert"]["death_alert_options_parent"] = "Deathlog"
		deathlog_settings["DeathAlert"]["alertFilter"] = function(player_data)
			local allowed = deathAlertAllowed[player_data]
			if allowed ~= nil then
				deathAlertAllowed[player_data] = nil
				return not allowed
			end

			return deathlog_isFilteredEntry(player_data)
		end

		local realmName = Deathlog_realmKey()
		realmTables(realmName)

		-- One-time dedup cleanup of existing data (runs before stats/widgets)
		deathlog_runDedupCleanup()

		local version = GetAddOnMetadata("Deathlog", "Version")
		DeathNotificationLib.AttachAddon({
			name             = "Deathlog",
			tag              = "DLG",
			isUnitTracked    = Deathlog_isUnitTracked,
			isUnitRecordedLocally = Deathlog_isUnitRecordedLocally,
			findEntryByName  = Deathlog_findEntryByName,
			watchlistIconProvider = Deathlog_watchlistIcon,
			syncWindowDays   = Deathlog_archiveSyncWindow,
			settings         = deathlog_settings,
			db               = deathlog_data[realmName],
			db_map           = deathlog_data_map[realmName],
			hardcoreDatabase = Deathlog_IS_FOREVER and not realmName:match(" HC$") and hardcoreDatabase or nil,
			dev_data         = deathlog_dev_data,
			addon_version    = version,
			char_state       = deathlog_char_state,
			currentRegion    = Deathlog_IS_FOREVER and Deathlog_liveRegion or nil,
		})
		DeathNotificationLib.HookOnNewAddonEntry("Deathlog", newEntry)
		DeathNotificationLib.HookOnSelfDeath(Deathlog_noteOwnDeath)

		local function finalizePrecompute()
			loadWidgets()

			-- Check if we should show changelog popup (version upgrade)
			if Deathlog_CheckShowChangelog then
				Deathlog_CheckShowChangelog()
			end

			initEntryCounters()
			C_Timer.After(2.5, function()
				Deathlog_CheckCTA()
				Deathlog_startInvalidEntryCleanse()
				Deathlog_startHunterCleanup()
				Deathlog_startArchiveRollover()
				DeathNotificationLib.UpdateDeathAlert()
			end)

			if not deathlog_sync_options_registered then
				deathlog_sync_options_registered = true
				LibStub("AceConfig-3.0"):RegisterOptionsTable("DeathlogSync", sync_options)
				LibStub("AceConfigDialog-3.0"):AddToBlizOptions("DeathlogSync", "Database Sync", "Deathlog")
			end
		end

		runPrecompute(false, finalizePrecompute)
	end
end

--- Print the versions of Deathlog and its bundled sub-addons/libraries to chat,
--- noting if a newer Deathlog version has been detected from other players.
local function printVersions()
	local function metaVersion(name)
		return GetAddOnMetadata(name, "Version")
	end
	local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded

	local function formatVersion(v)
		if type(v) == "number" and v >= 1e9 then
			return date("!%Y-%m-%d", v)
		elseif type(v) == "number" and v >= 10000 then
			return string.format("%d.%d.%d", math.floor(v / 10000), math.floor(v / 100) % 100, v % 100)
		end
		return tostring(v)
	end

	local function isSameVersion(runtimeVersion, tocVersion)
		local toc = tostring(tocVersion):gsub("^v", "")
		return tostring(runtimeVersion) == toc or formatVersion(runtimeVersion) == toc
	end

	local getInfo = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
	local embeds = {}
	for name in (GetAddOnMetadata("Deathlog", "X-Embeds") or ""):gmatch("[^,%s]+") do
		embeds[name] = true
	end
	local function printCompanion(label, name, lib)
		local runtimeVersion = type(lib) == "table" and lib.VERSION or nil
		local version = metaVersion(name)
		local standaloneLoaded = isLoaded and isLoaded(name)
		local installed, reason
		if getInfo then
			local addon, _, _, _, why = getInfo(name)
			installed, reason = addon, why
		end
		local embedded = embeds[name]
		local status
		if runtimeVersion then
			local origin = type(lib) == "table" and lib.origin
			local same = standaloneLoaded and isSameVersion(runtimeVersion, version)
			local standalone = origin == name
			if standalone then
				status = Deathlog_L.version_standalone
			elseif origin == "Deathlog" then
				status = embedded and string.format(Deathlog_L.version_embedded, "Deathlog") or Deathlog_L.version_development
			elseif origin then
				status = string.format(Deathlog_L.version_embedded, origin)
			else
				status = Deathlog_L.version_unknown_source
			end
			if not standalone and version and (origin or not same) then
				local state = standaloneLoaded and Deathlog_L.version_superseded
					or reason == "DISABLED" and Deathlog_L.version_standalone_disabled or Deathlog_L.version_standalone_waiting
				status = string.format(state, status, formatVersion(tonumber(version) or version))
			end
		elseif standaloneLoaded then
			status = Deathlog_L.version_unavailable
		elseif reason == "DISABLED" then
			status = Deathlog_L.version_disabled
		elseif reason == "DEMAND_LOADED" then
			status = Deathlog_L.version_lazy
		elseif installed or version or embedded then
			status = Deathlog_L.version_waiting
		else
			DEFAULT_CHAT_FRAME:AddMessage(string.format(Deathlog_L.version_missing, label))
			return
		end
		local shown = version or Deathlog_L.version_unknown
		if runtimeVersion then
			shown = runtimeVersion
		end
		DEFAULT_CHAT_FRAME:AddMessage("  " .. label .. ": |cffffffff" .. formatVersion(tonumber(shown) or shown) .. "|r |cff999999(" .. status .. ")|r")
	end

	DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog:|r " .. Deathlog_L.version_heading)

	local mainVersion = metaVersion("Deathlog") or "unknown"
	DEFAULT_CHAT_FRAME:AddMessage("  Deathlog: |cffffffff" .. mainVersion .. "|r")

	printCompanion("DeathNotificationLib", "DeathNotificationLib", DeathNotificationLib)

	-- Optional data companions: only report as active when actually loaded.
	printCompanion("DeathlogData", "DeathlogData", DeathlogData)
	printCompanion("DeathNotificationLibData", "DeathNotificationLibData", DeathNotificationLibData)
	printCompanion("ProfanityLib", "ProfanityLib", ProfanityLib)
	printCompanion("ProfanityLibData", "ProfanityLibData", ProfanityLibData)

	-- Note a known newer version, if one has been detected from other players.
	local detected = deathlog_settings and deathlog_settings["newest_detected_update_version"]
	if detected and Deathlog_IsVersionNewer and Deathlog_IsVersionNewer(detected, mainVersion) then
		DEFAULT_CHAT_FRAME:AddMessage("|cffff5555Update available:|r Deathlog |cffffffff" .. tostring(detected)
			.. "|r has been seen from other players. Type |cffffffff/dl update|r for download sources.")
	else
		DEFAULT_CHAT_FRAME:AddMessage("|cff55ff55You're up to date|r as far as Deathlog can tell.")
	end
end
Deathlog_PrintVersions = printVersions

local function recomputeLocalStats()
	if Deathlog_HasShippedStats() and Deathlog_HasShippedHeatmaps() then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog|r  " .. Deathlog_L.recompute_shipped)
		return
	end
	if precompute_running or not deathlog_initialized then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog|r  " .. Deathlog_L.recompute_busy)
		return
	end
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog|r  " .. Deathlog_L.recompute_start)
	runPrecompute(true, function(success)
		if not success then
			DEFAULT_CHAT_FRAME:AddMessage("|cffff5555Deathlog|r  " .. Deathlog_L.recompute_failed)
			return
		end
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Deathlog|r  " .. Deathlog_L.recompute_done)
	end)
end

local function SlashHandler(msg, editbox)
	local command, arg = string.match(string.lower(msg or ""), "^%s*(%S*)%s*(.-)%s*$")
	command = command or ""
	arg = arg or ""
	-- Character names are case-sensitive, so keep the untouched argument too.
	local raw_arg = string.match(msg or "", "^%s*%S*%s*(.-)%s*$") or ""

	if command == "version" or command == "versions" then
		printVersions()
	elseif command == "option" or command == "options" then
		Deathlog_OpenSettings()
	elseif command == "alert" then
		DeathNotificationLib.TestDeathAlert()
	elseif command == "sync" then
		DeathNotificationLib.SyncStatus()
	elseif command == "changelog" then
		if Deathlog_ShowChangelog then
			Deathlog_ShowChangelog()
		end
	elseif command == "update" or command == "updates" then
		Deathlog_ShowUpdateSources()
	elseif command == "hidden" or command == "unhide" then
		handleHiddenCommand(command, raw_arg)
	elseif command == "minilog" or command == "mini" or command == "mini-log" or command == "ml" then
		handleMiniLogCommand(arg)
	elseif command == "recompute" then
		recomputeLocalStats()
	else
		DeathlogShowMenu(deathlog_data, DeathlogDataCopy.PRECOMPUTED_GENERAL_STATS, DeathlogDataCopy.PRECOMPUTED_LOG_NORMAL_PARAMS)
	end
end

SLASH_DEATHLOG1, SLASH_DEATHLOG2 = "/deathlog", "/dl"
SlashCmdList["DEATHLOG"] = SlashHandler

local deathlog_event_handler = CreateFrame("Frame", "deathlog", nil, "BackdropTemplate")
deathlog_event_handler:RegisterEvent("ADDON_LOADED")
deathlog_event_handler:RegisterEvent("PLAYER_ENTERING_WORLD")
deathlog_event_handler:RegisterEvent("PLAYER_LOGOUT")

deathlog_event_handler:SetScript("OnEvent", handleEvent)

-- reset leaked SetWhoToUi on chat shift-click
hooksecurefunc("SetItemRef", function(link)
	if IsShiftKeyDown() and type(link) == "string" and not Deathlog_isSecret(link) and string.sub(link, 1, 6) == "player" then
		C_FriendList.SetWhoToUi(false)
	end
end)

local LSM30 = LibStub("LibSharedMedia-3.0", true)
local options = {
	name = addonName,
	handler = Hardcore,
	type = "group",
	args = {
		load_from_hc = {
			type = "execute",
			name = "Import deathlog from hardcore",
			desc = "Import deathlog from hardcore. This will append entries.",
			width = 1.3,
			order = 1,
			hidden = Deathlog_IS_FOREVER,
			func = function()
				Deathlog_LoadFromHardcore()
			end,
		},
		clear_cache_button = {
			type = "execute",
			name = Deathlog_L.cache_clear,
			desc = Deathlog_L.cache_clear_desc,
			confirm = true,
			confirmText = Deathlog_L.cache_clear_confirm,
			width = 1.3,
			order = 2,
			func = function()
				-- DNL keeps these two realm tables for query and sync until logout.
				local current = Deathlog_realmKey()
				for _, store in ipairs({ deathlog_data, deathlog_data_map }) do
					for realm, rows in pairs(store) do
						if type(rows) == "table" then wipe(rows) end
						if realm ~= current then store[realm] = nil end
					end
				end
				wipe(name_index)
				Deathlog_clearEntryOrigins()
				Deathlog_refreshAfterModeration()
			end,
		},
		peer_reporting = {
			type = "toggle",
			name = "Allow peer-reported deaths",
			desc = "When enabled, deaths that another player reports for the victim, such as a party or raid member's death or a tarnished soul detection, are added to your log and can show a death alert. When disabled, those reports are ignored; self-reported deaths, Blizzard's hardcore death notifications and database sync still arrive. This setting is shared with other addons that use DeathNotificationLib: while any of them allows peer reports, they are accepted.",
			width = 1.3,
			order = 10,
			get = function()
				if deathlog_settings["peer_reporting"] == nil then
					deathlog_settings["peer_reporting"] = true
				end
				return deathlog_settings["peer_reporting"]
			end,
			set = function()
				deathlog_settings["peer_reporting"] = not deathlog_settings["peer_reporting"]
			end,
		},
		accept_legacy_messages = {
			type = "toggle",
			hidden = Deathlog_IS_FOREVER,
			name = "Accept legacy protocol messages",
			desc = "Off by default. When enabled, death messages from older addon versions (v0–v2 protocol) are accepted. When disabled, only current (v3) protocol messages are processed. Like peer reports, this setting is shared with other addons that use DeathNotificationLib.",
			width = 1.5,
			order = 20,
			get = function()
				return deathlog_settings["legacy_messages"] == true
			end,
			set = function()
				deathlog_settings["legacy_messages"] = not deathlog_settings["legacy_messages"]
			end,
		},
		show_addonless_deaths = {
			type = "toggle",
			name = "Allow addonless death logging",
			desc = "Include Blizzard death announcements even when the player's race and class are unknown. These entries may lack precise locations.",
			width = 1.3,
			order = 30,
			get = function()
				if deathlog_settings["addonless_logging"] == nil then
					deathlog_settings["addonless_logging"] = false
				end
				return deathlog_settings["addonless_logging"]
			end,
			set = function()
				deathlog_settings["addonless_logging"] = not deathlog_settings["addonless_logging"]
				Deathlog_refreshAfterModeration()
			end,
		},
		auto_blizzard_deaths = {
			type = "toggle",
			name = "Auto-configure Blizzard death tracking",
			desc = "When enabled, Deathlog automatically configures the Blizzard hardcore death CVars, joins the HardcoreDeaths channel (hidden), and periodically verifies they remain active. This lets us convert Blizzard's built-in death notifications into full Deathlog entries. If you don't want lower-quality data from these notifications, you can leave this on and disable 'Allow addonless death logging' instead.",
			width = 1.5,
			order = 35,
			get = function()
				if deathlog_settings["auto_blizzard_deaths"] == nil then
					deathlog_settings["auto_blizzard_deaths"] = true
				end
				return deathlog_settings["auto_blizzard_deaths"]
			end,
			set = function()
				deathlog_settings["auto_blizzard_deaths"] = not deathlog_settings["auto_blizzard_deaths"]
			end,
		},
		auto_hide_chat_channels = {
			type = "toggle",
			name = "Auto-hide addon chat channels",
			desc = "When enabled, Deathlog automatically hides its chat channels (death alerts, sync) from all chat frames so they don't clutter your chat windows. Disable this if you want to see the raw channel traffic for debugging.",
			width = 1.3,
			order = 36,
			get = function()
				if deathlog_settings["auto_hide_chat_channels"] == nil then
					deathlog_settings["auto_hide_chat_channels"] = true
				end
				return deathlog_settings["auto_hide_chat_channels"]
			end,
			set = function()
				deathlog_settings["auto_hide_chat_channels"] = not deathlog_settings["auto_hide_chat_channels"]
			end,
		},
		share_playtime = {
			type = "toggle",
			name = "Keep playtime on logged deaths",
			desc = "Only controls whether the /played time that comes with a death is kept on deaths saved in your own log (and in their death alerts). When disabled, it is removed before they are saved. This never hides your own /played time from your death message.",
			width = 1.3,
			order = 37,
			get = function()
				if deathlog_settings["share_playtime"] == nil then
					deathlog_settings["share_playtime"] = true
				end
				return deathlog_settings["share_playtime"]
			end,
			set = function()
				deathlog_settings["share_playtime"] = not deathlog_settings["share_playtime"]
			end,
		},
		personal_log = {
			type = "toggle",
			name = "Keep a personal death log",
			desc = "Your own deaths are kept in a personal log that all your characters on this account share (each game version has its own), saved in Deathlog.lua. Hardcore deaths still go to the shared log as well; the personal copies are never broadcast or synced, and wowdeathmap.com ignores them if you share the file. The newest 5,000 across the account are kept. Find them in the Search tab under Server: Personal.",
			width = 1.3,
			order = 38,
			hidden = function()
				return not Deathlog_isPersonalLogAvailable()
			end,
			get = function()
				if deathlog_settings["personal_log"] == nil then
					deathlog_settings["personal_log"] = true
				end
				return deathlog_settings["personal_log"]
			end,
			set = function()
				deathlog_settings["personal_log"] = not deathlog_settings["personal_log"]
			end,
		},
		clear_personal_log = {
			type = "execute",
			name = "Clear personal log",
			desc = "Remove every death from the personal log, for all characters on this account.",
			width = 1.3,
			order = 39,
			confirm = true,
			confirmText = "Remove every death from the personal log of all characters on this account? This cannot be undone.",
			hidden = function()
				return not Deathlog_isPersonalLogAvailable()
			end,
			disabled = function()
				return Deathlog_personalLogCount() == 0
			end,
			func = function()
				Deathlog_clearPersonalLog()
				if Deathlog_menuRefreshSearchResults then
					Deathlog_menuRefreshSearchResults()
				end
			end,
		},
		show_minimap_button = {
			type = "toggle",
			name = "Show minimap button",
			desc = "Toggles whether the minimap button is visible.",
			width = 1.3,
			order = 40,
			get = function()
				if deathlog_settings["show_minimap"] == nil then
					deathlog_settings["show_minimap"] = true
				end
				return deathlog_settings["show_minimap"]
			end,
			set = function()
				deathlog_settings["show_minimap"] = not deathlog_settings["show_minimap"]

				if not deathlog_minimap_button_stub then return end

				if deathlog_settings["show_minimap"] then
					deathlog_minimap_button_stub:Show(addonName)
				else
					deathlog_minimap_button_stub:Hide(addonName)
				end
			end,
		},
		colored_tooltips = {
			type = "toggle",
			name = "Colored tooltips",
			desc = "Toggles whether tooltips have colored fields.",
			width = 1.3,
			order = 50,
			get = function()
				if deathlog_settings["colored_tooltips"] == nil then
					deathlog_settings["colored_tooltips"] = false
				end
				return deathlog_settings["colored_tooltips"]
			end,
			set = function()
				deathlog_settings["colored_tooltips"] = not deathlog_settings["colored_tooltips"]
			end,
		},
		auto_refresh_search = {
			type = "toggle",
			name = Deathlog_L.search_auto_refresh,
			desc = Deathlog_L.search_auto_refresh_desc,
			width = 1.3,
			order = 55,
			get = function()
				if deathlog_settings["auto_refresh_search"] == nil then
					deathlog_settings["auto_refresh_search"] = false
				end
				return deathlog_settings["auto_refresh_search"]
			end,
			set = function()
				deathlog_settings["auto_refresh_search"] = not deathlog_settings["auto_refresh_search"]
			end,
		},
		european_date_format = {
		type = "toggle",
		name = "Use DD/MM/YYYY date format",
		desc = "Display dates as DD/MM/YY instead of MM/DD/YY.",
		width = 1.3,
		order = 56,
		get = function()
			return not not deathlog_settings["european_date_format"]
		end,
		set = function()
			deathlog_settings["european_date_format"] = not deathlog_settings["european_date_format"]
		end,
		},
		prediction_radius = {
			type = "range",
			name = "Source prediction radius",
			desc = "Search radius (in map cells) when predicting the death source from heatmap data. Higher values may find matches further away but could be less accurate.",
			width = 1.5,
			order = 60,
			min = 0,
			max = 20,
			step = 1,
			get = function()
				if deathlog_settings["prediction_radius"] == nil then
					deathlog_settings["prediction_radius"] = 5
				end
				return deathlog_settings["prediction_radius"]
			end,
			set = function(_, val)
				deathlog_settings["prediction_radius"] = val
			end,
		},
	},
}

LibStub("AceConfig-3.0"):RegisterOptionsTable(addonName, options)
local _, deathlog_settings_category_id = LibStub("AceConfigDialog-3.0"):AddToBlizOptions(addonName, "Deathlog", nil)

-- Newer clients (TBC Anniversary 2.5.6+) require the numeric category ID returned
-- by AddToBlizOptions; passing the addon name string errors in OpenSettingsPanel.
function Deathlog_OpenSettings()
	if Settings and Settings.OpenToCategory and deathlog_settings_category_id then
		local ok = pcall(Settings.OpenToCategory, deathlog_settings_category_id)
		if ok then
			return
		end
	end
	LibStub("AceConfigDialog-3.0"):Open(addonName)
end

sync_options = {
	name = "Database Sync",
	type = "group",
	args = {
		sync_desc = {
			type = "description",
			name = "Continuously sync death entries with other Deathlog users in the background. Peers exchange watermarks, manifests, and entries over a dedicated addon channel.",
			fontSize = "medium",
			order = 1,
		},
		sync_enabled = {
			type = "toggle",
			name = "Enable database sync",
			desc = "Toggle background database sync on or off.",
			width = 1.3,
			order = 10,
			get = function()
				if deathlog_settings["sync_enabled"] == nil then
					deathlog_settings["sync_enabled"] = true
				end
				return deathlog_settings["sync_enabled"]
			end,
			set = function()
				deathlog_settings["sync_enabled"] = not deathlog_settings["sync_enabled"]
			end,
		},
		sync_window_days = {
			type = "range",
			name = "Sync window (days)",
			desc = "Only sync entries from the last N days. Larger windows exchange more data but cover more history. Set to -1 to sync ALL data (up to 30 days once older deaths are archived). Days that moved into the archive are never synced back.",
			width = 1.5,
			min = -1,
			max = 30,
			step = 1,
			order = 20,
			get = function()
				if deathlog_settings["sync_window_days"] == nil then
					deathlog_settings["sync_window_days"] = 7
				end
				return deathlog_settings["sync_window_days"]
			end,
			set = function(_, val)
				deathlog_settings["sync_window_days"] = val
			end,
		},
		sync_interval = {
			type = "range",
			name = "Watermark interval (seconds)",
			desc = "How often to broadcast your watermark to other peers. Lower values detect gaps faster but generate more traffic.",
			width = 1.5,
			min = 60,
			max = 3600,
			step = 30,
			order = 30,
			get = function()
				if deathlog_settings["sync_interval"] == nil then
					deathlog_settings["sync_interval"] = 300
				end
				return deathlog_settings["sync_interval"]
			end,
			set = function(_, val)
				deathlog_settings["sync_interval"] = val
			end,
		},
		sync_max_entries = {
			type = "range",
			name = "Max entries per sync",
			desc = "Maximum number of entries to request in a single sync session. Higher values catch up faster but use more bandwidth.",
			width = 1.5,
			min = 10,
			max = 2000,
			step = 10,
			order = 40,
			get = function()
				if deathlog_settings["sync_max_entries"] == nil then
					deathlog_settings["sync_max_entries"] = 500
				end
				return deathlog_settings["sync_max_entries"]
			end,
			set = function(_, val)
				deathlog_settings["sync_max_entries"] = val
			end,
		},
		sync_cooldown = {
			type = "range",
			name = "Sync cooldown (seconds)",
			desc = "Minimum time between sync sessions. Lower values re-sync sooner after finishing but generate more traffic. Set to 0 to sync continuously.",
			width = 1.5,
			min = 0,
			max = 3600,
			step = 30,
			order = 45,
			get = function()
				if deathlog_settings["sync_cooldown"] == nil then
					deathlog_settings["sync_cooldown"] = 300
				end
				return deathlog_settings["sync_cooldown"]
			end,
			set = function(_, val)
				deathlog_settings["sync_cooldown"] = val
			end,
		},
		sync_status = {
			type = "execute",
			name = "Show sync status",
			desc = "Print current sync status to chat (state, peer count, last sync time, cooldown).",
			width = 1.3,
			order = 50,
			func = function()
				DeathNotificationLib.SyncStatus()
			end,
		},
		db_size_header = {
			type = "header",
			name = "Database size",
			order = 60,
		},
		db_size = {
			type = "description",
			name = function()
				return Deathlog_archiveSizeText()
			end,
			fontSize = "medium",
			order = 61,
		},
		archive_live_cap = {
			type = "range",
			name = "Live log size (deaths)",
			desc = "How many of the newest deaths stay loaded, across all realms. Older deaths move into a packed archive inside Deathlog.lua; they still show up when you search or filter, and they are included when you share the file. If the file gets close to what WoW can load, Deathlog archives more on its own.",
			width = 1.5,
			min = 10000,
			max = 50000,
			step = 1000,
			order = 62,
			get = function()
				return Deathlog_archiveLiveCap()
			end,
			set = function(_, val)
				deathlog_settings["archive_live_cap"] = val
				Deathlog_startArchiveRollover()
			end,
		},
	},
}
