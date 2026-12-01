extends RefCounted
## Level-Schmiede: bewertet Karten nach echter Knobel-Schwierigkeit (nicht nur
## nach Zugzahl), verbessert sie Schritt für Schritt und legt Münzen als kleine
## Bonus-Rätsel an Stellen, die eine Extra-Idee verlangen.
##
## Maße (aus dem vollständigen Zustandsgraphen):
##   traps     – Züge entlang der besten Lösung, die in eine Sackgasse führen
##               (danach ist das Level nicht mehr lösbar)
##   trap_spots – Stellen der Lösung, an denen mindestens eine Falle lauert
##   dead      – Anteil aller erreichbaren Zustände, die Sackgassen sind
##   switches  – wie oft zwischen verschiedenen Kisten gewechselt wird (Reihenfolge)
##   backs     – Kisten, die später in Gegenrichtung zurückgeschoben werden (Umwege)
##   turns     – Richtungswechsel einer Kiste
##   states    – Größe des Suchraums

const BoardScript := preload("res://scripts/board.gd")
const LETTERS := ["R", "L", "D", "U", "W"]
## Diese Zeichen darf die Schmiede auf freie Wiese versetzen.
const MOVABLE := ["B", "1", "2", "3", "x", "i", "m", "q", "k", "o", "T", "R", "M", "N", "K", "7", "8", "9"]

var rng := RandomNumberGenerator.new()
var cap := 120000


# ───────────────────────── Analyse ─────────────────────────

## Vollständige Breitensuche + Rückwärtssuche. need_all: Sieg nur mit allen Münzen.
## Ergebnis "ok" = false, wenn unlösbar oder die Suchgrenze erreicht wurde.
func analyze(map: Array, hrows: Array, need_all := true) -> Dictionary:
	var board = BoardScript.new()
	board.load_map(map, hrows)
	var moves: Array = board.moves().keys()
	var snaps: Array = [board.snapshot()]
	var keys := {board.key(): 0}
	var succ: Array = []          # je Zustand: PackedInt32Array (ziel * 8 + buchstabe)
	var win_letter := PackedInt32Array()
	var ppos: Array = []
	var head := 0
	while head < snaps.size():
		board.restore(snaps[head])
		ppos.append(board.player)
		var s := PackedInt32Array()
		var wl := -1
		for li in LETTERS.size():
			var letter: String = LETTERS[li]
			if not moves.has(letter):
				continue
			board.restore(snaps[head])
			var ev: Dictionary = board.try_move(board.MOVES[letter])
			if not ev["moved"]:
				continue
			if ev["won"]:
				if not need_all or board.coins.is_empty():
					wl = li
				continue
			var k: String = board.key()
			var idx: int = keys.get(k, -1)
			if idx < 0:
				idx = snaps.size()
				keys[k] = idx
				snaps.append(board.snapshot())
			s.append(idx * 8 + li)
		succ.append(s)
		win_letter.append(wl)
		snaps[head] = null
		head += 1
		if snaps.size() > cap:
			return {"ok": false, "why": "cap"}
	var n := succ.size()
	# Rückwärts: Abstand jedes Zustands zum Sieg (-1 = Sackgasse)
	# (Packed-Arrays in einem Array sind Kopien – daher normale Arrays)
	var rev: Array = []
	rev.resize(n)
	for i in n:
		rev[i] = []
	for i in n:
		for e in (succ[i] as PackedInt32Array):
			(rev[e >> 3] as Array).append(i)
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var q := PackedInt32Array()
	for i in n:
		if win_letter[i] >= 0:
			dist[i] = 1
			q.append(i)
	var qh := 0
	while qh < q.size():
		var u := q[qh]
		qh += 1
		for v in (rev[u] as Array):
			if dist[v] < 0:
				dist[v] = dist[u] + 1
				q.append(v)
	if dist[0] < 0:
		return {"ok": false, "why": "unlösbar", "states": n}
	# Beste Lösung ablaufen, dabei Fallen zählen
	var sol := ""
	var path := PackedInt32Array([0])
	var cur := 0
	var traps := 0
	var spots := 0
	while true:
		if win_letter[cur] >= 0 and dist[cur] == 1:
			sol += LETTERS[win_letter[cur]]
			break
		var nxt := -1
		var nl := 0
		var dead_here := 0
		for e in (succ[cur] as PackedInt32Array):
			var v := e >> 3
			if dist[v] < 0:
				dead_here += 1
			elif dist[v] == dist[cur] - 1 and nxt < 0:
				nxt = v
				nl = e & 7
		traps += dead_here
		if dead_here > 0:
			spots += 1
		sol += LETTERS[nl]
		cur = nxt
		path.append(cur)
	var dead := 0
	var alive_pos := {}
	for i in n:
		if dist[i] < 0:
			dead += 1
		else:
			alive_pos[ppos[i]] = true
	var res := {"ok": true, "sol": sol, "states": n, "traps": traps, "trap_spots": spots,
		"dead": float(dead) / n, "alive_pos": alive_pos}
	res.merge(_push_stats(map, hrows, sol))
	res["walk"] = _walk_along(map, hrows, sol)
	return res


