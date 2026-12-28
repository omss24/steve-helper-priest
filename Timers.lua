local _, ns = ...

-- Priest timers: what the party is carrying from you, right under the combat
-- HUD. Every party member (you included) gets a row:
--
--   RENEW   seconds left on your Renew, or "-" when it is not on them
--   SHIELD  seconds until Power Word: Shield can be used again (Weakened Soul),
--           or READY once it can be
--
-- The row is highlighted while Weakened Soul is up (gold, hotter in the last
-- seconds) or, once the debuff is gone, while the shield's absorb is still on
-- the character (blue). The addon times its own casts and corrects them
-- against the real auras whenever the client lets addons read auras (Forever
-- hides them in fights).
local Timers = {}
ns.Timers = Timers

local WS_NAME = "Weakened Soul"          -- debuff, blocks the next shield
local SHIELD_NAME = "Power Word: Shield" -- the absorb itself
local RENEW_NAME = "Renew"               -- the heal over time
local MENDING_NAME = "Prayer of Mending" -- the bouncing heal, one charge a jump

-- Every rank of a spell, from the spell table (WoW Forever uses its own spell
-- IDs, e.g. Prayer of Mending is 401859 there) plus the retail IDs. Used only
-- when the client cannot name the spell for us.
local function rankSet(name, extra)
	local out = {}
	for _, id in ipairs(extra or {}) do
		out[id] = true
	end
	if ns.HealRanks then
		for _, id in ipairs(ns.HealRanks(name)) do
			out[id] = true
		end
	end
	return out
end

local SHIELD_RANKS = rankSet(SHIELD_NAME, { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901,
	25217, 25218 })
local RENEW_RANKS = rankSet(RENEW_NAME, { 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315 })
local MENDING_RANKS = rankSet(MENDING_NAME, { 33076, 48112, 48113 })

local DEFAULT_WS = 15
local DEFAULT_SHIELD = 30
local DEFAULT_RENEW = 15
local DEFAULT_MENDING = 30
local DEFAULT_MENDING_CHARGES = 5
local SETTLE = 1.5 -- a fresh cast is not called "gone" before the aura can show up
local REFRESH_INTERVAL = 0.5 -- UNIT_AURA fires a lot; the timers do not need it that often

local members = {} -- [name] = { name, unit, ws, shield, renew, mending }
local wsDuration, shieldDuration, renewDuration = DEFAULT_WS, DEFAULT_SHIELD, DEFAULT_RENEW
local mendingDuration = DEFAULT_MENDING
local lastRefresh = 0
local spellNames = {} -- [spellID] = name, or false when the client knows none
local learnedShield = {} -- spellIDs seen to put Weakened Soul on a target
local learnedMending = {} -- spellIDs seen to put Prayer of Mending on a target
-- Prayer of Mending: there is only one, so the addon keeps who has it and how
-- many jumps are left even when the aura itself is a secret value (a fight)
local mendingHolder, mendingCharges, mendingVacantSince
local lastCast -- the last cast on a group member, for /sph timers and for learning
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

function Timers.SetDebug(on)
	debugOn = on and true or false
	ringAdd(stamp(debugOn and "--- debug on ---" or "--- debug off ---"))
	return debugOn
end

function Timers.DebugOn()
	return debugOn
end

-- Throttled so a burst of aura events cannot flood the chat; state changes
-- (cast, dropped, cleared) pass keep = true and are always said.
function Timers.Debug(msg, keep)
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
		ns.Print("|cff9c9488[timers]|r " .. tostring(msg))
	end
end

-- Something that should never happen: said once per 10 s even without the
-- debug toggle, so it cannot be missed.
function Timers.ReportOnce(key, msg)
	local now = GetTime()
	if lastReport[key] and now - lastReport[key] < 10 then
		return
	end
	lastReport[key] = now
	ringAdd(stamp("REPORT " .. tostring(msg)))
	if ns.Print then
		ns.Print("|cffff7366[timers]|r " .. tostring(msg) .. "  (/sph debug on)")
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

local function isSpell(spellID, auraName, ranks, learned)
	if spellID == nil or ns.IsHidden(spellID) then
		return false
	end
	if learned[spellID] then
		return true
	end
	local name = spellName(spellID)
	if name then
		return name == auraName
	end
	if ns.HealName and ns.HealName(spellID) == auraName then
		return true -- the spell table knows it even when the client cannot name it
	end
	return ranks[spellID] == true
end

-- True when the cast spell is Power Word: Shield / Renew (any rank).
function Timers.IsShieldSpell(spellID)
	return isSpell(spellID, SHIELD_NAME, SHIELD_RANKS, learnedShield)
