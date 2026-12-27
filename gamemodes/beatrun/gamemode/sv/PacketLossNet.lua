hook.Add("PlayerPostThink", "PacketLossNet", function(ply)
	if CurTime() < (ply.NextPLoss or 0) then return end

	ply:SetNW2Int("PLoss", ply:PacketLoss())
	ply.NextPLoss = CurTime() + 4
end)
