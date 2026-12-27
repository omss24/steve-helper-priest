local _, ns = ...

-- The game can hide some values from addons (secret values). Comparing or
-- indexing one is an error, so anything read from the client goes through this.
function ns.IsHidden(value)
	return issecretvalue and issecretvalue(value) or false
end

-- True when the player is in a party or a raid (any group).
function ns.IsInParty()
	local fn = rawget(_G, "IsInGroup")
	if not fn then
		return false
	end
	local ok, grouped = pcall(fn)
	if not ok or ns.IsHidden(grouped) then
		return false
	end
	return grouped == true
end

-- True inside a dungeon ("party") or a raid ("raid").
function ns.InDungeonOrRaid()
	if not IsInInstance then
		return false
	end
	local ok, inInstance, instanceType = pcall(IsInInstance)
	if not ok or ns.IsHidden(inInstance) or ns.IsHidden(instanceType) then
		return false
	end
	if inInstance ~= true then
		return false
	end
	return instanceType == "party" or instanceType == "raid"
end

-- Seconds as "m:ss" (or "h:mm:ss" past an hour).
function ns.FormatTime(seconds)
	local total = math.floor((tonumber(seconds) or 0) + 0.5)
	if total < 0 then
		total = 0
	end
	local h = math.floor(total / 3600)
	local m = math.floor((total % 3600) / 60)
	local s = total % 60
	if h > 0 then
		return ("%d:%02d:%02d"):format(h, m, s)
	end
	return ("%d:%02d"):format(m, s)
end

function ns.FormatNumber(n)
	local s = tostring(math.floor(tonumber(n) or 0))
	local k
	repeat
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return s
end
