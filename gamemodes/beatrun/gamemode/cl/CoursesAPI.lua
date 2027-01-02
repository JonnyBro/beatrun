BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local L = UI.L

local currentMap = game.GetMap()

local databaseDomain = CreateClientConVar("Beatrun_Domain", "courses.jbro.top", true, false, language.GetPhrase("beatrun.convars.domain"))
local submitRecords = CreateClientConVar("Beatrun_SubmitRecords", "1", true, false, language.GetPhrase("beatrun.convars.submitrecords"), 0, 1)

function Courses.GetDomain() return databaseDomain:GetString() end

function Courses.SiteUrl(domain)
	domain = domain or databaseDomain:GetString()

	return string.find(domain, "^https?://") and domain or "https://" .. domain
end

Courses.CACHE_LIFETIME = 120

-- Database courses with the same content (one file uploaded twice) share a CRC, so the record also gets the code it was downloaded with
local courseCodes = {}

function Courses.RememberCourseCode(code, raw)
	local json = raw and (util.Decompress(raw) or raw)
	local course, id = Beatrun_DecodeCourse(json)

	if code and course then courseCodes[id] = code end
end

-- One token per domain, so pointing Beatrun_Domain somewhere else never sends the token of the real database there
local TOKENS_FILE = "beatrun/tokens.txt"
local tokens = util.JSONToTable(util.Decompress(file.Read(TOKENS_FILE, "DATA") or "") or "") or {}

local function SaveTokens()
	file.CreateDir("beatrun")
	file.Write(TOKENS_FILE, util.Compress(util.TableToJSON(tokens)))
end

function Courses.GetToken(domain)
	local token = tokens[string.lower(domain or databaseDomain:GetString())]

	return isstring(token) and token ~= "" and token or nil
end

function Courses.SetToken(domain, token)
	tokens[string.lower(domain)] = token
	SaveTokens()
end

local function SanitizeString(str)
	str = string.lower(str)
	str = string.gsub(str, "[^%w_%-]", "_")

	return str
end

function Courses.CourseFilePath(mapName, code)
	if not isstring(mapName) or not isstring(code) then return end

	local folder = string.gsub(mapName, "[%c/\\:*?\"<>|]", "_")
	if folder == "" or #folder > 64 or string.find(folder, "..", 1, true) then return end

	local dir = "beatrun/courses/" .. folder

	return dir .. "/" .. SanitizeString(code) .. ".txt", dir
end

function Courses.LogApiError(endpoint, code, body, res)
	print(string.format("> %s\n> Code: %s\n> Reply: %s", endpoint, tostring(res and res.code or code), tostring(res and res.message or body)))

	if res and res.data ~= nil then print("> Data: " .. (istable(res.data) and util.TableToJSON(res.data) or tostring(res.data))) end
end

local function GetCurrentMapWorkshopID()
	for _, addon in ipairs(engine.GetAddons()) do
		if not addon.mounted or not addon.downloaded or not addon.wsid then continue end
		if file.Exists("maps/" .. currentMap .. ".bsp", addon.title) then return addon.wsid end
	end

	return nil
end

local function GetBanReason(body)
	local res = util.JSONToTable(body or "")
	if not istable(res) or not istable(res.data) or not res.data.banned then return end

	return tostring(res.data.reason or "?")
end

function Courses.OpenDatabaseSite()
	gui.OpenURL(Courses.SiteUrl() .. "/profile")
end

local function ShowBannedPopup(reason)
	local frame = Courses.CreatePopup("#beatrun.coursesmenu.banned.title", 520, 240)

	Courses.MakeButtonRow(frame, {
		{
			text = "#beatrun.coursesmenu.banned.opensite",
			style = "primary",
			onClick = function()
				Courses.OpenDatabaseSite()
				Courses.ClosePopup()
			end
		},
		{ text = "#beatrun.misc.ok", style = "secondary", onClick = Courses.ClosePopup }
	})

	Courses.MakePopupMessage(frame, L("beatrun.coursesmenu.banned.text"):format(reason))
end

function Courses.UrlEncode(str)
	return string.gsub(str, "[^%w%-_%.~]", function(c) return string.format("%%%02X", string.byte(c)) end)
end

