local _, ns = ...

-- Weakened Soul: Power Word: Shield leaves a 15 second debuff on its target
-- during which it cannot be shielded again. The addon starts its own timer
-- from the shield cast and corrects it against the real aura whenever the
-- client lets addons read auras (Forever hides auras in boss fights and PvP).
local Shield = {}
ns.Shield = Shield

local WS_NAME = "Weakened Soul"
local SHIELD_NAME = "Power Word: Shield"
-- Power Word: Shield ranks, used only when the client cannot name the spell
local SHIELD_RANKS = {
	[17] = true, [592] = true, [600] = true, [3747] = true, [6065] = true, [6066] = true,
	[10898] = true, [10899] = true, [10900] = true, [10901] = true, [25217] = true, [25218] = true,
}
local SHIELD_BUFF_NAME = "Power Word: Shield" -- the absorb itself, longer than Weakened Soul
local DEFAULT_SECONDS = 15
local DEFAULT_SHIELD_SECONDS = 30
local READY_SECONDS = 15 -- how long a freed member stays listed (green)
local SETTLE = 1.5 -- a fresh cast is not called "dropped" before the aura can show up

local REFRESH_INTERVAL = 0.5 -- UNIT_AURA fires a lot; the timers do not need it that often

local entries = {} -- [name] = { name, castAt, untilAt, readyAt, shieldUntil }
local duration = DEFAULT_SECONDS
local shieldDuration = DEFAULT_SHIELD_SECONDS
local lastRefresh = 0
local spellNames = {} -- [spellID] = name, or false when the client knows none
local learned = {} -- spellIDs seen to put Weakened Soul on a target
local lastCast -- the last cast on a group member, for /sph shield and for learning
local demo -- rows for /sph demo, or nil
local debugOn = false -- /sph debug: say what the tracker sees in chat
local lastLogAt = 0
local lastReport = {} -- [key] = time of the last one-shot report
local RING_MAX = 150 -- lines kept in the saved variables (StevePriestHelperDB.shieldLog)

