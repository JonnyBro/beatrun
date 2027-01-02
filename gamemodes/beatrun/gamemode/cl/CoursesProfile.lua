BeatrunCourses = BeatrunCourses or {}

local Courses = BeatrunCourses
local UI = BeatrunUI
local S, L = UI.S, UI.L
local PaintPanel = UI.PaintPanel
local MakeButton, MakeLabel, MakeTitle = UI.MakeButton, UI.MakeLabel, UI.MakeTitle
local MakeScroll = UI.MakeScroll

local currentMap = game.GetMap()

local function BuildProfileCourses(scroll, myCourses)
	if not IsValid(scroll) then return end

	scroll:Clear()

	if #myCourses == 0 then
		Courses.MakeMessage(scroll, "#beatrun.coursesmenu.profilepage.nouploadedcourses")

		return
	end

	for _, v in ipairs(myCourses) do
		local isOtherMap = v.mapName ~= currentMap
		local row = Courses.MakeRow(scroll, 64)

		local function Start(edit)
			if not isOtherMap then return Courses.StartOnlineCourse(v, edit) end

			Courses.OpenConfirmPopup("#beatrun.coursesmenu.onlinepage.start", "#beatrun.coursesmenu.codepage.wrongmap.confirm", function() Courses.StartOnlineCourse(v, edit) end)
		end

		Courses.MakeRowButton(row, "#beatrun.coursesmenu.start", "primary", function() Start() end)
		Courses.MakeRowButton(row, "#beatrun.coursesmenu.edit", "secondary", function() Start(true) end):SetEnabled(LocalPlayer():IsSuperAdmin())

		local name = MakeLabel(row, v.name, "BeatrunUI")
		name:Dock(TOP)
		Courses.AddMedal(name, v.crc, v.authorTime)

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
	return Courses.SiteUrl(state.domain) .. "/link?code=" .. state.code
end

local function RefreshProfile()
	if IsValid(Courses.ProfilePanel) then Courses.BuildProfilePage() end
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
		url = Courses.SiteUrl(state.domain) .. "/api/link/poll",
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
				local oldToken = Courses.GetToken(state.domain)

				Courses.SetToken(state.domain, token)

				if isstring(oldToken) and oldToken ~= token then
					HTTP({
						method = "DELETE",
						url = Courses.SiteUrl(state.domain) .. "/api/devices/current",
						headers = {
							authorization = oldToken
						},
						failed = function(err) print("> /api/devices/current\nError: ", err) end
					})
				end

				BeatrunUI.Notify("#beatrun.coursesmenu.signin.done", NOTIFY_GENERIC, 4)
			else
				BeatrunUI.Notify("#beatrun.coursesmenu.signin.expired", NOTIFY_ERROR, 4)
				Courses.LogApiError("/api/link/poll", code, body, res)
			end

			RefreshProfile()
		end,
		failed = function(err) print("> /api/link/poll\nError: ", err) end
	})
end

