local _, ns = ...

-- Litany of Light (spell 1317006) is a regular node in the Holy tree whose
-- single entry has two ranks. The talent window stages edits as a "preview"
-- until they are saved, so a preview read is ignored: the addon keeps the
-- last committed points it saw.
local LITANY_SPELL_ID = 1317006
local MAX_POINTS = 2
local PERCENT_PER_POINT = 5 -- rank 1 = 5%, rank 2 = 10%

ns.MAX_LITANY_POINTS = MAX_POINTS

local litanyNode

local function getConfigID()
	if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
		local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
		if ok and type(id) == "number" and id > 0 then
			return id
		end
	end
	if C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup
		and C_SpecializationInfo.GetActiveSpecGroup then
		local ok, id = pcall(function()
			return C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup())
		end)
		if ok and type(id) == "number" and id > 0 then
			return id
		end
	end
	return nil
end

-- Finds the Litany of Light node. Returns node, scanned; scanned is the number
-- of nodes looked at, 0 meaning the tree data is not loaded yet.
local function findLitanyNode(config)
	local T = C_Traits
	if not (T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo
		and T.GetEntryInfo and T.GetDefinitionInfo) then
		return nil, 0
	end
	local info = T.GetConfigInfo(config)
	local scanned = 0
	for _, tree in ipairs(info and info.treeIDs or {}) do
		for _, node in ipairs(T.GetTreeNodes(tree) or {}) do
			scanned = scanned + 1
			local ni = T.GetNodeInfo(config, node)
			for _, entry in ipairs(ni and ni.entryIDs or {}) do
				local ei = T.GetEntryInfo(config, entry)
				local def = ei and ei.definitionID and T.GetDefinitionInfo(ei.definitionID)
				if def and def.spellID == LITANY_SPELL_ID then
					return node, scanned
				end
			end
		end
	end
	return nil, scanned
end

function ns.IsPriest()
	local _, class = UnitClass("player")
	return class == "PRIEST"
end

function ns.LitanyPercent(points)
	local p = tonumber(points) or 0
	if p <= 0 then
		return 0
	end
	if p > MAX_POINTS then
		p = MAX_POINTS
	end
	return p * PERCENT_PER_POINT
end

-- Committed points in Litany of Light: 0, 1, 2. nil = not readable right now.
function ns.GetLitanyPoints()
	local T = C_Traits
	if not (T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo) then
		-- No trait API: at least answer whether the spell is known.
		if C_SpellBook and C_SpellBook.IsSpellKnown then
			local ok, known = pcall(C_SpellBook.IsSpellKnown, LITANY_SPELL_ID)
			if ok then
				return known and 1 or 0
			end
		end
		return nil
	end

	local config = getConfigID()
	if not config then
		return nil
	end

	if T.ConfigHasStagedChanges then
		local ok, staged = pcall(T.ConfigHasStagedChanges, config)
		if ok and staged then
			return nil
		end
	end

	if litanyNode and not T.GetNodeInfo(config, litanyNode) then
		litanyNode = nil
	end
	if not litanyNode then
		local node, scanned = findLitanyNode(config)
		if node then
			litanyNode = node
		elseif scanned > 0 then
			return 0
		else
			return nil
		end
	end

	local ni = T.GetNodeInfo(config, litanyNode)
	if not ni then
		litanyNode = nil
		return nil
	end
	local ranks = tonumber(ni.ranksPurchased) or 0
	local committed = ni.entryIDsWithCommittedRanks
	if committed and #committed == 0 then
		ranks = 0
	end
	if ranks < 0 then
		ranks = 0
	end
	if ranks > MAX_POINTS then
		ranks = MAX_POINTS
	end
	return ranks
end
