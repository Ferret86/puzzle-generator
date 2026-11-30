extends RefCounted
## Baukasten für zufällige Level: Inseln mit Flüssen, Hecken, Toren, Kisten und
## Münzen, gelöst per Breitensuche mit den echten Spielregeln.

const BoardScript := preload("res://scripts/board.gd")
const Rater := preload("res://tools/rater.gd")

const DIRS := {"R": Vector2i(1, 0), "L": Vector2i(-1, 0), "D": Vector2i(0, 1), "U": Vector2i(0, -1)}
const GATES := ["A", "D", "C"]
const BUTTONS := ["1", "2", "3"]
var state_cap := 60000  # --cap=N  Suchgrenze der Breitensuche (größere Level brauchen mehr)

var rng := RandomNumberGenerator.new()
var opt_crumble := 0   # --crumble=N  bis zu N Bröselplatten je Level
var opt_ice := 0       # --ice=N      bis zu N Eisflächen je Level
var opt_tele := 0      # --tele=N     bis zu N Teleporter-Paare je Level
var opt_cloud := 0     # --cloud=N    Wolken und Wolkenschalter (bis zu N Wolken je Sorte)
var opt_belt := 0      # --belt=N     bis zu N Förderbänder je Level
var opt_ramp := 0      # --ramp=N     bis zu N Plateaus (Höhenstufen) mit Rampen
var opt_tide := 0      # --tide=N     Watt: Flüsse werden zu Prielen, dazu bis zu N Wattflächen
var opt_ghost := 0     # --ghost=1    Geisterwürfel, der gespiegelt mitläuft (mehr Tore, weniger Kisten)
var opt_caramel := 0   # --caramel=N  bis zu N Karamell-Pfützen (1–3 Felder) je Level
var opt_shroom := 0    # --shroom=N   bis zu N Sprungpilze, meist direkt vor Fluss oder Hecke
var opt_tricky := 0    # --tricky=1   nur Level, die NICHT mit geradeaus geschobenen Kisten lösbar sind
var opt_light := 0     # --light=1    Kristalltore mit Lampe, Spiegelkiste und Kristall statt Knopf
var light_cells := {}   # Felder von Lampe, Strahl, Spiegelkiste und Kristall (bleiben eben)
var last_h: Array = [] # Höhenzeilen des zuletzt gebauten Kandidaten
var size_w := Vector2(9, 15)   # --w0/--w1  Breite bei leicht/schwer
var size_h := Vector2(6, 9)    # --h0/--h1  Höhe bei leicht/schwer
var debug := false
var req_states := 0   # Mindestgröße des Suchraums (0 = egal) – Maß für echte Knobelei
var req_turns := 0    # Mindestzahl Kistenkurven (zusätzlich zur t-Regel)
var req_pushes := 0   # Mindestzahl Kistenstöße
var req_crates := 0   # Mindestzahl Kisten
var fast_checks := false  # Rätselwerkstatt: Prüfungen mit Tiefengrenze
var main_states := 0  # besuchte Zustände der Hauptsuche im letzten Versuch
var last_states := 0  # besuchte Zustände der letzten Suche
var debug_shown := 0