function Courses.UpdateOnlineCourse(path, code)
	local raw = file.Read(path, "DATA")
	local _, id = Beatrun_DecodeCourse(raw and (util.Decompress(raw) or raw))

	local function Ask()
		Courses.OpenConfirmPopup("#beatrun.coursesmenu.save.updateconfirm.title", L("beatrun.coursesmenu.save.updateconfirm"):format(code), function() Courses.UploadCourseFile(path, code) end, true, 220)
	end

	http.Fetch(Courses.SiteUrl() .. "/api/courses/info/" .. Courses.UrlEncode(code), function(body)
		local res = util.JSONToTable(body or "")
		local crc = res and istable(res.data) and res.data.crc

		if crc and tostring(crc) == id then return Courses.UploadCourseFile(path, code) end

		Ask()
	end, Ask)
end

local function SaveCourseToFile(mapName, code, data)
	local path, dir = Courses.CourseFilePath(mapName, code)
	if not path then return end

	file.CreateDir(dir)

	local success = file.Write(path, data)

	return success and path or nil
end

local function FetchAndSaveCourse(course)
	-- Without format the site thinks it's an old version of the game
	local headers = {
		code = course.code,
		format = "2"
	}

	http.Fetch(Courses.SiteUrl() .. "/api/courses/download", function(body, _, _, code)
		if code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			Courses.LogApiError("/api/courses/download", code, body)

			return
		end

		local res = util.JSONToTable(body)
		if res and res.code and res.code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			Courses.LogApiError("/api/courses/download", code, body, res)

			return
		end

		local data = util.Base64Decode(body)

		local valid, err = Beatrun_CheckCourseData(data)
		if not valid then
			BeatrunUI.Notify(language.GetPhrase("beatrun.coursesmenu.notification.invalid"):format(err), NOTIFY_ERROR, 6)
			print("[BR] Course " .. course.code .. " rejected: " .. err)

			return
		end

		local path = SaveCourseToFile(course.mapName, course.code, data)

		Courses.RememberCourseCode(course.code, data)
		if not path then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.save.failed", NOTIFY_ERROR, 4)

			return
		end

		BeatrunUI.Notify(language.GetPhrase("#beatrun.coursesmenu.notification.save.success"):format(path), NOTIFY_GENERIC, 4)
	end, function(err)
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.openconsole", NOTIFY_ERROR, 4)
		print("> /api/courses/download\nError: ", err)
	end, headers)
end

local function FetchAndStartCourse(v, edit)
	local code = v.code
	local headers = {
		code = code,
		format = "2"
	}

	http.Fetch(Courses.SiteUrl() .. "/api/courses/download", function(body, _, _, status)
		if status ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			Courses.LogApiError("/api/courses/download", status, body)

			return
		end

		local res = util.JSONToTable(body)
		if res and res.code and res.code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			Courses.LogApiError("/api/courses/download", status, body, res)

			return
		end

		local data = util.Base64Decode(body)
		local course = Beatrun_CheckCourseData(data)

		Courses.AskAddons(course and course.addons, function()
			if not LoadCourseRaw(data, edit) then return end

			Courses.databaseCourseCode = code
			Courses.localCourseFile = nil

			Courses.RememberCourseCode(code, data)
			if not edit then Courses.SetLastCourse({ code = code, name = v.name, workshopId = v.workshopId, crc = v.crc, authorTime = v.authorTime }) end

			BeatrunUI.Notify(language.GetPhrase("#beatrun.coursesmenu.notification.startingcourse"):format(code), NOTIFY_GENERIC, 4)
		end)
	end, function(err)
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.openconsole", NOTIFY_ERROR, 4)
		print("> /api/courses/download\nError: ", err)
	end, headers)
end

