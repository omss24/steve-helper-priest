local _, ns = ...

-- Reads the game's built-in damage meter (C_DamageMeter) so the after-combat
-- report can show what the fight actually healed for: cast-time heals, instant
-- heals and shield absorbs, with the overheal the meter reports per spell.
--
-- The meter's numbers are hidden from addons while in combat (secret values),
-- so everything here is read when combat ends.
local Meter = {}
ns.Meter = Meter

-- Heals with a cast time (or a channel). Everything else the meter lists as a
-- heal is an instant heal, a heal over time or a proc.
local CAST_TIME = {
	["Lesser Heal"] = true,
	["Heal"] = true,
	["Greater Heal"] = true,
	["Flash Heal"] = true,
	["Prayer of Healing"] = true,
	["Penance"] = true, -- channeled, so its spell data reports no cast time
}

local function damageMeter()
	local dm = rawget(_G, "C_DamageMeter")
	if type(dm) ~= "table" then
		return nil
	end
	return dm
end

-- A number/text from the client, or nil when the value is hidden from addons.
local function num(value)
	if value == nil or ns.IsHidden(value) then
		return nil
	end
	return tonumber(value)
end

local function text(value)
	if value == nil or ns.IsHidden(value) then
		return nil
	end
	return value
end

function Meter.Available()
	local dm = damageMeter()
	if not dm or not dm.IsDamageMeterAvailable then
		return false, "no damage meter API"
	end
	local ok, isAvailable, reason = pcall(dm.IsDamageMeterAvailable)
	if not ok then
		return false, "damage meter error"
	end
	if isAvailable ~= true then
		return false, reason or "damage meter unavailable"
	end
	return true
end

local function playerSource(session)
	local list = session and session.combatSources
	if type(list) ~= "table" then
		return nil
	end
	local guid = text(UnitGUID("player"))
	for i = 1, #list do
		local src = list[i]
		if type(src) == "table" then
			if text(src.isLocalPlayer) == true then
				return src
			end
			local srcGUID = text(src.sourceGUID)
			if guid and srcGUID and srcGUID == guid then
				return src
			end
		end
	end
	return nil
end

-- The local player's numbers for one damage meter category: the total and, when
-- the client offers them, the per-spell rows (spellID, amount, surplus amount).
local function readCategory(dmType, sessionType)
	local dm = damageMeter()
	if not dm or not dm.GetCombatSessionFromType then
		return nil
	end
	local ok, session = pcall(dm.GetCombatSessionFromType, sessionType, dmType)
	if not ok or type(session) ~= "table" then
		return nil
	end
	local okSrc, src = pcall(playerSource, session)
	if not okSrc or not src then
		return nil
	end

	local total = num(src.totalAmount)
	local spells = {}

	local guid = text(UnitGUID("player"))
	if dm.GetCombatSessionSourceFromType and guid then
		local okDetails, details = pcall(dm.GetCombatSessionSourceFromType, sessionType, dmType, guid)
		if okDetails and type(details) == "table" then
			if total == nil then
				total = num(details.totalAmount)
			end
			local list = details.combatSpells
			if type(list) == "table" then
				pcall(function()
					for i = 1, #list do
						local entry = list[i]
						if type(entry) == "table" then
							local spellID = num(entry.spellID)
							local amount = num(entry.totalAmount)
							if spellID and amount then
								spells[#spells + 1] = {
									spellID = spellID,
									amount = amount,
									surplus = num(entry.overkillAmount) or 0,
								}
							end
						end
					end
				end)
			end
		end
	end

	if total == nil and #spells == 0 then
		return nil
	end
	if total == nil then
		total = 0
		for _, spell in ipairs(spells) do
			total = total + spell.amount
		end
	end
	return { total = total, spells = spells }
end

local spellCache = {}

-- Spell name and whether it has a cast time, from the client spell data with the
-- addon's own heal table as fallback.
local function spellInfo(spellID)
	local cached = spellCache[spellID]
	if cached then
		return cached.name, cached.kind
	end

	local C_Spell = rawget(_G, "C_Spell")
	local info
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, res = pcall(C_Spell.GetSpellInfo, spellID)
		if ok and type(res) == "table" then
			info = res
		end
	end

	local name = info and text(info.name)
	if not name and C_Spell and C_Spell.GetSpellName then
		local ok, res = pcall(C_Spell.GetSpellName, spellID)
		if ok then
			name = text(res)
		end
	end
	name = name or ns.HealName(spellID) or ("Spell " .. tostring(spellID))

	local castTime = info and num(info.castTime) or 0
	local kind = "instant"
	if CAST_TIME[name] or (castTime and castTime > 0) then
		kind = "cast"
	end

	spellCache[spellID] = { name = name, kind = kind }
	return name, kind
end