## Ein Versuch: baut einen Kandidaten für Schwierigkeit t und prüft ihn.
## Ergebnis: {"lv": Level} bei Erfolg, sonst {"why": Grund} (leer = Kandidat unbrauchbar).
func attempt(t: float, len0: float, len1: float) -> Dictionary:
	var map := _candidate(t)
	if map.is_empty():
		return {"why": "kandidat"}
	var hrows: Array = last_h
	var sol := _solve(map, hrows, true)
	main_states = last_states
	if sol == "" and debug and debug_shown < 3:
		debug_shown += 1
		for r in map.size():
			print(map[r], "   ", hrows[r] if r < hrows.size() else "")
		print("")
	if sol == "" or sol.length() < int(lerpf(len0, len1, t)):
		return {"why": "unlösbar/kurz" if sol == "" else "zu kurz"}
	if req_states > 0 and main_states < req_states:
		return {"why": "zu einfach (Suchraum)"}
	# Die neue Mechanik soll auch wirklich vorkommen
	var joined := "".join(PackedStringArray(map))
	if req_crates > 0 and joined.count("B") + joined.count("M") + joined.count("N") < req_crates:
		return {"why": "zu wenig kisten"}
	if opt_light > 0 and not joined.contains("G"):
		return {"why": ""}
	if (opt_crumble > 0 and not joined.contains("x")) or (opt_ice > 0 and not joined.contains("i")) or (opt_tele > 0 and joined.count("7") != 2) or (opt_cloud > 0 and not (joined.contains("k") and joined.contains("u"))):
		return {"why": ""}
	if opt_caramel > 0 and not _caramel_matters(map, hrows, sol):
		return {"why": "karamell egal"}
	if opt_belt > 0 and not _rides_belt(map, sol):
		return {"why": ""}
	if opt_ramp > 0 and not _uses_ramp(map, hrows, sol):
		return {"why": "ohne rampe"}
	if opt_tide > 0 and not _uses_tide(map, hrows, sol):
		return {"why": "ohne watt"}
	var lv := {"map": map, "sol": sol}
	if not hrows.is_empty():
		lv["h"] = hrows
	# Schnellster Weg ins Ziel (Münzen egal) – das Zugziel für den dritten Stern
	var fast := _solve(map, hrows, false)
	if opt_tide > 0 and fast.length() * 5 < sol.length() * 2:
		return {"why": "ziel zu nah"}
	if opt_shroom > 0:
		var hops := _shroom_info(map, hrows, sol)
		if hops < 0:
			return {"why": "pilz egal"}
		if opt_tricky > 0:
			if hops < roundi(lerpf(1.0, 3.0, t)):
				return {"why": "zu wenig hüpfen"}
			if Rater.solve(map, hrows, false, true, state_cap * (1 if fast_checks else 3)) != "":
				return {"why": "geradeaus lösbar"}
	elif opt_ghost > 0:
		var ginfo := _ghost_info(map, hrows, sol)
		if ginfo < 0:
			return {"why": "geist egal"}
		if opt_tricky > 0 and ginfo < roundi(lerpf(1.0, 3.0, t)):
			return {"why": "geist zu einfach"}
	elif opt_tricky > 0:
		if Rater.solve(map, hrows, false, true, state_cap * (1 if fast_checks else 3)) != "":
			return {"why": "geradeaus lösbar"}
		var info := Rater.push_info(map, hrows, fast)
		if info["pushes"] < maxi(req_pushes, roundi(lerpf(3.0, 10.0, t))) or info["turns"] < maxi(req_turns, roundi(lerpf(1.0, 4.0, t))):
			return {"why": "zu wenig schieben"}
	if fast != "":
		lv["fast"] = fast
	return {"lv": lv}

