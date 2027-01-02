local UI = BeatrunUI
local S, L = UI.S, UI.L

local partners = {}
local sentselection = {}

local function PartnerColor(id)
	local color = HSVToColor(id * 137 % 360, 0.65, 1)

	return Color(color.r, color.g, color.b)
end

function BuildModeTakenBy(ent)
	local index = ent:EntIndex()

	for _, partner in pairs(partners) do
		if partner.selected[index] then return partner.name end
	end
end

function BuildModeNotifyTaken(name)
	BeatrunUI.Notify(language.GetPhrase("beatrun.buildmode.taken"):format(name), NOTIFY_ERROR, 3)
end

function BuildModeSendSelection()
	local count, changed = 0, false

	for ent, _ in pairs(buildmode_selected) do
		if IsValid(ent) then
			count = count + 1
			changed = changed or not sentselection[ent]
		end
	end

	if not changed and count == table.Count(sentselection) then return end

	sentselection = {}

	net.Start("BuildMode_Selection")
		net.WriteUInt(count, 16)

		for ent, _ in pairs(buildmode_selected) do
			if IsValid(ent) then
				sentselection[ent] = true

				net.WriteUInt(ent:EntIndex(), 16)
			end
		end
	net.SendToServer()
end

net.Receive("BuildMode_Selection", function()
	local id = net.ReadUInt(16)
	local name = net.ReadString()

	if not net.ReadBool() then
		partners[id] = nil

		return
	end

	local partner = partners[id] or { color = PartnerColor(id) }
	partner.name = name
	partner.selected = {}

	for _ = 1, net.ReadUInt(16) do partner.selected[net.ReadUInt(16)] = true end

	partners[id] = partner
end)

net.Receive("BuildMode_Camera", function()
	local partner = partners[net.ReadUInt(16)]
	if not partner then return end

	partner.pos = net.ReadVector()
	partner.ang = net.ReadAngle()
	partner.cursor = net.ReadVector()
	partner.shownpos = partner.shownpos or partner.pos
	partner.showncursor = partner.showncursor or partner.cursor
end)

-- Someone else was faster to select these
net.Receive("BuildMode_Taken", function()
	BuildModeNotifyTaken(net.ReadString())

	for _ = 1, net.ReadUInt(16) do
		local ent = Entity(net.ReadUInt(16))
		if IsValid(ent) then buildmode_selected[ent] = nil end
	end
end)

net.Receive("BuildMode_Placed", function()
	local known = {}

	for i = #buildmode_placed, 1, -1 do
		local ent = buildmode_placed[i]

		if IsValid(ent) then
			known[ent] = true
		else
			table.remove(buildmode_placed, i)
		end
	end

	for _ = 1, net.ReadUInt(16) do
		local ent = Entity(net.ReadUInt(16))
		if IsValid(ent) and not known[ent] then table.insert(buildmode_placed, ent) end
	end
end)

hook.Add("BuildModeState", "BuildModePartners", function()
	partners = {}
	sentselection = {}
end)

local function DrawCamera(partner)
	local ang = partner.ang
	local pos = partner.shownpos
	local front = pos + ang:Forward() * 24
	local right, up = ang:Right() * 14, ang:Up() * 9
	local corners = { front + right + up, front - right + up, front - right - up, front + right - up }

	for i, corner in ipairs(corners) do
		render.DrawLine(pos, corner, partner.color, true)
		render.DrawLine(corner, corners[i % 4 + 1], partner.color, true)
	end
end

hook.Add("PostDrawTranslucentRenderables", "BuildModePartners", function(depth, skybox, skybox3d)
	if not BuildMode or depth or skybox or skybox3d then return end

	for _, partner in pairs(partners) do
		if partner.pos then
			-- Positions come 10 times a second
			local speed = math.min(RealFrameTime() * 12, 1)

			partner.shownpos = LerpVector(speed, partner.shownpos, partner.pos)
			partner.showncursor = LerpVector(speed, partner.showncursor, partner.cursor)

			DrawCamera(partner)

			local size = partner.showncursor:Distance(EyePos()) * 0.006

			render.SetColorMaterialIgnoreZ()
			render.DrawSphere(partner.showncursor, size, 12, 12, partner.color)
		end

		for index, _ in pairs(partner.selected) do
			local ent = Entity(index)

			if IsValid(ent) and not ent:IsDormant() then
				local mins, maxs = ent:GetRenderBounds()

				render.DrawWireframeBox(ent:GetPos(), ent:GetAngles(), mins, maxs, partner.color, true)
			end
		end
	end
end)

hook.Add("HUDPaint", "BuildModePartners", function()
	if not BuildMode then return end

	for _, partner in pairs(partners) do
		if partner.pos then
			BuildModeDrawWorldTag(partner.shownpos, partner.name, partner.color)
			BuildModeDrawWorldTag(partner.showncursor, partner.name, partner.color)
		end

		-- One name is enough for the whole selection
		for index, _ in pairs(partner.selected) do
			local ent = Entity(index)

			if IsValid(ent) and not ent:IsDormant() then
				BuildModeDrawWorldTag(ent:GetPos(), partner.name, partner.color)

				break
			end
		end
	end
end)

local function InviteRow(scroll, ply)
	local row = scroll:Add("DPanel")
	row:SetTall(S(40))
	row:Dock(TOP)
	row:DockMargin(0, 0, 0, S(6))
	row:DockPadding(S(10), S(4), S(4), S(4))

	row.Paint = function(self, w, h)
		local theme = CurrentTheme()

		draw.RoundedBox(S(theme.radius), 0, 0, w, h, theme.panels.primary)
	end

	local btn = UI.MakeButton(row, "")
	btn:SetWide(S(180))
	btn:Dock(RIGHT)

	btn.Think = function(self)
		if not IsValid(ply) then return end

		local allowed = ply:GetNW2Bool("BRCanBuild")
		local text = string.upper(L(allowed and "beatrun.buildmode.invite.revoke" or "beatrun.buildmode.invite.allow"))

		self.style = allowed and "danger" or "primary"

		if self:GetText() ~= text then self:SetText(text) end
	end

	btn.DoClick = function()
		if not IsValid(ply) then return end

		net.Start("BuildMode_Invite")
			net.WriteEntity(ply)
			net.WriteBool(not ply:GetNW2Bool("BRCanBuild"))
		net.SendToServer()
	end

	UI.MakeLabel(row, ply:Nick()):Dock(FILL)
end

function BuildModeOpenInvites()
	local scroll = UI.MakeScroll(UI.MakeWindow("#beatrun.buildmode.invite.title", S(480), S(360)))
	local shown

	scroll.Think = function(self)
		local players, ids = {}, {}

		for _, ply in ipairs(player.GetAll()) do
			if ply ~= LocalPlayer() and not ply:IsSuperAdmin() then
				table.insert(players, ply)
				table.insert(ids, ply:UserID())
			end
		end

		local key = table.concat(ids, " ")
		if key == shown then return end

		shown = key
		self:Clear()

		for _, ply in ipairs(players) do InviteRow(self, ply) end

		if #players == 0 then
			local empty = UI.MakeLabel(self, L("beatrun.buildmode.invite.nobody"), nil, CurrentTheme().text.muted)
			empty:Dock(TOP)
			empty:SetWrap(true)
			empty:SetAutoStretchVertical(true)
		end
	end
end
