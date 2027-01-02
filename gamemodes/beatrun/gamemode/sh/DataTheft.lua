if SERVER then
	util.AddNetworkString("DataTheft_Start")

	function Beatrun_StartDataTheft()
		if GetGlobalBool("GM_DATATHEFT") then return end
		if Course_Name ~= "" then return end
		if player.GetCount() < 2 then return end
		if #ents.FindByClass("br_databank") == 0 then return end

		SetGlobalBool("GM_DATATHEFT", true)

		net.Start("DataTheft_Start")
		net.Broadcast()

		for _, v in ipairs(player.GetAll()) do
			BuildMode_Exit(v)

			v:DataTheft_Bank()

			v:SetNW2Int("DataCubes", 0)
			v:SetNW2Int("DataBanked", 0)

			Beatrun_LeaveNoclip(v)

			BeatrunGiveGMLoadout(v)
		end

		return true
	end

	function Beatrun_StopDataTheft()
		SetGlobalBool("GM_DATATHEFT", false)

		for _, v in ipairs(player.GetAll()) do
			v:SetNW2Int("DataCubes", 0)
			v:SetNW2Entity("DataBank", NULL)

			v:StripWeapons()
			v:StripAmmo()
			v:Give("runnerhands")
		end
	end

	local function DataTheftDeath(ply, inflictor, attacker)
		if GetGlobalBool("GM_DATATHEFT") then
			local datacount = ply:GetNW2Int("DataCubes", 0)

			if datacount > 0 then
				local pos = ply:GetPos() + Vector(0, 0, 32)

				for _ = 1, datacount + 1 do
					local datacube = ents.Create("br_datacube")

					datacube:SetPos(pos)
					datacube:Spawn()
				end

				ply:SetNW2Int("DataCubes", 0)
			elseif IsValid(attacker) and attacker ~= ply then
				local pos = ply:GetPos() + Vector(0, 0, 32)
				local datacube = ents.Create("br_datacube")

				datacube:SetPos(pos)
				datacube:Spawn()
			end
		end
	end

	hook.Add("PlayerDeath", "DataTheftDeath", DataTheftDeath)
end

if CLIENT then
	hook.Add("BeatrunHUDCourse", "DataTheftHUDName", function()
		if not GetGlobalBool("GM_DATATHEFT") then return end

		return language.GetPhrase("beatrun.datatheft.name"):format(LocalPlayer():GetNW2Int("DataCubes", 0))
	end)

	net.Receive("DataTheft_Start", function()
		chat.AddText(Color(200, 200, 200), language.GetPhrase("beatrun.datatheft.start"))
	end)
end