## Kistenwechsel, Rückschübe und Kurven entlang einer Zugfolge.
func _push_stats(map: Array, hrows: Array, sol: String) -> Dictionary:
	var b = BoardScript.new()
	b.load_map(map, hrows)
	var ids := {}       # Feld -> Kisten-Nummer
	for p in b.crates:
		ids[p] = ids.size()
	var last_dir := {}  # Kisten-Nummer -> Richtungen bisher
	var prev := -1
	var switches := 0
	var backs := 0
	var turns := 0
	var pushes := 0
	var used := {}
	for ch in sol:
		var d: Vector2i = b.MOVES[ch]
		var ev: Dictionary = b.try_move(d)
		if not ev.has("push_from"):
			continue
		pushes += 1
		var from: Vector2i = ev["push_from"]
		var id: int = ids.get(from, -1)
		ids.erase(from)
		if id < 0:
			continue
		used[id] = true
		if prev >= 0 and id != prev:
			switches += 1
		prev = id
		var hist: Array = last_dir.get(id, [])
		if not hist.is_empty() and hist[-1] != d:
			turns += 1
		if hist.has(-d):
			backs += 1
		hist.append(d)
		last_dir[id] = hist
		if b.crates.has(ev["push_to"]):
			ids[ev["push_to"]] = id
	return {"pushes": pushes, "switches": switches, "backs": backs, "turns": turns, "crates_used": used.size()}


## Alle Felder, die man entlang der Lösung OHNE etwas zu schieben erlaufen könnte.
func _walk_along(map: Array, hrows: Array, sol: String) -> Dictionary:
	var b = BoardScript.new()
	b.load_map(map, hrows)
	var seen := {}
	_flood(b, seen)
	for ch in sol:
		b.try_move(b.MOVES[ch])
		_flood(b, seen)
	return seen


func _flood(b, seen: Dictionary) -> void:
	var todo: Array = [b.player]
	var local := {b.player: true}
	while not todo.is_empty():
		var p: Vector2i = todo.pop_back()
		seen[p] = true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t: Vector2i = p + d
			if local.has(t) or not b._free(t, p) or b.ice.has(t) or b.belts.has(t) or b.tele.has(t) or b.mushrooms.has(t):
				continue
			local[t] = true
			todo.append(t)


## Knobel-Wert einer analysierten Karte (je höher, desto kniffliger).
static func score(a: Dictionary) -> float:
	if not a.get("ok", false):
		return -1.0
	return 3.0 * a["trap_spots"] + minf(a["traps"], 30.0) * 0.5 + 2.5 * a["switches"] \
		+ 3.0 * a["backs"] + 1.5 * a["turns"] + 0.6 * a["pushes"] \
		+ 2.0 * log(maxf(1.0, float(a["states"]))) / log(10.0) + 4.0 * a["dead"]


# ───────────────────────── Verbessern ─────────────────────────

## Verändert die Karte ein wenig: versetzt ein Objekt, setzt oder entfernt ein Hindernis.
func mutate(map: Array) -> Array:
	var g: Array = []
	for row in map:
		g.append((row as String).split(""))
	var h := g.size()
	var w: int = (g[0] as PackedStringArray).size()
	var grass: Array = []
	var movable: Array = []
	for y in h:
		for x in w:
			var c: String = g[y][x]
			if c == "_":
				grass.append(Vector2i(x, y))
			elif MOVABLE.has(c):
				movable.append(Vector2i(x, y))
	if grass.is_empty():
		return map
	var r := rng.randf()
	if r < 0.55 and not movable.is_empty():
		# Objekt auf ein freies Wiesenfeld versetzen (meist in die Nähe)
		var a: Vector2i = movable[rng.randi() % movable.size()]
		var near: Array = grass.filter(func(p: Vector2i) -> bool: return absi(p.x - a.x) + absi(p.y - a.y) <= 3)
		var pool: Array = near if not near.is_empty() and rng.randf() < 0.75 else grass
		var b: Vector2i = pool[rng.randi() % pool.size()]
		g[b.y][b.x] = g[a.y][a.x]
		g[a.y][a.x] = "_"
	elif r < 0.8:
		var b: Vector2i = grass[rng.randi() % grass.size()]
		g[b.y][b.x] = "T" if rng.randf() < 0.6 else "R"
	else:
		var trees: Array = movable.filter(func(p: Vector2i) -> bool: return g[p.y][p.x] == "T" or g[p.y][p.x] == "R")
		if trees.is_empty():
			return map
		var b: Vector2i = trees[rng.randi() % trees.size()]
		g[b.y][b.x] = "_"
	var out: Array = []
	for row in g:
		out.append("".join(row))
	return out


