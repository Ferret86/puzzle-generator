extends SceneTree
## Polierlauf: nimmt fertige Level eines Satzes (input/sel_world<N>.gd) und macht sie mit
## der Schmiede kniffliger, ohne Größe, Mechaniken oder Münzzahl zu ändern.
## Jeder Helfer übernimmt jedes n-te Level (n = Prozessorkerne, Helfer = seed % 100).
##
## Aufruf:
##   Godot --headless --path . --script res://tools/polish_run.gd -- --world=3 --seed=1 --out=polish_3 \
##       [--minutes=320] [--cap=250000] [--gain=1.1]
## Ergebnis: data/<out>.gd mit LEVELS = [{"idx", "old", "score", "sol", "fast", "map", ("h")}, ...]
## (nur Level, deren Knobelwert um mindestens den Faktor gain gestiegen ist).

const Forge := preload("res://scripts/forge.gd")


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var parts := a.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	var world := int(args.get("world", "1"))
	var seed := int(args.get("seed", "1"))
	var out_name := str(args.get("out", "polish_out"))
	var minutes := float(args.get("minutes", "320"))
	var gain := float(args.get("gain", "1.1"))
	var helpers := int(args.get("helpers", str(OS.get_processor_count())))
	var me := seed % 100
	var src = load("res://input/sel_world%d.gd" % world)
	var all: Array = src.LEVELS
	var mine: Array = []
	for i in all.size():
		if i % helpers == me:
			mine.append(i)
	print("Welt %d: Helfer %d/%d übernimmt %s" % [world, me, helpers, mine])
	var forge = Forge.new()
	forge.rng.seed = seed * 7919 + 13
	forge.cap = int(args.get("cap", "250000"))
	var t0 := Time.get_ticks_msec()
	var budget_ms := minutes * 60000.0
	var found: Array = []
	for n in mine.size():
		var i: int = mine[n]
		var lv: Dictionary = all[i]
		var hrows: Array = lv.get("h", [])
		var map: Array = lv["map"]
		var coins := 0
		for row in map:
			coins += (row as String).count("c")
		# Zeitanteil: Restzeit gleichmäßig auf die restlichen Level verteilen
		var left_ms := budget_ms - (Time.get_ticks_msec() - t0)
		var until := Time.get_ticks_msec() + left_ms / float(mine.size() - n)
		var base: Dictionary = forge.improve(map, hrows, 0, 9999)
		if not base.get("ok", false):
			print("Level %d: Ausgang nicht analysierbar (%s)" % [i, base.get("why", "?")])
			continue
		var old := float(base["score"])
		var max_len := int((base["sol"] as String).length() * 1.3) + 4
		var best: Dictionary = base
		var rounds := 0
		while Time.get_ticks_msec() < until:
			rounds += 1
			# ab der zweiten Runde: ein paar Zufallsschritte als Anstoß aus dem lokalen Gipfel
			var start: Array = best["map"]
			if rounds > 1:
				for k in 1 + forge.rng.randi() % 3:
					start = forge.mutate(start)
			var r: Dictionary = forge.improve(start, hrows, 150, max_len, Callable(), old * 1.8)
			if r.get("ok", false) and float(r["score"]) > float(best["score"]):
				best = r
			if float(best["score"]) >= old * 1.8 * 1.15:
				break
		if float(best["score"]) < old * gain:
			print("Level %d: %.1f -> %.1f (%d Runden) – zu wenig" % [i, old, best["score"], rounds])
			continue
		var done: Dictionary = {}
		if coins > 0:
			# mehrere Versuche, der mit den meisten Münzen gewinnt; zur Not kleine Umwege
			for attempt in 8:
				var d: Dictionary = forge.place_coins(best["map"], hrows, best, coins, i < 3 or attempt >= 5)
				if not d.is_empty() and (done.is_empty() or int(d["coins"]) > int(done["coins"])):
					done = d
				if not done.is_empty() and int(done["coins"]) >= coins:
					break
			if done.is_empty():
				print("Level %d: %.1f -> %.1f, aber Münzen passen nicht" % [i, old, best["score"]])
				continue
		else:
			done = {"map": best["map"], "sol": best["sol"], "fast": best["sol"]}
		var res := {"idx": i, "old": snappedf(old, 0.1), "score": snappedf(float(best["score"]), 0.1),
			"sol": done["sol"], "fast": done["fast"], "map": done["map"]}
		if not hrows.is_empty():
			res["h"] = hrows
		found.append(res)
		_write(found, out_name)
		print("Level %d: %.1f -> %.1f  (%d Runden, Züge %d)" % [i, old, res["score"], rounds, (res["sol"] as String).length()])
	_write(found, out_name)
	print("FERTIG: %d von %d Leveln verbessert" % [found.size(), mine.size()])
	quit()


func _write(found: Array, out_name: String) -> void:
	var out := "extends RefCounted\n## Automatisch erzeugt von tools/polish_run.gd – nicht von Hand ändern.\n\nconst LEVELS := [\n"
	for lv in found:
		out += "\t{\"idx\": %d, \"old\": %s, \"score\": %s, \"sol\": \"%s\", \"fast\": \"%s\", \"map\": [\n" % [
			lv["idx"], str(lv["old"]), str(lv["score"]), lv["sol"], lv["fast"]]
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
