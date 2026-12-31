-- TODO: API key is deprecated, will be removed in later releases
local databaseApiKey = CreateClientConVar("Beatrun_Apikey", "0", true, false, language.GetPhrase("beatrun.convars.apikey"))
local databaseDomain = CreateClientConVar("Beatrun_Domain", "courses.jbro.top", true, false, language.GetPhrase("beatrun.convars.domain"))
local submitRecords = CreateClientConVar("Beatrun_SubmitRecords", "1", true, false, language.GetPhrase("beatrun.convars.submitrecords"), 0, 1)

local function SiteUrl(domain)
	domain = domain or databaseDomain:GetString()

	return string.find(domain, "^https?://") and domain or "https://" .. domain
end

local UI = BeatrunUI
local S, L = UI.S, UI.L
local PaintWindowBackground, PaintPanel = UI.PaintWindowBackground, UI.PaintPanel
local MakeWindow, MakeButton, MakeLabel, MakeTitle = UI.MakeWindow, UI.MakeButton, UI.MakeLabel, UI.MakeTitle
local MakeTextEntry, MakeScroll, StyleCheckBox = UI.MakeTextEntry, UI.MakeScroll, UI.StyleCheckBox

local isCurrentMapOnly = true
local currentMap = game.GetMap()

Beatrun_MapImageCache = Beatrun_MapImageCache or {}

local CACHE_LIFETIME = 120
local UploadCourseFile, OpenConfirmPopup, AskAddons
local databaseCourseCode, localCourseFile
-- Database courses with the same content (one file uploaded twice) share a CRC, so the record also gets the code it was downloaded with
local courseCodes = {}

local function RememberCourseCode(code, raw)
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

local function GetToken()
	local token = tokens[string.lower(databaseDomain:GetString())]

	return isstring(token) and token ~= "" and token or nil
end

local function SetToken(domain, token)
	tokens[string.lower(domain)] = token
	SaveTokens()
end

do
	local legacyKey = databaseApiKey:GetString()

	if legacyKey ~= "" and legacyKey ~= "0" then
		local default = string.lower(databaseDomain:GetDefault())
		if not tokens[default] then SetToken(default, legacyKey) end

		databaseApiKey:SetString("")
	end
end

local Frame, List, OnlinePager, LocalPanel, AutosavePanel, PracticePanel, CodePanel, BrowsePanel, ProfilePanel, SettingsPanel, PopupFrame

local function SanitizeString(str)
	str = string.lower(str)
	str = string.gsub(str, "[^%w_%-]", "_")

	return str
end

local function CourseFilePath(mapName, code)
	if not isstring(mapName) or not isstring(code) then return end

	local folder = string.gsub(mapName, "[%c/\\:*?\"<>|]", "_")
	if folder == "" or #folder > 64 or string.find(folder, "..", 1, true) then return end

	local dir = "beatrun/courses/" .. folder

	return dir .. "/" .. SanitizeString(code) .. ".txt", dir
end

local function LogApiError(endpoint, code, body, res)
	print(string.format("> %s\n> Code: %s\n> Reply: %s", endpoint, tostring(res and res.code or code), tostring(res and res.message or body)))

	if res and res.data ~= nil then print("> Data: " .. (istable(res.data) and util.TableToJSON(res.data) or tostring(res.data))) end
end

function IsCoursesMenuOpen()
	return IsValid(Frame) or IsValid(PopupFrame)
end

local previewQueue = {}
local previewRequested = {}
local previewBusy = false
local previewToken = nil
local PREVIEW_TIMEOUT = 10

local function ProcessPreviewQueue()
	if previewBusy then return end

	if not IsCoursesMenuOpen() then
		for _, course in ipairs(previewQueue) do
			previewRequested[course.mapName] = nil
		end

		table.Empty(previewQueue)
		return
	end

	local course = table.remove(previewQueue, 1)
	if not course then return end

	previewBusy = true

	local token = {}

	previewToken = token

	local function done()
		if previewToken ~= token then return end

		previewToken = nil
		previewBusy = false

		timer.Simple(0.1, ProcessPreviewQueue)
	end

	timer.Simple(PREVIEW_TIMEOUT, done)

	steamworks.FileInfo(course.workshopId, function(result)
		if previewToken ~= token then return end
		if not result or not result.previewid then return done() end

		steamworks.Download(result.previewid, true, function(name)
			if name then Beatrun_MapImageCache[course.mapName] = AddonMaterial(name) end

			done()
		end)
	end)
end

