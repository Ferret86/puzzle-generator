extends SceneTree
## Riesen-Level (mindestens 30x30): schmiedet sechs schwere Rätselkammern mit
## scripts/forge.gd und verbindet sie zu einer Schlange (Reihe 1 links->rechts,
## Reihe 2 gespiegelt rechts->links, Reihe 3 wieder links->rechts).
## Zwischen den Kammern liegen schmale Pfade mit Knick – Kisten kommen dort nicht
## durch, jede Kammer bleibt ein eigenes Rätsel. Die ganze Lösung wird am Ende auf
## der fertigen Karte nachgespielt.
##
## Aufruf:
##   Godot --headless --path . --script res://tools/giant_run.gd -- --seed=1 --out=night_giant \
##       [--ice=2 --crumble=3 --belt=2 --caramel=2 --shroom=2] [--d0=0.85 --d1=1.1] [--cw=13 --ch=10]
## Jede Kammer bekommt zufällig einen Teil der angegebenen Mechaniken.
## Torwände: höchstens eine je Kammer, jede Riesenkarte nutzt jede Torfarbe nur einmal.

const LevelGen := preload("res://scripts/level_gen.gd")
const Forge := preload("res://scripts/forge.gd")
const BoardScript := preload("res://scripts/board.gd")

## Nur Mechaniken, die auf ihre Kammer beschränkt bleiben.
const NEED := {"crumble": "x", "ice": "i", "belt": ">", "caramel": "q", "shroom": "m"}
const GATE_CH := ["A", "D", "C"]
const BTN_CH := ["1", "2", "3"]
const SLOTS := 6

var W := 13
var H := 10
var gen
var forge
var args := {}
var opts: Array = []


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var parts := a.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	W = int(args.get("cw", "13"))
	H = int(args.get("ch", "10"))
	var d0 := float(args.get("d0", "0.85"))
	var d1 := float(args.get("d1", "1.1"))
	var count := int(args.get("count", "1000"))
	var out_name := str(args.get("out", "giant_out"))
	gen = LevelGen.new()
	gen.rng.seed = int(args.get("seed", "1"))
	gen.size_w = Vector2(W, W)
	gen.size_h = Vector2(H, H)
	forge = Forge.new()
	forge.rng.seed = gen.rng.seed + 77
	forge.cap = int(args.get("cap", "200000"))
	for k in NEED:
		if int(args.get(k, "0")) > 0:
			opts.append(k)
	var gated: Array = []
	var free: Array = []
	var found: Array = []
	var stats := {}
	var t0 := Time.get_ticks_msec()
	while found.size() < count:
		var d: float = gen.rng.randf_range(d0, d1)
		var ch: Dictionary = _chamber(d, stats)
		if ch.is_empty():
			continue
		(gated if ch["gates"] == 1 else free).append(ch)
		print("Kammer  d=%.2f  Wert %.1f  Züge %d  Tor %d  Mechanik %s   (Vorrat %d Tor / %d frei, %d min)" % [
			d, ch["score"], (ch["sol"] as String).length(), ch["gates"], ch["mech"], gated.size(), free.size(),
			(Time.get_ticks_msec() - t0) / 60000])
		# Sechs Kammern: bis zu drei mit Tor (je eine Farbe), Rest ohne Tor
		var ng := mini(3, gated.size())
		if ng + free.size() >= SLOTS:
			var pick: Array = gated.slice(0, ng) + free.slice(0, SLOTS - ng)
			var lv: Dictionary = _assemble(pick)
			if lv.is_empty():
				stats["zusammenbau"] = stats.get("zusammenbau", 0) + 1
				# eine Kammer tauschen, damit es beim nächsten Mal passt
				if not free.is_empty():
					free.push_back(free.pop_front())
				continue
			gated = gated.slice(ng)
			free = free.slice(SLOTS - ng)
			found.append(lv)
			_write(found, out_name)
			print("RIESE %d  Größe %dx%d  Wert %.1f  Züge %d (schnell %d)  Münzen %d" % [found.size(),
				(lv["map"][0] as String).length(), (lv["map"] as Array).size(), lv["score"],
				(lv["sol"] as String).length(), (lv["fast"] as String).length(), lv["coins"]])
	print("FERTIG: %d Riesen  %s" % [found.size(), stats])
	quit()