end

function Timers.IsRenewSpell(spellID)
	return isSpell(spellID, RENEW_NAME, RENEW_RANKS, {})
end

-- True when the cast spell is Prayer of Mending (any rank).
function Timers.IsMendingSpell(spellID)
	return isSpell(spellID, MENDING_NAME, MENDING_RANKS, learnedMending)
end

-- Does the priest have Prayer of Mending at all? (the column is hidden when
-- the talent was never picked). A tracked aura counts as well, so the column
-- shows up even when the client cannot answer the spell book question.
function Timers.MendingKnown()
	local now = GetTime()
	for name, member in pairs(members) do
		if member.mending.untilAt > now then
			return true
		end
	end
	if ns.KnowsHeal and ns.KnowsHeal(MENDING_NAME) then
		return true
	end
	local fn = rawget(_G, "IsPlayerSpell") or rawget(_G, "IsSpellKnown")
	if not fn then
		return false
	end
	for id in pairs(MENDING_RANKS) do
		local ok, known = pcall(fn, id)
		if ok and not ns.IsHidden(known) and known == true then
			return true
		end
	end
	return false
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
	local numMembers = rawget(_G, "GetNumGroupMembers")
	if numMembers then
		local ok, value = pcall(numMembers)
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
-- range has no readable auras at all, which must not look like "it is gone".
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

-- How much absorb the client says is left on a unit, or nil when it does not
-- say (the value can come back secret, like the mana one).
local function absorbLeft(unit)
	local fn = rawget(_G, "UnitGetTotalAbsorbs")
	if not fn then
		return nil
	end
	local ok, total = pcall(fn, unit)
	if not ok or ns.IsHidden(total) or type(total) ~= "number" or total < 0 then
		return nil
	end
	return total
end

-- How many charges an aura carries (Prayer of Mending), or nil when the client
-- does not say.
local function auraCharges(value)
	for _, field in ipairs({ "charges", "applications" }) do
		local ok, count = pcall(function()
			return value[field]
		end)
		if ok and not ns.IsHidden(count) and type(count) == "number" then
			return count
		end
	end
	return nil
end

-- An aura on a unit: seconds left and "present", nil and "absent", or nil and
-- "unknown" when the client hides auras (boss fights, PvP). The fourth value
-- is the charge count the aura carries, when it has one.
local lastProbe = 0

