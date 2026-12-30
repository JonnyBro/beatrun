local UI = BeatrunUI
local S, L = UI.S, UI.L

local function Toggle(mode)
	net.Start("Beatrun_ToggleGamemode")
		net.WriteString(mode.key)
	net.SendToServer()
end

local function Vote(alias) RunConsoleCommand("say", "!votemode " .. alias) end

local function BlockReason(mode, running, isAdmin)
	if not isAdmin and not mode.votealias then return L("beatrun.gamemodes.adminonly") end
	-- A successful vote stops the current gamemode by itself, but not the event mode
	if running and (isAdmin or not running.votealias) then return L("beatrun.toolsmenu.gamemodes.error") end
	if Course_Name ~= "" then return L("beatrun.gamemodes.stopcourse") end
	if player.GetCount() < (mode.minplayers or 1) then return L("beatrun.gamemodes.minplayers"):format(mode.minplayers) end
end

local function AddCard(body, mode, close)
	local isAdmin = LocalPlayer():IsAdmin()
	local running = Beatrun_GetGamemode()
	local isRunning = running == mode
	local reason = not isRunning and BlockReason(mode, running, isAdmin) or nil

	local card = body:Add("DPanel")
	card:Dock(TOP)
	card:DockMargin(0, 0, 0, S(8))
	card:DockPadding(S(18), S(12), S(14), S(12))
	card:SetTall(S(24) + draw.GetFontHeight("BeatrunUI") + draw.GetFontHeight("BeatrunUISmall") * 2 + S(6))
	card.Paint = function(_, w, h) UI.PaintPanel(w, h, nil, isRunning) end

	local text, style, action

	if isRunning and isAdmin then
		text, style, action = "stop", "danger", function() Toggle(mode) end
	elseif isRunning and mode.votealias then
		text, style, action = "votestop", "secondary", function()
			Vote("fp")
			close()
		end
	elseif not isRunning and isAdmin then
		text, style, action = "start", "primary", function()
			Toggle(mode)
			close()
		end
	elseif mode.votealias then
		text, style, action = "vote", "primary", function()
			Vote(mode.votealias)
			close()
		end
	end

	if text then
		local btn = UI.MakeButton(card, "#beatrun.gamemodes." .. text, style)
		btn:SetWide(math.max(btn:GetWide(), S(130)))
		btn:Dock(RIGHT)
		btn:DockMargin(S(12), S(8), 0, S(8))
		btn:SetEnabled(reason == nil)
		btn.DoClick = action
	end

	local theme = CurrentTheme()

	UI.MakeLabel(card, mode.label, "BeatrunUI"):Dock(TOP)

	local desc = UI.MakeLabel(card, mode.desc, "BeatrunUISmall", theme.text.muted)
	desc:Dock(TOP)
	desc:DockMargin(0, S(3), 0, S(3))

	local status = isRunning and L("beatrun.gamemodes.running") or reason
	if status then UI.MakeLabel(card, status, "BeatrunUISmall", isRunning and theme.accent or theme.buttons.danger.t):Dock(TOP) end
end

local function State()
	local running = Beatrun_GetGamemode()

	return string.format("%s %s %d %s", running and running.key or "", Course_Name ~= "", player.GetCount(), LocalPlayer():IsAdmin())
end

function UI.BuildGamemodes(parent, close)
	local state

	local function Rebuild()
		state = State()

		parent:Clear()

		local body = UI.MakeScroll(parent):GetCanvas()
		-- The panel itself has no size until the next layout
		local side = math.max(S(20), (parent:GetParent():GetWide() - S(800)) / 2)
		body:DockPadding(side, S(16), side, S(20))

		UI.MakeTitle(body, "#beatrun.toolsmenu.gamemodes.name")

		for _, mode in ipairs(BeatrunGamemodes) do AddCard(body, mode, close) end
	end

	parent.Think = function()
		if state ~= State() then Rebuild() end
	end

	Rebuild()
end
