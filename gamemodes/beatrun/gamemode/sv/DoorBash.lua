local doors = {
	["func_door_rotating"] = true,
	["prop_door_rotating"] = true
}

util.AddNetworkString("DoorBashAnim")

-- Returns true if it's a door, even if it's locked
function Beatrun_BashDoor(ply, ent)
	if not doors[ent:GetClass()] then return false end
	if ent:GetInternalVariable("m_bLocked") then return true end

	if not ent.oldspeed then ent.oldspeed = ent:GetInternalVariable("speed") end

	ent:SetSaveValue("speed", ent.oldspeed * 4)
	ent:Use(ply)
	ent.bashdelay = CurTime() + 1
	ent:SetCycle(1)
	ent:Fire("Lock")

	timer.Simple(1, function()
		if IsValid(ent) then
			ent:SetSaveValue("speed", ent.oldspeed)
			ent:Fire("Unlock")
		end
	end)

	ent:EmitSound("Door.Barge")

	return true
end

hook.Add("PlayerUse", "DoorBash", function(ply, ent)
	if doors[ent:GetClass()] then
		if ply:GetVelocity():Length() < 150 or ply:Crouching() then return end
		if ent.bashdelay and ent.bashdelay > CurTime() then return end
		if ent:GetInternalVariable("m_bLocked") then return end

		net.Start("DoorBashAnim")
		net.Send(ply)

		Beatrun_BashDoor(ply, ent)

		return false
	end
end)
