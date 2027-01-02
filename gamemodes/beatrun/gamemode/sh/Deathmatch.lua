if SERVER then
	util.AddNetworkString("Deathmatch_Start")

	function Beatrun_StartDeathmatch()
		if GetGlobalBool("GM_DEATHMATCH") then return end
		if Course_Name ~= "" then return end
		if player.GetCount() < 2 then return end

		SetGlobalBool("GM_DEATHMATCH", true)

		net.Start("Deathmatch_Start")
		net.Broadcast()

		for _, v in ipairs(player.GetAll()) do
			BuildMode_Exit(v)

			Beatrun_LeaveNoclip(v)

			BeatrunGiveGMLoadout(v)
		end

		return true
	end

	function Beatrun_StopDeathmatch()
		SetGlobalBool("GM_DEATHMATCH", false)

		for _, v in ipairs(player.GetAll()) do
			v:SetNW2Int("DeathmatchKills", 0)

			v:StripWeapons()
			v:StripAmmo()
			v:Give("runnerhands")
		end
	end

	local function DeathmatchDeath(ply, inflictor, attacker)
		if GetGlobalBool("GM_DEATHMATCH") then
			local plyKills = ply:GetNW2Int("DeathmatchKills", 0)

			if ply == attacker and plyKills > 0 then
				ply:SetNW2Int("DeathmatchKills", plyKills - 1)
			elseif IsValid(attacker) and attacker ~= ply then
				local kills = attacker:GetNW2Int("DeathmatchKills", 0)

				attacker:SetNW2Int("DeathmatchKills", kills + 1)
			end
		end
	end

	hook.Add("PlayerDeath", "DeathmatchDeath", DeathmatchDeath)
end

if CLIENT then
	hook.Add("BeatrunHUDCourse", "DeathmatchHUDName", function()
		if GetGlobalBool("GM_DEATHMATCH") then return "#beatrun.deathmatch.name" end
	end)

	net.Receive("Deathmatch_Start", function()
		chat.AddText(Color(200, 200, 200), language.GetPhrase("beatrun.deathmatch.start"))
	end)
end
