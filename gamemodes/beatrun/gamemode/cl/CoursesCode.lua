BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local PaintPanel = UI.PaintPanel
local MakeButton, MakeLabel = UI.MakeButton, UI.MakeLabel
local MakeTextEntry = UI.MakeTextEntry

local currentMap = game.GetMap()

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
		return Courses.BuildCodePage()
	end

	if codeLookup.code == code and (codeLookup.status == "loading" or codeLookup.status == "found") then return end

	local cached = codeLookup.cache[code]
	if cached and CurTime() - cached.at < Courses.CACHE_LIFETIME then
		codeLookup.code = code
		codeLookup.course = cached.course
		codeLookup.status = "found"

		return Courses.BuildCodePage()
	end

	if (codeLookup.lastRequest[code] or 0) + CODE_RETRY_DELAY > CurTime() then return end

	codeLookup.lastRequest[code] = CurTime()
	codeLookup.code = code
	codeLookup.course = nil
	codeLookup.status = "loading"

	Courses.BuildCodePage()

	http.Fetch(Courses.SiteUrl() .. "/api/courses/info/" .. code, function(body, _, _, status)
		if codeLookup.code ~= code then return end

		local res = util.JSONToTable(body or "")

		if status == 404 then
			codeLookup.status = "notfound"
		elseif status ~= 200 or not res or not res.data then
			codeLookup.status = "error"

			Courses.LogApiError("/api/courses/info/" .. code, status, body, res)
		else
			local course = Courses.ToMenuCourse(res.data)
			codeLookup.course = course
			codeLookup.status = "found"
			codeLookup.cache[code] = {
				course = course,
				at = CurTime()
			}

			Courses.CacheMapPreview(course)
		end

		Courses.BuildCodePage()
	end, function(err)
		if codeLookup.code ~= code then return end

		codeLookup.status = "error"

		print("> /api/courses/info/" .. code .. "\nError: ", err)

		Courses.BuildCodePage()
	end)
end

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
		Courses.DrawCoursePreview(v, S(4) + pad, pad, previewW, h - pad * 2)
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
			Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() Courses.StartOnlineCourse(v) end)
			return
		end

		Courses.StartOnlineCourse(v)
	end

	local downloadBtn = MakeButton(buttons, "#beatrun.coursesmenu.onlinepage.download", "secondary")
	downloadBtn:Dock(LEFT)
	downloadBtn:DockMargin(0, 0, S(8), 0)
	downloadBtn.DoClick = function() Courses.DownloadOnlineCourse(v) end
	downloadBtn.Think = function(self)
		if (self.checkedAt or 0) > CurTime() then return end
		self.checkedAt = CurTime() + 1
		self:SetText(Courses.IsCourseDownloaded(v) and "#beatrun.coursesmenu.onlinepage.overwrite" or "#beatrun.coursesmenu.onlinepage.download")
	end

	local siteBtn = MakeButton(buttons, "#beatrun.coursesmenu.codepage.website", "secondary")
	siteBtn:Dock(LEFT)
	siteBtn.DoClick = function() gui.OpenURL(Courses.SiteUrl() .. "/course/" .. v.code) end

	local name = MakeLabel(card, v.name or v.code, "BeatrunUILarge")
	name:Dock(TOP)

	local codeRow = vgui.Create("DPanel", card)
	codeRow:SetTall(draw.GetFontHeight("BeatrunUI"))
	codeRow:Dock(TOP)
	codeRow.Paint = nil

	Courses.CopyCodeLink(codeRow, v.code):Dock(LEFT)

	local mapLink = Courses.MakeLink(codeRow, "  |  " .. v.mapName, "BeatrunUI", v.workshopId and function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId) end)
	mapLink:Dock(LEFT)

	local author = Courses.MakeLink(card, L("beatrun.coursesmenu.codepage.author"):format(v.uploadedBy.username or "?") .. "  |  " .. L("beatrun.coursesmenu.uploadedat"):format(v.uploadedAt) .. "  |  " .. L("beatrun.coursesmenu.version"):format(v.revision), "BeatrunUISmall", v.uploadedBy.steamId and function() gui.OpenURL("https://steamcommunity.com/profiles/" .. v.uploadedBy.steamId) end)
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

function Courses.BuildCodePage()
	if not IsValid(Courses.CodePanel) then return end

	Courses.CodePanel:Clear()

	local bar = Courses.MakeToolbar(Courses.CodePanel)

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

	local body = Courses.MakeBody(Courses.CodePanel)
	local status = codeLookup.status
	local danger = CurrentTheme().buttons.danger.t

	if status == "idle" then
		Courses.MakeMessage(body, "#beatrun.coursesmenu.codepage.hint")
		entry:RequestFocus()
	elseif status == "invalid" then
		Courses.MakeMessage(body, "#beatrun.coursesmenu.codepage.invalid", danger)
		entry:RequestFocus()
	elseif status == "loading" then
		Courses.MakeMessage(body, "#beatrun.coursesmenu.codepage.loading")
	elseif status == "notfound" then
		Courses.MakeMessage(body, L("beatrun.coursesmenu.codepage.notfound"):format(codeLookup.code), danger)
		entry:RequestFocus()
	elseif status == "error" then
		Courses.MakeMessage(body, "#beatrun.coursesmenu.codepage.error", danger)
	elseif status == "found" and codeLookup.course then
		BuildCodeCourseCard(body, codeLookup.course)
	end
end
