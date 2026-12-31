extends Node
# Headless check of object spots and layout rules.
func _ready() -> void:
	var cfg = get_node_or_null("/root/Config")
	print("config autoload: ", cfg != null)
	var t0 := Time.get_ticks_msec()
	for room in ["kitchen", "storage"]:
		var spots: Array = MapBuilder.room_spots(room)
		print(room, " spots: ", spots.size())
	print("spot gen ms: ", Time.get_ticks_msec() - t0)
	var worst := 0.0
	for seed in 20:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var layout: Array = MapBuilder.generate_layout(rng)
		for room in ["kitchen", "storage"]:
			var rect: Rect2 = MapBuilder.AREAS[room]
			var pts: Array = []
			var counts := {}
			for o in layout:
				var p := Vector2(o[1], o[2])
				if rect.has_point(p):
					pts.append(p)
					counts[o[0]] = counts.get(o[0], 0) + 1
			# furniture counts as cover too
			for f in MapBuilder.FURNITURE:
				if rect.has_point(Vector2(f[1], f[2])):
					pts.append(Vector2(f[1], f[2]))
			var maxd := 0.0
			for ix in 50:
				for iz in 50:
					var q := rect.position + Vector2(ix * 0.2 + 0.1, iz * 0.2 + 0.1)
					var best := 99.0
					for p in pts:
						best = minf(best, q.distance_to(p))
					maxd = maxf(maxd, best)
			worst = maxf(worst, maxd)
			if seed == 0:
				print(room, " objects=", pts.size() - 4, " types=", counts, " max dist to object=", snappedf(maxd, 0.01))
		for id in MapBuilder.STATIONS:
			var s: Array = MapBuilder.STATIONS[id]
			var n := 0
			for o in layout:
				if Vector2(o[1], o[2]).distance_to(Vector2(s[0], s[1])) <= 4.0 and MapBuilder.area_of(Vector3(o[1], 0, o[2])) == MapBuilder.area_of(Vector3(s[0], 0, s[1])):
					n += 1
			if n < 3:
				print("FAIL station ", id, " seed ", seed, " has ", n)
	print("worst max-dist over 20 layouts: ", snappedf(worst, 0.01))
	get_tree().quit()
