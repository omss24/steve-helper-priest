local _, ns = ...

-- Priest healing spells that trigger Litany of Light (WoW Forever 1.60.1),
-- every rank, with the spell's flat base mana cost from the client data
-- (talentsforever.com export of the 1.60.1 spellbook).
--
-- Ranks of one spell count as the same spell: the talent compares names.
-- Penance heals allies and hurts enemies; only the friendly cast counts.
-- Desperate Prayer and Divine Grace cost no mana (base cost 0).
local HEALS = {
	["Lesser Heal"] = { { 2050, 30 }, { 2052, 45 }, { 2053, 75 } },
	["Heal"] = { { 2054, 155 }, { 2055, 205 }, { 6063, 255 }, { 6064, 305 } },
	["Greater Heal"] = { { 2060, 370 }, { 10963, 455 }, { 10964, 545 }, { 10965, 655 }, { 25314, 710 } },
	["Flash Heal"] = { { 2061, 125 }, { 9472, 155 }, { 9473, 185 }, { 9474, 215 },
		{ 10915, 265 }, { 10916, 315 }, { 10917, 380 } },
	["Renew"] = { { 139, 30 }, { 6074, 65 }, { 6075, 105 }, { 6076, 140 }, { 6077, 170 },
		{ 6078, 205 }, { 10927, 250 }, { 10928, 305 }, { 10929, 365 }, { 25315, 410 } },
	["Prayer of Healing"] = { { 596, 410 }, { 996, 560 }, { 10960, 770 }, { 10961, 1030 }, { 25316, 1070 } },
	["Holy Nova"] = { { 15237, 185 }, { 15430, 290 }, { 15431, 400 }, { 27799, 520 },
		{ 27800, 635 }, { 27801, 750 } },
	["Penance"] = { { 402174, 150 }, { 1240720, 220 }, { 1240721, 270 }, { 1316995, 385 } },
	["Prayer of Mending"] = { { 401859, 210 }, { 1240826, 305 }, { 1240827, 390 } },
	["Desperate Prayer"] = { { 13908, 0 }, { 19236, 0 }, { 19238, 0 }, { 19240, 0 },
		{ 19241, 0 }, { 19242, 0 }, { 19243, 0 } },
	["Divine Grace"] = { { 1277370, 0 }, { 1277371, 0 }, { 1277372, 0 }, { 1277374, 0 },
		{ 1277376, 0 }, { 1277377, 0 }, { 1277378, 0 } },
}

-- Cheap heals: the almost-free ones. Everything else is an expensive heal, and
-- paying one of those in full is what costs the priest real mana.
local CHEAP_HEALS = {
	["Lesser Heal"] = true,
}

function ns.IsCheapHeal(name)
	return name ~= nil and CHEAP_HEALS[name] == true
end

local byID = {}
for name, ranks in pairs(HEALS) do
	for _, rank in ipairs(ranks) do
		byID[rank[1]] = { name = name, cost = rank[2] }
	end
end

-- The client's own name / mana cost for a spell, for ranks the table does not
-- know (a new rank, or a server-side spell ID).
local function clientSpellName(spellID)
	local C_Spell = rawget(_G, "C_Spell")
	if C_Spell and C_Spell.GetSpellName then
		local ok, value = pcall(C_Spell.GetSpellName, spellID)
		if ok and type(value) == "string" and not ns.IsHidden(value) then
			return value
		end
	end
	local fn = rawget(_G, "GetSpellInfo")
	if fn then
		local ok, value = pcall(fn, spellID)
		if ok and type(value) == "string" and not ns.IsHidden(value) then
			return value
		end
	end
end

local function clientSpellCost(spellID)
	local C_Spell = rawget(_G, "C_Spell")
	if C_Spell and C_Spell.GetSpellPowerCost then
		local ok, costs = pcall(C_Spell.GetSpellPowerCost, spellID)
		if ok and type(costs) == "table" then
			for _, cost in ipairs(costs) do
				local value = type(cost) == "table" and cost.cost or nil
				if type(value) == "number" and not ns.IsHidden(value) and value > 0 then
					return value
				end
			end
		end
	end
end

local function atEnemy(sentTo)
	local hostile = UnitCanAttack("player", "target")
	if ns.IsHidden(hostile) or not hostile then
		return false
	end
	local targetName = UnitName("target")
	if sentTo == nil or ns.IsHidden(sentTo) or ns.IsHidden(targetName) then
		return true
	end
	return sentTo == targetName
end

-- The heal's spell-family name and its base mana cost for a cast success,
-- or nil when the spell is not a heal that can trigger the talent.
function ns.HealInfo(spellID, sentTo)
	if spellID == nil or ns.IsHidden(spellID) then
		return nil
	end
	local info = byID[spellID]
	if not info then
		-- a rank the table does not list (a new one, or a server-side ID): the
		-- client still knows the spell by name, and its mana cost
		local name = clientSpellName(spellID)
		if not name or not HEALS[name] then
			return nil
		end
		info = { name = name, cost = clientSpellCost(spellID) or 0 }
	end
	if info.name == "Penance" and atEnemy(sentTo) then
		return nil
	end
	return info.name, info.cost, CHEAP_HEALS[info.name] == true
end

-- The heal's spell-family name without a cast context (used by the damage
-- meter breakdown to label a spell the client has no name for).
function ns.HealName(spellID)
	local info = byID[spellID]
	if info then
		return info.name
	end
	local name = spellID ~= nil and not ns.IsHidden(spellID) and clientSpellName(spellID) or nil
	if name and HEALS[name] then
		return name
	end
	return nil
end

-- Every spell ID of one heal family (all ranks).
function ns.HealRanks(name)
	local ranks = HEALS[name]
	local out = {}
	if ranks then
		for _, rank in ipairs(ranks) do
			out[#out + 1] = rank[1]
		end
	end
	return out
end

-- Is a heal family in the priest's spellbook? (No spellbook API on the
-- character sheet here, so the client is asked about each rank.)
function ns.KnowsHeal(name)
	local fn = rawget(_G, "IsPlayerSpell") or rawget(_G, "IsSpellKnown")
	if not fn then
		return false
	end
	for _, id in ipairs(ns.HealRanks(name)) do
		local ok, known = pcall(fn, id)
		if ok and not ns.IsHidden(known) and known == true then
			return true
		end
	end
	return false
end

-- Mana returned by the talent: floor(base cost * pct / 100), as the server does.
function ns.ManaGain(baseCost, pct)
	if not baseCost or baseCost <= 0 or not pct or pct <= 0 then
		return 0
	end
	return math.floor(baseCost * pct / 100 + 1e-9)
end
