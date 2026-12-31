Course_AuthorTime = Course_AuthorTime or 0

BeatrunMedals = {
	{ id = "author", color = Color(80, 220, 160) },
	{ id = "gold", color = Color(255, 215, 0), factor = 1.06 },
	{ id = "silver", color = Color(192, 192, 192), factor = 1.2 },
	{ id = "bronze", color = Color(205, 127, 50), factor = 1.5 }
}

-- Rounded up to 0.1 seconds. The site counts them the same way in lib/medals.ts
function Beatrun_MedalTime(index, authortime)
	local factor = BeatrunMedals[index].factor

	-- 50 * 1.06 is a bit more than 53, and 2.3 is a bit less than itself and would be shown as 2.299
	return factor and math.ceil(authortime * factor * 10 - 0.00001) / 10 + 0.000001 or authortime
end

function Beatrun_GetMedal(time, authortime)
	if not time or not authortime or authortime <= 0 then return end

	for i = 1, #BeatrunMedals do
		if time <= Beatrun_MedalTime(i, authortime) + 0.0005 then return i end
	end
end

if SERVER then return end

function Beatrun_LocalTime(id)
	local times = LoadCheckpointTime(id)
	if not times then return end

	local total = 0
	for _, time in pairs(times) do total = total + time end

	return total > 0 and total or nil
end

local bestid, bestsplits

local function SplitsPath()
	return "beatrun/splits/" .. game.GetMap() .. "/", Course_ID .. ".txt"
end

local function LoadBestSplits()
	if bestid == Course_ID then return end

	local dir, name = SplitsPath()

	bestid = Course_ID
	bestsplits = util.JSONToTable(file.Read(dir .. name, "DATA") or "") or LoadCheckpointTime() or {}
end

hook.Add("BeatrunCheckpoint", "BestSplits", function(num, split)
	if Course_ID == "" or Beatrun_RulesIgnored() or LocalPlayer().BuildModePlaying or Beatrun_GetPractice(LocalPlayer()) > 0 then return end

	LoadBestSplits()

	if bestsplits[num] and bestsplits[num] <= split then return end

	bestsplits[num] = split

	local dir, name = SplitsPath()

	file.CreateDir(dir)
	file.Write(dir .. name, util.TableToJSON(bestsplits))
end)

function Beatrun_IdealTime(count)
	LoadBestSplits()

	local total = 0

	for i = 1, count do
		if not bestsplits[i] then return end

		total = total + bestsplits[i]
	end

	return total
end
