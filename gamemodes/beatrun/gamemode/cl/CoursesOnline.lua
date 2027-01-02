BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local MakeButton, MakeLabel = UI.MakeButton, UI.MakeLabel
local MakeTextEntry, MakeScroll = UI.MakeTextEntry, UI.MakeScroll

local currentMap = game.GetMap()
local List, OnlinePager

local isCurrentMapOnly = true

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

	if isCurrentMapOnly then params[#params + 1] = "map=" .. Courses.UrlEncode(currentMap) end
	if onlineState.query ~= "" then params[#params + 1] = "q=" .. Courses.UrlEncode(onlineState.query) end

	Courses.BuildOnlinePage()

	http.Fetch(Courses.SiteUrl() .. "/api/courses/search?" .. table.concat(params, "&"), function(body, _, _, code)
		if request ~= onlineState.request then return end

		local res = util.JSONToTable(body or "")
		local data = res and res.data

		if code ~= 200 or not data or not data.items then
			Courses.LogApiError("/api/courses/search", code, body, res)
			onlineState.status = "error"
			return Courses.BuildOnlinePage()
		end

		local items = {}
		for _, course in ipairs(data.items) do
			items[#items + 1] = Courses.ToMenuCourse(course)
		end

		onlineState.items = items
		onlineState.at = CurTime()
		onlineState.total = data.total or #items
		onlineState.pages = math.max(1, data.pages or 1)
		onlineState.status = "done"

		Courses.BuildOnlinePage()
	end, function(err)
		if request ~= onlineState.request then return end

		onlineState.status = "error"

		print("> /api/courses/search\nError: ", err)

		Courses.BuildOnlinePage()
	end)
end

local function SetOnlinePage(page)
	onlineState.page = math.Clamp(page, 1, onlineState.pages)
	FetchOnlinePage()
end

local function BuildOnlineEntry(v)
	local isOtherMap = v.mapName ~= currentMap
	local previewW, _previewH = S(178), S(100)

	local row = Courses.MakeRow(List, 120)
	row:DockPadding(S(10) + previewW + S(14), S(10), S(12), S(10))

	local rowPaint = row.Paint

	row.Paint = function(self, w, h)
		rowPaint(self, w, h)
		Courses.DrawCoursePreview(v, S(10), S(10), previewW, h - S(20))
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

	local authorLink = Courses.MakeLink(authorRow, v.uploadedBy.username or "?", "BeatrunUISmall", v.uploadedBy.steamId and function() gui.OpenURL("https://steamcommunity.com/profiles/" .. v.uploadedBy.steamId) end, CurrentTheme().text.primary)
	authorLink:Dock(FILL)

	local downloadBtn = MakeButton(side, "#beatrun.coursesmenu.onlinepage.download", "secondary")
	downloadBtn:Dock(BOTTOM)
	downloadBtn:DockMargin(0, S(6), 0, 0)
	downloadBtn.DoClick = function() Courses.DownloadOnlineCourse(v) end

	if Courses.IsCourseDownloaded(v) then downloadBtn:SetText("#beatrun.coursesmenu.onlinepage.overwrite") end

	local startBtn = MakeButton(side, "#beatrun.coursesmenu.onlinepage.start", "primary")
	startBtn:Dock(BOTTOM)
	startBtn.DoClick = function()
		if isOtherMap then
			Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() Courses.StartOnlineCourse(v) end)
			return
		end

		Courses.StartOnlineCourse(v)
	end

	local name = MakeLabel(row, v.name, "BeatrunUILarge")
	name:Dock(TOP)
	Courses.AddMedal(name, v.crc, v.authorTime)

	local codeRow = vgui.Create("DPanel", row)
	codeRow:SetTall(draw.GetFontHeight("BeatrunUI"))
	codeRow:Dock(TOP)
	codeRow.Paint = nil

	Courses.CopyCodeLink(codeRow, v.code):Dock(LEFT)

	local mapLink = Courses.MakeLink(codeRow, "  |  " .. v.mapName, "BeatrunUI", v.workshopId and function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId) end)
	mapLink:Dock(LEFT)

	local info = MakeLabel(row, L("beatrun.coursesmenu.uploadedat"):format(v.uploadedAt) .. "  |  " .. L("beatrun.coursesmenu.version"):format(v.revision) .. "  |  " .. L("beatrun.coursesmenu.downloads"):format(v.downloadCount), "BeatrunUISmall", CurrentTheme().text.muted)
	info:Dock(BOTTOM)
end

function Courses.BuildOnlinePage()
	if not IsValid(List) then return end

	List:Clear()

	if onlineState.status == "idle" or onlineState.status == "done" and CurTime() - (onlineState.at or 0) > Courses.CACHE_LIFETIME then return FetchOnlinePage() end
	if IsValid(OnlinePager) then OnlinePager:Update() end

	if onlineState.status == "loading" and not onlineState.items then
		Courses.MakeMessage(List, "#beatrun.coursesmenu.loading")

		return
	end

	if onlineState.status == "error" then
		Courses.MakeMessage(List, "#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t)

		return
	end

	if not onlineState.items or #onlineState.items == 0 then
		Courses.MakeMessage(List, "#beatrun.coursesmenu.onlinepage.empty")

		return
	end

	for _, v in ipairs(onlineState.items) do
		BuildOnlineEntry(v)
	end
end

cvars.AddChangeCallback("Beatrun_Domain", function()
	onlineState.status = "idle"
	onlineState.items = nil
end, "BeatrunOnlineCourses")

function Courses.BuildOnlineChrome(panel)
	local bar = Courses.MakeToolbar(panel)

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
