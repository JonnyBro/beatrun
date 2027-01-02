Course_Rules = Course_Rules or {}

local allowed = CreateConVar("Beatrun_CourseRules", 1, { FCVAR_REPLICATED, FCVAR_ARCHIVE, FCVAR_NOTIFY }, "Use the rules set by the authors of courses", 0, 1)

local MOVES = "#beatrun.toolsmenu.moves."

-- The ids are the same as in the settings of a run on the site, a number has min and max
BeatrunRules = {
	{ id = "gravity", label = "#beatrun.rules.gravity", engine = "sv_gravity", min = 100, max = 2000 },
	{ id = "airAccelerate", label = "#beatrun.rules.airaccelerate", engine = "sv_airaccelerate", min = 0, max = 1000 },
	{ id = "purist", label = "#beatrun.toolsmenu.gameplay.puristmode" },
	{ id = "puristWallrun", label = MOVES .. "realisticwallrunning", convar = "Beatrun_PuristWallrun" },
	{ id = "kickGlitch", label = "#beatrun.rules.kickglitch", convar = "Beatrun_KickGlitch", min = 0, max = 2, choices = { "#beatrun.rules.off", "#beatrun.rules.kickglitch1", "#beatrun.rules.kickglitch2" } },
	{ id = "overdrive", label = "#beatrun.rules.overdrive", convar = "Beatrun_DisableOverdrive", inverted = true },
	{ id = "rollSpeedLoss", label = "#beatrun.toolsmenu.gameplay.rollspeedloss", convar = "Beatrun_RollSpeedLoss" },
	{ id = "dropkick", label = MOVES .. "dropkick", convar = "Beatrun_Dropkick" },
	{ id = "quakeJump", label = MOVES .. "quakejump", convar = "Beatrun_QuakeJump" },
	{ id = "sideStep", label = MOVES .. "sidestep", convar = "Beatrun_SideStep" },
	{ id = "totsugeki", label = MOVES .. "totsugeki", convar = "Beatrun_Totsugeki" },
	{ id = "totsugekiSpam", label = MOVES .. "totsugekispam", convar = "Beatrun_TotsugekiSpam" },
	{ id = "totsugekiHeading", label = MOVES .. "totsugekiheading", convar = "Beatrun_TotsugekiHeading" },
	{ id = "totsugekiDir", label = MOVES .. "totsugekidirection", convar = "Beatrun_TotsugekiDir" }
}

local byid = {}
for _, rule in ipairs(BeatrunRules) do byid[rule.id] = rule end

function Beatrun_CourseRule(id)
	if allowed:GetBool() then return Course_Rules[id] end
end

function Beatrun_RulesIgnored()
	return not allowed:GetBool() and next(Course_Rules) ~= nil
end

function Beatrun_GetRule(id)
	local value = Beatrun_CourseRule(id)
	if value ~= nil then return value end

	local rule = byid[id]
	rule.cvar = rule.cvar or GetConVar(rule.convar)

	if rule.min then return rule.cvar:GetInt() end

	return rule.cvar:GetBool() ~= (rule.inverted or false)
end

function Beatrun_ValidateRules(raw)
	local out = {}
	if not istable(raw) then return out end

	for _, rule in ipairs(BeatrunRules) do
		local value = raw[rule.id]

		if rule.min then
			if isnumber(value) and value >= rule.min and value <= rule.max and (not rule.choices or value == math.floor(value)) then out[rule.id] = value end
		elseif isbool(value) then
			out[rule.id] = value
		end
	end

	return out
end

if CLIENT then
	local MAX_SHOWN = 4

	local function RuleText(rule, value)
		if rule.choices then return language.GetPhrase(rule.choices[value + 1]) end
		if rule.min then return tostring(value) end

		return language.GetPhrase(value and "beatrun.rules.on" or "beatrun.rules.off")
	end

	function Beatrun_NotifyRules()
		local parts, count = {}, table.Count(Course_Rules)
		if count == 0 then return end

		if Beatrun_RulesIgnored() then return BeatrunUI.Notify("#beatrun.rules.ignored", NOTIFY_ERROR, 10) end

		for _, rule in ipairs(BeatrunRules) do
			local value = Course_Rules[rule.id]
			if value ~= nil and #parts < MAX_SHOWN then table.insert(parts, language.GetPhrase(rule.label) .. " - " .. RuleText(rule, value)) end
		end

		local text = table.concat(parts, ", ")
		if count > MAX_SHOWN then text = text .. " (+" .. count - MAX_SHOWN .. ")" end

		BeatrunUI.Notify(language.GetPhrase("beatrun.rules.active"):format(text), NOTIFY_HINT, 10)
	end

	return
end

-- Lua can't change these per course like the rest, so the values of the server are kept here
Course_ConvarBackup = Course_ConvarBackup or {}

function Beatrun_ApplyRules(restore)
	for _, rule in ipairs(BeatrunRules) do
		local name = rule.engine
		if not name then continue end

		local value = Beatrun_CourseRule(rule.id)

		if value ~= nil and not restore then
			Course_ConvarBackup[name] = Course_ConvarBackup[name] or GetConVar(name):GetString()

			RunConsoleCommand(name, tostring(value))
		elseif Course_ConvarBackup[name] then
			RunConsoleCommand(name, Course_ConvarBackup[name])

			Course_ConvarBackup[name] = nil
		end
	end
end

-- Otherwise they stay for the next map
hook.Add("ShutDown", "BeatrunRules", function() Beatrun_ApplyRules(true) end)

cvars.AddChangeCallback("Beatrun_CourseRules", function() Beatrun_ApplyRules() end, "BeatrunRules")
