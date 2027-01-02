-- Full Mana Forever - Mana %
--
-- A small local patch that adds the mana percentage to the Full Mana Forever
-- mana text: "412 / 664" becomes "45%   412 / 664".
--
-- Full Mana Forever already knows that text (its own "Mana text" setting, mode
-- "both"), so this addon touches none of its files: it only switches that
-- setting on in the profile this character uses, once per profile. If you pick
-- another text in its options afterwards it stays that way - /fmfpct sets it
-- again.

local function Say(msg)
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cff4fa3ffFMF Mana %|r: " .. tostring(msg))
	end
end

local db -- FMFManaPercentDB { applied = { [profile] = true } }

local function InitDB()
	if type(FMFManaPercentDB) ~= "table" then
		FMFManaPercentDB = {}
	end
	db = FMFManaPercentDB
	if type(db.applied) ~= "table" then
		db.applied = {}
	end
end

-- The profile Full Mana Forever uses for this character: its chars list keeps
-- "Name Surname" -> profile, everything else runs on "Shared".
local function profileInUse(acct)
	local profiles = type(acct.profiles) == "table" and acct.profiles or nil
	if not profiles then
		return nil, nil
	end
	local full
	local ok, name, surname = pcall(UnitName, "player")
	if ok and type(name) == "string" and name ~= "" then
		full = name
		if type(surname) == "string" and surname ~= "" and surname ~= name then
			full = name .. " " .. surname
		end
	end
	if full and type(acct.chars) == "table" then
		for _, entry in pairs(acct.chars) do
			if type(entry) == "table" and entry.name == full and type(entry.profile) == "string"
				and profiles[entry.profile] then
				return entry.profile, profiles[entry.profile]
			end
		end
	end
	if profiles["Shared"] then
		return "Shared", profiles["Shared"]
	end
	return nil, nil
end

-- Turns the mana text into "percentage + numbers". Returns what happened, for
-- the chat line: "set", "already" (percent/both is on already), "other" (the
-- text is off or something else was chosen), "skipped" (set once before),
-- "no-addon" (Full Mana Forever's saved settings are not there).
local function Apply(force)
	local acct = rawget(_G, "FullManaForeverDB")
	if type(acct) ~= "table" then
		return "no-addon"
	end
	local key, profile = profileInUse(acct)
	if not profile then
		return "no-addon"
	end
	if profile.manaText == "both" and profile.manaTextOn ~= false then
		db.applied[key] = true
		return "already"
	end
	if profile.manaText == "percent" and profile.manaTextOn ~= false then
		db.applied[key] = true
		return "already"
	end
	if not force and db.applied[key] then
		return "skipped"
	end
	profile.manaTextOn = true
	profile.manaText = "both"
	db.applied[key] = true
	return "set"
end

local function Report(result)
	if result == "set" then
		Say("mana text now shows the percentage too (45%   412 / 664).")
	elseif result == "already" then
		Say("the percentage is already shown.")
	elseif result == "skipped" then
		Say("already switched on once - /fmfpct puts it back if needed.")
	elseif result == "no-addon" then
		Say("Full Mana Forever's settings were not found.")
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == "FMFManaPercent" then
			InitDB()
		end
	elseif event == "PLAYER_LOGIN" then
		if not db then
			InitDB()
		end
		Report(Apply(false))
	end
end)

SLASH_FMFMANAPERCENT1 = "/fmfpct"
SlashCmdList["FMFMANAPERCENT"] = function(msg)
	if not db then
		InitDB()
	end
	local result = Apply((msg or ""):lower():find("force") ~= nil)
	if result == "skipped" then
		result = Apply(true)
	end
	Report(result)
end