## Eine schwere Kammer (W x H) mit Start am linken und Ziel am rechten Rand.
## Rückgabe enthält die gepolsterte Karte (je ein Pfadfeld links von P und rechts von E).
func _chamber(d: float, stats: Dictionary) -> Dictionary:
	var mech: Array = []
	for k in opts:
		if gen.rng.randf() < 0.6:
			mech.append(k)
	for k in NEED:
		gen.set("opt_" + k, 0)
	for k in mech:
		gen.set("opt_" + k, int(args.get(k, "2")))
	var need: Array = mech.map(func(k): return NEED[k])
	var map: Array = gen._candidate(d)
	if map.is_empty() or map.size() != H or (map[0] as String).length() != W or not (gen.last_h as Array).is_empty():
		stats["kandidat"] = stats.get("kandidat", 0) + 1
		return {}
	map = _edges(map)
	if map.is_empty():
		stats["ränder"] = stats.get("ränder", 0) + 1
		return {}
	var keep := func(m: Array) -> bool:
		var j := "".join(PackedStringArray(m))
		if j.count("A") + j.count("D") + j.count("C") > 1 or j.contains("G"):
			return false
		# Pfadfelder und Start/Ziel bleiben frei
		var py := _row_of(m, "P")
		var ey := _row_of(m, "E")
		if py < 0 or ey < 0 or (m[py] as String)[0] != "_" or (m[ey] as String)[W + 1] != "_":
			return false
		# Pilze nicht am Rand (ein Sprung über 2 Felder könnte sonst auf einem Pfad landen)
		for y in m.size():
			var row: String = m[y]
			for x in [1, 2, W, W - 1]:
				if row[x] == "m":
					return false
		for c in need:
			if c == ">":
				if not (j.contains(">") or j.contains("<") or j.contains("^") or j.contains("v")):
					return false
			elif not j.contains(c):
				return false
		return true
	if not keep.call(map):
		stats["kandidat"] = stats.get("kandidat", 0) + 1
		return {}
	var min_len := int(lerpf(8.0, 40.0, d))
	var max_len := int(lerpf(24.0, 110.0, d))
	var target := lerpf(8.0, 50.0, d)
	var res: Dictionary = forge.improve(map, [], int(args.get("iters", "260")), max_len, keep, target)
	if not res.get("ok", false):
		stats[res.get("why", "?")] = stats.get(res.get("why", "?"), 0) + 1
		return {}
	if (res["sol"] as String).length() < min_len or float(res["score"]) < target * 0.85:
		stats["zu leicht"] = stats.get("zu leicht", 0) + 1
		return {}
	var lv: Dictionary = forge.place_coins(res["map"], [], res, 1, false)
	if lv.is_empty():
		stats["keine münze"] = stats.get("keine münze", 0) + 1
		return {}
	var j := "".join(PackedStringArray(lv["map"]))
	return {"map": lv["map"], "sol": lv["sol"], "fast": lv["fast"], "score": float(res["score"]), "coins": lv["coins"],
		"gates": j.count("A"), "mech": mech, "py": _row_of(lv["map"], "P"), "ey": _row_of(lv["map"], "E")}


## Setzt P an den linken und E an den rechten Rand (in einer zufälligen freien
## Zeile) und polstert die Karte um je eine Spalte: dort liegt nur das Pfadfeld.
func _edges(map: Array) -> Array:
	var g: Array = []
	for row in map:
		g.append((row as String).replace("P", "_").replace("E", "_").split(""))
	var left: Array = []
	var right: Array = []
	for y in H:
		if g[y][0] == "_" and g[y][1] == "_":
			left.append(y)
		if g[y][W - 1] == "_" and g[y][W - 2] == "_":
			right.append(y)
	if left.is_empty() or right.is_empty():
		return []
	var py: int = left[gen.rng.randi() % left.size()]
	var ey: int = right[gen.rng.randi() % right.size()]
	g[py][0] = "P"
	g[ey][W - 1] = "E"
	var out: Array = []
	for y in H:
		out.append(("_" if y == py else " ") + "".join(g[y]) + ("_" if y == ey else " "))
	return out


func _row_of(m: Array, c: String) -> int:
	for y in m.size():
		if (m[y] as String).contains(c):
			return y
	return -1


## Spiegelt eine Kammer waagerecht (Förderbänder drehen mit).
func _mirror(m: Array) -> Array:
	var out: Array = []
	for row in m:
		var s := ""
		for i in range((row as String).length() - 1, -1, -1):
			var c: String = row[i]
			s += {">": "<", "<": ">"}.get(c, c)
		out.append(s)
	return out


func _mirror_moves(s: String) -> String:
	return s.replace("R", "#").replace("L", "R").replace("#", "L")