## Bergsteigen: behält Veränderungen, die die Karte kniffliger machen, solange
## die beste Lösung nicht länger als max_len wird. Münzen werden vorher entfernt.
## goal: ab diesem Knobelwert darf früher aufgehört werden.
func improve(map: Array, hrows: Array, iters: int, max_len: int, keep: Callable = Callable(), goal := 1e9) -> Dictionary:
	var best: Array = []
	for row in map:
		best.append((row as String).replace("c", "_"))
	var full_cap := cap
	cap = mini(full_cap, 40000)   # unbrauchbare Zufallskarten schnell verwerfen
	var ba := analyze(best, hrows, false)
	if not ba["ok"]:
		cap = full_cap
		return ba
	var bs := score(ba)
	var stale := 0
	for i in iters:
		if bs >= goal * 1.15 or stale > 40:
			break
		var m := mutate(best)
		if keep.is_valid() and not keep.call(m):
			continue
		# Veränderungen, die den Suchraum explodieren lassen, früh abbrechen
		cap = mini(full_cap, maxi(15000, int(ba["states"]) * 3))
		var a := analyze(m, hrows, false)
		stale += 1
		if not a["ok"] or (a["sol"] as String).length() > max_len:
			continue
		var s := score(a)
		if s >= bs:
			if s > bs:
				stale = 0
			best = m
			ba = a
			bs = s
	cap = full_cap
	ba["map"] = best
	ba["score"] = bs
	return ba


# ───────────────────────── Bonus-Münzen ─────────────────────────

## Legt bis zu want Münzen an Stellen, die man nur mit einer Extra-Idee erreicht
## (nicht einfach entlang der Lösung erlaufbar, und sie kosten zusätzliche
## Kistenschübe). easy: in den ersten Leveln dürfen es auch kleine Umwege sein.
## Ergebnis: {"map", "sol", "fast", "coins"} oder {} wenn nichts passt.
func place_coins(map: Array, hrows: Array, base: Dictionary, want: int, easy: bool) -> Dictionary:
	var fast: String = base["sol"]
	var walk: Dictionary = base["walk"]
	var alive: Dictionary = base["alive_pos"]
	var cands: Array = []
	var walk_cands: Array = []
	for y in map.size():
		var row: String = map[y]
		for x in row.length():
			var p := Vector2i(x, y)
			if row[x] != "_" or not alive.has(p):
				continue
			if walk.has(p):
				walk_cands.append(p)
			else:
				cands.append(p)
	cands.shuffle()
	walk_cands.shuffle()
	var cur: Array = map.duplicate()
	var cur_sol := fast
	var placed := 0
	var pool: Array = cands + (walk_cands if easy else [])
	var base_push: int = base["pushes"]
	for p in pool:
		if placed >= want:
			break
		var trial: Array = cur.duplicate()
		var row: String = trial[p.y]
		trial[p.y] = row.substr(0, p.x) + "c" + row.substr(p.x + 1)
		var a := analyze(trial, hrows, true)
		if not a["ok"]:
			continue
		var extra := (a["sol"] as String).length() - cur_sol.length()
		# Bonus-Rätsel: kostet zusätzliche Schübe, oder liegt abseits aller
		# Laufwege der Lösung (man muss erst etwas umbauen, um hinzukommen)
		var puzzle: bool = int(a["pushes"]) > base_push or (not walk.has(p) and extra >= 2)
		if not puzzle and not (easy and extra >= 3):
			continue
		cur = trial
		cur_sol = a["sol"]
		base_push = a["pushes"]
		placed += 1
	if placed == 0:
		return {}
	# Schnellster Weg auf der fertigen Karte: Münzen blockieren Kisten,
	# der Weg ohne Münzen kann also länger werden.
	var f: Dictionary = analyze(cur, hrows, false)
	if f["ok"]:
		fast = f["sol"]
	return {"map": cur, "sol": cur_sol, "fast": fast, "coins": placed}