func _candidate(t: float) -> Array:
	light_cells.clear()
	var w := int(round(lerpf(size_w.x, size_w.y, t))) + rng.randi_range(-1, 1)
	var h := int(round(lerpf(size_h.x, size_h.y, t))) + rng.randi_range(-1, 1)
	var g: Array = []
	for y in h:
		var row: Array = []
		for x in w:
			row.append("_")
		g.append(row)
	# Ecken abschneiden, damit die Insel nicht wie ein Rechteck aussieht
	for corner in 4:
		var cx := rng.randi_range(0, 2)
		var cy := rng.randi_range(0, 2)
		if cx + cy > 3:
			cy = 1
		for y in cy:
			for x in cx:
				var px := x if corner % 2 == 0 else w - 1 - x
				var py := y if corner < 2 else h - 1 - y
				g[py][px] = " "

	# Barrieren (Fluss oder Hecke mit Tor) teilen die Insel in Abschnitte
	# Breitere Inseln bekommen mehr Abschnitte
	var want := clampi(1 + int(t * 2.6 + rng.randf() * 0.9) + maxi(0, (w - 15) / 4), 1, 6)
	var cols: Array = []
	for n in 40:
		if cols.size() >= want:
			break
		var x := rng.randi_range(3, w - 4)
		var ok := true
		for c in cols:
			if absi(c - x) < 4:
				ok = false
		if ok:
			cols.append(x)
	if cols.is_empty():
		return []
	cols.sort()
	# Jede Barriere darf einmal um ein Feld versetzt verlaufen (lo/hi = belegte Spalten)
	var lo: Array = []
	var hi: Array = []
	var shift_row: Array = []
	var shift_dx: Array = []
	for x in cols:
		var dx := 0
		if rng.randf() < 0.6:
			dx = -1 if rng.randf() < 0.5 else 1
		shift_dx.append(dx)
		shift_row.append(rng.randi_range(2, h - 3))
		lo.append(mini(x, x + dx))
		hi.append(maxi(x, x + dx))
	var bounds_l: Array = [-1] + hi
	var bounds_r: Array = lo + [w]
	var bounds: Array = [bounds_l, bounds_r]
	var walls := 0
	var barriers: Array = []
	for bi in cols.size():
		var x: int = cols[bi]
		var is_wall := walls < 3 and rng.randf() < (0.8 if opt_ghost > 0 else 0.45)
		var mark := "H" if is_wall else "~"
		var sy: int = shift_row[bi]
		var x2: int = x + int(shift_dx[bi])
		for y in h:
			if y <= sy and g[y][x] != " ":
				g[y][x] = mark
			if y >= sy and g[y][x2] != " ":
				g[y][x2] = mark
		if is_wall:
			var spots: Array = []
			for y in h:
				if y == sy:
					continue
				var bx := x if y < sy else x2
				if g[y][bx] == "H" and g[y][bx - 1] == "_" and g[y][bx + 1] == "_":
					spots.append(Vector2i(bx, y))
			if spots.is_empty():
				return []
			var gate: Vector2i = spots[rng.randi() % spots.size()]
			var lit := opt_light > 0 and (walls == 0 or rng.randf() < 0.5)
			g[gate.y][gate.x] = "G" if lit else GATES[walls]
			barriers.append({"wall": true, "id": walls, "light": lit})
			walls += 1
		else:
			barriers.append({"wall": false})

	if not _place(g, "P", 0, bounds, false):
		return []
	if not _place(g, "E", cols.size(), bounds, false):
		return []
	for bi in barriers.size():
		var b: Dictionary = barriers[bi]
		var region := bi
		if bi > 0 and rng.randf() < 0.4 * t:
			region = rng.randi_range(0, bi)
		if not (opt_ghost > 0 and b["wall"] and rng.randf() < 0.6) and not _place(g, "B", region, bounds, true):
			return []
		if b["wall"] and b.get("light", false):
			if not _place_light(g, bi, bounds):
				return []
		elif b["wall"]:
			var breg := bi if rng.randf() > 0.3 else rng.randi_range(0, bi)
			if not _place(g, BUTTONS[b["id"]], breg, bounds, true):
				return []
	if rng.randf() < t * 0.6:
		_place(g, "B", rng.randi_range(0, cols.size()), bounds, true)

	var regions := cols.size() + 1
	var blockers := int(w * h * lerpf(0.04, 0.11, t))
	for n in blockers:
		_place(g, "T" if rng.randf() < 0.6 else "R", rng.randi() % regions, bounds, false)
	for n in int(t * 3.0 * rng.randf()):
		_place(g, "~", rng.randi() % regions, bounds, true)
	for n in 2 + int(t * 3.0) + rng.randi_range(0, 1):
		_place(g, "c", rng.randi() % regions, bounds, false)
	if opt_crumble > 0:
		for n in rng.randi_range(2, maxi(2, int(opt_crumble * (0.5 + t * 0.5)))):
			_place(g, "x", rng.randi() % regions, bounds, false)
	for n in rng.randi_range(mini(1, opt_ice), opt_ice):
		var iw := rng.randi_range(2, 5)
		var ih := rng.randi_range(2, 4)
		var ix := rng.randi_range(0, w - iw)
		var iy := rng.randi_range(0, h - ih)
		for y in range(iy, iy + ih):
			for x in range(ix, ix + iw):
				if g[y][x] == "_":
					g[y][x] = "i"

	# Wolken: Flussfelder werden zu Wolken, die erst nach dem Schalter oben sind;
	# einige Wiesenfelder werden zu Wolken, die nach dem Schalter verschwinden.
	if opt_cloud > 0:
		var river: Array = []
		for y in h:
			for x in w:
				if g[y][x] == "~":
					river.append(Vector2i(x, y))
		for n in mini(river.size(), rng.randi_range(1, opt_cloud)):
			var rp: Vector2i = river.pop_at(rng.randi() % river.size())
			g[rp.y][rp.x] = "u"
		for n in rng.randi_range(1, opt_cloud):
			_place(g, "o", rng.randi() % regions, bounds, false)
		for n in rng.randi_range(1, 2):
			_place(g, "k", rng.randi() % regions, bounds, false)

	# Förderbänder: gerade Bahnen, gern auch quer über den Fluss
	if opt_belt > 0:
		var arrows := {Vector2i(1, 0): ">", Vector2i(-1, 0): "<", Vector2i(0, -1): "^", Vector2i(0, 1): "v"}
		var placed := 0
		for n in 60:
			if placed >= rng.randi_range(1, opt_belt):
				break
			var dir: Vector2i = arrows.keys()[rng.randi() % 4]
			var x0 := rng.randi_range(0, w - 1)
			var y0 := rng.randi_range(0, h - 1)
			var blen := rng.randi_range(2, 5)
			var cells: Array = []
			var q := Vector2i(x0, y0)
			for i in blen:
				if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or not (g[q.y][q.x] in ["_", "~"]):
					break
				cells.append(q)
				q += dir
			# Das Band muss auf Wiese enden, sonst landet man im Nichts
			if cells.size() < 2 or q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or g[q.y][q.x] == " ":
				continue
			for c in cells:
				g[c.y][c.x] = arrows[dir]
			placed += 1

	# Teleporter-Paare verbinden meist zwei verschiedene Abschnitte
	for n in rng.randi_range(mini(1, opt_tele), opt_tele):
		var ch := str(7 + n)
		var ra := rng.randi() % regions
		var rb := rng.randi() % regions
		if regions > 1 and rb == ra and rng.randf() < 0.8:
			rb = (ra + 1 + rng.randi() % (regions - 1)) % regions
		if not _place(g, ch, ra, bounds, false) or not _place(g, ch, rb, bounds, false):
			return []

	if opt_tide > 0:
		_add_watt(g, w, h)
	if opt_ghost > 0 and not _place(g, "g", rng.randi() % regions, bounds, false):
		return []
	for n in rng.randi_range(mini(1, opt_caramel), opt_caramel):
		_add_caramel(g, w, h)
	if opt_shroom > 0:
		_add_shrooms(g, w, h, rng.randi_range(1, opt_shroom))

	last_h = []
	if opt_ramp > 0 and not _add_plateaus(g, w, h):
		return []
	# Watt gibt es nur ganz unten am Wasser
	for y in last_h.size():
		for x in w:
			if g[y][x] == "w" and (last_h[y] as String)[x] != "0":
				g[y][x] = "_"

	var out: Array = []
	for row in g:
		out.append("".join(PackedStringArray(row)))
	return out