-- Everything the report needs about this fight's healing, or nil when the
-- game's damage meter has nothing for it.
--
-- Returns {
--   total, split,                       -- split: the meter listed the spells
--   cast, castOverheal, instant, instantOverheal,
--   overheal, hasOverheal,              -- hasOverheal: the meter reported any
--   absorb, spells, absorbSpells,
-- }
function Meter.Breakdown()
	if not Meter.Available() then
		return nil
	end
	local E = rawget(_G, "Enum")
	local types = E and E.DamageMeterType
	local sessionTypes = E and E.DamageMeterSessionType
	if not types or not sessionTypes or sessionTypes.Current == nil then
		return nil
	end
	local sessionType = sessionTypes.Current

	local heal = readCategory(types.HealingDone, sessionType)
	local absorb = readCategory(types.Absorbs, sessionType)
	if not heal and not absorb then
		return nil
	end

	local out = {
		split = false,
		total = 0,
		cast = 0,
		castOverheal = 0,
		instant = 0,
		instantOverheal = 0,
		overheal = 0,
		hasOverheal = false,
		absorb = absorb and absorb.total or 0,
		spells = {},
		absorbSpells = {},
	}

	if heal then
		out.total = heal.total
		if #heal.spells > 0 then
			out.split = true
			local cast, instant = 0, 0
			for _, spell in ipairs(heal.spells) do
				local name, kind = spellInfo(spell.spellID)
				local surplus = spell.surplus or 0
				if surplus > 0 then
					out.hasOverheal = true
					out.overheal = out.overheal + surplus
				end
				if kind == "cast" then
					cast = cast + spell.amount
					out.castOverheal = out.castOverheal + surplus
				else
					instant = instant + spell.amount
					out.instantOverheal = out.instantOverheal + surplus
				end
				out.spells[#out.spells + 1] = {
					name = name,
					kind = kind,
					amount = spell.amount,
					overheal = surplus,
				}
			end
			out.cast, out.instant = cast, instant
			out.total = cast + instant
			table.sort(out.spells, function(a, b)
				return a.amount > b.amount
			end)
		end
	end

	if absorb then
		for _, spell in ipairs(absorb.spells) do
			local name = spellInfo(spell.spellID)
			out.absorbSpells[#out.absorbSpells + 1] = { name = name, amount = spell.amount }
		end
		table.sort(out.absorbSpells, function(a, b)
			return a.amount > b.amount
		end)
	end

	if out.total <= 0 and out.absorb <= 0 then
		return nil
	end
	return out
end

-- One chat line for the fight's healing, so the numbers survive the report fading.
function Meter.ReportLine(b)
	if not b or ((b.total or 0) <= 0 and (b.absorb or 0) <= 0) then
		return nil
	end
	local parts = {}
	if b.split then
		local cast = ("cast-time %s"):format(ns.FormatNumber(b.cast or 0))
		if b.hasOverheal and (b.castOverheal or 0) > 0 then
			cast = cast .. (" (overheal %s)"):format(ns.FormatNumber(b.castOverheal))
		end
		local instant = ("instant %s"):format(ns.FormatNumber(b.instant or 0))
		if b.hasOverheal and (b.instantOverheal or 0) > 0 then
			instant = instant .. (" (overheal %s)"):format(ns.FormatNumber(b.instantOverheal))
		end
		parts[#parts + 1] = cast
		parts[#parts + 1] = instant
	else
		parts[#parts + 1] = ("healed %s"):format(ns.FormatNumber(b.total or 0))
	end
	if (b.absorb or 0) > 0 then
		parts[#parts + 1] = ("shield absorb %s"):format(ns.FormatNumber(b.absorb))
	end
	local total = b.split and ((b.cast or 0) + (b.instant or 0)) or (b.total or 0)
	return ("Healing this fight: %s - %s"):format(ns.FormatNumber(total), table.concat(parts, ", "))
end

-- Lines for /sph meter: what the game's damage meter currently holds for the
-- player, so a report that looks off can be checked against the raw numbers.
function Meter.Describe()
	local lines = {}
	local ok, reason = Meter.Available()
	if not ok then
		lines[#lines + 1] = "Game damage meter: unavailable (" .. tostring(reason) .. ")"
		return lines
	end
	lines[#lines + 1] = "Game damage meter: available"
	if UnitAffectingCombat("player") then
		lines[#lines + 1] = "In combat the game hides these numbers - run this after the fight."
	end

	local E = rawget(_G, "Enum")
	local types = E and E.DamageMeterType
	local sessionTypes = E and E.DamageMeterSessionType
	if not types or not sessionTypes or sessionTypes.Current == nil then
		lines[#lines + 1] = "Damage meter enums are missing."
		return lines
	end

	local categories = {
		{ "Healing done", types.HealingDone },
		{ "Absorbs", types.Absorbs },
	}
	for _, category in ipairs(categories) do
		local data = readCategory(category[2], sessionTypes.Current)
		if data then
			lines[#lines + 1] = ("%s: %s"):format(category[1], ns.FormatNumber(data.total or 0))
			for _, spell in ipairs(data.spells) do
				local name, kind = spellInfo(spell.spellID)
				lines[#lines + 1] = ("   %s (%s, id %d): %s, surplus %s"):format(
					name, kind, spell.spellID, ns.FormatNumber(spell.amount), ns.FormatNumber(spell.surplus or 0))
			end
		else
			lines[#lines + 1] = ("%s: no data"):format(category[1])
		end
	end
	return lines
end
