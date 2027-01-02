BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local MakeButton, MakeLabel = UI.MakeButton, UI.MakeLabel
local MakeTextEntry = UI.MakeTextEntry

local currentMap = game.GetMap()
local Browser, OnlinePager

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

local browserState = {}

local function FetchOnlinePage()
	onlineState.request = onlineState.request + 1
	onlineState.status = "loading"

	local request = onlineState.request
	local params = { "limit=" .. ONLINE_PAGE_SIZE, "page=" .. onlineState.page, "sort=newest" }

	-- The search also looks for codes, and the map of a course found by its code doesn't matter
	local isCode = string.match(onlineState.query, "^%w+%-[%w%-]*%w$")

	if isCurrentMapOnly and not isCode then params[#params + 1] = "map=" .. Courses.UrlEncode(currentMap) end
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

local function ShowOnlineCourse(details, v, isOwn, isLoading)
	local isOtherMap = v.mapName ~= currentMap
	local isAdmin = LocalPlayer():IsSuperAdmin()
	local unknown = isLoading and "..." or "-"

	local function Start(edit)
		if not isOtherMap then return Courses.StartOnlineCourse(v, edit) end

		Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() Courses.StartOnlineCourse(v, edit) end)
	end

	local rows = { { "record", v.bestTime and Courses.FormatTime(v.bestTime) or unknown } }

	Courses.AddLocalTime(rows, v.crc, v.authorTime)

	if v.authorTime then table.insert(rows, { "authortime", Courses.FormatTime(v.authorTime) }) end

	table.insert(rows, { "checkpoints", tostring(v.checkpoints or unknown) })

	if v.speedLimit and v.speedLimit > 0 then table.insert(rows, { "speed", tostring(v.speedLimit) }) end

	table.insert(rows, { "players", isLoading and unknown or tostring(v.players) })
	table.insert(rows, { "downloads", tostring(v.downloadCount) })
	table.insert(rows, { "code", v.code, function(link) Courses.CopyCode(link, v.code) end })
	table.insert(rows, { "map", v.mapName, v.workshopId and function() gui.OpenURL("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. v.workshopId) end })

	if not isOwn then
		table.insert(rows, { "author", v.uploadedBy.username or "?", v.uploadedBy.steamId and function() gui.OpenURL("https://steamcommunity.com/profiles/" .. v.uploadedBy.steamId) end })
	end

	table.insert(rows, { "uploaded", v.uploadedAt })
	table.insert(rows, { "version", tostring(v.revision) })

	local buttons = {}

	if isOwn then
		table.insert(buttons, { text = "#beatrun.coursesmenu.edit", style = "secondary", enabled = isAdmin, onClick = function() Start(true) end })
	else
		table.insert(buttons, { text = Courses.IsCourseDownloaded(v) and "#beatrun.coursesmenu.onlinepage.overwrite" or "#beatrun.coursesmenu.onlinepage.download", style = "secondary", onClick = function() Courses.DownloadOnlineCourse(v) end })
	end

	table.insert(buttons, { text = "#beatrun.coursesmenu.codepage.website", style = "secondary", onClick = function() gui.OpenURL(Courses.SiteUrl() .. "/course/" .. v.code) end })

	Courses.ShowDetails(details, {
		course = v,
		name = v.name or v.code,
		id = v.crc,
		authortime = v.authorTime,
		warning = isOtherMap and L("beatrun.coursesmenu.codepage.wrongmap"):format(v.mapName, currentMap) or nil,
		start = { enabled = isAdmin, onClick = function() Start() end },
		buttons = buttons,
		rows = rows
	})
end

function Courses.MakeOnlineItem(v, isOwn)
	return {
		id = v.code,
		name = v.name or v.code,
		note = v.mapName ~= currentMap and v.mapName or not isOwn and v.uploadedBy.username or nil,
		medalid = v.crc,
		authortime = v.authorTime,
		build = function(details)
			-- A cached answer comes right away
			local done = false

			Courses.FetchInfo(v.code, function(full)
				done = true

				if IsValid(details) and details.shown == v.code then ShowOnlineCourse(details, full or v, isOwn) end
			end)

			if not done then ShowOnlineCourse(details, v, isOwn, true) end
		end
	}
end

function Courses.BuildOnlinePage()
	if not IsValid(Courses.BrowsePanel) or not Browser then return end

	if onlineState.status == "idle" or onlineState.status == "done" and CurTime() - (onlineState.at or 0) > Courses.CACHE_LIFETIME then return FetchOnlinePage() end
	if IsValid(OnlinePager) then OnlinePager:Update() end

	if onlineState.status == "loading" and not onlineState.items then return Browser:SetMessage("#beatrun.coursesmenu.loading") end
	if onlineState.status == "error" then return Browser:SetMessage("#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t) end
	if not onlineState.items or #onlineState.items == 0 then return Browser:SetMessage("#beatrun.coursesmenu.onlinepage.empty") end

	local items = {}

	for _, v in ipairs(onlineState.items) do table.insert(items, Courses.MakeOnlineItem(v)) end

	Browser:SetItems(items)
end

cvars.AddChangeCallback("Beatrun_Domain", function()
	onlineState.status = "idle"
	onlineState.items = nil
end, "BeatrunOnlineCourses")

local function BuildOnlineHeader(panel)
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
end

function Courses.BuildOnlineChrome(panel) Browser = Courses.MakeBrowser(panel, browserState, BuildOnlineHeader) end
