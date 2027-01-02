local UI = BeatrunUI
local S, L = UI.S, UI.L

local function Toggle(mode)
	net.Start("Beatrun_ToggleGamemode")
		net.WriteString(mode.key)
	net.SendToServer()
end

local function Vote(alias) RunConsoleCommand("say", "!votemode " .. alias) end

-- These block every gamemode
local function CommonReason()
	if Course_Name ~= "" then return L("beatrun.gamemodes.stopcourse") end
	if player.GetCount() < 2 then return L("beatrun.gamemodes.minplayers"):format(2) end
end

local function BankCount() return #ents.FindByClass("br_databank") end

local function BlockReason(mode, running, isAdmin)
	if not isAdmin and not mode.votealias then return L("beatrun.gamemodes.adminonly") end
	-- A successful vote stops the current gamemode by itself, but not the event mode
	if running and (isAdmin or not running.votealias) then return L("beatrun.toolsmenu.gamemodes.error") end

	local common = CommonReason()
	if common then return common end

	if mode.key == "datatheft" and BankCount() == 0 then return L("beatrun.gamemodes.nobanks") end
end

local function AddCard(body, mode, close, width, common)
	local isAdmin = LocalPlayer():IsAdmin()
	local running = Beatrun_GetGamemode()
	local isRunning = running == mode
	local reason = not isRunning and BlockReason(mode, running, isAdmin) or nil

	local card = body:Add("DPanel")
	card:Dock(TOP)
	card:DockMargin(0, 0, 0, S(8))
	card:DockPadding(S(18), S(12), S(14), S(12))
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
		btn:DockMargin(S(12), S(4), 0, S(4))
		btn:SetEnabled(reason == nil)
		btn.DoClick = action
	end

	local buttonsW = S(150)

	if mode.key == "datatheft" and isAdmin and not isRunning and not BuildMode then
		local banks = UI.MakeButton(card, L("beatrun.databanks.button"):format(BankCount()), "secondary")
		banks:Dock(RIGHT)
		banks:DockMargin(S(12), S(4), 0, S(4))

		banks.DoClick = function()
			close()
			Beatrun_EditDataBanks()
		end

		buttonsW = buttonsW + banks:GetWide() + S(12)
	end

	local theme = CurrentTheme()

	UI.MakeLabel(card, mode.label, "BeatrunUI"):Dock(TOP)

	surface.SetFont("BeatrunUISmall")

	local lines = surface.GetTextSize(L(mode.desc)) / (width - S(18 + 14 + 12) - buttonsW)
	-- With some space for the words that don't fit and move to the next line
	lines = lines <= 1 and 1 or math.ceil(lines * 1.1)

	local lineH = draw.GetFontHeight("BeatrunUISmall")

	local desc = UI.MakeLabel(card, mode.desc, "BeatrunUISmall", theme.text.muted)
	desc:SetWrap(true)
	desc:SetTall(lineH * lines)
	desc:Dock(TOP)
	desc:DockMargin(0, S(3), 0, S(3))

	local status = isRunning and L("beatrun.gamemodes.running") or reason ~= common and reason or nil

	card:SetTall(S(30) + draw.GetFontHeight("BeatrunUI") + lineH * (lines + (status and 1 or 0)))

	if status then UI.MakeLabel(card, status, "BeatrunUISmall", isRunning and theme.accent or theme.buttons.danger.t):Dock(TOP) end
end

local function State()
	local running = Beatrun_GetGamemode()

	return string.format("%s %s %d %s %d", running and running.key or "", Course_Name ~= "", player.GetCount(), LocalPlayer():IsAdmin(), BankCount())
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

		local common = not Beatrun_GetGamemode() and CommonReason() or nil

		if common then
			local label = UI.MakeLabel(body, common, "BeatrunUI", CurrentTheme().buttons.danger.t)
			label:Dock(TOP)
			label:DockMargin(0, 0, 0, S(12))
		end

		local width = parent:GetParent():GetWide() - side * 2

		for _, mode in ipairs(BeatrunGamemodes) do AddCard(body, mode, close, width, common) end
	end

	parent.Think = function()
		if state ~= State() then Rebuild() end
	end

	Rebuild()
end
