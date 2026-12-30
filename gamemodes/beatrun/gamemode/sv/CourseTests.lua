local pos, ang = Vector(1, 2, 3), Angle(0, 90, 0)

local function Course(props, cps, entities)
	return { props or {}, cps or {}, pos, 90, "Test", entities or {}, 325, {} }
end

local function Ladder(height)
	return { ent = "br_ladder", pos = pos, ang = ang, LadderHeight = height }
end

local function Validate(course)
	return Beatrun_ValidateCourse(Beatrun_UnpackCourse(course))
end

local function Dropped(course)
	local valid = Validate(course)

	return valid and valid.dropped
end

local tests = {
	{ "saved course survives parsing", function()
		local json = util.TableToJSON(Course({ { model = 1, pos = pos, ang = ang } }, { pos }, { Ladder(50) }))
		local course = Beatrun_CheckCourseData(util.Compress(json))

		return course and course.dropped == 0 and #course.props == 1 and #course.cps == 1 and #course.entities == 1 and course.pos == pos
	end },
	{ "saving again keeps the course ID", function()
		local course = Course({ { model = 1, pos = pos, ang = ang } }, { pos }, { Ladder(50) })

		return util.TableToJSON(Beatrun_PackCourse(Beatrun_UnpackCourse(course))) == util.TableToJSON(course)
	end },
	{ "course without the newer fields", function() return Dropped({ {}, { pos }, pos, 90, "Test", {} }) == 0 end },
	{ "short ladder", function() return Dropped(Course(nil, nil, { Ladder(-20) })) == 0 end },
	{ "huge ladder", function() return Dropped(Course(nil, nil, { Ladder(1e9) })) == 1 end },
	{ "NaN ladder", function() return Dropped(Course(nil, nil, { Ladder(0 / 0) })) == 1 end },
	{ "unknown entity", function() return Dropped(Course(nil, nil, { { ent = "prop_physics", pos = pos, ang = ang } })) == 1 end },
	{ "model outside of models/", function() return Dropped(Course({ { model = "../a.mdl", pos = pos, ang = ang } })) == 1 end },
	{ "NaN checkpoint", function() return Validate(Course(nil, { Vector(0 / 0, 0, 0) })) == nil end },
	{ "too many checkpoints", function()
		local cps = {}
		for i = 1, 513 do cps[i] = pos end

		return Validate(Course(nil, cps)) == nil
	end },
	{ "deep nesting", function() return Beatrun_ParseCourse(string.rep("[", 9) .. string.rep("]", 9)) == nil end },
	{ "comments in JSON", function() return Beatrun_ParseCourse("[/* */]") == nil end },
	{ "not a course", function() return Beatrun_CheckCourseData("garbage") == nil end }
}

concommand.Add("beatrun_testcourses", function(ply)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end

	local failed = 0

	for _, test in ipairs(tests) do
		local ok, result = pcall(test[2])

		if not ok or not result then
			failed = failed + 1

			print("[BR] FAILED: " .. test[1] .. (ok and "" or " - " .. result))
		end
	end

	print(string.format("[BR] Course tests: %d passed, %d failed", #tests - failed, failed))
end)