## Hebt rechteckige Plateaus um eine Stufe an (auch übereinander) und baut
## Rampen hinauf. Rampen entstehen nur auf freier Wiese vor dem Plateau.
func _add_plateaus(g: Array, w: int, h: int) -> bool:
	var hg: Array = []
	for y in h:
		var row: Array = []
		row.resize(w)
		row.fill(0)
		hg.append(row)
	var rects: Array = []
	for n in 40:
		if rects.size() >= rng.randi_range(1, opt_ramp):
			break
		var pw := rng.randi_range(3, maxi(3, w / 2))
		var ph := rng.randi_range(2, maxi(2, h - 3))
		var px := rng.randi_range(0, w - pw)
		var py := rng.randi_range(0, h - ph)
		var base: int = hg[py][px]
		var ok := true
		for y in range(py, py + ph):
			for x in range(px, px + pw):
				if hg[y][x] != base:
					ok = false
		for lc in light_cells:
			if Rect2i(px, py, pw, ph).has_point(lc):
				ok = false
		if not ok or base >= 2:
			continue
		for y in range(py, py + ph):
			for x in range(px, px + pw):
				hg[y][x] = base + 1
		rects.append(Rect2i(px, py, pw, ph))
	if rects.is_empty():
		return false
	# Jedes Plateau bekommt ein bis zwei Rampen: Feld auf Höhe k vor dem
	# Plateau (Höhe k+1), dahinter wieder Höhe k
	var dirs := {Vector2i(1, 0): "r", Vector2i(-1, 0): "l", Vector2i(0, -1): "n", Vector2i(0, 1): "s"}
	var bad := ["T", "R", "H", "~", " "]
	var used := {}
	for rect in rects:
		var spots: Array = []
		for y in h:
			for x in w:
				if g[y][x] != "_" or used.has(Vector2i(x, y)) or light_cells.has(Vector2i(x, y)):
					continue
				for d in dirs:
					var hi: Vector2i = Vector2i(x, y) + d
					var lo: Vector2i = Vector2i(x, y) - d
					if not (rect as Rect2i).has_point(hi):
						continue
					if lo.x < 0 or lo.y < 0 or lo.x >= w or lo.y >= h:
						continue
					var k: int = hg[y][x]
					if hg[hi.y][hi.x] == k + 1 and hg[lo.y][lo.x] == k and not (g[hi.y][hi.x] in bad) and not (g[lo.y][lo.x] in bad):
						spots.append([Vector2i(x, y), dirs[d]])
		if spots.is_empty():
			return false
		for n in rng.randi_range(1, 2):
			if spots.is_empty():
				break
			var sp: Array = spots.pop_at(rng.randi() % spots.size())
			var c: Vector2i = sp[0]
			if used.has(c):
				continue
			g[c.y][c.x] = sp[1]
			used[c] = true
	for y in h:
		var line := ""
		for x in w:
			line += str(hg[y][x])
		last_h.append(line)
	return true


