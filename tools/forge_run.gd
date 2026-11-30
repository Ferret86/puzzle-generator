extends SceneTree
## Level-Schmiede (Kommandozeile): baut Karten mit scripts/level_gen.gd, macht sie
## mit scripts/forge.gd Schritt für Schritt kniffliger und legt Bonus-Münzen.
##
## Aufruf:
##   Godot --headless --path . --script res://tools/forge_run.gd -- --world=1 --count=10 --seed=1 \
##       --d0=0.0 --d1=0.3 [Mechanik-Optionen wie generate.gd] --out=forge_1a
## d0/d1 = Schwierigkeitsbereich 0..1 über das ganze Spiel (steuert Größe,
## Mindest-Knobelwert, Zuglänge und Münzen).

const LevelGen := preload("res://scripts/level_gen.gd")
const Forge := preload("res://scripts/forge.gd")

## Zeichen, die je Mechanik in der fertigen Karte vorkommen müssen.
const NEED := {"crumble": "x", "ice": "i", "tele": "7", "cloud": "k", "belt": ">", "light": "G",
	"caramel": "q", "ghost": "g", "shroom": "m"}


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var parts := a.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	var count := int(args.get("count", "10"))
	var d0 := float(args.get("d0", "0.0"))
	var d1 := float(args.get("d1", "0.3"))
	var iters := int(args.get("iters", "120"))
	var out_name := str(args.get("out", "forge_out"))
	var gen = LevelGen.new()
	gen.rng.seed = int(args.get("seed", "1"))
	for k in ["crumble", "ice", "tele", "cloud", "belt", "ramp", "tide", "light", "caramel", "ghost", "shroom"]:
		gen.set("opt_" + k, int(args.get(k, "0")))
	gen.size_w = Vector2(float(args.get("w0", "7")), float(args.get("w1", "16")))
	gen.size_h = Vector2(float(args.get("h0", "5")), float(args.get("h1", "10")))
	var forge = Forge.new()
	forge.rng.seed = gen.rng.seed + 77
	forge.cap = int(args.get("cap", "60000"))
	var need: Array = []
	for k in NEED:
		if int(args.get(k, "0")) > 0:
			need.append(NEED[k])
	var keep := func(m: Array) -> bool:
		var j := "".join(PackedStringArray(m))
		for c in need:
			if c == ">":
				if not (j.contains(">") or j.contains("<") or j.contains("^") or j.contains("v")):
					return false
			elif not j.contains(c):
				return false
		return true

	var found: Array = []
	var tries := 0
	var max_tries := int(args.get("tries", "100000"))
	var stats := {}
	while found.size() < count and tries < max_tries:
		tries += 1
		var d := lerpf(d0, d1, float(found.size()) / maxf(1.0, count - 1.0))
		var map: Array = gen._candidate(d)
		if map.is_empty() or not keep.call(map):
			stats["kandidat"] = stats.get("kandidat", 0) + 1
			continue
		var hrows: Array = gen.last_h
		var min_len := int(lerpf(8.0, 40.0, d))
		var max_len := int(lerpf(24.0, 110.0, d))
		var target := lerpf(8.0, 50.0, d)       # Mindest-Knobelwert (geeicht an den alten Leveln)
		var t_try := Time.get_ticks_msec()
		var res: Dictionary = forge.improve(map, hrows, iters, max_len, keep, target)
		if args.has("verbose"):
			print("  Versuch %d: d=%.2f  %s  Wert %.1f  Züge %d  %dms" % [tries, d, res.get("why", "ok"), res.get("score", -1.0), (res.get("sol", "") as String).length(), Time.get_ticks_msec() - t_try])
		if not res.get("ok", false):
			stats[res.get("why", "?")] = stats.get(res.get("why", "?"), 0) + 1
			continue
		if (res["sol"] as String).length() < min_len or float(res["score"]) < target * 0.85:
			stats["zu leicht"] = stats.get("zu leicht", 0) + 1
			continue
		var want := 1 if d < 0.15 else (2 if d < 0.5 else 3)
		var lv: Dictionary = forge.place_coins(res["map"], hrows, res, want, d < 0.15)
		if lv.is_empty() and d < 0.4:
			lv = forge.place_coins(res["map"], hrows, res, 1, true)  # notfalls ein kleiner Umweg
		if lv.is_empty():
			if args.has("verbose"):
				print("    -> keine Bonusmünze möglich")
			stats["keine bonusmünze"] = stats.get("keine bonusmünze", 0) + 1
			continue
		if not hrows.is_empty():
			lv["h"] = hrows
		lv["score"] = snappedf(float(res["score"]), 0.1)
		found.append(lv)
		_write(found, out_name)
		print("%d/%d  (Versuch %d)  Knobelwert %.1f  Fallen %d  Wechsel %d  Züge %d  Münzen %d  Größe %dx%d" % [
			found.size(), count, tries, res["score"], res["trap_spots"], res["switches"],
			(lv["sol"] as String).length(), lv["coins"], (lv["map"][0] as String).length(), (lv["map"] as Array).size()])
	_write(found, out_name)
	print("FERTIG: %d Level nach %d Versuchen  %s" % [found.size(), tries, stats])
	quit()


func _write(found_in: Array, out_name: String) -> void:
	var found := found_in.duplicate()
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) < float(b["score"]))
	var out := "extends RefCounted\n## Automatisch erzeugt von tools/forge_run.gd – nicht von Hand ändern.\n\nconst LEVELS := [\n"
	for lv in found:
		out += "\t{\"sol\": \"%s\", \"fast\": \"%s\", \"score\": %s, \"map\": [\n" % [lv["sol"], lv["fast"], str(lv["score"])]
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
