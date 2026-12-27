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
local DEFAULT_SECONDS = 15
local READY_SECONDS = 15 -- how long a freed member stays listed (green)
local SETTLE = 1.5 -- a fresh cast is not called "dropped" before the aura can show up

local REFRESH_INTERVAL = 0.5 -- UNIT_AURA fires a lot; the timers do not need it that often

local entries = {} -- [name] = { name, castAt, untilAt, readyAt }
local duration = DEFAULT_SECONDS
local lastRefresh = 0
local spellNames = {} -- [spellID] = name, or false when the client knows none
local demo -- rows for /sph demo, or nil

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
		if not ok or ns.IsHidden(grouped) or not grouped then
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
	if isRaid then
		for i = 1, count do
			units[#units + 1] = "raid" .. i
		end
	else
		units[#units + 1] = "player"
		for i = 1, math.max(count - 1, 0) do
			units[#units + 1] = "party" .. i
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

-- Weakened Soul on a unit: seconds left and "present", nil and "absent", or nil
-- and "unknown" when the client hides auras (boss fights, PvP).
local function readWeakenedSoul(unit)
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
		collect(lookup(unit, WS_NAME, "HARMFUL"))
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
	return math.max(0, expires - GetTime()), "present"
end

-- Power Word: Shield went off on targetName: start (or restart) its timer.
function Shield.OnCast(spellID, targetName)
	if not Shield.IsShieldSpell(spellID) then
		return false
	end
	local name = targetName
	if type(name) ~= "string" or ns.IsHidden(name) or name == "" then
		name = unitName("target")
	end
	if not name then
		return false
	end
	local now = GetTime()
	local _, unitOf = groupNames()
	entries[name] = {
		name = name,
		unit = unitOf[name],
		castAt = now,
		untilAt = now + duration,
		fromCast = true,
	}
	return true
end

-- Sync the timers with the real auras and drop stale rows. A member with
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
		for name in pairs(entries) do
			if not unitOf[name] then
				entries[name] = nil
			end
		end
	end
	for _, name in ipairs(names) do
		local entry = entries[name]
		if entry then
			entry.unit = unitOf[name]
		end
		local secs, state = readWeakenedSoul(unitOf[name])
		if state == "present" and secs then
			if not entry then
				entry = { name = name, unit = unitOf[name], castAt = now + secs - duration, untilAt = now + secs }
				entries[name] = entry
			end
			entry.untilAt = now + secs
			entry.readyAt = nil
			-- just after our own cast the aura still runs its full time: learn it
			if entry.fromCast and now - entry.castAt <= 2.5 then
				entry.fromCast = false
				local total = entry.untilAt - entry.castAt
				if total >= 3 and total <= 60 then
					duration = total
				end
			end
		elseif entry then
			if state == "absent" and entry.untilAt > now and now - entry.castAt >= SETTLE then
				entry.untilAt = now -- the debuff is gone early (dispelled, cleansed)
			end
			if entry.untilAt <= now and not entry.readyAt then
				entry.readyAt = entry.untilAt or now
			end
			if entry.readyAt and now - entry.readyAt >= READY_SECONDS then
				entries[name] = nil
			end
		end
	end
end

-- Rows for the panel: { name, seconds } while Weakened Soul is up, and
-- { name, ready = true } once it dropped (green for READY_SECONDS).
function Shield.Rows()
	local rows = {}
	if demo then
		local now = GetTime()
		for _, row in ipairs(demo) do
			local left = row.ready and 0 or (row.seconds - (now - row.at))
			if left > 0 then
				rows[#rows + 1] = { name = row.name, seconds = left, sort = left, unit = row.unit, class = row.class }
			else
				rows[#rows + 1] = { name = row.name, ready = true, sort = -1, unit = row.unit, class = row.class }
			end
		end
	else
		local now = GetTime()
		for name, entry in pairs(entries) do
			local left = entry.untilAt - now
			if left > 0 then
				rows[#rows + 1] = { name = name, seconds = left, sort = left, unit = entry.unit }
			elseif entry.readyAt and now - entry.readyAt < READY_SECONDS then
				rows[#rows + 1] = { name = name, ready = true, sort = -1, unit = entry.unit }
			end
		end
	end
	table.sort(rows, function(a, b)
		if a.sort ~= b.sort then
			return a.sort < b.sort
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
			unit = row.unit,
			class = row.class,
			at = now,
		}
	end
end

function Shield.Clear()
	for name in pairs(entries) do
		entries[name] = nil
	end
	demo = nil
end

function Shield.IsEmpty()
	return demo == nil and next(entries) == nil
end

-- For /sph shield.
function Shield.Describe()
	local rows = Shield.Rows()
	if #rows == 0 then
		return "Weakened Soul: nobody shielded right now."
	end
	local parts = {}
	for _, row in ipairs(rows) do
		if row.ready then
			parts[#parts + 1] = row.name .. " READY"
		else
			parts[#parts + 1] = ("%s %ds"):format(row.name, math.ceil(row.seconds))
		end
	end
	local aura = "hidden by the client"
	if #rows > 0 then
		local _, unitOf = groupNames()
		for name in pairs(entries) do
			if unitOf[name] then
				local _, state = readWeakenedSoul(unitOf[name])
				if state ~= "unknown" then
					aura = "readable"
				end
				break
			end
		end
	end
	return ("Weakened Soul (%ds applied on a shield): %s - auras %s"):format(
		math.floor(duration + 0.5), table.concat(parts, ", "), aura)
end