## Lampe, Spiegelkiste und Kristall in einem Abschnitt: Der Strahl der Lampe
## läuft über freie Felder; an einer Stelle muss die Spiegelkiste hinein, damit
## das Licht um die Ecke auf den Kristall fällt. Die Kiste steht anfangs daneben.
func _place_light(g: Array, region: int, bounds: Array) -> bool:
	var h := g.size()
	var w: int = (g[0] as Array).size()
	var lo := int(bounds[0][region]) + 1
	var hi := int(bounds[1][region])
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	var lamp_ch := {Vector2i(1, 0): "Y", Vector2i(-1, 0): "y", Vector2i(0, -1): "Z", Vector2i(0, 1): "z"}
	var clear := ["_", "c", "~"]
	var inside := func(q: Vector2i) -> bool: return q.x >= lo and q.x < hi and q.y >= 0 and q.y < h
	for attempt in 80:
		var lp := Vector2i(rng.randi_range(lo, hi - 1), rng.randi_range(0, h - 1))
		if g[lp.y][lp.x] != "_":
			continue
		var d: Vector2i = dirs[rng.randi() % 4]
		var cells: Array = []
		var q := lp + d
		while inside.call(q) and g[q.y][q.x] in clear:
			cells.append(q)
			q += d
		if cells.size() < 3:
			continue
		var turn: Vector2i = cells[rng.randi_range(1, cells.size() - 1)]
		if g[turn.y][turn.x] != "_":
			continue
		var e := Vector2i(d.y, d.x) if rng.randf() < 0.5 else Vector2i(-d.y, -d.x)
		var dist := rng.randi_range(2, 4)
		var c := turn
		var ok := true
		for i in dist:
			c += e
			if not inside.call(c) or not (g[c.y][c.x] in clear) or (i == dist - 1 and g[c.y][c.x] != "_"):
				ok = false
				break
		if not ok:
			continue
		# Startplatz der Spiegelkiste: nahe der Knickstelle, nicht im Strahl, rundum Boden
		var spots: Array = []
		for y in range(turn.y - 3, turn.y + 4):
			for x in range(turn.x - 3, turn.x + 4):
				var m := Vector2i(x, y)
				var md := absi(x - turn.x) + absi(y - turn.y)
				if md < 1 or md > 3 or not inside.call(m) or m == c or cells.has(m) or g[y][x] != "_":
					continue
				if x <= 0 or y <= 0 or x >= w - 1 or y >= h - 1:
					continue
				if g[y][x - 1] == " " or g[y][x + 1] == " " or g[y - 1][x] == " " or g[y + 1][x] == " ":
					continue
				spots.append(m)
		if spots.is_empty():
			continue
		var mp: Vector2i = spots[rng.randi() % spots.size()]
		g[lp.y][lp.x] = lamp_ch[d]
		g[c.y][c.x] = "K"
		light_cells[lp] = true
		light_cells[mp] = true
		var q2 := lp
		while q2 != turn:
			q2 += d
			light_cells[q2] = true
		q2 = turn
		while q2 != c:
			q2 += e
			light_cells[q2] = true
		g[mp.y][mp.x] = "M" if e == Vector2i(-d.y, -d.x) else "N"
		return true
	return false


