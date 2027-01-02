local DISTANCE = 8192

local function GetZone()
	local bank = scripted_ents.GetStored("br_databank").t

	return bank.ZoneMins, bank.ZoneMaxs
end

local function TraceWorld(ply, start, endpos)
	return util.TraceLine({
		start = start,
		endpos = endpos,
		filter = function(ent) return ent ~= ply and ent:GetClass() ~= "br_databank" end
	})
end

local function GetBankPos(ply)
	local eyes = ply:EyePos()
	local tr = TraceWorld(ply, eyes, eyes + ply:GetAimVector() * DISTANCE)
	if not tr.Hit or tr.HitSky then return end

	local start = tr.HitPos + tr.HitNormal * 16
	local floor = TraceWorld(ply, start, start - Vector(0, 0, DISTANCE))
	if not floor.Hit or floor.StartSolid then return end

	local mins, maxs = GetZone()

	for _, bank in ipairs(ents.FindByClass("br_databank")) do
		if floor.HitPos:WithinAABox(bank:GetPos() + mins, bank:GetPos() + maxs) then return end
	end

	return floor.HitPos
end

if SERVER then
	util.AddNetworkString("Beatrun_DataBank")

	local DIR = "beatrun/databanks/"
	local PATH = DIR .. string.lower(game.GetMap()) .. ".json"

	-- A removed entity is still found until the end of the tick
	local function SaveBanks(removed)
		local banks = {}

		for _, bank in ipairs(ents.FindByClass("br_databank")) do
			if bank ~= removed then table.insert(banks, bank:GetPos()) end
		end

		file.CreateDir(DIR)

		return file.Write(PATH, util.TableToJSON(banks))
	end

	-- The file has all banks of the map, so it replaces the ones from Maps/
	local function LoadBanks()
		local banks = util.JSONToTable(file.Read(PATH, "DATA") or "")
		if not banks then return end

		for _, bank in ipairs(ents.FindByClass("br_databank")) do bank:Remove() end

		for _, pos in ipairs(banks) do
			if isvector(pos) then BRProtectedEntity("br_databank", pos, angle_zero) end
		end
	end

	-- Scripts from Maps/ create their banks in the same hooks
	hook.Add("InitPostEntity", "DataBanks", function() timer.Simple(0, LoadBanks) end)
	hook.Add("PostCleanupMap", "DataBanks", function() timer.Simple(0, LoadBanks) end)

	net.Receive("Beatrun_DataBank", function(_, ply)
		if not ply:IsAdmin() or GetGlobalBool("GM_DATATHEFT") then return end

		local removed

		if net.ReadBool() then
			removed = net.ReadEntity()
			if not IsValid(removed) or removed:GetClass() ~= "br_databank" then return end

			removed:Remove()
		else
			local pos = GetBankPos(ply)
			if not pos then return end

			BRProtectedEntity("br_databank", pos, angle_zero)
		end

		if SaveBanks(removed) == false then
			net.Start("Beatrun_DataBank")
			net.Send(ply)
		end
	end)

	return
end

net.Receive("Beatrun_DataBank", function() BeatrunUI.Notify("#beatrun.databanks.savefailed", NOTIFY_ERROR, 5) end)

local color_bank = Color(0, 255, 0)
local color_aimed = Color(255, 0, 0)
local color_new = color_white

local hintPanel

local function GetAimedBank()
	local ply = LocalPlayer()
	local mins, maxs = GetZone()
	local aimed, closest = nil, 2

	for _, bank in ipairs(ents.FindByClass("br_databank")) do
		local _, _, fraction = util.IntersectRayWithOBB(ply:EyePos(), ply:GetAimVector() * DISTANCE, bank:GetPos(), angle_zero, mins, maxs)

		-- 0 is the bank the player stands in, others go first
		if fraction == 0 then fraction = 1 end
		if fraction and fraction < closest then aimed, closest = bank, fraction end
	end

	return aimed
end

local function StopEditing()
	if IsValid(hintPanel) then hintPanel:Remove() end

	hook.Remove("PlayerBindPress", "DataBanks")
	hook.Remove("PostDrawTranslucentRenderables", "DataBanks")
	hook.Remove("Think", "DataBanks")
end

local function MakeHints()
	local S, L = BeatrunUI.S, BeatrunUI.L

	hintPanel = vgui.Create("DPanel")
	hintPanel.Paint = BeatrunUI.PaintWindowBackground

	local pad = S(14)
	local title = BeatrunUI.MakeLabel(hintPanel, L("beatrun.databanks.title"):format(99))
	title:SetPos(pad, pad)
	title.Think = function(self) self:SetText(L("beatrun.databanks.title"):format(#ents.FindByClass("br_databank"))) end

	local x, y = pad, pad + title:GetTall() + S(8)
	local bottom = y

	for _, hint in ipairs({ { "+attack", "place" }, { "+attack2", "remove" }, { "+reload", "exit" } }) do
		local keyhint = BeatrunUI.MakeKeyHint(hintPanel, input.LookupBinding(hint[1]) or hint[1], "#beatrun.databanks." .. hint[2])
		keyhint:SetPos(x, y)

		x = x + keyhint:GetWide() + S(18)
		bottom = y + keyhint:GetTall()
	end

	hintPanel:SetSize(math.max(x - S(18), pad + title:GetWide()) + pad, bottom + pad)
	hintPanel:SetPos((ScrW() - hintPanel:GetWide()) / 2, ScrH() - hintPanel:GetTall() - S(40))
end

local function Send(bank)
	net.Start("Beatrun_DataBank")
		net.WriteBool(bank ~= nil)
		if bank then net.WriteEntity(bank) end
	net.SendToServer()
end

function Beatrun_EditDataBanks()
	StopEditing()
	MakeHints()

	hook.Add("PlayerBindPress", "DataBanks", function(_, bind, pressed)
		if bind ~= "+attack" and bind ~= "+attack2" and bind ~= "+reload" then return end

		if pressed then
			if bind == "+reload" then
				StopEditing()
			elseif bind == "+attack2" then
				local bank = GetAimedBank()
				if bank then Send(bank) end
			elseif GetBankPos(LocalPlayer()) then
				Send()
			end
		end

		return true
	end)

	hook.Add("PostDrawTranslucentRenderables", "DataBanks", function(_, skybox)
		if skybox then return end

		local mins, maxs = GetZone()
		local aimed, pos = GetAimedBank(), GetBankPos(LocalPlayer())

		for _, bank in ipairs(ents.FindByClass("br_databank")) do
			render.DrawWireframeBox(bank:GetPos(), angle_zero, mins, maxs, bank == aimed and color_aimed or color_bank, false)
		end

		if pos then render.DrawWireframeBox(pos, angle_zero, mins, maxs, color_new, true) end
	end)

	hook.Add("Think", "DataBanks", function()
		if BuildMode or GetGlobalBool("GM_DATATHEFT") or not LocalPlayer():IsAdmin() then StopEditing() end
	end)
end