function Courses.UploadCourseFile(course, updateCode)
	local token = Courses.GetToken()

	if not token then
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.nokey", NOTIFY_ERROR, 4)

		return
	end

	local raw = file.Read(course, "DATA")
	if not raw then
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.read.failed", NOTIFY_ERROR, 4)

		return
	end

	local encoded = util.Base64Encode(raw, true)
	local headers = {
		authorization = token,
		mapName = currentMap,
		workshopId = GetCurrentMapWorkshopID(),
		code = updateCode
	}

	local endpoint = updateCode and "/api/courses/update" or "/api/courses/upload"

	http.Post(Courses.SiteUrl() .. endpoint, {
		data = encoded
	}, function(body, _, _, code)
		if code == 409 then
			local res = util.JSONToTable(body or "")
			local duplicate = res and istable(res.data) and res.data.duplicate

			if isstring(duplicate) then
				BeatrunUI.Notify(L("beatrun.coursesmenu.notification.upload.duplicate"):format(duplicate), NOTIFY_ERROR, 8)
				print("> " .. tostring(res.message))

				return
			end
		end

		if code ~= 200 then
			local banReason = GetBanReason(body)

			if banReason then
				ShowBannedPopup(banReason)
			else
				BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			end

			Courses.LogApiError(endpoint, code, body)

			return
		end

		local res = util.JSONToTable(body)
		if res and res.code and res.code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			Courses.LogApiError(endpoint, code, body, res)

			return
		end

		if updateCode then
			local removed = res and istable(res.data) and res.data.removedRecords or 0

			BeatrunUI.Notify(L("beatrun.coursesmenu.notification.update.success"):format(updateCode, removed), NOTIFY_GENERIC, 6)
		else
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.upload.success", NOTIFY_GENERIC, 4)
		end

		print("> " .. tostring(res and res.message or body))
	end, function(err)
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.openconsole", NOTIFY_ERROR, 4)
		print("> " .. endpoint .. "\nError: ", err)
	end, headers)
end

function Courses.StartOnlineCourse(v, edit)
	if v.workshopId and not steamworks.IsSubscribed(v.workshopId) then
		local frame = Courses.CreatePopup("#beatrun.coursesmenu.onlinepage.start", 560, 220)

		Courses.MakeButtonRow(frame, {
			{
				text = "#beatrun.coursesmenu.onlinepage.openworkshop",
				style = "primary",
				onClick = function()
					gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId)
					Courses.ClosePopup()
				end
			},
			{
				text = "#beatrun.coursesmenu.onlinepage.iknowwhatimdoing",
				style = "danger",
				onClick = function()
					FetchAndStartCourse(v, edit)

					Courses.ClosePopup()

					if IsValid(Courses.Frame) then Courses.Frame:Close() end
				end
			}
		})

		Courses.MakePopupMessage(frame, "#beatrun.coursesmenu.onlinepage.start.message")

		return
	end

	FetchAndStartCourse(v, edit)

	if IsValid(Courses.Frame) then Courses.Frame:Close() end
end

function Courses.IsCourseDownloaded(v)
	local path = Courses.CourseFilePath(v.mapName, v.code)

	return path ~= nil and file.Exists(path, "DATA")
end

function Courses.DownloadOnlineCourse(v)
	if Courses.IsCourseDownloaded(v) then
		Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.overwrite", "#beatrun.coursesmenu.onlinepage.overwrite.confirm", function() FetchAndSaveCourse(v) end, true)

		return
	end

	FetchAndSaveCourse(v)
end

function Courses.ToMenuCourse(data)
	local author = data.author or {}

	return {
		code = data.code,
		name = data.name,
		mapName = data.mapName,
		workshopId = data.workshopId,
		downloadCount = data.downloadCount or 0,
		runsCount = data.runsCount or 0,
		elementsCount = data.elementsCount or 0,
		revision = data.revision or 1,
		crc = data.crc,
		authorTime = data.authorTime,
		players = data.players or 0,
		checkpoints = data.checkpoints,
		bestTime = data.bestTime,
		speedLimit = data.speedLimit,
		uploadedAt = os.date("%Y-%m-%d %H:%M", (data.uploadedAt or 0) / 1000),
		uploadedBy = {
			steamId = author.steamId,
			username = author.username or author.steamId
		}
	}
end

local infocache = {}

-- The lists from the site don't have the record, players and checkpoints. Without an answer onDone gets nothing
function Courses.FetchInfo(code, onDone)
	local cached = infocache[code]
	if cached and CurTime() - cached.at < Courses.CACHE_LIFETIME then return onDone(cached.course) end

	http.Fetch(Courses.SiteUrl() .. "/api/courses/info/" .. Courses.UrlEncode(code), function(body, _, _, status)
		local res = util.JSONToTable(body or "")

		if status ~= 200 or not res or not istable(res.data) then
			Courses.LogApiError("/api/courses/info/" .. code, status, body, res)

			return onDone()
		end

		local course = Courses.ToMenuCourse(res.data)
		infocache[code] = { course = course, at = CurTime() }

		onDone(course)
	end, function(err)
		print("> /api/courses/info/" .. code .. "\nError: ", err)

		onDone()
	end)
end

cvars.AddChangeCallback("Beatrun_Domain", function() infocache = {} end, "BeatrunCourseInfo")