## Flüsse werden (meist) zu breiten Prielen aus Watt, dazu kommen Wattflächen
## auf der Wiese. Münzen, Start und Ziel bleiben auf festem Boden.
func _add_watt(g: Array, w: int, h: int) -> void:
	var cols := {}
	for y in h:
		for x in w:
			if g[y][x] == "~":
				cols[x] = true
	for x in cols:
		if rng.randf() > 0.65:
			continue
		var wide_l := rng.randf() < 0.6
		var wide_r := rng.randf() < 0.5
		for y in h:
			if g[y][x] != "~":
				continue
			g[y][x] = "w"
			if wide_l and x > 0 and g[y][x - 1] == "_":
				g[y][x - 1] = "w"
			if wide_r and x < w - 1 and g[y][x + 1] == "_":
				g[y][x + 1] = "w"
	for n in rng.randi_range(1, opt_tide):
		var pw := rng.randi_range(2, 4)
		var ph := rng.randi_range(2, 3)
		var px := rng.randi_range(0, w - pw)
		var py := rng.randi_range(0, h - ph)
		for y in range(py, py + ph):
			for x in range(px, px + pw):
				if g[y][x] == "_":
					g[y][x] = "w"


## Betritt die Lösung das Watt (oder versinkt dort eine Kiste)?
func _uses_tide(map: Array, hrows: Array, sol: String) -> bool:
	var board = BoardScript.new()
	board.load_map(map, hrows)
	for ch in sol:
		var ev: Dictionary = board.try_move(board.MOVES[ch])
		if board.watt.has(board.player) or not (ev.get("flooded", []) as Array).is_empty():
			return true
		if ev.has("push_to") and board.watt.has(ev["push_to"]):
			return true
	return false


## Benutzt die Lösung mindestens eine Rampe?
func _uses_ramp(map: Array, hrows: Array, sol: String) -> bool:
	var board = BoardScript.new()
	board.load_map(map, hrows)
	for ch in sol:
		board.try_move(board.MOVES[ch])
		if board.ramps.has(board.player):
			return true
	return false


## Setzt ein Zeichen auf ein freies Wiesenfeld des Abschnitts.
## interior = nur Felder, die rundum Boden haben (wichtig für schiebbare Kisten).
func _place(g: Array, ch: String, region: int, bounds: Array, interior: bool) -> bool:
	var h := g.size()
	var w: int = (g[0] as Array).size()
	var free: Array = []
	for y in h:
		for x in range(int(bounds[0][region]) + 1, int(bounds[1][region])):
			if g[y][x] != "_":
				continue
			if interior:
				if x <= 0 or y <= 0 or x >= w - 1 or y >= h - 1:
					continue
				if g[y][x - 1] == " " or g[y][x + 1] == " " or g[y - 1][x] == " " or g[y + 1][x] == " ":
					continue
			free.append(Vector2i(x, y))
	if free.is_empty():
		return false
	var p: Vector2i = free[rng.randi() % free.size()]
	g[p.y][p.x] = ch
	return true


## Sprungpilze: meist direkt vor einem Fluss oder einer Hecke, sodass man (oder
## eine Kiste) darüber hinweg auf Wiese landet; ab und zu irgendwo auf der Wiese.
func _add_shrooms(g: Array, w: int, h: int, want: int) -> void:
	var placed := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for attempt in 120:
		if placed >= want:
			return
		var p := Vector2i(rng.randi_range(0, w - 1), rng.randi_range(0, h - 1))
		if g[p.y][p.x] != "_":
			continue
		if rng.randf() < 0.75:
			var d: Vector2i = dirs[rng.randi() % 4]
			var b := p + d
			var l := p + d * 2
			if l.x < 0 or l.y < 0 or l.x >= w or l.y >= h:
				continue
			if not (g[b.y][b.x] in ["H", "~", "T", "R"]) or not (g[l.y][l.x] in ["_", "c"]):
				continue
		g[p.y][p.x] = "m"
		placed += 1