local function StartLink()
	local domain = Courses.GetDomain()

	HTTP({
		method = "POST",
		url = Courses.SiteUrl(domain) .. "/api/link/start",
		headers = {
			os = system.IsWindows() and "windows" or system.IsLinux() and "linux" or system.IsOSX() and "osx" or "",
			branch = BRANCH or ""
		},
		success = function(code, body)
			local res = util.JSONToTable(body or "")
			local data = res and res.data

			if code ~= 200 or not istable(data) or not isstring(data.poll) or not isstring(data.code) or not string.match(data.code, "^%w%w%w%w%-%w%w%w%w$") then
				BeatrunUI.Notify("#beatrun.coursesmenu.notification.fetch.failed", NOTIFY_ERROR, 4)
				Courses.LogApiError("/api/link/start", code, body, res)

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
	local domain = Courses.GetDomain()
	local token = Courses.GetToken()

	Courses.SetToken(domain, nil)

	if token then
		HTTP({
			method = "DELETE",
			url = Courses.SiteUrl(domain) .. "/api/devices/current",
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
		local token = Courses.GetToken()
		if not token then return end

		http.Fetch(Courses.SiteUrl() .. "/api/key/validate", function(body, _, _, code)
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
	signOutBtn.DoClick = function() Courses.OpenConfirmPopup("#beatrun.coursesmenu.profilepage.signout", "#beatrun.coursesmenu.profilepage.signout.confirm", SignOut, true) end

	local siteBtn = MakeButton(keyRow, "#beatrun.coursesmenu.profilepage.website", "secondary")
	siteBtn:Dock(LEFT)
	siteBtn.DoClick = function() gui.OpenURL(Courses.SiteUrl() .. "/user/" .. steamId) end

	http.Fetch(Courses.SiteUrl() .. "/api/users/profile/" .. steamId, function(statsBody, _, _, statsCode)
		if not IsValid(card) then return end

		local statsRes = util.JSONToTable(statsBody or "")
		local data = statsRes and statsRes.data
		local s = data and data.stats

		if statsCode ~= 200 or not s then
			Courses.LogApiError("/api/users/profile/" .. steamId, statsCode, statsBody, statsRes)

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
	local waiting = linkState and linkState.domain == Courses.GetDomain() and linkState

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

function Courses.BuildProfilePage()
	if not IsValid(Courses.ProfilePanel) then return end

	Courses.ProfilePanel:Clear()

	local body = Courses.MakeBody(Courses.ProfilePanel)
	local domain = Courses.GetDomain()
	local token = Courses.GetToken()

	if not token then return BuildProfileSignIn(body) end

	local loading = Courses.MakeMessage(body, "#beatrun.coursesmenu.loading")
	local headers = {
		key = token
	}

	http.Fetch(Courses.SiteUrl(domain) .. "/api/key/validate", function(validateBody, _, _, code)
		if not IsValid(body) then return end

		loading:Remove()

		local res = util.JSONToTable(validateBody or "")
		if code ~= 200 or not res or res.code and res.code ~= 200 then
			Courses.LogApiError("/api/key/validate", code, validateBody, res)
			Courses.MakeMessage(body, "#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t)
			return
		end

		if not res.data then
			if Courses.GetToken(domain) == token then Courses.SetToken(domain, nil) end

			return BuildProfileSignIn(body)
		end

		BuildProfileCard(body)

		if res.legacy then
			local warning = Courses.MakeMessage(body, "#beatrun.coursesmenu.signin.legacy", CurrentTheme().buttons.danger.t)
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
			local banned = Courses.MakeMessage(body, L("beatrun.coursesmenu.banned.text"):format(tostring(res.ban.reason or "?")), CurrentTheme().buttons.danger.t)
			banned:DockMargin(0, 0, 0, S(6))

			local openSite = MakeButton(body, "#beatrun.coursesmenu.banned.opensite", "primary")
			openSite:Dock(TOP)
			openSite:DockMargin(0, 0, 0, S(14))
			openSite.DoClick = Courses.OpenDatabaseSite
		end

		MakeTitle(body, "#beatrun.coursesmenu.profilepage.mycourses")

		local scroll = MakeScroll(body)

		Courses.MakeMessage(scroll, "#beatrun.coursesmenu.loading")

		local steamId = LocalPlayer():SteamID64()

		http.Fetch(Courses.SiteUrl() .. "/api/courses/search?limit=100&author=" .. steamId, function(listBody, _, _, listCode)
			if not IsValid(scroll) then return end

			local listRes = util.JSONToTable(listBody or "")
			local items = listRes and listRes.data and listRes.data.items

			if listCode ~= 200 or not items then
				Courses.LogApiError("/api/courses/search", listCode, listBody, listRes)

				scroll:Clear()

				Courses.MakeMessage(scroll, "#beatrun.coursesmenu.notification.fetch.failed", CurrentTheme().buttons.danger.t)

				return
			end

			local myCourses = {}
			for _, course in ipairs(items) do
				myCourses[#myCourses + 1] = Courses.ToMenuCourse(course)
			end

			BuildProfileCourses(scroll, myCourses)
		end, function(err) print("> /api/courses/search\nError: ", err) end)
	end, function(err)
		if IsValid(loading) then loading:SetText("#beatrun.coursesmenu.notification.openconsole") end
		print("> /api/key/validate\nError: ", err)
	end, headers)
end