local LAST_COURSE = "Beatrun_LastCourse_" .. currentMap

-- It has a code or a file
function Courses.SetLastCourse(course) cookie.Set(LAST_COURSE, util.TableToJSON(course)) end

function Courses.GetLastCourse()
	local course = util.JSONToTable(cookie.GetString(LAST_COURSE, ""))
	if not course or not isstring(course.name) then return end
	if course.file and not file.Exists(Courses.CoursesPath() .. course.file, "DATA") then return end

	return course
end

local function GetRunSettings()
	return {
		purist = Beatrun_IsPurist(LocalPlayer()),
		puristWallrun = Beatrun_GetRule("puristWallrun"),
		kickGlitch = Beatrun_GetRule("kickGlitch"),
		speedLimit = Beatrun_GetSpeedLimit(),
		gravity = math.Round(GetConVar("sv_gravity"):GetFloat(), 2),
		airAccelerate = math.Round(GetConVar("sv_airaccelerate"):GetFloat(), 2),
		overdrive = Beatrun_GetRule("overdrive"),
		rollSpeedLoss = Beatrun_GetRule("rollSpeedLoss"),
		dropkick = Beatrun_GetRule("dropkick"),
		quakeJump = Beatrun_GetRule("quakeJump"),
		sideStep = Beatrun_GetRule("sideStep"),
		totsugeki = Beatrun_GetRule("totsugeki"),
		totsugekiSpam = Beatrun_GetRule("totsugekiSpam"),
		totsugekiHeading = Beatrun_GetRule("totsugekiHeading"),
		totsugekiDir = Beatrun_GetRule("totsugekiDir"),
		quickturnGround = GetConVar("Beatrun_QuickturnGround"):GetBool()
	}
end

local runSettings, runSettingsStart

local function TrackRunSettings()
	local settings = GetRunSettings()

	if runSettingsStart ~= Course_StartTime then
		runSettingsStart = Course_StartTime
		runSettings = settings

		return
	end

	for k, v in pairs(settings) do
		if runSettings[k] ~= v then runSettings.changed = true end
	end
end

-- Convars can be switched in the middle of a run, so checking them only at the finish is not enough
timer.Create("BeatrunRunSettings", 0.5, 0, function()
	if Course_Name == "" or CheckpointNumber == -1 or CurTime() < Course_StartTime then return end

	TrackRunSettings()
end)

function Beatrun_SubmitCourseRecord(time, splits)
	if not submitRecords:GetBool() then return end
	if Beatrun_RulesIgnored() then return end
	if Course_Name == "" or not Course_ID or Course_ID == "" then return end
	if not time or time <= 0 or not splits then return end

	local token = Courses.GetToken()
	if not token then return end

	if GetConVar("sv_cheats"):GetBool() then return end

	TrackRunSettings()

	local headers = {
		authorization = token,
		hash = Course_ID,
		code = courseCodes[Course_ID]
	}

	http.Post(Courses.SiteUrl() .. "/api/courses/records", {
		time = tostring(time),
		splits = util.TableToJSON(splits),
		settings = util.TableToJSON(runSettings)
	}, function(body, _, _, code)
		if code == 404 then return end -- Course is not in the database

		if code == 202 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.record.pending", NOTIFY_HINT, 6)

			return
		end

		local banReason = GetBanReason(body)

		if banReason then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.banned", NOTIFY_ERROR, 6)
			print("> /api/courses/records\n" .. L("beatrun.coursesmenu.banned.text"):format(banReason))

			return
		end

		local res = util.JSONToTable(body or "")

		if code ~= 200 or not res or not res.data then
			if code == 400 then BeatrunUI.Notify("#beatrun.coursesmenu.notification.record.rejected", NOTIFY_ERROR, 5) end

			Courses.LogApiError("/api/courses/records", code, body, res)
			return
		end

		if res.data.personalBest then
			BeatrunUI.Notify(language.GetPhrase("#beatrun.coursesmenu.notification.record.pb"):format(res.data.position), NOTIFY_GENERIC, 5)
			surface.PlaySound("buttons/bell1.wav")
		else
			BeatrunUI.Notify(language.GetPhrase("#beatrun.coursesmenu.notification.record.saved"):format(res.data.position), NOTIFY_HINT, 4)
		end
	end, function(err) print("> /api/courses/records\nError: ", err) end, headers)
end