-- /sph debug only: when the normal aura read fails, try the other aura entry
-- points once and say what each of them does, so one log tells us which one
-- works in a fight.
local function probeOnce(unit, name, err)
	if not debugOn or GetTime() - lastProbe < 5 then
		return
	end
	lastProbe = GetTime()
	local function describe(ok, value)
		if not ok then
			return "ERR(" .. tostring(value):sub(1, 40) .. ")"
		end
		if value == nil then
			return "nil"
		end
		if ns.IsHidden(value) then
			return "secret"
		end
		return type(value)
	end
	local parts = { "probe " .. tostring(unit) .. "/" .. tostring(name) .. " err=" .. tostring(err):sub(1, 50) }
	local auras = rawget(_G, "C_UnitAuras")
	if auras then
		if auras.GetAuraDataBySpellName then
			local ok, value = pcall(auras.GetAuraDataBySpellName, unit, name, "HELPFUL")
			parts[#parts + 1] = "byName=" .. describe(ok, value)
		end
		if auras.GetAuraDataByIndex then
			local ok, value = pcall(auras.GetAuraDataByIndex, unit, 1, "HELPFUL")
			parts[#parts + 1] = "byIndex1=" .. describe(ok, value)
		end
		if auras.GetAuraDataBySlot then
			local ok, value = pcall(auras.GetAuraDataBySlot, unit, 1)
			parts[#parts + 1] = "bySlot1=" .. describe(ok, value)
		end
	end
	local legacy = rawget(_G, "UnitAura")
	if legacy then
		local ok, value = pcall(legacy, unit, name, "HELPFUL")
		parts[#parts + 1] = "UnitAura=" .. describe(ok, value)
	end
	local auraUtil = rawget(_G, "AuraUtil")
	if auraUtil and auraUtil.FindAura then
		local ok, value = pcall(auraUtil.FindAura, function() return nil end, unit, "HELPFUL",
			function(_, _, _, _, _, _, _, data) return data end)
		parts[#parts + 1] = "AuraUtil=" .. describe(ok, value)
	end
	local absorbs = rawget(_G, "UnitGetTotalAbsorbs")
	if absorbs then
		local ok, value = pcall(absorbs, unit)
		parts[#parts + 1] = "absorbs=" .. describe(ok, value)
	end
	local logFn = rawget(_G, "CombatLogGetCurrentEventInfo")
	if logFn then
		local got = {}
		local ok = pcall(function()
			local n = 0
			local function collect(...)
				n = select("#", ...)
				for i = 1, n do
					got[i] = select(i, ...)
				end
			end
			collect(logFn())
		end)
		if not ok then
			parts[#parts + 1] = "combatlog=ERR"
		elseif #got == 0 then
			parts[#parts + 1] = "combatlog=empty"
		else
			local subevent = got[2]
			local spellName = got[13]
			parts[#parts + 1] = ("combatlog=%s/%s"):format(
				ns.IsHidden(subevent) and "secret" or tostring(subevent),
				ns.IsHidden(spellName) and "secret" or tostring(spellName))
		end
	end
	Timers.Debug(table.concat(parts, " "), true)
end

-- Returns: seconds left, state, does the aura exist (true/false/nil), charges,
-- and a short reason for "unknown" (kept for /sph debug).
--
-- In a fight the client hands the whole aura out as a **secret value**: the
-- time cannot be read, but the aura being there is still an answer - so
-- "present but no usable time" says exists = true, which is what makes the
-- Prayer of Mending jump and the shield highlight work in fights.
local function readAura(unit, name, filter)
	local auras = rawget(_G, "C_UnitAuras")
	local lookup = auras and auras.GetAuraDataBySpellName
	if not lookup then
		return nil, "unknown", nil, nil, "no-api"
	end
	local value, returned
	local ok, err = pcall(function()
		local function collect(...)
			returned = select("#", ...)
			value = ...
		end
		collect(lookup(unit, name, filter))
	end)
	if not ok or (returned or 0) == 0 then
		probeOnce(unit, name, err)
		return nil, "unknown", nil, nil, "call" .. (err ~= nil and (":" .. tostring(err):sub(1, 60)) or "")
	end
	if value == nil then
		return nil, "absent", false, nil, "gone"
	end
	if type(value) ~= "table" or ns.IsHidden(value) then
		-- a secret answer says nothing about the aura being there: in a fight
		-- the client hands out a secret value for every query, absent or not
		return nil, "unknown", nil, nil, "secret"
	end
	local expires
	local okField = pcall(function()
		expires = value.expirationTime
	end)
	if not okField or expires == nil or ns.IsHidden(expires) or type(expires) ~= "number" then
		return nil, "unknown", true, auraCharges(value), "no-time"
	end
	if expires <= 0 then
		-- the client gave no expiration time (0 = runs forever, or it is not
		-- telling us): keep our own timer instead of ending it right here
		return nil, "unknown", true, auraCharges(value), "time-0"
	end
	local left = expires - GetTime()
	if left <= 0 or left > 300 then
		return nil, "unknown", true, auraCharges(value), "time-odd" -- the aura is there, the time is no use
	end
	return left, "present", true, auraCharges(value), "ok"
end

local shieldIsUp -- is the shield really on that member (see shieldIsUp below)

local function newEffect()
	-- exists: what the client last said about the aura itself - true (it is
	-- there), false (it is gone) or nil (the client hides auras)
	return { untilAt = 0, castAt = 0, fromCast = false, seen = false, exists = nil, charges = nil }
end

local function memberFor(name, unit)
	local member = members[name]
	if not member then
		member = { name = name, ws = newEffect(), shield = newEffect(), renew = newEffect(),
			mending = newEffect() }
		members[name] = member
	end
	if unit then
		member.unit = unit -- never forget a unit we already know
	end
	return member
end

-- Prayer of Mending: "This spell can only be placed on one target at a time per
-- caster" - so whoever has it now is the only one who keeps it, and the moment
-- the aura shows up somewhere else the old row drops it.
local function clearMendingExcept(name)
	for otherName, other in pairs(members) do
		if otherName ~= name and other.mending.untilAt > 0 then
			other.mending.untilAt = 0
			other.mending.charges = nil
			other.mending.exists = false
			Timers.Debug(("mending jumped from %s to %s"):format(tostring(otherName), tostring(name)), true)
		end
	end
end

-- One effect against its real aura: the aura sets the timer when the client
-- shows it, our own cast timer stands when the client hides it. Returns the
-- state the aura reported ("present" / "absent" / "unknown").
-- "Prayer of Mending is on this member now": whoever had it loses it, the
-- charge count goes down on a jump, and a fresh 30 s starts when it moved (or
-- when the old timer ran out - not on every refresh, so it counts down).
local function mendingOn(name, now, chargesRead)
	clearMendingExcept(name)
	local holderChanged = mendingHolder ~= name
	if mendingHolder and mendingHolder ~= name then
		-- it jumped here: one of the 5 jumps is used up
		mendingCharges = mendingCharges and math.max(mendingCharges - 1, 0) or nil
	end
	mendingHolder = name
	mendingVacantSince = nil
	if chargesRead then
		mendingCharges = chargesRead -- the aura said how many are left
	end
	local member = memberFor(name)
	member.mending.charges = mendingCharges
	if holderChanged or member.mending.untilAt <= now then
		member.mending.untilAt = now + mendingDuration
	end
	return member
end

local function syncEffect(effect, unit, now, auraName, filter, inside, rangeKnown)
	local secs, state, exists, charges, why = readAura(unit, auraName, filter)
	if state == "present" and secs then
		effect.untilAt = now + secs
		effect.seen = true
		effect.exists = true
		effect.charges = charges or effect.charges
		return "present", true, charges, why
	end
	if state == "absent" then
		local absent = inside
		if not rangeKnown then
			-- cannot check the distance: only trust "absent" once it was seen
			absent = effect.seen == true
		end
		if absent then
			effect.untilAt = 0
			effect.seen = false
			effect.exists = false
			effect.charges = nil
			return "absent", false, nil, why
		end
		effect.exists = nil -- out of range: the client shows nothing either way
		return state, nil, nil, why
	end
	effect.exists = exists
	if exists == true then
		-- the aura is on them, the client just will not give its time: keep the
		-- timer alive so the aura that is there is not dropped by the clock
		effect.seen = true
		if effect.untilAt <= now then
			effect.untilAt = now + 2
		end
	end
	return state, exists, charges, why
end

-- Just after our own cast the aura still runs its full time: learn the length.
local function learnDuration(effect, now)
	if effect.fromCast and effect.untilAt > now and now - effect.castAt <= 2.5 then
		effect.fromCast = false
		local total = effect.untilAt - effect.castAt
		if total >= 3 and total <= 120 then
			return total
		end
	end
end

-- Power Word: Shield or Renew went off on a target: its timer starts right
-- here, so the panel switches on the cast itself. targetName is the cast
-- event's target and only passed when it belongs to this cast (instant casts
-- do not always send it); the current target is the fallback.
function Timers.OnCast(spellID, targetName)
	local now = GetTime()
	local castName = type(targetName) == "string" and not ns.IsHidden(targetName) and targetName ~= ""
		and targetName or nil
	local renew = Timers.IsRenewSpell(spellID)
	local shield = not renew and Timers.IsShieldSpell(spellID)
	local mending = not renew and not shield and Timers.IsMendingSpell(spellID)
	if not renew and not shield and not mending then
		-- remember it: if Weakened Soul shows up on that target right after, the
		-- spell was a Power Word: Shield the client could not name for us
		lastCast = { spellID = spellID, name = castName or unitName("target"), at = now }
		return false
	end
	local _, unitOf = groupNames()
	local name = matchGroupName(castName, unitOf) or matchGroupName(unitName("target"), unitOf)
		or castName or unitName("target")
	local kind = renew and "renew" or (shield and "shield" or "mending")
	if not name then
		lastCast = { spellID = spellID, at = now, kind = kind, spell = spellName(spellID) }
		return false
	end
	lastCast = { spellID = spellID, name = name, at = now, kind = kind, spell = spellName(spellID) }
	Timers.Debug(("cast %s %s on %s (unit %s, from cast event: %s)"):format(
		kind, tostring(spellID), tostring(name), tostring(unitOf[name]),
		castName and "yes" or "no, used the target"), true)
	local member = memberFor(name, unitOf[name])
	if mending then
		clearMendingExcept(name)
		member.mending.untilAt = now + mendingDuration
		member.mending.castAt = now
		member.mending.fromCast = true
		member.mending.exists = nil
		mendingHolder, mendingCharges, mendingVacantSince = name, DEFAULT_MENDING_CHARGES, nil
		member.mending.charges = mendingCharges
	elseif renew then
		member.renew.untilAt = now + renewDuration
		member.renew.castAt = now
		member.renew.fromCast = true
	else
		member.ws.untilAt = now + wsDuration
		member.ws.castAt = now
		member.ws.fromCast = true
		member.shield.untilAt = now + shieldDuration
		member.shield.castAt = now
		member.shield.fromCast = true
		member.shield.exists = nil
		member.shield.absorb = nil
		member.shield.absorbSeen = nil
		member.shield.optimisticAt = now -- it is certainly up right now
	end
	return true
end

-- One member against its real auras.
local function syncMember(name, unit, now)
	local member = memberFor(name, unit)
	local inside, rangeKnown = inRange(unit)

	local renewState = syncEffect(member.renew, unit, now, RENEW_NAME, "HELPFUL", inside, rangeKnown)
	local renewLen = learnDuration(member.renew, now)
	if renewLen then
		renewDuration = renewLen
	end

	local mendingState, mendingExists, mendingChargesRead, mendingWhy = syncEffect(member.mending, unit, now,
		MENDING_NAME, "HELPFUL", inside, rangeKnown)
	-- Prayer of Mending lasts 30 s after every jump (the tooltip says so), so
	-- its length is not learned: a cached aura read made it come out too long
	learnDuration(member.mending, now)
	if mendingState == "present" or mendingExists == true then
		mendingOn(name, now, mendingChargesRead)
	else
		if mendingHolder == name and member.mending.untilAt <= now then
			-- it left this member: keep who had it and the charge count for a
			-- moment, the jump shows up on the next member a breath later
			mendingVacantSince = mendingVacantSince or now
		end
		if mendingVacantSince and now - mendingVacantSince > 2 then
			mendingCharges, mendingVacantSince, mendingHolder = nil, nil, nil
		end
	end

	local shieldState, _, _, shieldWhy = syncEffect(member.shield, unit, now, SHIELD_NAME, "HELPFUL", inside,
		rangeKnown)
	local shieldLen = learnDuration(member.shield, now)
	if shieldLen then
		shieldDuration = shieldLen
	end

	-- a cast we could not name that just put Weakened Soul here was a shield
	if member.ws.untilAt <= now then
		local cast = lastCast
		if cast and cast.spellID and not cast.kind and cast.name and cast.name:lower() == name:lower()
			and now - cast.at <= 2.5 then
			local _, state = readAura(unit, WS_NAME, "HARMFUL")
			if state == "present" then
				learnedShield[cast.spellID] = true
				cast.kind = "shield"
			end
		end
	end

	local wsState = syncEffect(member.ws, unit, now, WS_NAME, "HARMFUL", inside, rangeKnown)
	local wsLen = learnDuration(member.ws, now)
	if wsLen then
		wsDuration = wsLen
	end
	if shieldState == "present" then
		member.shield.absorbSeen = nil -- the aura itself is the word on it now
	end
	if shieldState == "present" and wsState == "unknown" and member.ws.untilAt <= now then
		-- the shield is up and the client hides Weakened Soul (a fight): keep a
		-- timer of our own instead of showing READY while it is really blocked
		member.ws.untilAt = now + wsDuration
	end

	-- The client hides the aura (a fight), so the cast timer is our only word
	-- on the shield - but the absorb it still reports tells us when the shield
	-- has been used up: then it is gone, and so is the row highlight.
	if shieldState ~= "present" and shieldState ~= "absent" and member.shield.exists == nil then
		-- no aura answer either way (hidden auras): the absorb report is the only
		-- other word on the shield
		if member.shield.untilAt > now then
			local total = absorbLeft(unit)
			if total and total > 0 then
				member.shield.absorbSeen = true -- the client does report absorb here
			end
			member.shield.absorb = total
			if total == 0 and member.shield.absorbSeen then
				-- it was reporting absorb for this shield and now reports none:
				-- the shield ate its last damage
				member.shield.untilAt = 0
				member.shield.exists = false
				member.shield.optimisticAt = nil
				member.shield.absorbSeen = nil
				Timers.Debug(("%s: shield used up (absorb 0) - cleared"):format(tostring(name)), true)
			end
		else
			member.shield.absorb = nil
			member.shield.absorbSeen = nil
		end
	end
	local line = ("%s: renew %s, shield %s(%s), ws %s, mending %s(%s) (%s charges, holder %s) up=%s absorb=%s/%s"):format(
		tostring(name), tostring(renewState), tostring(shieldState), tostring(shieldWhy), tostring(wsState),
		tostring(mendingState), tostring(mendingWhy), tostring(member.mending.charges), tostring(mendingHolder),
		tostring(shieldIsUp(member, now)), tostring(member.shield.absorb), tostring(member.shield.absorbSeen))
	local sig = table.concat({ tostring(renewState), tostring(shieldState), tostring(shieldWhy), tostring(wsState),
		tostring(mendingState), tostring(mendingWhy), tostring(member.mending.charges), tostring(mendingHolder),
		tostring(member.shield.exists), tostring(shieldIsUp(member, now)) }, "|")
	if member.lastSig ~= sig then
		member.lastSig = sig
		Timers.Debug(line, true) -- a change: always written down
	else
		Timers.Debug(line)
	end
end

-- The names of the auras in an UNIT_AURA update list, when the client lets us
-- read them (in a fight they can be secret, then nothing is known).
local function auraListNames(list)
	local out = {}
	pcall(function()
		if type(list) ~= "table" or ns.IsHidden(list) then
			return
		end
		for _, aura in ipairs(list) do
			local name
			local okName = pcall(function()
				name = aura and aura.name
			end)
			if okName and type(name) == "string" and not ns.IsHidden(name) then
				out[name] = true
			end
			local id
			local okId = pcall(function()
				id = aura and aura.spellId
			end)
			if okId and type(id) == "number" and not ns.IsHidden(id) then
				local named = spellName(id)
				if named then
					out[named] = true
				end
			end
		end
	end)
	return out
end

local function namesOf(set)
	local parts = {}
	for name in pairs(set) do
		parts[#parts + 1] = name
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- The shield absorbed (or lost) damage / an aura changed: look at that member
-- at once instead of waiting for the next tick. updateInfo is the list of auras
-- that changed, the one thing that can tell a Prayer of Mending jump in a fight
-- where the auras themselves cannot be read.
function Timers.RefreshUnit(unit, updateInfo)
	if type(unit) ~= "string" or ns.IsHidden(unit) then
		return false
	end
	local name = unitName(unit)
	if not name then
		return false
	end
	local now = GetTime()
	if type(updateInfo) == "table" or updateInfo ~= nil then
		local added = auraListNames(updateInfo and updateInfo.addedAuras)
		local updated = auraListNames(updateInfo and updateInfo.updatedAuras)
		local removed = auraListNames(updateInfo and updateInfo.removedAuras)
		if next(added) or next(removed) or next(updated) then
			Timers.Debug(("%s aura event: +[%s] ~[%s] -[%s]"):format(tostring(name), namesOf(added),
				namesOf(updated), namesOf(removed)), true)
		elseif updateInfo ~= nil then
			Timers.Debug(("%s aura event without readable names"):format(tostring(name)))
		end
		if added[MENDING_NAME] or updated[MENDING_NAME] then
			mendingOn(name, now) -- it is here now (it just jumped)
		elseif removed[MENDING_NAME] then
			local member = members[name]
			if member and member.mending.untilAt > now then
				member.mending.untilAt = 0
				member.mending.exists = false
				Timers.Debug(("mending left %s"):format(tostring(name)), true)
			end
		end
	end
	local member = members[name]
	local hadMending = member ~= nil and member.mending.untilAt > now
	syncMember(name, unit, now)
	Timers.Debug(("aura %s (%s): mending %s -> %+.1fs"):format(tostring(unit), tostring(name),
		hadMending and "yes" or "no", (members[name] and members[name].mending.untilAt or 0) - now), true)
	if not hadMending then
		return
	end
	if member and member.mending.untilAt > now then
		return -- still on the same character
	end
	-- Prayer of Mending left this member: find the one it jumped to right now
	-- instead of waiting for the next tick
	for otherName, other in pairs(members) do
		if otherName ~= name and other.unit then
			syncMember(otherName, other.unit, now)
		end
	end
end

-- The absorb on a unit changed (UNIT_ABSORB_AMOUNT_CHANGED): if we think a
-- shield is on them, look again - a shield that just ate its last point has
-- to drop off the panel right away, not on the next tick.
local lastAbsorbCheck = 0

-- True when it looked (and the panel should be redrawn), false when it did not.
function Timers.NoteAbsorb(unit)
	if type(unit) ~= "string" or ns.IsHidden(unit) then
		return false
	end
	local now = GetTime()
	if now - lastAbsorbCheck < 0.2 then
		return false
	end
	local name = unitName(unit)
	local member = name and members[name]
	if not member or member.shield.untilAt <= now then
		return false
	end
	lastAbsorbCheck = now
	syncMember(name, unit, now)
	return true
end

-- Sync every member with its real auras and drop the ones that left the group.
function Timers.Refresh()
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
			for name in pairs(members) do
				Timers.Debug(("dropped %s: not in a group any more"):format(tostring(name)), true)
				members[name] = nil
			end
		elseif grouped and #names >= 2 then
			for name in pairs(members) do
				if not unitOf[name] then
					Timers.Debug(("dropped %s: not in the group (%s)"):format(
						tostring(name), table.concat(names, ",")), true)
					members[name] = nil
				end
			end
		else
			-- in a group but the client hands out no member names (it hides
			-- group data in a fight): dropping them here would empty the panel
			local kept = 0
			for _ in pairs(members) do
				kept = kept + 1
			end
			if kept > 0 then
				Timers.Debug(("kept %d entries: the group members could not be read"):format(kept))
			end
		end
	end
	for _, name in ipairs(names) do
		syncMember(name, unitOf[name], now)
	end
end

-- Is the shield (the absorb) really on that character? The row is highlighted
-- for that, so the addon only says yes when the client actually shows the aura
-- (or, while the client hides auras, when it still reports absorb on them).
-- A shield eaten by damage is gone at once, even if Weakened Soul runs on.
shieldIsUp = function(member, now)
	if member.shield.untilAt <= now then
		return false
	end
	if member.shield.exists == false then
		return false
	end
	if member.shield.exists == true then
		return true
	end
	if member.shield.optimisticAt and now - member.shield.optimisticAt <= 2 then
		return true -- just cast: it cannot be gone already
	end
	if member.shield.absorbSeen then
		-- the client has been reporting absorb for this shield: trust it
		return (member.shield.absorb or 0) > 0
	end
	-- no word from the client either way (the aura is hidden and the absorb is
	-- not reported): hold the cast timer rather than drop the highlight off a
	-- shield that is still on them
	return true
end

local function makeRow(name, unit, member, now)
	local row = { name = name, unit = unit }
	if member then
		if member.renew.untilAt > now then
			row.renewLeft = member.renew.untilAt - now
		end
		if member.ws.untilAt > now then
			row.shieldLeft = member.ws.untilAt - now
		end
		if member.mending.untilAt > now then
			row.mendingLeft = member.mending.untilAt - now
			row.mendingCharges = member.mending.charges
		end
		row.shieldUp = shieldIsUp(member, now)
	end
	return row
end

local function isPlayerUnit(unit)
	local fn = rawget(_G, "UnitIsUnit")
	if not fn then
		return unit == "player"
	end
	local ok, value = pcall(fn, unit, "player")
	if not ok or ns.IsHidden(value) then
		return unit == "player"
	end
	return value == true
end

-- Where a unit sits in the panel: you on top, then the game's own party / raid
-- frame order (party1, party2, ... / raid1, raid2, ...). Anything we cannot
-- place goes to the end.
local function unitOrder(unit)
	if type(unit) ~= "string" then
		return math.huge
	end
	if isPlayerUnit(unit) then
		return -1
	end
	local index = tonumber(unit:match("^party(%d+)$")) or tonumber(unit:match("^raid(%d+)$"))
	return index or math.huge
end

-- Rows for the panel: you first, then every group member in the same order as
-- the game's party / raid frames, plus anyone still tracked when the client
-- hides the group list.
function Timers.Rows()
	local now = GetTime()
	local rows = {}
	if demo then
		for i, row in ipairs(demo) do
			local age = now - row.at
			rows[#rows + 1] = {
				name = row.name,
				unit = row.unit,
				class = row.class,
				role = row.role,
				renewLeft = row.renew and (row.renew - age) or nil,
				shieldLeft = row.shield and (row.shield - age) or nil,
				mendingLeft = row.mending and (row.mending - age) or nil,
				mendingCharges = row.mendingCharges,
				shieldUp = row.shieldUp == true,
				order = i,
			}
		end
	else
		local names, unitOf = groupNames()
		local listed = {}
		for _, name in ipairs(names) do
			listed[name] = true
			rows[#rows + 1] = makeRow(name, unitOf[name], members[name] or memberFor(name, unitOf[name]), now)
		end
		for name, member in pairs(members) do
			if not listed[name] then
				rows[#rows + 1] = makeRow(name, member.unit, member, now)
			end
		end
		for _, row in ipairs(rows) do
			row.order = unitOrder(row.unit)
		end
	end
	table.sort(rows, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		local an, bn = a.name:lower(), b.name:lower()
		if an ~= bn then
			return an < bn
		end
		return a.name < b.name
	end)
	return rows
end

-- Sample rows for /sph demo (they count down like the real ones).
function Timers.SetDemo(list)
	if not list then
		demo = nil
		return
	end
	local now = GetTime()
	demo = {}
	for _, row in ipairs(list) do
		demo[#demo + 1] = {
			name = row.name,
			renew = row.renew,
			shield = row.shield,
			mending = row.mending,
			mendingCharges = row.mendingCharges,
			shieldUp = row.shieldUp,
			unit = row.unit,
			class = row.class,
			role = row.role,
			at = now,
		}
	end
end

function Timers.Clear()
	mendingHolder, mendingCharges, mendingVacantSince = nil, nil, nil
	if not Timers.IsEmpty() then
		Timers.Debug("cleared (" .. Timers.Snapshot() .. ")", true)
	end
	for name in pairs(members) do
		members[name] = nil
	end
	demo = nil
end

function Timers.IsEmpty()
	return demo == nil and next(members) == nil
end

-- True while /sph demo is drawing sample rows (the panel ignores its combat
-- window then, so the preview still shows up out of combat).
function Timers.InDemo()
	return demo ~= nil
end

-- One line with everything the tracker holds right now.
function Timers.Snapshot()
	local now = GetTime()
	local names, unitOf = groupNames()
	local parts, count = {}, 0
	for name, member in pairs(members) do
		count = count + 1
		local unit = member.unit or unitOf[name]
		local wsSecs, wsState, shSecs, shState, rnSecs, rnState = nil, "no unit", nil, "no unit", nil, "no unit"
		local mdSecs, mdState, mdCharges = nil, "no unit", nil
		if unit then
			wsSecs, wsState = readAura(unit, WS_NAME, "HARMFUL")
			shSecs, shState = readAura(unit, SHIELD_NAME, "HELPFUL")
			rnSecs, rnState = readAura(unit, RENEW_NAME, "HELPFUL")
			mdSecs, mdState, _, mdCharges = readAura(unit, MENDING_NAME, "HELPFUL")
		end
		parts[#parts + 1] = ("%s unit=%s ws=%s/%s sh=%s/%s rn=%s/%s md=%s/%s/%sx wsLeft=%+.1f shLeft=%+.1f renewLeft=%+.1f mendLeft=%+.1f shUp=%s/%s/absorb=%s"):format(
			tostring(name), tostring(unit),
			wsSecs and ("%.1f"):format(wsSecs) or "-", tostring(wsState),
			shSecs and ("%.1f"):format(shSecs) or "-", tostring(shState),
			rnSecs and ("%.1f"):format(rnSecs) or "-", tostring(rnState),
			mdSecs and ("%.1f"):format(mdSecs) or "-", tostring(mdState), tostring(mdCharges),
			member.ws.untilAt - now, member.shield.untilAt - now, member.renew.untilAt - now,
			member.mending.untilAt - now,
			tostring(shieldIsUp(member, now)), tostring(member.shield.exists), tostring(member.shield.absorb))
	end
	table.sort(parts)
	return ("entries=%d group=%s%s%s"):format(count,
		#names > 0 and table.concat(names, ",") or "none",
		#parts > 0 and " | " or "", table.concat(parts, "; "))
end

-- How many debug lines are waiting in the saved variables.
function Timers.LogCount()
	local db = ns.db
	return db and type(db.shieldLog) == "table" and #db.shieldLog or 0
end

-- For /sph timers.
function Timers.Describe()
	local rows = Timers.Rows()
	local names, unitOf = groupNames()
	local readable, hidden = false, false
	for _, name in ipairs(names) do
		local _, state = readAura(unitOf[name], WS_NAME, "HARMFUL")
		if state == "unknown" then
			hidden = true
		else
			readable = true
		end
	end
	local parts = {}
	for _, row in ipairs(rows) do
		local renew = row.renewLeft and ("%ds"):format(math.ceil(row.renewLeft)) or "-"
		local mending = "-"
		if row.mendingLeft then
			mending = ("%sx %ds"):format(row.mendingCharges and tostring(row.mendingCharges) or "?",
				math.ceil(row.mendingLeft))
		end
		local shield
		if row.shieldLeft then
			shield = ("%ds"):format(math.ceil(row.shieldLeft))
		else
			shield = row.shieldUp and "READY (shield up)" or "READY"
		end
		parts[#parts + 1] = ("%s renew=%s mending=%s shield=%s"):format(tostring(row.name), renew, mending, shield)
	end
	local listed = #parts > 0 and table.concat(parts, "; ") or "nobody in the group"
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
			tostring(lastCast.name or "?"), tostring(lastCast.kind or "not a shield or renew"))
	end
	return ("Priest timers (ws %ds, shield %ds, renew %ds, mending %ds): %s - auras %s; %s\n%s\ndebug log: %d lines saved"):format(
		math.floor(wsDuration + 0.5), math.floor(shieldDuration + 0.5), math.floor(renewDuration + 0.5),
		math.floor(mendingDuration + 0.5),
		listed, aura, cast, Timers.Snapshot(), Timers.LogCount())
end
