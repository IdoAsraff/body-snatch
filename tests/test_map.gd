extends Node
# Headless check of object spots and layout rules.
func _ready() -> void:
	var cfg = get_node_or_null("/root/Config")
	print("config autoload: ", cfg != null)
	var t0 := Time.get_ticks_msec()
	var spots: Array = MapBuilder.spots()
	print("spots: ", spots.size(), "   spot gen ms: ", Time.get_ticks_msec() - t0)
	var fails := 0
	# every station is reachable from the work spot
	for id in MapBuilder.STATIONS:
		var d := MapBuilder.station_dist(id, MapBuilder.WORK_SPOT)
		if d > Config.f("use_range"):
			print("FAIL station ", id, " is ", snappedf(d, 0.01), " m from the work spot")
			fails += 1
	var pts: Array = MapBuilder.ring_points()
	var cover: Array = MapBuilder.fixed_cover()
	var worst := 0.0
	t0 = Time.get_ticks_msec()
	for seed in 10:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var layout: Array = MapBuilder.generate_layout(rng)
		var objs: Array = cover.duplicate()
		var counts := {}
		for o in layout:
			var p := Vector2(o[1], o[2])
			objs.append(p)
			counts[o[0]] = counts.get(o[0], 0) + 1
			if p.distance_to(MapBuilder.CENTER) < MapBuilder.CLEAR_R:
				print("FAIL object inside the island at ", p)
				fails += 1
		var maxd := 0.0
		for q in pts:
			var best := 99.0
			for p in objs:
				best = minf(best, q.distance_to(p))
			maxd = maxf(maxd, best)
		worst = maxf(worst, maxd)
		if seed == 0:
			print("objects=", layout.size(), " types=", counts, " max dist to cover=", snappedf(maxd, 0.01))
	print("layout ms (10 rounds): ", Time.get_ticks_msec() - t0)
	print("worst max-dist over 10 layouts: ", snappedf(worst, 0.01))
	print("MAP TEST ", "OK" if fails == 0 else "FAILED (%d)" % fails)
	get_tree().quit()
