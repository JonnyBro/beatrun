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
	notification.AddLegacy(language.GetPhrase("beatrun.buildmode.taken"):format(name), NOTIFY_ERROR, 3)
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

	for _, ent in ipairs(buildmode_placed) do known[ent] = true end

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