## Baut die Riesenkarte. Reihenfolge: leichteste Kammer zuerst.
func _assemble(pick: Array) -> Dictionary:
	var order: Array = pick.duplicate()
	order.sort_custom(func(a, b): return a["score"] < b["score"])
	# Gleiche Zeile für Ziel und nächsten Start ergäbe einen geraden Pfad, durch den
	# Kisten geschoben werden könnten – dann umsortieren.
	var ok := false
	for attempt in 40:
		ok = order[0]["ey"] != order[1]["py"] and order[2]["ey"] != order[3]["py"] and order[4]["ey"] != order[5]["py"]
		if ok:
			break
		var i: int = gen.rng.randi() % SLOTS
		var k: int = gen.rng.randi() % SLOTS
		var t = order[i]
		order[i] = order[k]
		order[k] = t
	if not ok:
		return {}
	var mw := 7 + 2 * W
	var mh := 3 * H + 4
	var grid: Array = []
	for y in mh:
		var r: Array = []
		r.resize(mw)
		r.fill(" ")
		grid.append(r)
	var col_x := [2, 5 + W]
	# Platz -> (Reihe, Spalte, gespiegelt)
	var slots := [[0, 0, false], [0, 1, false], [1, 1, true], [1, 0, true], [2, 0, false], [2, 1, false]]
	var sol := ""
	var fast := ""
	var gate_id := 0
	var score := 0.0
	var coins := 0
	var exits: Array = []     # Ziel jeder Kammer (Weltkoordinaten)
	var entries: Array = []   # Start jeder Kammer
	var sols: Array = []
	var fasts: Array = []
	for i in SLOTS:
		var ch: Dictionary = order[i]
		var m: Array = ch["map"]
		var mirrored: bool = slots[i][2]
		if mirrored:
			m = _mirror(m)
		var x0: int = col_x[slots[i][1]]
		var y0: int = slots[i][0] * (H + 2)
		var gid := -1
		if ch["gates"] == 1:
			gid = gate_id
			gate_id += 1
		for y in H:
			var row: String = m[y]
			for x in W:
				var c: String = row[x + 1]
				if gid >= 0:
					if c == "A":
						c = GATE_CH[gid]
					elif c == "1":
						c = BTN_CH[gid]
				if c == "P":
					entries.append(Vector2i(x0 + x, y0 + y))
					if i > 0:
						c = "_"
				elif c == "E":
					exits.append(Vector2i(x0 + x, y0 + y))
					if i < SLOTS - 1:
						c = "_"
				grid[y0 + y][x0 + x] = c
		var s: String = ch["sol"]
		var f: String = ch["fast"]
		if mirrored:
			s = _mirror_moves(s)
			f = _mirror_moves(f)
		score += float(ch["score"])
		coins += int(ch["coins"])
		sols.append(s)
		fasts.append(f)
	for i in SLOTS:
		sol += sols[i]
		fast += fasts[i]
		if i < SLOTS - 1:
			var walk := _corridor(grid, exits[i], entries[i + 1], i)
			sol += walk
			fast += walk
	var out: Array = []
	for r in grid:
		out.append("".join(r))
	var lv := {"map": out, "sol": sol, "fast": fast, "score": snappedf(score, 0.1), "coins": coins}
	if not _replay(out, sol, true) or not _replay(out, fast, false):
		print("  Nachspielen fehlgeschlagen")
		return {}
	return lv


## Pfad von Ziel i zum Start i+1: 2 Felder hinaus, senkrecht, 2 Felder weiter
## (innen) bzw. zurück (am Rand). Trägt die Felder ein, gibt die Zugfolge zurück.
func _corridor(grid: Array, from: Vector2i, to: Vector2i, i: int) -> String:
	var dx := 1 if i in [0, 1, 4] else -1
	var back := i in [1, 3]
	var hl := "R" if dx > 0 else "L"
	var bl := "L" if dx > 0 else "R"
	var cx := from.x + 2 * dx
	grid[from.y][from.x + dx] = "_"
	var moves := hl + hl
	var y := from.y
	while y != to.y:
		grid[y][cx] = "_"
		var sy := signi(to.y - y)
		moves += "D" if sy > 0 else "U"
		y += sy
	grid[y][cx] = "_"
	var nx := cx - dx if back else cx + dx
	grid[to.y][nx] = "_"
	moves += (bl + bl) if back else (hl + hl)
	assert(nx + (nx - cx) == to.x)
	return moves


func _replay(map: Array, moves: String, need_all: bool) -> bool:
	var b = BoardScript.new()
	b.load_map(map, [])
	for k in moves.length():
		var ev: Dictionary = b.try_move(b.MOVES[moves[k]])
		if not ev["moved"]:
			return false
		if ev["won"]:
			return k == moves.length() - 1 and (not need_all or b.coins.is_empty())
	return false


func _write(found_in: Array, out_name: String) -> void:
	var found := found_in.duplicate()
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) < float(b["score"]))
	var out := "extends RefCounted\n## Automatisch erzeugt von tools/giant_run.gd – nicht von Hand ändern.\n\nconst LEVELS := [\n"
	for lv in found:
		out += "\t{\"sol\": \"%s\", \"fast\": \"%s\", \"score\": %s, \"giant\": true, \"map\": [\n" % [lv["sol"], lv["fast"], str(lv["score"])]
		for row in lv["map"]:
			out += "\t\t\"%s\",\n" % row
		out += "\t]},\n"
	out += "]\n"
	var f := FileAccess.open("res://data/%s.gd" % out_name, FileAccess.WRITE)
	f.store_string(out)
	f.close()
