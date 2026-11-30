extends SceneTree
## Level-Generator (Kommandozeile): baut zufällige Inseln mit scripts/level_gen.gd
## und behält nur Level, die (mit allen Münzen) lösbar und schwer genug sind.
## Die Level werden nach Lösungslänge sortiert in data/gen_world<N>.gd geschrieben.
##
## Aufruf:
##   Godot --headless --path . --script res://tools/generate.gd -- --world=1 --count=30 --seed=11 --t0=0.0 --t1=0.55
## t0/t1 = Schwierigkeitsbereich (0 = klein und leicht, 1 = groß und knifflig)
## Optionen: --crumble --ice --tele --cloud --belt --ramp --tide --ghost --caramel
##   --shroom --tricky --light --w0/--w1 --h0/--h1 --cap (siehe scripts/level_gen.gd)

const LevelGen := preload("res://scripts/level_gen.gd")


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var parts := a.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	var world := int(args.get("world", "1"))
	var count := int(args.get("count", "30"))
	var t0 := float(args.get("t0", "0.0"))
	var t1 := float(args.get("t1", "0.55"))
	var gen = LevelGen.new()
	gen.rng.seed = int(args.get("seed", "11"))
	gen.opt_crumble = int(args.get("crumble", "0"))
	gen.opt_ice = int(args.get("ice", "0"))
	gen.opt_tele = int(args.get("tele", "0"))
	gen.opt_cloud = int(args.get("cloud", "0"))
	gen.opt_belt = int(args.get("belt", "0"))
	gen.opt_ramp = int(args.get("ramp", "0"))
	gen.opt_tide = int(args.get("tide", "0"))
	gen.opt_light = int(args.get("light", "0"))
	gen.opt_tricky = int(args.get("tricky", "0"))
	gen.opt_caramel = int(args.get("caramel", "0"))
	gen.opt_ghost = int(args.get("ghost", "0"))
	gen.opt_shroom = int(args.get("shroom", "0"))
	gen.size_w = Vector2(float(args.get("w0", "9")), float(args.get("w1", "15")))
	gen.size_h = Vector2(float(args.get("h0", "6")), float(args.get("h1", "9")))
	gen.state_cap = int(args.get("cap", "60000"))
	gen.debug = args.has("debug")
	var len0 := float(args.get("len0", "18"))
	var len1 := float(args.get("len1", "75"))
	var out_name := str(args.get("out", "gen_world%d" % world))

	var found: Array = []
	var stats := {}
	var attempts := 0
	var max_tries := int(args.get("tries", str(count * 150)))  # --tries=N  Versuche insgesamt
	while found.size() < count and attempts < max_tries:
		attempts += 1
		var t := lerpf(t0, t1, float(found.size()) / maxf(1.0, count - 1.0))
		var res: Dictionary = gen.attempt(t, len0, len1)
		if not res.has("lv"):
			var why: String = res.get("why", "")
			if why != "":
				stats[why] = stats.get(why, 0) + 1
			continue
		var lv: Dictionary = res["lv"]
		found.append(lv)
		_write(found, out_name)  # nach jedem Fund speichern – so geht bei Abbruch nichts verloren
		print("%d/%d  (Versuch %d)  Züge: %d  Größe: %dx%d" % [found.size(), count, attempts, (lv["sol"] as String).length(), (lv["map"][0] as String).length(), (lv["map"] as Array).size()])
	_write(found, out_name)
	print("FERTIG: %d Level für Welt %d nach %d Versuchen  %s" % [found.size(), world, attempts, stats])
	quit()


func _write(found_in: Array, out_name: String) -> void:
	var found := found_in.duplicate()
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["sol"] as String).length() < (b["sol"] as String).length())

	var out := "extends RefCounted\n## Automatisch erzeugt von tools/generate.gd – nicht von Hand ändern.\n\nconst LEVELS := [\n"
	for lv in found:
		out += "\t{\"sol\": \"%s\", " % lv["sol"]
		if lv.has("fast"):
			out += "\"fast\": \"%s\", " % lv["fast"]
		out += "\"map\": [\n"
		for row in lv["map"]:
			out += "\t\t\"%s\",\n" % row
		out += "\t]"
		if lv.has("h"):
			out += ", \"h\": [\n"
			for row in lv["h"]:
				out += "\t\t\"%s\",\n" % row
			out += "\t]"
		out += "},\n"
	out += "]\n"
	var f := FileAccess.open("res://data/%s.gd" % out_name, FileAccess.WRITE)
	f.store_string(out)
	f.close()