local function CacheMapPreview(course)
	local mapName = course.mapName
	if not mapName or Beatrun_MapImageCache[mapName] or previewRequested[mapName] then return end

	previewRequested[mapName] = true

	if not course.workshopId then
		if file.Size("maps/thumb/" .. mapName .. ".png", "GAME") > 0 then Beatrun_MapImageCache[mapName] = Material("maps/thumb/" .. mapName .. ".png", "smooth") end

		return
	end

	previewQueue[#previewQueue + 1] = course

	ProcessPreviewQueue()
end

local function GetCurrentMapWorkshopID()
	for _, addon in ipairs(engine.GetAddons()) do
		if not addon.mounted or not addon.downloaded or not addon.wsid then continue end
		if file.Exists("maps/" .. currentMap .. ".bsp", addon.title) then return addon.wsid end
	end

	return nil
end

local function CreatePopup(title, w, h)
	if IsValid(PopupFrame) then PopupFrame:Remove() end

	PopupFrame = MakeWindow(title, S(w), S(h))

	return PopupFrame
end

local function MakePopupButtons(frame, buttons)
	local row = vgui.Create("DPanel", frame)
	row:SetTall(S(34))
	row:Dock(BOTTOM)
	row.Paint = nil

	local gap = S(10)

	row.PerformLayout = function(self, w, h)
		local count = #self:GetChildren()
		local bw = (w - gap * (count - 1)) / count

		for i, child in ipairs(self:GetChildren()) do
			child:SetPos((i - 1) * (bw + gap), 0)
			child:SetSize(bw, h)
		end
	end

	for _, data in ipairs(buttons) do
		local btn = MakeButton(row, data.text, data.style)
		btn.DoClick = data.onClick
	end

	return row
end

local function MakePopupMessage(frame, text)
	local label = MakeLabel(frame, text)
	label:Dock(FILL)
	label:SetWrap(true)
	label:SetContentAlignment(5)

	return label
end

local function ClosePopup()
	if IsValid(PopupFrame) then PopupFrame:Close() end
end

local function GetBanReason(body)
	local res = util.JSONToTable(body or "")
	if not istable(res) or not istable(res.data) or not res.data.banned then return end

	return tostring(res.data.reason or "?")
end

local function OpenDatabaseSite()
	gui.OpenURL(SiteUrl() .. "/profile")
end

local function ShowBannedPopup(reason)
	local frame = CreatePopup("#beatrun.coursesmenu.banned.title", 520, 240)

	MakePopupButtons(frame, {
		{
			text = "#beatrun.coursesmenu.banned.opensite",
			style = "primary",
			onClick = function()
				OpenDatabaseSite()
				ClosePopup()
			end
		},
		{ text = "#beatrun.misc.ok", style = "secondary", onClick = ClosePopup }
	})

	MakePopupMessage(frame, L("beatrun.coursesmenu.banned.text"):format(reason))
end

local function WrapText(text, font, width)
	surface.SetFont(font)

	local lines, line = {}, ""

	for word in string.gmatch(text, "%S+") do
		local candidate = line == "" and word or line .. " " .. word

		if line ~= "" and surface.GetTextSize(candidate) > width then
			table.insert(lines, line)
			line = word
		else
			line = candidate
		end
	end

	if line ~= "" then table.insert(lines, line) end

	return lines
end

local function UrlEncode(str)
	return string.gsub(str, "[^%w%-_%.~]", function(c) return string.format("%%%02X", string.byte(c)) end)
end

local function UpdateOnlineCourse(path, code)
	local raw = file.Read(path, "DATA")
	local _, id = Beatrun_DecodeCourse(raw and (util.Decompress(raw) or raw))

	local function Ask()
		OpenConfirmPopup("#beatrun.coursesmenu.save.updateconfirm.title", L("beatrun.coursesmenu.save.updateconfirm"):format(code), function() UploadCourseFile(path, code) end, true, 220)
	end

	http.Fetch(SiteUrl() .. "/api/courses/info/" .. UrlEncode(code), function(body)
		local res = util.JSONToTable(body or "")
		local crc = res and istable(res.data) and res.data.crc

		if crc and tostring(crc) == id then return UploadCourseFile(path, code) end

		Ask()
	end, Ask)
end

local function ShowCourseSaveMenu(data, warnings)
	local frame = CreatePopup("#beatrun.coursesmenu.localpage.savecourse", 460, 400)
	local hasKey = GetToken() ~= nil
	local padL, padT, padR, padB = frame:GetDockPadding()
	local width = frame:GetWide() - padL - padR
	local items = {}

	local function Add(panel, gap)
		table.insert(items, { panel = panel, gap = gap or 0 })

		return panel
	end

	local function Section(text, first)
		Add(MakeLabel(frame, "// " .. string.upper(L(text)), "BeatrunUISmall", CurrentTheme().text.muted), first and 0 or S(14))
	end

	local function Check(text)
		local check = vgui.Create("DCheckBoxLabel", frame)
		check:SetText(text)
		check:SetFont("BeatrunUISmall")
		check:SetTextColor(CurrentTheme().text.primary)
		check:SetTall(S(20))
		check.Button:SetSize(S(18), S(18))

		StyleCheckBox(check.Button)

		return Add(check, S(6))
	end

	local function Text(text, color, gap)
		local labels = {}

		for i, line in ipairs(WrapText(L(text), "BeatrunUISmall", width)) do
			table.insert(labels, Add(MakeLabel(frame, line, "BeatrunUISmall", color), i == 1 and gap or S(2)))
		end

		return labels
	end

	Section("#beatrun.coursesmenu.save.name", true)

	local entry = Add(MakeTextEntry(frame, "#beatrun.coursesmenu.save.placeholder"), S(6))
	entry:SetText(Course_Name or "")

	Section("#beatrun.coursesmenu.save.speed")

	local speedCheck = Check("#beatrun.coursesmenu.save.maxspeedlock")
	speedCheck:SetValue(Course_Speed and Course_Speed > 0)

	local slider = Add(UI.MakeSlider(frame), S(4))
	slider:SetMin(325)
	slider:SetMax(1000)
	slider:SetDecimals(0)
	slider:SetValue(Course_Speed and Course_Speed > 0 and Course_Speed or 325)

	local function UpdateSlider()
		local on = speedCheck:GetChecked()

		slider:SetMouseInputEnabled(on)
		slider:SetAlpha(on and 255 or 80)
	end

	speedCheck.OnChange = UpdateSlider
	UpdateSlider()

	local localDir = "beatrun/courses/" .. currentMap .. "/"
	local localNames = {}

	for _, filename in ipairs(file.Find(localDir .. "*.txt", "DATA") or {}) do
		local raw = file.Read(localDir .. filename, "DATA")
		local json = raw and (util.Decompress(raw) or raw)
		local course = Beatrun_DecodeCourse(json)

		if course and isstring(course.name) then localNames[filename] = string.lower(string.Trim(course.name)) end
	end

	local loadedFile = Course_Name ~= "" and localCourseFile and localNames[localCourseFile] and localCourseFile or nil

	local function FindOldFile()
		local name = string.lower(string.Trim(entry:GetValue()))
		local match

		if name ~= "" then
			for filename, courseName in SortedPairs(localNames) do
				if courseName == name and (not match or filename == loadedFile) then match = filename end
			end
		end

		if match then return match, true end

		return loadedFile, false
	end

	Section("#beatrun.coursesmenu.save.database")

	local uploadCheck = Check(hasKey and "#beatrun.coursesmenu.save.upload" or "#beatrun.coursesmenu.save.uploadnokey")
	local updateCheck = Check("#beatrun.coursesmenu.save.update")

	for _, check in ipairs({ uploadCheck, updateCheck }) do
		check:SetMouseInputEnabled(hasKey)
		check:SetAlpha(hasKey and 255 or 80)
	end

	local codeEntry = Add(MakeTextEntry(frame, "#beatrun.coursesmenu.save.updatecode"), S(6))
	codeEntry:SetText(Course_Name ~= "" and databaseCourseCode or "")

	local updateWarning = Text("#beatrun.coursesmenu.save.updatewarning", CurrentTheme().accent, S(6))
	local updateOnly = { codeEntry, unpack(updateWarning) }
	local Relayout

	Section("#beatrun.coursesmenu.save.summary")
	Text(L("beatrun.coursesmenu.save.counts"):format(#data.props, #data.entities, #data.cps, #data.spawnables), CurrentTheme().text.primary, 0)

	if #data.cps == 0 then Text("#beatrun.coursesmenu.save.nocheckpoints", CurrentTheme().accent, S(6)) end

	for _, warning in ipairs(warnings) do
		Text(L("beatrun.coursesmenu.save.warning." .. warning[1]):format(warning[2]), CurrentTheme().accent, S(6))
	end

	local function UpdateDatabaseOptions()
		local updating = hasKey and updateCheck:GetChecked()

		for _, panel in ipairs(updateOnly) do panel:SetVisible(updating) end

		Relayout()
	end

	uploadCheck.OnChange = function(_, value)
		if value then updateCheck:SetChecked(false) end

		UpdateDatabaseOptions()
	end

	updateCheck.OnChange = function(_, value)
		if value then uploadCheck:SetChecked(false) end

		UpdateDatabaseOptions()
	end

	local function Finish(name, speed, updateCode, upload, replaceFile)
		SaveCourse(name, speed, function(saved)
			if not saved then return end

			local path = localDir .. saved .. ".txt"

			BeatrunUI.Notify(L("beatrun.coursesmenu.notification.save.success"):format(path), NOTIFY_GENERIC, 6)

			if replaceFile and replaceFile ~= saved .. ".txt" then file.Delete(localDir .. replaceFile, "DATA") end

			localCourseFile = saved .. ".txt"

			if IsValid(LocalPanel) then BuildLocalPage() end

			if updateCode then
				UpdateOnlineCourse(path, updateCode)
			elseif upload then
				UploadCourseFile(path)
			end
		end)
	end

	local function AskReplace(oldFile, sameName, onChoice)
		local ask = MakeWindow("#beatrun.coursesmenu.save.exists.title", S(520), S(230))

		local function Choose(replace)
			ask:Remove()
			onChoice(replace)
		end

		MakePopupButtons(ask, {
			{ text = "#beatrun.coursesmenu.save.exists.replace", style = "danger", onClick = function() Choose(true) end },
			{ text = "#beatrun.coursesmenu.save.exists.keep", style = "secondary", onClick = function() Choose(false) end },
			{ text = "#beatrun.misc.cancel", style = "secondary", onClick = function() ask:Remove() end }
		})

		local message = sameName and L("beatrun.coursesmenu.save.exists.samename"):format(string.Trim(entry:GetValue()), oldFile) or L("beatrun.coursesmenu.save.exists.loaded"):format(oldFile)

		MakePopupMessage(ask, message)
	end

	local function Save()
		local name = string.Trim(entry:GetValue())
		if name == "" then return entry:RequestFocus() end

		local updateCode = hasKey and updateCheck:GetChecked() and string.upper(string.Trim(codeEntry:GetValue())) or nil
		if updateCode == "" then return codeEntry:RequestFocus() end

		local speed = speedCheck:GetChecked() and math.floor(slider:GetValue()) or nil
		local upload = hasKey and uploadCheck:GetChecked()
		local oldFile, sameName = FindOldFile()

		if not oldFile then
			ClosePopup()

			return Finish(name, speed, updateCode, upload)
		end

		AskReplace(oldFile, sameName, function(replace)
			ClosePopup()
			Finish(name, speed, updateCode, upload, replace and oldFile)
		end)
	end

	entry.OnEnter = Save

	local buttons = MakePopupButtons(frame, {
		{ text = "#beatrun.coursesmenu.save", style = "primary", onClick = Save },
		{ text = "#beatrun.misc.cancel", style = "secondary", onClick = ClosePopup }
	})
	buttons:Dock(NODOCK)
	Add(buttons, S(18))

	Relayout = function()
		local y = padT

		for _, item in ipairs(items) do
			if item.panel:IsVisible() then
				y = y + item.gap

				item.panel:SetPos(padL, y)
				item.panel:SetWide(width)

				y = y + item.panel:GetTall()
			end
		end

		frame:SetTall(y + padB)
		frame:Center()
	end

	UpdateDatabaseOptions()

	entry:RequestFocus()
	entry:SetCaretPos(#entry:GetValue())
end

local function OpenCourseSaveMenu()
	RequestCourse("", 0, function(json, warnings) ShowCourseSaveMenu(Beatrun_DecodeCourse(json), warnings) end)
end

function OpenConfirmPopup(title, message, onConfirm, danger, height)
	local frame = CreatePopup(title, 520, height or 200)
	MakePopupButtons(frame, {
		{
			text = "#beatrun.misc.ok",
			style = danger and "danger" or "primary",
			onClick = function()
				ClosePopup()

				if onConfirm then onConfirm() end
			end
		},
		{
			text = "#beatrun.misc.cancel",
			style = "secondary",
			onClick = ClosePopup
		}
	})

	MakePopupMessage(frame, message)
end

local function SaveCourseToFile(mapName, code, data)
	local path, dir = CourseFilePath(mapName, code)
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

	http.Fetch(SiteUrl() .. "/api/courses/download", function(body, _, _, code)
		if code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			LogApiError("/api/courses/download", code, body)

			return
		end

		local res = util.JSONToTable(body)
		if res and res.code and res.code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			LogApiError("/api/courses/download", code, body, res)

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

		RememberCourseCode(course.code, data)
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

local function FetchAndStartCourse(code, edit)
	local headers = {
		code = code,
		format = "2"
	}

	http.Fetch(SiteUrl() .. "/api/courses/download", function(body, _, _, status)
		if status ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			LogApiError("/api/courses/download", status, body)

			return
		end

		local res = util.JSONToTable(body)
		if res and res.code and res.code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			LogApiError("/api/courses/download", status, body, res)

			return
		end

		local data = util.Base64Decode(body)
		local course = Beatrun_CheckCourseData(data)

		AskAddons(course and course.addons, function()
			if not LoadCourseRaw(data, edit) then return end

			databaseCourseCode = code
			localCourseFile = nil

			RememberCourseCode(code, data)
			BeatrunUI.Notify(language.GetPhrase("#beatrun.coursesmenu.notification.startingcourse"):format(code), NOTIFY_GENERIC, 4)
		end)
	end, function(err)
		BeatrunUI.Notify("#beatrun.coursesmenu.notification.openconsole", NOTIFY_ERROR, 4)
		print("> /api/courses/download\nError: ", err)
	end, headers)
end

function UploadCourseFile(course, updateCode)
	local token = GetToken()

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

	http.Post(SiteUrl() .. endpoint, {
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

			LogApiError(endpoint, code, body)

			return
		end

		local res = util.JSONToTable(body)
		if res and res.code and res.code ~= 200 then
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			LogApiError(endpoint, code, body, res)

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

local function StartOnlineCourse(v, edit)
	if v.workshopId and not steamworks.IsSubscribed(v.workshopId) then
		local frame = CreatePopup("#beatrun.coursesmenu.onlinepage.start", 560, 220)

		MakePopupButtons(frame, {
			{
				text = "#beatrun.coursesmenu.onlinepage.openworkshop",
				style = "primary",
				onClick = function()
					gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId)
					ClosePopup()
				end
			},
			{
				text = "#beatrun.coursesmenu.onlinepage.iknowwhatimdoing",
				style = "danger",
				onClick = function()
					FetchAndStartCourse(v.code, edit)

					ClosePopup()

					if IsValid(Frame) then Frame:Close() end
				end
			}
		})

		MakePopupMessage(frame, "#beatrun.coursesmenu.onlinepage.start.message")

		return
	end

	FetchAndStartCourse(v.code, edit)

	if IsValid(Frame) then Frame:Close() end
end

local function IsCourseDownloaded(v)
	local path = CourseFilePath(v.mapName, v.code)

	return path ~= nil and file.Exists(path, "DATA")
end

local function DownloadOnlineCourse(v)
	if IsCourseDownloaded(v) then
		OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.overwrite", "#beatrun.coursesmenu.onlinepage.overwrite.confirm", function() FetchAndSaveCourse(v) end, true)

		return
	end

	FetchAndSaveCourse(v)
end

local function ToMenuCourse(data)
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
		uploadedAt = os.date("%Y-%m-%d %H:%M", (data.uploadedAt or 0) / 1000),
		uploadedBy = {
			steamId = author.steamId,
			username = author.username or author.steamId
		}
	}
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

	local token = GetToken()
	if not token then return end

	if GetConVar("sv_cheats"):GetBool() then return end

	TrackRunSettings()

	local headers = {
		authorization = token,
		hash = Course_ID,
		code = courseCodes[Course_ID]
	}

	http.Post(SiteUrl() .. "/api/courses/records", {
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

			LogApiError("/api/courses/records", code, body, res)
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

local codeLookup = {
	input = "",
	status = "idle", -- idle, invalid, loading, found, notfound, error
	code = nil,
	course = nil,
	lastRequest = {},
	cache = {}
}

local CODE_RETRY_DELAY = 2

local function NormalizeCourseCode(text)
	local code = string.upper(string.gsub(string.Trim(text or ""), "%s+", ""))
	if not string.match(code, "^%w+%-[%w%-]*%w$") then return nil end

	return code
end

local function LookupCourseByCode(text)
	codeLookup.input = text or ""

	local code = NormalizeCourseCode(text)
	if not code then
		codeLookup.status = "invalid"
		codeLookup.course = nil
		return BuildCodePage()
	end

	if codeLookup.code == code and (codeLookup.status == "loading" or codeLookup.status == "found") then return end

	local cached = codeLookup.cache[code]
	if cached and CurTime() - cached.at < CACHE_LIFETIME then
		codeLookup.code = code
		codeLookup.course = cached.course
		codeLookup.status = "found"

		return BuildCodePage()
	end

	if (codeLookup.lastRequest[code] or 0) + CODE_RETRY_DELAY > CurTime() then return end

	codeLookup.lastRequest[code] = CurTime()
	codeLookup.code = code
	codeLookup.course = nil
	codeLookup.status = "loading"

	BuildCodePage()

	http.Fetch(SiteUrl() .. "/api/courses/info/" .. code, function(body, _, _, status)
		if codeLookup.code ~= code then return end

		local res = util.JSONToTable(body or "")

		if status == 404 then
			codeLookup.status = "notfound"
		elseif status ~= 200 or not res or not res.data then
			codeLookup.status = "error"

			LogApiError("/api/courses/info/" .. code, status, body, res)
		else
			local course = ToMenuCourse(res.data)
			codeLookup.course = course
			codeLookup.status = "found"
			codeLookup.cache[code] = {
				course = course,
				at = CurTime()
			}

			CacheMapPreview(course)
		end

		BuildCodePage()
	end, function(err)
		if codeLookup.code ~= code then return end

		codeLookup.status = "error"

		print("> /api/courses/info/" .. code .. "\nError: ", err)

		BuildCodePage()
	end)
end

-- Pages
local function MakeToolbar(parent)
	local bar = vgui.Create("DPanel", parent)
	bar:SetTall(S(54))
	bar:Dock(TOP)
	bar:DockPadding(S(20), S(10), S(20), S(10))
	bar.Paint = function(self, w, h)
		local theme = CurrentTheme()
		surface.SetDrawColor(theme.header)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(theme.border)
		surface.DrawLine(0, h - 1, w, h - 1)
	end

	return bar
end

local function MakeBody(parent)
	local body = vgui.Create("DPanel", parent)
	body:Dock(FILL)
	body:DockPadding(S(20), S(16), S(20), S(20))
	body.Paint = nil

	return body
end

local function MakeRow(parent, height)
	local row = parent:Add("DPanel")
	row:SetTall(S(height))
	row:Dock(TOP)
	row:DockMargin(0, 0, S(10), S(8))
	row:DockPadding(S(14), S(10), S(12), S(10))
	row.Paint = function(self, w, h)
		local theme = CurrentTheme()
		PaintPanel(w, h, (self:IsHovered() or self:IsChildHovered()) and theme.panels.secondary or theme.panels.primary)
	end

	return row
end

-- From pixelarticons, (c) 2019 Gerrit Halfmann, MIT license
local medalicon = Material("vgui/medal.png")

local function AddMedal(name, id, authortime)
	if not isstring(id) or not string.match(id, "^%d+$") then return end

	local medal = BeatrunMedals[Beatrun_GetMedal(Beatrun_LocalTime(id), tonumber(authortime))]
	if not medal then return end

	local icon = vgui.Create("DPanel", name)
	icon:SetTooltip(L("beatrun.finish.medal"):format(L("beatrun.medal." .. medal.id)))
	icon.Paint = function(self, w, h)
		surface.SetDrawColor(medal.color)
		surface.SetMaterial(medalicon)
		surface.DrawTexturedRect(0, 0, w, h)
	end

	-- Labels ignore the mouse, the tooltip needs it
	name:SetMouseInputEnabled(true)

	name.PerformLayout = function(self, w, h)
		local size = h > 24 and h - h % 24 or h

		icon:SetSize(size, size)
		icon:SetPos(math.min(self:GetTextSize() + S(10), w - size), math.floor((h - size) / 2))
	end
end

local function MakeRowButton(row, text, style, onClick)
	local btn = MakeButton(row, text, style)
	btn:SetWide(math.max(btn:GetWide(), S(110)))
	btn:Dock(RIGHT)
	btn:DockMargin(S(8), 0, 0, 0)
	btn.DoClick = onClick

	return btn
end

local function MakeLink(parent, text, font, onClick, color)
	local link = vgui.Create("DButton", parent)
	link:SetText(text)
	link:SetFont(font or "BeatrunUI")
	link:SetContentAlignment(4)
	link:SetCursor(onClick and "hand" or "arrow")
	link:SizeToContents()
	link.Paint = function(self)
		local theme = CurrentTheme()
		self:SetTextColor(onClick and self:IsHovered() and theme.accent or color or theme.text.muted)
	end

	link.DoClick = function(self) if onClick then onClick(self) end end

	return link
end

local function MakeMessage(parent, text, color)
	local label = MakeLabel(parent, text, "AEUIDefault", color or CurrentTheme().text.muted)
	label:Dock(TOP)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)

	return label
end

local function DrawCoursePreview(course, x, y, w, h)
	local theme = CurrentTheme()

	CacheMapPreview(course)

	local mapMaterial = Beatrun_MapImageCache[course.mapName]
	if mapMaterial and not mapMaterial:IsError() then
		surface.SetMaterial(mapMaterial)
		surface.SetDrawColor(255, 255, 255)
		surface.DrawTexturedRect(x, y, w, h)
	else
		surface.SetDrawColor(theme.panels.secondary)
		surface.DrawRect(x, y, w, h)
		draw.SimpleText(course.mapName or "?", "BeatrunUISmall", x + w / 2, y + h / 2, theme.text.dark, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end

	surface.SetDrawColor(theme.border)
	surface.DrawOutlinedRect(x, y, w, h, 1)
end

local function CopyCodeLink(parent, code, font)
	return MakeLink(parent, code, font or "BeatrunUI", function(self)
		SetClipboardText(code)

		self:SetText("#beatrun.coursesmenu.copied")
		self:SizeToContents()

		timer.Simple(2, function()
			if not IsValid(self) then return end
			self:SetText(code)
			self:SizeToContents()
		end)
	end, CurrentTheme().text.primary)
end

function AskAddons(ids, onStart)
	local missing = Beatrun_MissingAddons(ids)
	if #missing == 0 then return onStart() end

	local frame = CreatePopup("#beatrun.coursesmenu.addons.title", 620, 460)

	MakePopupButtons(frame, {
		{
			text = "#beatrun.coursesmenu.addons.start",
			style = "danger",
			onClick = function()
				ClosePopup()
				onStart()
			end
		},
		{ text = "#beatrun.misc.cancel", style = "secondary", onClick = ClosePopup }
	})

	local info = MakeLabel(frame, "#beatrun.coursesmenu.addons.info", "BeatrunUISmall", CurrentTheme().text.muted)
	info:Dock(TOP)
	info:DockMargin(0, 0, 0, S(10))
	info:SetWrap(true)
	info:SetAutoStretchVertical(true)

	local scroll = MakeScroll(frame)
	scroll:DockMargin(0, 0, 0, S(12))

	for _, id in ipairs(missing) do
		local row = MakeRow(scroll, 52)
		MakeRowButton(row, "#beatrun.coursesmenu.addons.open", "secondary", function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. id) end)

		local name = MakeLabel(row, id)
		name:Dock(FILL)

		steamworks.FileInfo(id, function(result)
			if IsValid(name) and result and result.title then name:SetText(result.title) end
		end)
	end
end

-- Local courses
local function MoveCourseFile(path, mapName, filename)
	local newPath, dir = CourseFilePath(mapName, string.StripExtension(filename))

	if newPath then file.CreateDir(dir) end

	if not newPath or file.Exists(newPath, "DATA") or not file.Rename(path, newPath) then
		return BeatrunUI.Notify("#beatrun.coursesmenu.move.failed", NOTIFY_ERROR, 5)
	end

	BeatrunUI.Notify(L("beatrun.coursesmenu.move.success"):format(newPath), NOTIFY_GENERIC, 6)
	BuildLocalPage()
end

local function ConvertCourseFile(path, course)
	local json = Beatrun_EncodeCourse({ name = course.name, map = currentMap, addons = Beatrun_FindAddons(course) }, course.inner)

	if not file.Write(path, util.Compress(json)) then
		return BeatrunUI.Notify("#beatrun.coursesmenu.notification.save.failed", NOTIFY_ERROR, 5)
	end

	BeatrunUI.Notify("#beatrun.coursesmenu.convert.success", NOTIFY_GENERIC, 5)
	BuildLocalPage()
end

local function AddLocalCourses(scroll, path, files, isAutosave)
	for _, filename in ipairs(files) do
		local raw = file.Read(path .. filename, "DATA")
		local data = raw and (util.Decompress(raw) or raw)
		local course, courseid = Beatrun_DecodeCourse(data)
		local isReadable = course ~= nil and isstring(course.name)
		local otherMap = isReadable and isstring(course.map) and string.lower(course.map) ~= string.lower(currentMap) and course.map or nil
		local row = MakeRow(scroll, 64)
		local canLoad = isReadable and LocalPlayer():IsSuperAdmin()

		local function Load(edit)
			databaseCourseCode = nil
			localCourseFile = filename

			-- Files saved from the database are named after the course code
			local code = string.upper(string.StripExtension(filename))
			if string.match(code, "^%w+%-[%w%-]*%w$") then RememberCourseCode(code, raw) end

			LoadCourse(filename, edit)

			if IsValid(Frame) then Frame:Close() end
		end

		local function AskLoad(edit)
			local function Ask() AskAddons(course.addons, function() Load(edit) end) end

			if not otherMap then return Ask() end

			OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", Ask)
		end

		MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() AskLoad() end):SetEnabled(canLoad)
		MakeRowButton(row, "#beatrun.coursesmenu.edit", "secondary", function() AskLoad(true) end):SetEnabled(canLoad)

		if otherMap and not isAutosave then
			MakeRowButton(row, "#beatrun.coursesmenu.move", "secondary", function() MoveCourseFile(path .. filename, otherMap, filename) end)
		elseif not isAutosave then
			local uploadBtn = MakeRowButton(row, "#beatrun.coursesmenu.upload", "secondary", function() OpenConfirmPopup("#beatrun.coursesmenu.upload", "#beatrun.coursesmenu.upload.confirm", function() UploadCourseFile(path .. filename) end) end)
			uploadBtn:SetEnabled(isReadable)

			if isReadable and course.version == 1 then
				MakeRowButton(row, "#beatrun.coursesmenu.convert", "secondary", function() OpenConfirmPopup("#beatrun.coursesmenu.convert", "#beatrun.coursesmenu.convert.confirm", function() ConvertCourseFile(path .. filename, course) end) end)
			end
		end

		MakeRowButton(row, "#beatrun.coursesmenu.delete", "danger", function() OpenConfirmPopup("#beatrun.coursesmenu.delete", "#beatrun.coursesmenu.delete.confirm", function() if file.Delete(path .. filename, "DATA") ~= false then (isAutosave and BuildAutosavePage or BuildLocalPage)() end end, true) end)

		local name = MakeLabel(row, isReadable and course.name or "#beatrun.coursesmenu.localpage.broken", "BeatrunUI", isReadable and CurrentTheme().text.primary or CurrentTheme().text.muted)
		name:Dock(TOP)
		if course then AddMedal(name, courseid, course.authortime) end

		local id = MakeLabel(row, isAutosave and os.date("%Y-%m-%d %H:%M", tonumber(string.match(filename, "%d+"))) or string.upper(string.StripExtension(filename)), "BeatrunUISmall", CurrentTheme().text.muted)
		id:Dock(TOP)

		if otherMap then
			id:SetText(L("beatrun.coursesmenu.codepage.wrongmap"):format(otherMap, currentMap))
			id:SetTextColor(CurrentTheme().buttons.danger.t)
		end
	end
end

local function CoursesPath() return string.format("beatrun/courses/%s/", currentMap) end

function BuildLocalPage()
	if not IsValid(LocalPanel) then return end

	LocalPanel:Clear()

	local body = MakeBody(LocalPanel)
	MakeTitle(body, L("beatrun.coursesmenu.localpage.savedcourses"):format(currentMap))

	local scroll = MakeScroll(body)
	local files = file.Find(CoursesPath() .. "*.txt", "DATA") or {}
	if #files == 0 then return MakeMessage(scroll, "#beatrun.coursesmenu.localpage.nosavedcourses") end

	AddLocalCourses(scroll, CoursesPath(), files)
end

function BuildAutosavePage()
	if not IsValid(AutosavePanel) then return end

	AutosavePanel:Clear()

	local body = MakeBody(AutosavePanel)
	MakeTitle(body, "#beatrun.coursesmenu.localpage.autosaves")

	local scroll = MakeScroll(body)
	local files = file.Find(CoursesPath() .. "autosave/*.txt", "DATA", "namedesc") or {}
	if #files == 0 then return MakeMessage(scroll, "#beatrun.coursesmenu.localpage.noautosaves") end

	-- LoadCourse looks for files in the folder of the map
	for i, filename in ipairs(files) do files[i] = "autosave/" .. filename end

	AddLocalCourses(scroll, CoursesPath(), files, true)
end

-- Practice
local function StartPractice(num)
	net.Start("Course_Practice")
		net.WriteUInt(num, 10)
	net.SendToServer()

	if IsValid(Frame) then Frame:Close() end
end

local function BuildPracticePage()
	if not IsValid(PracticePanel) then return end

	PracticePanel:Clear()

	local body = MakeBody(PracticePanel)
	MakeTitle(body, "#beatrun.coursesmenu.practice")

	local count = table.Count(Checkpoints)

	if Course_Name == "" or count < 2 or BuildMode or LocalPlayer().BuildModePlaying then
		return MakeMessage(body, "#beatrun.coursesmenu.practice.unavailable")
	end

	MakeMessage(body, "#beatrun.coursesmenu.practice.hint"):DockMargin(0, 0, 0, S(12))

	if Beatrun_GetPractice(LocalPlayer()) > 0 then
		local row = MakeRow(body, 56)
		MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() StartPractice(0) end)
		MakeLabel(row, "#beatrun.coursesmenu.practice.fullrun"):Dock(FILL)
	end

	local scroll = MakeScroll(body)
	local times = LoadCheckpointTime() or {}

	for num = 1, count - 1 do
		local row = MakeRow(scroll, 64)
		MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() StartPractice(num) end)

		MakeLabel(row, L("beatrun.buildmode.checkpoint"):format(num)):Dock(TOP)

		if times[num + 1] then
			MakeLabel(row, L("beatrun.coursesmenu.practice.best"):format(string.FormattedTime(times[num + 1], "%02i:%02i:%03i")), "BeatrunUISmall", CurrentTheme().text.muted):Dock(TOP)
		end
	end
end

-- Course by code
local function BuildCodeCourseCard(parent, v)
	local isOtherMap = v.mapName ~= currentMap
	local previewW, previewH = S(320), S(180)
	local pad = S(16)

	local textH = draw.GetFontHeight("BeatrunUILarge") + draw.GetFontHeight("BeatrunUI") * 2 + draw.GetFontHeight("BeatrunUISmall") * 2 + S(12) + S(34) + S(10)
	if isOtherMap then textH = textH + draw.GetFontHeight("BeatrunUI") + S(6) end

	local card = vgui.Create("DPanel", parent)
	card:Dock(TOP)
	card:SetTall(math.max(previewH, textH) + pad * 2)
	card:DockPadding(S(4) + pad + previewW + pad, pad, pad, pad)
	card.Paint = function(self, w, h)
		PaintPanel(w, h, nil, true)
		DrawCoursePreview(v, S(4) + pad, pad, previewW, h - pad * 2)
	end

	local buttons = vgui.Create("DPanel", card)
	buttons:SetTall(S(34))
	buttons:Dock(BOTTOM)
	buttons.Paint = nil

	local startBtn = MakeButton(buttons, "#beatrun.coursesmenu.onlinepage.start", "primary")
	startBtn:Dock(LEFT)
	startBtn:DockMargin(0, 0, S(8), 0)
	startBtn.DoClick = function()
		if isOtherMap then
			OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() StartOnlineCourse(v) end)
			return
		end

		StartOnlineCourse(v)
	end

	local downloadBtn = MakeButton(buttons, "#beatrun.coursesmenu.onlinepage.download", "secondary")
	downloadBtn:Dock(LEFT)
	downloadBtn:DockMargin(0, 0, S(8), 0)
	downloadBtn.DoClick = function() DownloadOnlineCourse(v) end
	downloadBtn.Think = function(self)
		if (self.checkedAt or 0) > CurTime() then return end
		self.checkedAt = CurTime() + 1
		self:SetText(IsCourseDownloaded(v) and "#beatrun.coursesmenu.onlinepage.overwrite" or "#beatrun.coursesmenu.onlinepage.download")
	end

	local siteBtn = MakeButton(buttons, "#beatrun.coursesmenu.codepage.website", "secondary")
	siteBtn:Dock(LEFT)
	siteBtn.DoClick = function() gui.OpenURL(SiteUrl() .. "/course/" .. v.code) end

	local name = MakeLabel(card, v.name or v.code, "BeatrunUILarge")
	name:Dock(TOP)

	local codeRow = vgui.Create("DPanel", card)
	codeRow:SetTall(draw.GetFontHeight("BeatrunUI"))
	codeRow:Dock(TOP)
	codeRow.Paint = nil

	CopyCodeLink(codeRow, v.code):Dock(LEFT)

	local mapLink = MakeLink(codeRow, "  |  " .. v.mapName, "BeatrunUI", v.workshopId and function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId) end)
	mapLink:Dock(LEFT)

	local author = MakeLink(card, L("beatrun.coursesmenu.codepage.author"):format(v.uploadedBy.username or "?") .. "  |  " .. L("beatrun.coursesmenu.uploadedat"):format(v.uploadedAt) .. "  |  " .. L("beatrun.coursesmenu.version"):format(v.revision), "BeatrunUISmall", v.uploadedBy.steamId and function() gui.OpenURL("https://steamcommunity.com/profiles/" .. v.uploadedBy.steamId) end)
	author:Dock(TOP)

	local stats = MakeLabel(card, L("beatrun.coursesmenu.codepage.stats"):format(v.downloadCount, v.runsCount, v.players, v.checkpoints or "?"), "BeatrunUISmall", CurrentTheme().text.muted)
	stats:Dock(TOP)
	stats:DockMargin(0, S(8), 0, 0)

	local recordText = v.bestTime and L("beatrun.coursesmenu.codepage.record"):format(string.FormattedTime(v.bestTime, "%02i:%02i:%03i")) or L("beatrun.coursesmenu.codepage.norecord")
	if v.authorTime then recordText = recordText .. "  |  " .. L("beatrun.coursesmenu.codepage.authortime"):format(string.FormattedTime(v.authorTime, "%02i:%02i:%03i")) end

	local record = MakeLabel(card, recordText, "BeatrunUI")
	record:Dock(TOP)
	record:DockMargin(0, S(4), 0, 0)

	if isOtherMap then
		local warn = MakeLabel(card, L("beatrun.coursesmenu.codepage.wrongmap"):format(v.mapName, currentMap), "BeatrunUI", CurrentTheme().buttons.danger.t)
		warn:Dock(TOP)
		warn:DockMargin(0, S(6), 0, 0)
	end
end

function BuildCodePage()
	if not IsValid(CodePanel) then return end

	CodePanel:Clear()

	local bar = MakeToolbar(CodePanel)

	local findBtn = MakeButton(bar, "#beatrun.coursesmenu.codepage.find", "primary")
	findBtn:SetWide(math.max(findBtn:GetWide(), S(110)))
	findBtn:Dock(RIGHT)
	findBtn:DockMargin(S(8), 0, 0, 0)
	findBtn:SetEnabled(codeLookup.status ~= "loading")

	local entry = MakeTextEntry(bar, "#beatrun.coursesmenu.codepage.placeholder")
	entry:Dock(FILL)
	entry:SetText(codeLookup.input)
	entry:SetUpdateOnType(false)
	entry.OnChange = function(self) codeLookup.input = self:GetValue() end
	entry.OnEnter = function(self, value) LookupCourseByCode(value) end

	findBtn.DoClick = function() LookupCourseByCode(entry:GetValue()) end

	local body = MakeBody(CodePanel)
	local status = codeLookup.status
	local danger = CurrentTheme().buttons.danger.t

	if status == "idle" then
		MakeMessage(body, "#beatrun.coursesmenu.codepage.hint")
		entry:RequestFocus()
	elseif status == "invalid" then
		MakeMessage(body, "#beatrun.coursesmenu.codepage.invalid", danger)
		entry:RequestFocus()
	elseif status == "loading" then
		MakeMessage(body, "#beatrun.coursesmenu.codepage.loading")
	elseif status == "notfound" then
		MakeMessage(body, L("beatrun.coursesmenu.codepage.notfound"):format(codeLookup.code), danger)
		entry:RequestFocus()
	elseif status == "error" then
		MakeMessage(body, "#beatrun.coursesmenu.codepage.error", danger)
	elseif status == "found" and codeLookup.course then
		BuildCodeCourseCard(body, codeLookup.course)
	end
end

-- Online
local ONLINE_PAGE_SIZE = 20
local SEARCH_DELAY = 0.4
local onlineState = {
	page = 1,
	pages = 1,
	total = 0,
	query = "",
	items = nil,
	status = "idle", -- idle, loading, done, error
	request = 0,
	at = 0
}

local function FetchOnlinePage()
	onlineState.request = onlineState.request + 1
	onlineState.status = "loading"

	local request = onlineState.request
	local params = { "limit=" .. ONLINE_PAGE_SIZE, "page=" .. onlineState.page, "sort=newest" }

	if isCurrentMapOnly then params[#params + 1] = "map=" .. UrlEncode(currentMap) end
	if onlineState.query ~= "" then params[#params + 1] = "q=" .. UrlEncode(onlineState.query) end

	BuildOnlinePage()

	http.Fetch(SiteUrl() .. "/api/courses/search?" .. table.concat(params, "&"), function(body, _, _, code)
		if request ~= onlineState.request then return end

		local res = util.JSONToTable(body or "")
		local data = res and res.data

		if code ~= 200 or not data or not data.items then
			LogApiError("/api/courses/search", code, body, res)
			onlineState.status = "error"
			return BuildOnlinePage()
		end

		local items = {}
		for _, course in ipairs(data.items) do
			items[#items + 1] = ToMenuCourse(course)
		end

		onlineState.items = items
		onlineState.at = CurTime()
		onlineState.total = data.total or #items
		onlineState.pages = math.max(1, data.pages or 1)
		onlineState.status = "done"

		BuildOnlinePage()
	end, function(err)
		if request ~= onlineState.request then return end

		onlineState.status = "error"

		print("> /api/courses/search\nError: ", err)

		BuildOnlinePage()
	end)
end

local function SetOnlinePage(page)
	onlineState.page = math.Clamp(page, 1, onlineState.pages)
	FetchOnlinePage()
end

local function BuildOnlineEntry(v)
	local isOtherMap = v.mapName ~= currentMap
	local previewW, _previewH = S(178), S(100)

	local row = MakeRow(List, 120)
	row:DockPadding(S(10) + previewW + S(14), S(10), S(12), S(10))

	local rowPaint = row.Paint

	row.Paint = function(self, w, h)
		rowPaint(self, w, h)
		DrawCoursePreview(v, S(10), S(10), previewW, h - S(20))
	end

	local side = vgui.Create("DPanel", row)
	side:SetWide(S(220))
	side:Dock(RIGHT)
	side.Paint = nil

	local authorRow = vgui.Create("DPanel", side)
	authorRow:SetTall(S(26))
	authorRow:Dock(TOP)
	authorRow.Paint = nil

	if v.uploadedBy.steamId then
		local avatar = vgui.Create("AvatarImage", authorRow)
		avatar:SetSteamID(v.uploadedBy.steamId, 32)
		avatar:SetWide(S(26))
		avatar:Dock(LEFT)
		avatar:DockMargin(0, 0, S(8), 0)
	end

	local authorLink = MakeLink(authorRow, v.uploadedBy.username or "?", "BeatrunUISmall", v.uploadedBy.steamId and function() gui.OpenURL("https://steamcommunity.com/profiles/" .. v.uploadedBy.steamId) end, CurrentTheme().text.primary)
	authorLink:Dock(FILL)

	local downloadBtn = MakeButton(side, "#beatrun.coursesmenu.onlinepage.download", "secondary")
	downloadBtn:Dock(BOTTOM)
	downloadBtn:DockMargin(0, S(6), 0, 0)
	downloadBtn.DoClick = function() DownloadOnlineCourse(v) end

	if IsCourseDownloaded(v) then downloadBtn:SetText("#beatrun.coursesmenu.onlinepage.overwrite") end

	local startBtn = MakeButton(side, "#beatrun.coursesmenu.onlinepage.start", "primary")
	startBtn:Dock(BOTTOM)
	startBtn.DoClick = function()
		if isOtherMap then
			OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() StartOnlineCourse(v) end)
			return
		end

		StartOnlineCourse(v)
	end

	local name = MakeLabel(row, v.name, "BeatrunUILarge")
	name:Dock(TOP)
	AddMedal(name, v.crc, v.authorTime)

	local codeRow = vgui.Create("DPanel", row)
	codeRow:SetTall(draw.GetFontHeight("BeatrunUI"))
	codeRow:Dock(TOP)
	codeRow.Paint = nil

	CopyCodeLink(codeRow, v.code):Dock(LEFT)

	local mapLink = MakeLink(codeRow, "  |  " .. v.mapName, "BeatrunUI", v.workshopId and function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId) end)
	mapLink:Dock(LEFT)

	local info = MakeLabel(row, L("beatrun.coursesmenu.uploadedat"):format(v.uploadedAt) .. "  |  " .. L("beatrun.coursesmenu.version"):format(v.revision) .. "  |  " .. L("beatrun.coursesmenu.downloads"):format(v.downloadCount), "BeatrunUISmall", CurrentTheme().text.muted)
	info:Dock(BOTTOM)
end

function BuildOnlinePage()
	if not IsValid(List) then return end

	List:Clear()

	if onlineState.status == "idle" or onlineState.status == "done" and CurTime() - (onlineState.at or 0) > CACHE_LIFETIME then return FetchOnlinePage() end
	if IsValid(OnlinePager) then OnlinePager:Update() end

	if onlineState.status == "loading" and not onlineState.items then
		MakeMessage(List, "#beatrun.coursesmenu.loading")

		return
	end

	if onlineState.status == "error" then
		MakeMessage(List, "#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t)

		return
	end

	if not onlineState.items or #onlineState.items == 0 then
		MakeMessage(List, "#beatrun.coursesmenu.onlinepage.empty")

		return
	end

	for _, v in ipairs(onlineState.items) do
		BuildOnlineEntry(v)
	end
end

-- Profile
local function BuildProfileCourses(scroll, myCourses)
	if not IsValid(scroll) then return end

	scroll:Clear()

	if #myCourses == 0 then
		MakeMessage(scroll, "#beatrun.coursesmenu.profilepage.nouploadedcourses")

		return
	end

	for _, v in ipairs(myCourses) do
		local isOtherMap = v.mapName ~= currentMap
		local row = MakeRow(scroll, 64)

		local function Start(edit)
			if not isOtherMap then return StartOnlineCourse(v, edit) end

			OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() StartOnlineCourse(v, edit) end)
		end

		MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() Start() end)
		MakeRowButton(row, "#beatrun.coursesmenu.edit", "secondary", function() Start(true) end):SetEnabled(LocalPlayer():IsSuperAdmin())

		local name = MakeLabel(row, v.name, "BeatrunUI")
		name:Dock(TOP)
		AddMedal(name, v.crc, v.authorTime)

		local info = MakeLabel(row, v.code .. "  |  " .. v.mapName .. "  |  " .. L("beatrun.coursesmenu.version"):format(v.revision) .. "  |  " .. L("beatrun.coursesmenu.downloads"):format(v.downloadCount), "BeatrunUISmall", CurrentTheme().text.muted)
		info:Dock(TOP)
	end
end

local linkState

local function StopLink()
	timer.Remove("Beatrun_LinkPoll")
	linkState = nil
end

local function LinkUrl(state)
	return SiteUrl(state.domain) .. "/link?code=" .. state.code
end

local function RefreshProfile()
	if IsValid(ProfilePanel) then BuildProfilePage() end
end

local function PollLink()
	local state = linkState
	if not state then return end

	if SysTime() > state.expires then
		StopLink()
		return RefreshProfile()
	end

	HTTP({
		method = "POST",
		url = SiteUrl(state.domain) .. "/api/link/poll",
		headers = {
			poll = state.poll
		},
		success = function(code, body)
			-- 202 is "not confirmed yet", 429 is a poll too early
			if linkState ~= state or code == 202 or code == 429 then return end

			StopLink()

			local res = util.JSONToTable(body or "")
			local token = code == 200 and res and istable(res.data) and res.data.token

			if isstring(token) and token ~= "" then
				local oldToken = tokens[string.lower(state.domain)]

				SetToken(state.domain, token)

				if isstring(oldToken) and oldToken ~= token then
					HTTP({
						method = "DELETE",
						url = SiteUrl(state.domain) .. "/api/devices/current",
						headers = {
							authorization = oldToken
						},
						failed = function(err) print("> /api/devices/current\nError: ", err) end
					})
				end

				BeatrunUI.Notify("#beatrun.coursesmenu.signin.done", NOTIFY_GENERIC, 4)
			else
				BeatrunUI.Notify("#beatrun.coursesmenu.signin.expired", NOTIFY_ERROR, 4)
				LogApiError("/api/link/poll", code, body, res)
			end

			RefreshProfile()
		end,
		failed = function(err) print("> /api/link/poll\nError: ", err) end
	})
end

local function StartLink()
	local domain = databaseDomain:GetString()

	HTTP({
		method = "POST",
		url = SiteUrl(domain) .. "/api/link/start",
		headers = {
			os = system.IsWindows() and "windows" or system.IsLinux() and "linux" or system.IsOSX() and "osx" or "",
			branch = BRANCH or ""
		},
		success = function(code, body)
			local res = util.JSONToTable(body or "")
			local data = res and res.data

			if code ~= 200 or not istable(data) or not isstring(data.poll) or not isstring(data.code) or not string.match(data.code, "^%w%w%w%w%-%w%w%w%w$") then
				BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
				LogApiError("/api/link/start", code, body, res)

				return
			end

			StopLink()

			linkState = {
				domain = domain,
				code = data.code,
				poll = data.poll,
				expires = SysTime() + (tonumber(data.expiresIn) or 600)
			}

			timer.Create("Beatrun_LinkPoll", math.max(tonumber(data.interval) or 5, 2), 0, PollLink)
			gui.OpenURL(LinkUrl(linkState))

			RefreshProfile()
		end,
		failed = function(err)
			BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
			print("> /api/link/start\nError: ", err)
		end
	})
end

local function SignOut()
	local domain = databaseDomain:GetString()
	local token = GetToken()

	SetToken(domain, nil)

	if token then
		HTTP({
			method = "DELETE",
			url = SiteUrl(domain) .. "/api/devices/current",
			headers = {
				authorization = token
			},
			failed = function(err) print("> /api/devices/current\nError: ", err) end
		})
	end

	RefreshProfile()
end

hook.Add("InitPostEntity", "Beatrun_LegacyKeyReminder", function()
	timer.Simple(10, function()
		local token = GetToken()
		if not token then return end

		http.Fetch(SiteUrl() .. "/api/key/validate", function(body, _, _, code)
			local res = code == 200 and util.JSONToTable(body or "")
			if not res or not res.legacy then return end

			BeatrunUI.Notify("#beatrun.coursesmenu.signin.legacy.short", NOTIFY_HINT, 10)
			print("[BR] " .. L("beatrun.coursesmenu.signin.legacy"))
		end, nil, {
			key = token
		})
	end)
end)

local function BuildProfileCard(body)
	local steamId = LocalPlayer():SteamID64()
	local pad = S(16)
	local avatarSize = S(84)
	local textH = draw.GetFontHeight("BeatrunUILarge") + draw.GetFontHeight("BeatrunUI") + draw.GetFontHeight("BeatrunUISmall") + S(30) + S(8)

	local card = vgui.Create("DPanel", body)
	card:Dock(TOP)
	card:SetTall(math.max(avatarSize, textH) + pad * 2)
	card:DockMargin(0, 0, 0, S(20))
	card:DockPadding(S(4) + pad, pad, pad, pad)
	card.Paint = function(self, w, h) PaintPanel(w, h, nil, true) end

	local avatarHolder = vgui.Create("DPanel", card)
	avatarHolder:SetWide(avatarSize)
	avatarHolder:Dock(LEFT)
	avatarHolder:DockMargin(0, 0, pad, 0)
	avatarHolder.Paint = nil

	local avatar = vgui.Create("AvatarImage", avatarHolder)
	avatar:SetSteamID(steamId, 184)
	avatar:SetSize(avatarSize, avatarSize)

	avatarHolder.PerformLayout = function(self, w, h) avatar:SetPos(0, math.floor((h - avatarSize) / 2)) end

	local rank = MakeLabel(card, "★ ...", "BeatrunUILarge")
	rank:Dock(TOP)

	local nameRow = MakeLabel(card, LocalPlayer():Nick(), "BeatrunUI")
	nameRow:Dock(TOP)

	local stats = MakeLabel(card, "#beatrun.coursesmenu.profilepage.loading", "BeatrunUISmall", CurrentTheme().text.muted)
	stats:Dock(TOP)

	local keyRow = vgui.Create("DPanel", card)
	keyRow:SetTall(S(30))
	keyRow:Dock(BOTTOM)
	keyRow.Paint = nil

	local signOutBtn = MakeButton(keyRow, "#beatrun.coursesmenu.profilepage.signout", "secondary")
	signOutBtn:Dock(LEFT)
	signOutBtn:DockMargin(0, 0, S(8), 0)
	signOutBtn.DoClick = function() OpenConfirmPopup("#beatrun.coursesmenu.profilepage.signout", "#beatrun.coursesmenu.profilepage.signout.confirm", SignOut, true) end

	local siteBtn = MakeButton(keyRow, "#beatrun.coursesmenu.profilepage.website", "secondary")
	siteBtn:Dock(LEFT)
	siteBtn.DoClick = function() gui.OpenURL(SiteUrl() .. "/user/" .. steamId) end

	http.Fetch(SiteUrl() .. "/api/users/profile/" .. steamId, function(statsBody, _, _, statsCode)
		if not IsValid(card) then return end

		local statsRes = util.JSONToTable(statsBody or "")
		local data = statsRes and statsRes.data
		local s = data and data.stats

		if statsCode ~= 200 or not s then
			LogApiError("/api/users/profile/" .. steamId, statsCode, statsBody, statsRes)

			rank:SetText("★ " .. L("beatrun.coursesmenu.profilepage.unranked"))
			stats:SetText("#beatrun.coursesmenu.profilepage.statsfailed")

			return
		end

		rank:SetText("★ " .. (s.rank and L("beatrun.coursesmenu.profilepage.rank"):format(s.rank) or L("beatrun.coursesmenu.profilepage.unranked")))
		nameRow:SetText((data.user and data.user.username or LocalPlayer():Nick()) .. " | " .. L("beatrun.coursesmenu.profilepage.points"):format(s.points or 0))
		stats:SetText(L("beatrun.coursesmenu.profilepage.stats.short"):format(s.worldRecords or 0, s.completed or 0, s.courses or 0, s.downloads or 0))
	end, function(err)
		if IsValid(stats) then stats:SetText("#beatrun.coursesmenu.profilepage.statsfailed") end
		print("> /api/users/profile\nError: ", err)
	end)
end

local function BuildProfileSignIn(body)
	local pad = S(20)
	local waiting = linkState and linkState.domain == databaseDomain:GetString() and linkState

	local card = vgui.Create("DPanel", body)
	card:Dock(TOP)
	card:DockPadding(S(4) + pad, pad, pad, pad)
	card.Paint = function(self, w, h) PaintPanel(w, h, nil, true) end

	local title = MakeLabel(card, "★ " .. string.upper(L("beatrun.coursesmenu.profilepage.signin")), "BeatrunUILarge")
	title:Dock(TOP)
	title:DockMargin(0, 0, 0, S(10))

	if waiting then
		local code = MakeLabel(card, waiting.code, "BeatrunUILarge")
		code:Dock(TOP)
		code:DockMargin(0, 0, 0, S(10))
	end

	local msg = MakeLabel(card, waiting and "#beatrun.coursesmenu.signin.waiting" or "#beatrun.coursesmenu.profilepage.message", "AEUIDefault", CurrentTheme().text.muted)
	msg:Dock(TOP)
	msg:SetWrap(true)
	msg:SetAutoStretchVertical(true)

	local buttons = vgui.Create("DPanel", card)
	buttons:SetTall(S(34))
	buttons:Dock(TOP)
	buttons:DockMargin(0, S(16), 0, 0)
	buttons.Paint = nil

	local function Button(text, style, onClick)
		local btn = MakeButton(buttons, text, style)
		btn:Dock(LEFT)
		btn:DockMargin(0, 0, S(8), 0)
		btn.DoClick = onClick

		return btn
	end

	if not waiting then
		Button("#beatrun.coursesmenu.profilepage.signin", "primary", StartLink)
	else
		Button("#beatrun.coursesmenu.signin.reopen", "primary", function() gui.OpenURL(LinkUrl(waiting)) end)

		Button("#beatrun.coursesmenu.profilepage.copylink", "secondary", function(self)
			SetClipboardText(LinkUrl(waiting))
			self:SetText("#beatrun.coursesmenu.copied")
			timer.Simple(2, function() if IsValid(self) then self:SetText("#beatrun.coursesmenu.profilepage.copylink") end end)
		end)

		Button("#beatrun.misc.cancel", "secondary", function()
			StopLink()
			RefreshProfile()
		end)
	end

	card.PerformLayout = function(self)
		self:SizeToChildren(false, true)
		self:SetTall(self:GetTall() + pad)
	end
end

function BuildProfilePage()
	if not IsValid(ProfilePanel) then return end

	ProfilePanel:Clear()

	local body = MakeBody(ProfilePanel)
	local domain = databaseDomain:GetString()
	local token = GetToken()

	if not token then return BuildProfileSignIn(body) end

	local loading = MakeMessage(body, "#beatrun.coursesmenu.loading")
	local headers = {
		key = token
	}

	http.Fetch(SiteUrl(domain) .. "/api/key/validate", function(validateBody, _, _, code)
		if not IsValid(body) then return end

		loading:Remove()

		local res = util.JSONToTable(validateBody or "")
		if code ~= 200 or not res or res.code and res.code ~= 200 then
			LogApiError("/api/key/validate", code, validateBody, res)
			MakeMessage(body, "#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t)
			return
		end

		if not res.data then
			if tokens[string.lower(domain)] == token then SetToken(domain, nil) end

			return BuildProfileSignIn(body)
		end

		BuildProfileCard(body)

		if res.legacy then
			local warning = MakeMessage(body, "#beatrun.coursesmenu.signin.legacy", CurrentTheme().buttons.danger.t)
			warning:DockMargin(0, 0, 0, S(6))

			if linkState and linkState.domain == domain then
				BuildProfileSignIn(body)
			else
				local resign = MakeButton(body, "#beatrun.coursesmenu.signin.again", "primary")
				resign:Dock(TOP)
				resign:DockMargin(0, 0, 0, S(14))
				resign.DoClick = StartLink
			end
		end

		if istable(res.ban) then
			local banned = MakeMessage(body, L("beatrun.coursesmenu.banned.text"):format(tostring(res.ban.reason or "?")), CurrentTheme().buttons.danger.t)
			banned:DockMargin(0, 0, 0, S(6))

			local openSite = MakeButton(body, "#beatrun.coursesmenu.banned.opensite", "primary")
			openSite:Dock(TOP)
			openSite:DockMargin(0, 0, 0, S(14))
			openSite.DoClick = OpenDatabaseSite
		end

		MakeTitle(body, "#beatrun.coursesmenu.profilepage.mycourses")

		local scroll = MakeScroll(body)

		MakeMessage(scroll, "#beatrun.coursesmenu.loading")

		local steamId = LocalPlayer():SteamID64()

		http.Fetch(SiteUrl() .. "/api/courses/search?limit=100&author=" .. steamId, function(listBody, _, _, listCode)
			if not IsValid(scroll) then return end

			local listRes = util.JSONToTable(listBody or "")
			local items = listRes and listRes.data and listRes.data.items

			if listCode ~= 200 or not items then
				LogApiError("/api/courses/search", listCode, listBody, listRes)

				scroll:Clear()

				MakeMessage(scroll, "#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t)

				return
			end

			local myCourses = {}
			for _, course in ipairs(items) do
				myCourses[#myCourses + 1] = ToMenuCourse(course)
			end

			BuildProfileCourses(scroll, myCourses)
		end, function(err) print("> /api/courses/search\nError: ", err) end)
	end, function(err)
		if IsValid(loading) then loading:SetText("#beatrun.coursesmenu.notification.openconsole") end
		print("> /api/key/validate\nError: ", err)
	end, headers)
end

cvars.AddChangeCallback("Beatrun_Domain", function()
	onlineState.status = "idle"
	onlineState.items = nil
end, "BeatrunOnlineCourses")

function BuildSettingsPage()
	if not IsValid(SettingsPanel) then return end

	SettingsPanel:Clear()

	UI.BuildSettings(SettingsPanel)
end

local function BuildOnlineChrome(panel)
	local bar = MakeToolbar(panel)

	local mapBtn = MakeButton(bar, "", "secondary")
	mapBtn:Dock(LEFT)
	mapBtn:DockMargin(0, 0, S(8), 0)

	surface.SetFont("BeatrunUISmall")

	local w1 = surface.GetTextSize(L("beatrun.coursesmenu.onlinepage.currentmap"))
	local w2 = surface.GetTextSize(L("beatrun.coursesmenu.onlinepage.notcurrentmap"))

	mapBtn:SetWide(math.max(w1, w2) + S(32))

	local function updateMapBtn()
		mapBtn:SetText(isCurrentMapOnly and "#beatrun.coursesmenu.onlinepage.currentmap" or "#beatrun.coursesmenu.onlinepage.notcurrentmap")
	end

	updateMapBtn()

	mapBtn.DoClick = function()
		isCurrentMapOnly = not isCurrentMapOnly
		updateMapBtn()
		SetOnlinePage(1)
	end

	local search = MakeTextEntry(bar, "#beatrun.coursesmenu.onlinepage.search.placeholder")
	search:Dock(FILL)
	search:SetText(onlineState.query)
	search:SetUpdateOnType(true)

	local searchTimer = "Beatrun_CourseSearchDebounce"

	function search:OnValueChange(text)
		timer.Create(searchTimer, SEARCH_DELAY, 1, function()
			local query = string.Trim(text or "")
			if query == onlineState.query then return end

			onlineState.query = query

			SetOnlinePage(1)
		end)
	end

	OnlinePager = vgui.Create("DPanel", panel)
	OnlinePager:SetTall(S(54))
	OnlinePager:Dock(BOTTOM)
	OnlinePager:DockPadding(S(20), S(10), S(20), S(10))
	OnlinePager.Paint = function(self, w, h)
		local theme = CurrentTheme()
		surface.SetDrawColor(theme.border)
		surface.DrawLine(0, 0, w, 0)
	end

	local prevBtn = MakeButton(OnlinePager, "#beatrun.coursesmenu.onlinepage.prev", "secondary")
	prevBtn:Dock(LEFT)
	prevBtn.DoClick = function() SetOnlinePage(onlineState.page - 1) end

	local nextBtn = MakeButton(OnlinePager, "#beatrun.coursesmenu.onlinepage.next", "secondary")
	nextBtn:Dock(RIGHT)
	nextBtn.DoClick = function() SetOnlinePage(onlineState.page + 1) end

	local pageLabel = MakeLabel(OnlinePager, "", "BeatrunUISmall", CurrentTheme().text.muted)
	pageLabel:Dock(FILL)
	pageLabel:SetContentAlignment(5)

	function OnlinePager:Update()
		local loading = onlineState.status == "loading"

		pageLabel:SetText(loading and L("beatrun.coursesmenu.loading") or L("beatrun.coursesmenu.onlinepage.page"):format(onlineState.page, onlineState.pages, onlineState.total))
		prevBtn:SetEnabled(not loading and onlineState.page > 1)
		nextBtn:SetEnabled(not loading and onlineState.page < onlineState.pages)
	end

	List = MakeScroll(panel)
	List:DockMargin(S(20), S(16), S(10), 0)
end

-- Returns the function that shows the selected list again
local function BuildCoursesChrome(panel)
	local sidebar = UI.MakeSidebar(panel)
	local lists, current = {}, nil

	local content = vgui.Create("DPanel", panel)
	content:Dock(FILL)
	content.Paint = nil

	local function Select(key)
		current = key

		for other, list in pairs(lists) do list.panel:SetVisible(other == key) end

		lists[key].builder()
	end

	local function AddList(key, label, builder)
		local listPanel = vgui.Create("DPanel", content)
		listPanel:Dock(FILL)
		listPanel:SetPaintBackground(false)
		listPanel:SetVisible(false)

		lists[key] = { panel = listPanel, builder = builder }

		sidebar:AddButton(label, function() Select(key) end, function() return current == key end)

		return listPanel
	end

	sidebar:AddGroup("#beatrun.toolsmenu.courses.name")

	LocalPanel = AddList("local", "#beatrun.coursesmenu.localpage", BuildLocalPage)
	AutosavePanel = AddList("autosaves", "#beatrun.coursesmenu.localpage.autosaves", BuildAutosavePage)
	BrowsePanel = AddList("online", "#beatrun.coursesmenu.onlinepage", BuildOnlinePage)
	CodePanel = AddList("code", "#beatrun.coursesmenu.codepage", BuildCodePage)

	BuildOnlineChrome(BrowsePanel)

	local isSuperAdmin = LocalPlayer():IsSuperAdmin()

	sidebar:AddGroup("#beatrun.coursesmenu.now")

	PracticePanel = AddList("practice", "#beatrun.coursesmenu.practice", BuildPracticePage)

	sidebar:AddButton("#beatrun.coursesmenu.localpage.buildmode", function()
		LocalPlayer():ConCommand("beatrun_buildmode")
		if IsValid(Frame) then Frame:Close() end
	end):SetEnabled(isSuperAdmin or LocalPlayer():GetNW2Bool("BRCanBuild"))

	sidebar:AddButton("#beatrun.coursesmenu.localpage.savecourse", function() OpenCourseSaveMenu() end)

	sidebar:AddButton("#beatrun.coursesmenu.localpage.freeplay", function()
		if CourseGhost:GetBool() then StopGhostRecording(false, false) end
		net.Start("Course_Stop")
		net.SendToServer()
	end):SetEnabled(isSuperAdmin)

	-- An empty list is useless, so new players start with the database
	current = #file.Find(CoursesPath() .. "*.txt", "DATA") > 0 and "local" or "online"

	return function() Select(current) end
end

local function OpenMenu(startPage)
	if IsValid(Frame) then Frame:Remove() end

	local headerH = S(36)

	Frame = vgui.Create("DFrame")
	Frame:SetTitle("")
	Frame:SetSize(math.min(ScrW() * 0.9, S(1600)), math.min(ScrH() * 0.9, S(960)))
	Frame:Center()
	Frame:DockPadding(1, headerH, 1, 1)
	Frame:ShowCloseButton(false)
	Frame:MakePopup()
	Frame.Paint = function(self, w, h)
		local theme = CurrentTheme()
		local radius = S(theme.radius)

		PaintWindowBackground(self, w, h)
		draw.RoundedBoxEx(radius, 0, 0, w, headerH, theme.header, true, true, false, false)

		if theme.outline then
			surface.SetDrawColor(theme.border)
			surface.DrawOutlinedRect(0, 0, w, h, 1)
		end

		draw.SimpleText("★ BEATRUN", "BeatrunUI", S(14), headerH / 2, theme.text.primary, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

		local ply = LocalPlayer()

		if IsValid(ply) and ply.GetLevel then
			local right = w - headerH - S(14)
			local barW = S(120)
			draw.SimpleText(L("beatrun.hud.lvl"):format(ply:GetLevel()) .. " | " .. ply:Nick(), "BeatrunUISmall", right - barW - S(12), headerH / 2, theme.text.primary, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			surface.SetDrawColor(theme.panels.secondary)
			surface.DrawRect(right - barW, headerH / 2 - S(2), barW, S(4))
			surface.SetDrawColor(theme.text.primary)
			surface.DrawRect(right - barW, headerH / 2 - S(2), barW * math.Clamp(ply:GetLevelRatio(), 0, 1), S(4))
		end
	end

	local close = MakeButton(Frame, "X", "close")
	close:SetSize(headerH, headerH)
	close:SetPos(Frame:GetWide() - headerH, 0)
	close.DoClick = function() if IsValid(Frame) then Frame:Close() end end

	local tabBar = vgui.Create("DPanel", Frame)
	tabBar:SetTall(S(40))
	tabBar:Dock(TOP)
	tabBar:DockPadding(S(12), 0, S(12), 0)
	tabBar.Paint = function(self, w, h)
		local theme = CurrentTheme()
		surface.SetDrawColor(theme.border)
		surface.DrawLine(0, h - 1, w, h - 1)
	end

	local content = vgui.Create("DPanel", Frame)
	content:Dock(FILL)
	content.Paint = nil

	local pages = {}
	local activePage

	local function SelectPage(key)
		local page = pages[key] or pages.courses
		activePage = page
		for _, p in pairs(pages) do
			p.panel:SetVisible(p == page)
		end

		page.builder()
	end

	local function AddPage(key, label, builder)
		local panel = vgui.Create("DPanel", content)
		panel:Dock(FILL)
		panel:SetPaintBackground(false)
		panel:SetVisible(false)

		local tab = vgui.Create("DButton", tabBar)
		tab:SetText(string.upper(L(label)))
		tab:SetFont("BeatrunUISmall")
		tab:SetCursor("hand")
		tab:Dock(LEFT)
		tab:SizeToContentsX(S(28))

		local page = {
			panel = panel,
			builder = builder
		}

		tab.Paint = function(self, w, h)
			local theme = CurrentTheme()
			local active = activePage == page

			self:SetTextColor(active and theme.text.primary or self:IsHovered() and theme.accent or theme.text.muted)

			if active then
				surface.SetDrawColor(theme.accent)
				surface.DrawRect(0, h - S(3), w, S(3))
			end
		end

		tab.DoClick = function() if activePage ~= page then SelectPage(key) end end
		pages[key] = page

		return panel
	end

	local coursesPanel = AddPage("courses", "#beatrun.toolsmenu.courses.name")
	pages.courses.builder = BuildCoursesChrome(coursesPanel)

	local gamemodesPanel = AddPage("gamemodes", "#beatrun.toolsmenu.gamemodes.name")
	pages.gamemodes.builder = function() UI.BuildGamemodes(gamemodesPanel, function() if IsValid(Frame) then Frame:Close() end end) end

	ProfilePanel = AddPage("profile", "#beatrun.coursesmenu.profilepage", BuildProfilePage)
	SettingsPanel = AddPage("settings", "#beatrun.coursesmenu.settings", BuildSettingsPage)
	timer.Simple(0, function() if IsValid(Frame) then SelectPage(startPage or "courses") end end)
end

BeatrunUI.OpenCourseSave = OpenCourseSaveMenu
BeatrunUI.OpenMenu = OpenMenu

function OpenDBMenu()
	OpenMenu()
end

concommand.Add("beatrun_coursesmenu", OpenDBMenu)
