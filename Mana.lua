local _, ns = ...

-- Reading the player's mana.
--
-- In WoW Forever the client gives addons the player's mana as a "secret value":
-- it can be formatted into text and shown, but never compared or used in
-- arithmetic (doing so is a Lua error). So there are two ways in:
--
--   * UnitPower / UnitPowerMax as plain numbers, when the client allows it
--   * UnitPowerPercent with CurveConstants.ScaleTo100 - a secret number that
--     can only be turned into display text
--
-- Percent() gives the plain number when there is one (nil otherwise);
-- Text() gives the display text either way (the text may be a secret value:
-- show it, never compare it).
local Mana = {}
ns.Mana = Mana

local MANA = 0 -- Enum.PowerType.Mana

local function percentCall()
	local fn = rawget(_G, "UnitPowerPercent")
	local constants = rawget(_G, "CurveConstants")
	if not (fn and constants and constants.ScaleTo100) then
		return nil
	end
	-- two argument orders were seen in the wild; the working one first
	local ok, result = pcall(fn, "player", MANA, false, constants.ScaleTo100)
	if not ok or result == nil then
		ok, result = pcall(fn, "player", MANA, constants.ScaleTo100)
	end
	if not ok or result == nil then
		return nil
	end
	return result
end

-- The mana as a whole percentage, or nil when the client hides it (secret).
function Mana.Percent()
	local power = UnitPower("player", MANA)
	local maxPower = UnitPowerMax("player", MANA)
	if power == nil or maxPower == nil or ns.IsHidden(power) or ns.IsHidden(maxPower) then
		return nil
	end
	power, maxPower = tonumber(power), tonumber(maxPower)
	if not power or not maxPower or maxPower <= 0 then
		return nil
	end
	return math.floor(power / maxPower * 100 + 0.5)
end

-- The mana as display text: "87%". The plain number when there is one, else the
-- secret percentage put into a string. Never compare the returned text.
function Mana.Text()
	local pct = Mana.Percent()
	if pct then
		return ("%d%%"):format(pct)
	end
	local value = percentCall()
	if value == nil then
		return nil
	end
	local ok, text = pcall(string.format, "%.0f%%", value)
	if ok and text ~= nil then
		return text
	end
	return nil
end

-- True when the mana can only be read as a secret value (no arithmetic on it).
function Mana.IsSecret()
	if Mana.Percent() then
		return false
	end
	return percentCall() ~= nil
end

-- What the client is doing with the mana, for /sph diag.
function Mana.Describe()
	local power = UnitPower("player", MANA)
	local maxPower = UnitPowerMax("player", MANA)
	local function show(v)
		if v == nil then
			return "nil"
		end
		if ns.IsHidden(v) then
			return "SECRET"
		end
		return tostring(v)
	end
	local secrecy = "?"
	local secrets = rawget(_G, "C_Secrets")
	if secrets and secrets.GetPowerTypeSecrecy then
		local ok, level = pcall(secrets.GetPowerTypeSecrecy, MANA)
		if ok then
			secrecy = tostring(level)
		end
	end
	local hasRestrictions = "?"
	if secrets and secrets.HasSecretRestrictions then
		local ok, value = pcall(secrets.HasSecretRestrictions)
		if ok then
			hasRestrictions = tostring(value)
		end
	end
	return ("UnitPower=%s UnitPowerMax=%s powerSecrecy=%s secretRestrictions=%s curveText=%s"):format(
		show(power), show(maxPower), secrecy, hasRestrictions, Mana.Text() and "yes" or "no")
end
