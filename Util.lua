local _, ns = ...

-- The game can hide some values from addons (secret values). Comparing or
-- indexing one is an error, so anything read from the client goes through this.
function ns.IsHidden(value)
	return issecretvalue and issecretvalue(value) or false
end

-- true / false, or nil when the client does not give a plain answer (it hands
-- IsInGroup out as a secret value in a fight).
function ns.PartyState()
	local fn = rawget(_G, "IsInGroup")
	if not fn then
		return nil
	end
	local ok, grouped = pcall(fn)
	if not ok or ns.IsHidden(grouped) or type(grouped) ~= "boolean" then
		return nil
	end
	return grouped
end

-- True when the player is in a party or a raid (any group).
function ns.IsInParty()
	return ns.PartyState() == true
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

-- Thousands and millions with one decimal: 980 stays "980", then 1k, 1.5k,
-- 12.8k, 2.3m (a value that would round up to 1000k turns into "1m").
local function withSuffix(value, suffix)
	local rounded = math.floor(value * 10 + 0.5) / 10
	if rounded >= 1000 and suffix == "k" then
		return withSuffix(value / 1000, "m")
	end
	local text = ("%.1f"):format(rounded)
	if text:sub(-2) == ".0" then
		text = text:sub(1, -3)
	end
	return text .. suffix
end

function ns.FormatNumber(n)
	n = tonumber(n) or 0
	if n >= 1000 then
		return withSuffix(n / 1000, "k")
	elseif n <= -1000 then
		return "-" .. withSuffix(-n / 1000, "k")
	end
	return tostring(math.floor(n))
end
