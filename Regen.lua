local _, ns = ...

-- Mana the player regenerates during a fight, split by the 5-second rule:
-- after any spell that costs mana, spirit-based regeneration is shut off for 5
-- seconds (Meditation lets part of it through). The client's own rates
-- (GetManaRegen: mana per second outside / inside the rule) are integrated over
-- the time spent in each state, so potions, Shadowfiend, Hymn of Hope and the
-- Litany of Light refund are not counted here.
local Regen = {}
ns.Regen = Regen

local RULE_SECONDS = 5
local SAMPLE_INTERVAL = 0.25

local state = {
	active = false,
	readable = false,
	base = 0, -- mana per second outside the 5-second rule
	casting = 0, -- mana per second inside the 5-second rule (Meditation, MP5)
	lastAt = 0,
	ruleUntil = 0,
	innerMana = 0,
	outerMana = 0,
	innerSeconds = 0,
	outerSeconds = 0,
}
local ticker
-- The rates are readable out of combat and secret in combat, so the last
-- out-of-combat reading is kept and used for the fight.
local cachedBase, cachedCasting

-- mana per second outside the rule, mana per second inside it; nil when the
-- client will not tell addons (hidden values in combat).
local function readRates()
	local ok, base, casting
	local getter = rawget(_G, "GetManaRegen") or rawget(_G, "GetPowerRegen")
	if getter then
		ok, base, casting = pcall(getter)
	else
		local byType = rawget(_G, "GetPowerRegenForPowerType")
		if not byType then
			return nil
		end
		ok, base, casting = pcall(byType, 0) -- Enum.PowerType.Mana
	end
	if not ok or base == nil or casting == nil then
		return nil
	end
	if ns.IsHidden(base) or ns.IsHidden(casting) then
		return nil
	end
	return tonumber(base) or 0, tonumber(casting) or 0
end

-- Does this spell spend mana when it is cast? Only those start the 5-second rule.
local function spellUsesMana(spellID)
	if spellID == nil or ns.IsHidden(spellID) then
		return false
	end
	local C_Spell = rawget(_G, "C_Spell")
	local getter = (C_Spell and C_Spell.GetSpellPowerCost) or rawget(_G, "GetSpellPowerCost")
	if not getter then
		return false
	end
	local ok, costs = pcall(getter, spellID)
	if not ok or type(costs) ~= "table" then
		return false
	end
	for _, cost in ipairs(costs) do
		if type(cost) == "table" and cost.type == 0 then -- Enum.PowerType.Mana
			local needed = cost.requiredAuraID
			if needed == nil or needed == 0 or cost.hasRequiredAura ~= false then
				for _, field in ipairs({ "cost", "costPercent", "costPerSec" }) do
					local value = cost[field]
					if value ~= nil and not ns.IsHidden(value) and value > 0 then
						return true
					end
				end
			end
		end
	end
	return false
end

-- Remember the current rates while the client lets us read them (out of combat).
function Regen.CacheRates()
	local base, casting = readRates()
	if base then
		cachedBase, cachedCasting = base, casting
		return true
	end
	return false
end

local function sample(now)
	if not state.active then
		return
	end
	local base, casting = readRates()
	if base then
		cachedBase, cachedCasting = base, casting
	end
	if base then
		state.base, state.casting, state.readable = base, casting, true
	end
	local from = state.lastAt
	state.lastAt = now
	if not state.readable or now <= from then
		return
	end

	local boundary = state.ruleUntil or 0
	local inner, outer = 0, 0
	if boundary <= from then
		outer = now - from
	elseif boundary >= now then
		inner = now - from
	else
		inner = boundary - from
		outer = now - boundary
	end

	state.innerMana = state.innerMana + state.casting * inner
	state.outerMana = state.outerMana + state.base * outer
	state.innerSeconds = state.innerSeconds + inner
	state.outerSeconds = state.outerSeconds + outer
end

-- A spell that costs mana was cast: the 5-second rule starts (again).
function Regen.NoteCast(spellID)
	if not state.active or not spellUsesMana(spellID) then
		return
	end
	state.ruleUntil = GetTime() + RULE_SECONDS
end

function Regen.Start()
	local base, casting = readRates()
	if base then
		cachedBase, cachedCasting = base, casting
	else
		base, casting = cachedBase, cachedCasting
	end
	state.readable = base ~= nil
	state.base = base or 0
	state.casting = casting or 0
	state.active = true
	state.lastAt = GetTime()
	state.ruleUntil = 0
	state.innerMana, state.outerMana = 0, 0
	state.innerSeconds, state.outerSeconds = 0, 0
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	if C_Timer and C_Timer.NewTicker then
		ticker = C_Timer.NewTicker(SAMPLE_INTERVAL, function()
			sample(GetTime())
		end)
	end
end

function Regen.Cancel()
	state.active = false
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

-- Mana regenerated so far in the running fight, or nil while the rates are unknown.
function Regen.Current()
	if not state.active or not state.readable then
		return nil
	end
	sample(GetTime())
	return state.innerMana + state.outerMana
end

-- The fight's regen, or nil when the client hid the rates the whole time.
function Regen.Stop()
	if not state.active then
		return nil
	end
	sample(GetTime())
	Regen.Cancel()
	if not state.readable then
		return nil
	end
	if (state.innerSeconds + state.outerSeconds) <= 0 then
		return nil
	end
	return {
		inner = math.floor(state.innerMana + 0.5),
		outer = math.floor(state.outerMana + 0.5),
		innerSeconds = state.innerSeconds,
		outerSeconds = state.outerSeconds,
		base = state.base,
		casting = state.casting,
	}
end

-- Current regeneration rates, for /sph regen.
function Regen.Describe()
	local base, casting = readRates()
	if not base then
		return "Mana regen: the client is not giving addons the rates right now."
	end
	return ("Mana regen: %.1f/s outside the 5s rule, %.1f/s in it%s"):format(
		base, casting, casting <= 0 and " (no Meditation share, no MP5)" or "")
end

-- One chat line for the fight's regeneration.
function Regen.ReportLine(data)
	if not data then
		return nil
	end
	local total = (data.inner or 0) + (data.outer or 0)
	local function part(amount, seconds)
		return ("%s over %ds"):format(ns.FormatNumber(amount), math.floor((seconds or 0) + 0.5))
	end
	return ("Mana regen this fight: %s - in 5s rule %s, outside 5s rule %s"):format(
		ns.FormatNumber(total), part(data.inner, data.innerSeconds), part(data.outer, data.outerSeconds))
end
