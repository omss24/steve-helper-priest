local _, ns = ...

-- The game can hide some values from addons (secret values). Comparing or
-- indexing one is an error, so anything read from the client goes through this.
function ns.IsHidden(value)
	return issecretvalue and issecretvalue(value) or false
end

function ns.FormatNumber(n)
	local s = tostring(math.floor(tonumber(n) or 0))
	local k
	repeat
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return s
end