-- Keeps the last lines in the saved variables (readable on disk after a
-- /reload: WTF/Account/<account>/<realm>/<character>/SavedVariables/
-- steve-priest-helper.lua, field shieldLog) so a bug report needs no copying.
local function ringAdd(line)
	local db = ns.db
	if not db then
		return
	end
	local log = db.shieldLog
	if type(log) ~= "table" then
		log = {}
		db.shieldLog = log
	end
	log[#log + 1] = line
	while #log > RING_MAX do
		table.remove(log, 1)
	end
end

local function stamp(msg)
	local clock = date and date("%H:%M:%S") or ("+%.1fs"):format(GetTime())
	return clock .. "  " .. tostring(msg)
end

-- Debug lines go to chat while /sph debug is on (a bug report is easier to read
-- than a description of one).
function Shield.SetDebug(on)
	debugOn = on and true or false
	ringAdd(stamp(debugOn and "--- debug on ---" or "--- debug off ---"))
	return debugOn
end

function Shield.DebugOn()
	return debugOn
end

-- Throttled so a burst of aura events cannot flood the chat; state changes
-- (cast, dropped, cleared) pass keep = true and are always said.
function Shield.Debug(msg, keep)
	if not debugOn then
		return
	end
	local now = GetTime()
	if not keep and now - lastLogAt < 0.2 then
		return
	end
	lastLogAt = now
	local line = stamp(msg)
	ringAdd(line)
	if ns.Print then
		ns.Print("|cff9c9488[shield]|r " .. tostring(msg))
	end
end

-- Something that should never happen: said once per 10 s even without the
-- debug toggle, so it cannot be missed.
function Shield.ReportOnce(key, msg)
	local now = GetTime()
	if lastReport[key] and now - lastReport[key] < 10 then
		return
	end
	lastReport[key] = now
	ringAdd(stamp("REPORT " .. tostring(msg)))
	if ns.Print then
		ns.Print("|cffff7366[shield]|r " .. tostring(msg) .. "  (/sph debug on)")
	end
end

local function spellName(spellID)
	local cached = spellNames[spellID]
	if cached ~= nil then
		return cached or nil
	end
	local name
	local C_Spell = rawget(_G, "C_Spell")
	if C_Spell and C_Spell.GetSpellName then
		local ok, value = pcall(C_Spell.GetSpellName, spellID)
		if ok and type(value) == "string" and not ns.IsHidden(value) then
			name = value
		end
	end
	if not name then
		local info = rawget(_G, "GetSpellInfo")
		if info then
			local ok, value = pcall(info, spellID)
			if ok and type(value) == "string" and not ns.IsHidden(value) then
				name = value
			end
		end
	end
	spellNames[spellID] = name or false
	return name
end

-- True when the cast spell is Power Word: Shield (any rank).
function Shield.IsShieldSpell(spellID)
	if spellID == nil or ns.IsHidden(spellID) then
		return false
	end
	if learned[spellID] then
		return true
	end
	local name = spellName(spellID)
	if name then
		return name == SHIELD_NAME
	end
	return SHIELD_RANKS[spellID] == true
end

local function unitName(unit)
	local fn = rawget(_G, "UnitName")
	if not fn then
		return nil
	end
	local ok, name = pcall(fn, unit)
	if not ok or type(name) ~= "string" or ns.IsHidden(name) then
		return nil
	end
	return name
end

-- Every group member the addon can see, player included, with their names.
local function groupNames()
	local names = {}
	local inGroup = rawget(_G, "IsInGroup")
	if inGroup then
		local ok, grouped = pcall(inGroup)
		-- only a plain "no" ends it here; a secret answer just means the client
		-- will not say (in a fight), so the unit tokens are probed below
		if ok and not ns.IsHidden(grouped) and grouped == false then
			return names, {}
		end
	end
	local isRaid = false
	local raid = rawget(_G, "IsInRaid")
	if raid then
		local ok, value = pcall(raid)
		isRaid = ok and not ns.IsHidden(value) and value == true
	end
	local count = 0
	local members = rawget(_G, "GetNumGroupMembers")
	if members then
		local ok, value = pcall(members)
		if ok and not ns.IsHidden(value) then
			count = tonumber(value) or 0
		end
	end
	local units = {}
	if isRaid and count > 0 then
		for i = 1, count do
			units[#units + 1] = "raid" .. i
		end
	elseif count > 0 then
		units[#units + 1] = "player"
		for i = 1, math.max(count - 1, 0) do
			units[#units + 1] = "party" .. i
		end
	else
		-- the group size is unreadable right now: try the party tokens anyway
		units[#units + 1] = "player"
		for i = 1, 4 do
			units[#units + 1] = "party" .. i
		end
		for i = 1, 40 do
			units[#units + 1] = "raid" .. i
		end
	end
	local unitOf = {}
	for _, unit in ipairs(units) do
		local name = unitName(unit)
		if name and not unitOf[name] then
			unitOf[name] = unit
			names[#names + 1] = name
		end
	end
	return names, unitOf
end

-- The group member a name belongs to, whatever case the cast event used.
local function matchGroupName(name, unitOf)
	if not name then
		return nil
	end
	if unitOf[name] then
		return name
	end
	local lower = name:lower()
	for groupName in pairs(unitOf) do
		if groupName:lower() == lower then
			return groupName
		end
	end
end

-- Is the client able to see this unit's auras at all? A party member out of
-- range has no readable auras at all, which must not look like "the debuff is
-- gone". Returns inRange, known.
local function inRange(unit)
	if unit == "player" then
		return true, true
	end
	local fn = rawget(_G, "UnitInRange")
	if not fn then
		return nil, false
	end
	local ok, inside, checked = pcall(fn, unit)
	if not ok or ns.IsHidden(checked) or checked ~= true or ns.IsHidden(inside) then
		return nil, false
	end
	return inside == true, true
end

-- An aura on a unit: seconds left and "present", nil and "absent", or nil and
-- "unknown" when the client hides auras (boss fights, PvP).
local function readAura(unit, name, filter)
	local auras = rawget(_G, "C_UnitAuras")
	local lookup = auras and auras.GetAuraDataBySpellName
	if not lookup then
		return nil, "unknown"
	end
	local value, returned
	local ok = pcall(function()
		local function collect(...)
			returned = select("#", ...)
			value = ...
		end
		collect(lookup(unit, name, filter))
	end)
	if not ok or (returned or 0) == 0 then
		return nil, "unknown"
	end
	if value == nil then
		return nil, "absent"
	end
	if type(value) ~= "table" or ns.IsHidden(value) then
		return nil, "unknown"
	end
	local expires
	local okField = pcall(function()
		expires = value.expirationTime
	end)
	if not okField or expires == nil or ns.IsHidden(expires) or type(expires) ~= "number" then
		return nil, "unknown"
	end
	if expires <= 0 then
		-- the client gave no expiration time (0 = runs forever, or it is not
		-- telling us): keep our own timer instead of ending it right here
		return nil, "unknown"
	end
	local left = expires - GetTime()
	if left <= 0 or left > 300 then
		return nil, "unknown" -- an expired or nonsense time is no use either
	end
	return left, "present"
end

-- Power Word: Shield went off: the timer starts right here, so the panel
-- switches from READY to the countdown on the cast itself. targetName is the
-- cast event's target and only passed when it belongs to this cast (instant
-- casts do not always send it); the current target is the fallback.
function Shield.OnCast(spellID, targetName)
	local now = GetTime()
	local castName = type(targetName) == "string" and not ns.IsHidden(targetName) and targetName ~= ""
		and targetName or nil
	if not Shield.IsShieldSpell(spellID) then
		-- remember it: if Weakened Soul shows up on that target right after, the
		-- spell was a Power Word: Shield the client could not name for us
		lastCast = { spellID = spellID, name = castName or unitName("target"), at = now, shield = false }
		return false
	end
	local _, unitOf = groupNames()
	local name = matchGroupName(castName, unitOf) or matchGroupName(unitName("target"), unitOf)
		or castName or unitName("target")
	if not name then
		lastCast = { spellID = spellID, at = now, shield = true, spell = spellName(spellID) }
		return false
	end
	lastCast = { spellID = spellID, name = name, at = now, shield = true, spell = spellName(spellID) }
	Shield.Debug(("cast %s on %s (unit %s, from cast event: %s)"):format(
		tostring(spellID), tostring(name), tostring(unitOf[name]),
		castName and "yes" or "no, used the target"), true)
	entries[name] = {
		name = name,
		unit = unitOf[name],
		castAt = now,
		untilAt = now + duration,
		fromCast = true,
		-- the shield itself (the absorb) outlasts Weakened Soul
		shieldUntil = now + shieldDuration,
		shieldFromCast = true,
	}
	return true
end

-- One member against its real aura: the entry follows the debuff when the
-- client shows it, otherwise the cast timer stands.
local function syncMember(name, unit, now)
	local entry = entries[name]
	if entry and unit then
		entry.unit = unit -- never forget a unit we already know
	end
	local inside, rangeKnown = inRange(unit)

	-- Power Word: Shield itself: it stays on the target after Weakened Soul is
	-- gone, so the row keeps its highlight while the shield is still there
	local shSecs, shState = readAura(unit, SHIELD_BUFF_NAME, "HELPFUL")
	if shState == "present" and shSecs then
		if not entry then
			entry = {
				name = name,
				unit = unit,
				castAt = now + shSecs - shieldDuration,
				untilAt = now - 1,
				shieldUntil = now + shSecs,
			}
			entries[name] = entry
		end
		entry.shieldUntil = now + shSecs
		entry.shieldSeen = true
		if entry.shieldFromCast and now - entry.castAt <= 2.5 then
			entry.shieldFromCast = false
			local total = entry.shieldUntil - entry.castAt
			if total >= 5 and total <= 120 then
				shieldDuration = total
			end
		end
	elseif entry and entry.shieldUntil then
		local absent = shState == "absent"
		if absent then
			if rangeKnown then
				absent = inside
			else
				absent = entry.shieldSeen == true
			end
		end
		if absent and now - entry.castAt >= SETTLE then
			entry.shieldUntil = nil -- the shield broke: all its absorb was used up
		end
	end

	local secs, state = readAura(unit, WS_NAME, "HARMFUL")
	if state == "present" and secs then
		if not entry then
			local cast = lastCast
			if cast and not cast.shield and cast.spellID and cast.name and cast.name:lower() == name:lower()
				and now - cast.at <= 2.5 then
				-- a cast we could not name (another language, a new rank) put this
				-- debuff here: remember the spell and time it from that cast
				learned[cast.spellID] = true
				cast.shield = true
				entry = { name = name, unit = unit, castAt = cast.at, untilAt = now + secs, fromCast = true }
			else
				-- another priest's shield, or one cast before the addon loaded
				entry = { name = name, unit = unit, castAt = now + secs - duration, untilAt = now + secs }
			end
			entries[name] = entry
		end
		entry.untilAt = now + secs
		entry.readyAt = nil
		entry.auraSeen = true
		-- just after our own cast the aura still runs its full time: learn it
		if entry.fromCast and now - entry.castAt <= 2.5 then
			entry.fromCast = false
			local total = entry.untilAt - entry.castAt
			if total >= 3 and total <= 60 then
				duration = total
			end
		end
	elseif entry then
		local absent = state == "absent"
		if absent then
			if rangeKnown then
				-- a member out of range reports no auras at all
				absent = inside
			else
				-- cannot check the distance: only trust "absent" once the aura was seen
				absent = entry.auraSeen == true
			end
		end
		if absent and entry.untilAt > now and now - entry.castAt >= SETTLE then
			entry.untilAt = now -- the debuff is gone early (dispelled, cleansed)
		end
		if entry.untilAt <= now and not entry.readyAt then
			entry.readyAt = entry.untilAt or now
		end
	end

	if entry then
		if entry.untilAt <= now and not entry.readyAt then
			entry.readyAt = now -- never leave a finished timer without its grace stamp
		end
		local shielded = entry.shieldUntil and entry.shieldUntil > now
		-- the row lives while the debuff or the shield is on, then a short grace
		if not shielded and entry.untilAt <= now and entry.readyAt and now - entry.readyAt >= READY_SECONDS then
			Shield.Debug(("row %s removed: %ds past the debuff and no shield left"):format(
				tostring(name), math.floor(now - entry.readyAt)), true)
			entries[name] = nil
		end
	end
end

-- One unit's auras changed (UNIT_AURA): look at that member at once, so a
-- shield shows its timer the moment the debuff lands and a cleanse is noticed
-- without waiting for the next tick.
function Shield.RefreshUnit(unit)
	if type(unit) ~= "string" or ns.IsHidden(unit) then
		return
	end
	local name = unitName(unit)
	if not name then
		return
	end
	syncMember(name, unit, GetTime())
end

-- Sync every member with its real aura and drop stale rows. A member with
-- Weakened Soul that the addon did not shield (another priest's shield, or one
-- cast before the addon was loaded) gets a row too while auras are readable.
function Shield.Refresh()
	local now = GetTime()
	if now - lastRefresh < REFRESH_INTERVAL then
		return
	end
	lastRefresh = now
	local names, unitOf = groupNames()
	if not demo then
		-- ns.PartyState(): true / false, or nil when the client hands IsInGroup
		-- out as a secret value (it does in a fight) - then nothing is dropped
		local grouped = nil
		if ns.PartyState then
			grouped = ns.PartyState()
		end
		if grouped == false then
			for name in pairs(entries) do
				Shield.Debug(("dropped %s: not in a group any more"):format(tostring(name)), true)
				entries[name] = nil
			end
		elseif grouped and #names >= 2 then
			for name in pairs(entries) do
				if not unitOf[name] then
					Shield.Debug(("dropped %s: not in the group (%s)"):format(
						tostring(name), table.concat(names, ",")), true)
					entries[name] = nil
				end
			end
		else
			-- in a group but the client hands out no member names (it hides
			-- group data in a fight): dropping them here would empty the panel
			local kept = 0
			for _ in pairs(entries) do
				kept = kept + 1
			end
			if kept > 0 then
				Shield.Debug(("kept %d entries: the group members could not be read"):format(kept))
			end
		end
	end
	for _, name in ipairs(names) do
		syncMember(name, unitOf[name], now)
	end
end

-- Rows for the panel, always in the same alphabetical order: { name, seconds }
-- while Weakened Soul is up, { name, ready = true } once it dropped (green for
-- READY_SECONDS).
function Shield.Rows()
	local rows = {}
	if demo then
		local now = GetTime()
		for _, row in ipairs(demo) do
			local left = row.ready and 0 or (row.seconds - (now - row.at))
			local shielded = row.shield == true
			if left > 0 then
				rows[#rows + 1] = { name = row.name, seconds = left, unit = row.unit, class = row.class,
					role = row.role, shield = shielded }
			else
				rows[#rows + 1] = { name = row.name, ready = true, unit = row.unit, class = row.class,
					role = row.role, shield = shielded }
			end
		end
	else
		local now = GetTime()
		for name, entry in pairs(entries) do
			local left = entry.untilAt - now
			local shielded = (entry.shieldUntil or 0) > now
			if left > 0 then
				rows[#rows + 1] = { name = name, seconds = left, unit = entry.unit, shield = shielded }
			else
				-- a member we still track always has a row: the timer running out
				-- turns it READY (Refresh drops the entry after the grace)
				rows[#rows + 1] = { name = name, ready = true, unit = entry.unit, shield = shielded }
			end
		end
	end
	table.sort(rows, function(a, b)
		local an, bn = a.name:lower(), b.name:lower()
		if an ~= bn then
			return an < bn
		end
		return a.name < b.name
	end)
	return rows
end

-- Sample rows for /sph demo (they count down and turn READY like the real ones).
function Shield.SetDemo(list)
	if not list then
		demo = nil
		return
	end
	local now = GetTime()
	demo = {}
	for _, row in ipairs(list) do
		demo[#demo + 1] = {
			name = row.name,
			seconds = row.seconds or 0,
			ready = row.ready,
			shield = row.shield,
			unit = row.unit,
			class = row.class,
			role = row.role,
			at = now,
		}
	end
end

function Shield.Clear()
	if not Shield.IsEmpty() then
		Shield.Debug("cleared (" .. Shield.Snapshot() .. ")", true)
	end
	for name in pairs(entries) do
		entries[name] = nil
	end
	demo = nil
end

function Shield.IsEmpty()
	return demo == nil and next(entries) == nil
end

-- One line with everything the tracker holds right now: what /sph shield and
-- the debug log print.
function Shield.Snapshot()
	local now = GetTime()
	local names, unitOf = groupNames()
	local parts, count = {}, 0
	for name, entry in pairs(entries) do
		count = count + 1
		local unit = entry.unit or unitOf[name]
		local wsSecs, wsState, shSecs, shState = nil, "no unit", nil, "no unit"
		if unit then
			wsSecs, wsState = readAura(unit, WS_NAME, "HARMFUL")
			shSecs, shState = readAura(unit, SHIELD_BUFF_NAME, "HELPFUL")
		end
		parts[#parts + 1] = ("%s unit=%s ws=%s/%s sh=%s/%s until=%+.1f shield=%s"):format(
			tostring(name), tostring(unit),
			wsSecs and ("%.1f"):format(wsSecs) or "-", tostring(wsState),
			shSecs and ("%.1f"):format(shSecs) or "-", tostring(shState),
			entry.untilAt - now,
			entry.shieldUntil and ("%+.1f"):format(entry.shieldUntil - now) or "nil")
	end
	table.sort(parts)
	return ("entries=%d group=%s%s%s"):format(count,
		#names > 0 and table.concat(names, ",") or "none",
		#parts > 0 and " | " or "", table.concat(parts, "; "))
end

-- How many debug lines are waiting in the saved variables.
function Shield.LogCount()
	local db = ns.db
	return db and type(db.shieldLog) == "table" and #db.shieldLog or 0
end

-- For /sph shield.
function Shield.Describe()
	local rows = Shield.Rows()
	local names, unitOf = groupNames()
	local auraOf, readable, hidden = {}, false, false
	for _, name in ipairs(names) do
		local _, state = readAura(unitOf[name], WS_NAME, "HARMFUL")
		auraOf[name] = state
		if state == "unknown" then
			hidden = true
		else
			readable = true
		end
	end
	local parts = {}
	for _, row in ipairs(rows) do
		local state = auraOf[row.name]
		local suffix = state and (" [" .. state .. "]") or ""
		if row.ready then
			parts[#parts + 1] = row.name .. " READY" .. suffix
		else
			parts[#parts + 1] = ("%s %ds%s"):format(row.name, math.ceil(row.seconds), suffix)
		end
	end
	local listed = #parts > 0 and table.concat(parts, ", ") or "nobody shielded right now"
	local aura
	if readable and hidden then
		aura = "partly readable"
	elseif readable then
		aura = "readable"
	elseif hidden then
		aura = "hidden by the client"
	else
		aura = "no group to check"
	end
	local cast = "no cast seen yet"
	if lastCast then
		cast = ("last cast: spell %s%s on %s - %s"):format(
			tostring(lastCast.spellID), lastCast.spell and (' "' .. lastCast.spell .. '"') or "",
			tostring(lastCast.name or "?"), lastCast.shield and "shield" or "not a shield")
	end
	return ("Weakened Soul (%ds applied on a shield): %s - auras %s; %s\n%s\ndebug log: %d lines saved"):format(
		math.floor(duration + 0.5), listed, aura, cast, Shield.Snapshot(), Shield.LogCount())
end