## Pilze: -1, wenn sie unwichtig sind (ohne sie gleich schnell lösbar),
## sonst wie oft in der Lösung gehüpft oder eine Kiste geschleudert wird.
func _shroom_info(map: Array, hrows: Array, sol: String) -> int:
	# Erst nachspielen (billig): ohne Hüpfer in der Lösung sind die Pilze sicher egal
	var board = BoardScript.new()
	board.load_map(map, hrows)
	var n := 0
	for ch in sol:
		var ev: Dictionary = board.try_move(board.MOVES[ch])
		n += (ev.get("hops", []) as Array).size() + (ev.get("crate_hops", []) as Array).size()
	if n == 0:
		return -1
	if fast_checks:
		return n  # Werkstatt: Hüpfen in der Lösung genügt (die teure Gegenprobe entfällt)
	var plain: Array = []
	for r in map:
		plain.append((r as String).replace("m", "_"))
	# fast_checks: nur Lösungen ohne sie bis 2 Züge länger suchen (viel schneller;
	# ist der Umweg größer, gelten sie als wichtig)
	var s2 := _solve(plain, hrows, true, sol.length() + 2 if fast_checks else 0)
	if s2 != "" and s2.length() >= sol.length() - 1:
		return -1
	return n


## Karamell-Pfütze aus 1–3 benachbarten Wiesenfeldern.
func _add_caramel(g: Array, w: int, h: int) -> void:
	for attempt in 30:
		var p := Vector2i(rng.randi_range(0, w - 1), rng.randi_range(0, h - 1))
		if g[p.y][p.x] != "_":
			continue
		g[p.y][p.x] = "q"
		var c := p
		for k in rng.randi_range(0, 2):
			var d: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rng.randi() % 4]
			var n := c + d
			if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and g[n.y][n.x] == "_":
				g[n.y][n.x] = "q"
				c = n
		return


## Geist: -1, wenn er unwichtig ist (ohne ihn gleich schnell lösbar),
## sonst die Anzahl der Züge, in denen er an etwas hängen bleibt (Kniff zum Versetzen).
func _ghost_info(map: Array, hrows: Array, sol: String) -> int:
	var plain: Array = []
	for r in map:
		plain.append((r as String).replace("g", "_"))
	# fast_checks: nur Lösungen ohne sie bis 2 Züge länger suchen (viel schneller;
	# ist der Umweg größer, gelten sie als wichtig)
	var s2 := _solve(plain, hrows, true, sol.length() + 2 if fast_checks else 0)
	if s2 != "" and s2.length() >= sol.length() - 1:
		return -1
	var board = BoardScript.new()
	board.load_map(map, hrows)
	var n := 0
	for ch in sol:
		var ev: Dictionary = board.try_move(board.MOVES[ch])
		if ev.get("ghost_blocked", false):
			n += 1
	return n


## Spielt der Karamell eine Rolle? Ohne ihn muss die Lösung anders (kürzer) sein.
func _caramel_matters(map: Array, hrows: Array, sol: String) -> bool:
	if not "".join(PackedStringArray(map)).contains("q"):
		return false
	var plain: Array = []
	for r in map:
		plain.append((r as String).replace("q", "_"))
	var s2 := _solve(plain, hrows, true)
	return s2 == "" or s2.length() < sol.length() - 1


## Fährt die Lösung mindestens einmal mit einem Förderband?
func _rides_belt(map: Array, sol: String) -> bool:
	var board = BoardScript.new()
	board.load_map(map)
	for ch in sol:
		var ev: Dictionary = board.try_move(board.MOVES[ch])
		if ev.has("belt_at"):
			return true
	return false


## Kürzeste Lösung mit allen Münzen (need_all) bzw. schnellster Weg ins Ziel ("" = keine).
## max_len > 0: nur Lösungen bis zu dieser Länge suchen (bricht viel früher ab).
func _solve(map: Array, hrows: Array = [], need_all := true, max_len := 0) -> String:
	var board = BoardScript.new()
	board.load_map(map, hrows)
	var snaps: Array = [board.snapshot()]
	var paths: Array = [""]
	var seen := {board.key(): true}
	var head := 0
	while head < snaps.size():
		var snap: Dictionary = snaps[head]
		var path: String = paths[head]
		head += 1
		last_states = seen.size()
		if max_len > 0 and path.length() >= max_len:
			return ""
		for letter in board.moves():
			board.restore(snap)
			var ev: Dictionary = board.try_move(board.MOVES[letter])
			if not ev["moved"]:
				continue
			if ev["won"]:
				if not need_all or board.coins.is_empty():
					return path + letter
				continue
			var k: String = board.key()
			if seen.has(k):
				continue
			seen[k] = true
			snaps.append(board.snapshot())
			paths.append(path + letter)
		if seen.size() > state_cap:
			return ""
	return ""
