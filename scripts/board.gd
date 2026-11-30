extends RefCounted
## Reine Rätsel-Logik ohne Grafik. Wird vom Generator und von den Lösern benutzt,
## damit alle exakt dieselben Regeln haben.
##
## Kartenzeichen:
##   ' ' oder '.'  Leere (kein Boden)
##   '_'  Wiese          '~'  Wasser
##   'T'  Baum           'R'  Fels         'H'  Hecke   (alle blockieren)
##   'P'  Startfeld      'E'  Ziel
##   'c'  Münze          'B'  Kiste
##   '1' '2' '3'  Knopf  'A' 'D' 'C'  dazugehöriges Tor (1-A, 2-D, 3-C)
##   'x'  Bröselplatte: bricht weg, sobald der Würfel sie verlässt. Das Loch
##        verhält sich wie Wasser – eine Kiste füllt es und wird zur Brücke.
##   'i'  Eis: der Würfel (und eine geschobene Kiste) rutscht weiter, bis
##        etwas im Weg ist oder das Eis endet.
##   '7' '8' '9'  Teleporter: jedes Zeichen kommt genau zweimal vor. Wer ein
##        Feld betritt, landet auf dem Partnerfeld (wenn dort nichts steht).
##        Auch eine geschobene Kiste wird so weitergereicht.
##   'o'  Wolke (anfangs oben)   'u'  Wolke (anfangs unten = Lücke)
##   'k'  Wolkenschalter: betritt der Würfel ihn, tauschen alle Wolken
##        die Seite. Eine Kiste auf einer versinkenden Wolke fällt hinunter.
##   '>' '<' '^' 'v'  Förderband: wer darauf landet, wird in Pfeilrichtung
##        weitergetragen, bis das Band endet oder etwas im Weg ist. Läuft auch
##        über Wasser. Geschobene Kisten fahren ebenfalls mit.
##   'r' 'l' 'n' 's'  Rampe, steigt nach rechts / links / oben (Norden) / unten.
##        Optional liefert eine zweite Zeilenliste ("h") die Höhe jedes Feldes
##        (Ziffern 0–9). Zwischen zwei Feldern kommt man nur auf gleicher Höhe
##        hin und her – oder über eine Rampe, die genau eine Stufe überwindet.
##        Rampen betritt man nur längs; Kisten können nicht auf Rampen.
##   'w'  Watt: bei Ebbe trockener Sand, bei Flut Wasser. Die Gezeiten wechseln
##        alle TIDE_PERIOD Züge. Bei Flut kommt man nicht aufs Watt, und ein Zug,
##        nach dem die Flut steigt, darf nicht auf dem Watt enden. Eine Kiste
##        auf dem Watt versinkt bei Flut und wird zur Brücke.
##   'Y' 'y' 'Z' 'z'  Kristall-Lampe, leuchtet nach rechts / links / oben / unten.
##   'M' 'N'  Spiegelkiste '/' bzw. '\' – schiebbar wie eine Kiste, lenkt das Licht um 90°.
##   'K'  Kristall: wird er vom Licht getroffen, leuchtet er.
##   'G'  Kristalltor: offen, solange ALLE Kristalle leuchten.
##        Licht geht über Wasser und Leere, wird aber von Bäumen, Felsen, Hecken,
##        Toren, Kisten, Lampen – und vom Spielerwürfel selbst – aufgehalten.
##   'q'  Karamell: klebrig. Der Würfel bleibt darauf stehen (auch beim Rutschen
##        oder auf dem Förderband) und braucht einen Zug, um sich loszureißen.
##        Eine Kiste, die auf Karamell landet, klebt für immer fest.
##   'g'  Geisterwürfel (Startfeld): macht jeden Schritt des Würfels gespiegelt
##        mit (links <-> rechts, hoch und runter gleich). Wände, Kisten, geschlossene
##        Tore, Wasser und Löcher halten ihn auf – dann bleibt er stehen. Er drückt
##        Knöpfe, schiebt aber nichts und schwebt durch den Spielerwürfel hindurch.
##   'm'  Sprungpilz: wer ihn betritt, hüpft in Laufrichtung 2 Felder weit –
##        über alles, was dazwischen liegt. Eine Kiste, die auf den Pilz geschoben
##        wird, fliegt ebenso 2 Felder weiter (ins Wasser: wird zur Brücke).
##        Ist der Landeplatz belegt, bleibt man bzw. die Kiste auf dem Pilz.

var width := 0
var height := 0
var ground := {}    # Vector2i -> true
var water := {}     # Vector2i -> true
var blockers := {}  # Vector2i -> "T" / "R" / "H"
var buttons := {}   # Vector2i -> id (int)
var gates := {}     # Vector2i -> id (int)
var crumble := {}   # Vector2i -> true
var ice := {}       # Vector2i -> true
var tele := {}      # Vector2i -> Partnerfeld (Vector2i)
var clouds_up := {}     # Wolken, die anfangs oben sind
var clouds_down := {}   # Wolken, die anfangs unten sind
var switches := {}      # Wolkenschalter
var belts := {}         # Förderbänder: Vector2i -> Richtung
var heights := {}       # Vector2i -> Stufe (fehlt = 0)
var ramps := {}         # Vector2i -> Richtung, in die die Rampe ansteigt
var watt := {}          # Wattfelder (bei Flut unter Wasser)
var lamps := {}         # Kristall-Lampe -> Leuchtrichtung
var crystals := {}      # Kristalle (Lichtempfänger)
var caramel := {}       # Karamellfelder
var mushrooms := {}     # Sprungpilze
var mirrors := {}       # Spiegelkiste -> "/" oder "\" (steht zusätzlich in crates)
var light_on := false   # leuchten gerade alle Kristalle?
var exit_pos := Vector2i(-1, -1)
var start_pos := Vector2i.ZERO
var ghost_start := Vector2i(-99, -99)
var total_coins := 0

# Veränderlicher Zustand
var player := Vector2i.ZERO
var crates := {}
var coins := {}
var bridges := {}   # Wasserfelder oder Löcher, in denen eine Kiste steckt
var holes := {}     # weggebrochene Bröselplatten
var phase := false  # Wolken getauscht?
var tick := 0       # Züge seit Levelbeginn (nur für die Gezeiten wichtig)
var stuck := false  # klebt der Würfel gerade im Karamell?
var ghost := Vector2i(-99, -99)   # Geisterwürfel (-99 = keiner im Level)

const TIDE_PERIOD := 4  # so viele Züge Ebbe, dann ebenso viele Züge Flut
const LIGHT_GATE := 4   # Tor-Nummer der Kristalltore
const LAMP_DIRS := {"Y": Vector2i(1, 0), "y": Vector2i(-1, 0), "Z": Vector2i(0, -1), "z": Vector2i(0, 1)}


## Zugbuchstaben. "W" = abwarten (nur in Leveln mit Gezeiten).
const MOVES := {"R": Vector2i(1, 0), "L": Vector2i(-1, 0), "D": Vector2i(0, 1), "U": Vector2i(0, -1), "W": Vector2i.ZERO}
const STEPS := {"R": Vector2i(1, 0), "L": Vector2i(-1, 0), "D": Vector2i(0, 1), "U": Vector2i(0, -1)}

const RAMP_DIRS := {"r": Vector2i(1, 0), "l": Vector2i(-1, 0), "n": Vector2i(0, -1), "s": Vector2i(0, 1)}


func load_map(rows: Array, hrows: Array = []) -> void:
	var pads := {}
	for y in hrows.size():
		var hr: String = hrows[y]
		for x in hr.length():
			var hv := hr.unicode_at(x) - 48
			if hv > 0 and hv <= 9:
				heights[Vector2i(x, y)] = hv
	height = rows.size()
	for y in height:
		var row: String = rows[y]
		width = maxi(width, row.length())
		for x in row.length():
			var ch := row[x]
			var p := Vector2i(x, y)
			if ch == " " or ch == ".":
				continue
			if ch == "~":
				water[p] = true
				continue
			ground[p] = true
			match ch:
				"T", "R", "H":
					blockers[p] = ch
				"P":
					start_pos = p
				"E":
					exit_pos = p
				"c":
					coins[p] = true
				"B":
					crates[p] = true
				"1", "2", "3":
					buttons[p] = int(ch)
				"A":
					gates[p] = 1
				"D":
					gates[p] = 2
				"C":
					gates[p] = 3
				"x":
					crumble[p] = true
				"i":
					ice[p] = true
				"o":
					clouds_up[p] = true
				"u":
					clouds_down[p] = true
				"k":
					switches[p] = true
				"7", "8", "9":
					pads[ch] = pads.get(ch, []) + [p]
				">":
					belts[p] = Vector2i(1, 0)
				"<":
					belts[p] = Vector2i(-1, 0)
				"^":
					belts[p] = Vector2i(0, -1)
				"v":
					belts[p] = Vector2i(0, 1)
				"r", "l", "n", "s":
					ramps[p] = RAMP_DIRS[ch]
				"w":
					watt[p] = true
				"Y", "y", "Z", "z":
					lamps[p] = LAMP_DIRS[ch]
					blockers[p] = "L"
				"K":
					crystals[p] = true
					blockers[p] = "K"
				"M", "N":
					crates[p] = true
					mirrors[p] = "/" if ch == "M" else "\\"
				"G":
					gates[p] = LIGHT_GATE
				"q":
					caramel[p] = true
				"m":
					mushrooms[p] = true
				"g":
					ghost_start = p
	for ch in pads:
		var pr: Array = pads[ch]
		if pr.size() == 2:
			tele[pr[0]] = pr[1]
			tele[pr[1]] = pr[0]
	player = start_pos
	ghost = ghost_start
	total_coins = coins.size()
	_update_light()


## Mögliche Züge in diesem Level (mit Gezeiten darf man auch abwarten).
func moves() -> Dictionary:
	return STEPS if watt.is_empty() else MOVES


func h_at(p: Vector2i) -> int:
	return heights.get(p, 0)


## Höhe der Kante von Feld p in Richtung d (-1 = über diese Kante geht nichts).
func edge_h(p: Vector2i, d: Vector2i) -> int:
	var hv: int = heights.get(p, 0)
	if ramps.has(p):
		var r: Vector2i = ramps[p]
		if d == r:
			return hv + 1
		if d == -r:
			return hv
		return -1
	return hv


## Passen die Höhen zweier Nachbarfelder zusammen?
func step_ok(a: Vector2i, b: Vector2i) -> bool:
	if heights.is_empty() and ramps.is_empty():
		return true
	var d := b - a
	var ea := edge_h(a, d)
	return ea >= 0 and ea == edge_h(b, -d)


func walkable_base(p: Vector2i) -> bool:
	if bridges.has(p):
		return true
	if watt.has(p) and tide_high():
		return false
	return ground.has(p) and not holes.has(p) and cloud_solid(p)


## Steht gerade die Flut?
func tide_high(t := -1) -> bool:
	if watt.is_empty():
		return false
	return ((tick if t < 0 else t) / TIDE_PERIOD) % 2 == 1


## Züge bis zum nächsten Gezeitenwechsel (1 = nach dem nächsten Zug).
func tide_left() -> int:
	return TIDE_PERIOD - tick % TIDE_PERIOD


## Ist das Feld gerade fester Boden (oder eine Wolke, die oben ist)?
func cloud_solid(p: Vector2i) -> bool:
	if clouds_up.has(p):
		return not phase
	if clouds_down.has(p):
		return phase
	return true


## Offenes Wasser oder offenes Loch – eine Kiste versinkt darin.
func is_pit(p: Vector2i) -> bool:
	return (water.has(p) or holes.has(p) or (watt.has(p) and tide_high())) and not bridges.has(p)


func is_pressed(id: int) -> bool:
	if id == LIGHT_GATE:
		return light_on
	for b in buttons:
		if buttons[b] == id and (player == b or crates.has(b) or ghost == b):
			return true
	return false


func gate_open(p: Vector2i) -> bool:
	# Ein Tor schließt nie, solange etwas darin steht.
	return is_pressed(gates[p]) or player == p or crates.has(p) or ghost == p


func can_crate_enter(p: Vector2i, from := Vector2i(-999, -999)) -> bool:
	if from.x != -999 and (ramps.has(p) or not step_ok(from, p)):
		return false
	if is_pit(p):
		return true
	if not walkable_base(p) or blockers.has(p) or crates.has(p):
		return false
	if coins.has(p) or p == exit_pos:
		return false
	if gates.has(p) and not gate_open(p):
		return false
	return true


## Kann der Würfel das Feld betreten, ohne etwas zu schieben?
func _free(t: Vector2i, from := Vector2i(-999, -999)) -> bool:
	if from.x != -999 and not step_ok(from, t):
		return false
	if not walkable_base(t) or blockers.has(t) or crates.has(t):
		return false
	return not (gates.has(t) and not gate_open(t))


func _enter(t: Vector2i, ev: Dictionary) -> void:
	var from := player
	player = t
	if crumble.has(from) and not holes.has(from):
		holes[from] = true
		ev["broke"].append(from)
	ev["path"].append(t)
	if switches.has(t):
		phase = not phase
		ev["toggled"] = true
		for c in crates.keys():
			if not cloud_solid(c):
				crates.erase(c)
				mirrors.erase(c)
				ev["fell"].append(c)
	if coins.has(t):
		coins.erase(t)
		ev["coins"].append(t)
		ev["coin"] = true


## Versucht einen Schritt. Liefert ein Ereignis-Dictionary:
## moved, push_from, push_to, sunk, coin, won,
## path (alle Felder, die der Würfel durchläuft), coins (eingesammelte Felder),
## broke (weggebrochene Platten)
func try_move(d: Vector2i) -> Dictionary:
	var ev := {"moved": false, "sunk": false, "coin": false, "won": false, "path": [], "coins": [], "broke": [], "fell": []}
	var t := player + d
	# Steigt nach diesem Zug die Flut? Dann darf er nicht auf dem Watt enden.
	var rising := not watt.is_empty() and not tide_high() and tide_high(tick + 1)
	var before: Dictionary = snapshot() if rising else {}
	if d == Vector2i.ZERO:
		if watt.is_empty():
			return ev
		ev["wait"] = true
		return _tide_step(ev, rising, before)
	# Im Karamell: dieser Zug reißt den Würfel nur los
	if stuck:
		stuck = false
		ev["unstick"] = true
		return _tide_step(ev, rising, before)
	if not walkable_base(t) or blockers.has(t) or not step_ok(player, t):
		return ev
	if gates.has(t) and not gate_open(t):
		return ev
	if crates.has(t):
		if caramel.has(t):
			ev["glued_push"] = true
			return ev
		var u := t + d
		if not can_crate_enter(u, t):
			return ev
		crates.erase(t)
		# Auf Eis rutscht die Kiste weiter
		while ice.has(u) and not is_pit(u) and can_crate_enter(u + d, u):
			u += d
		# Auf dem Förderband fährt sie mit (nicht in das Feld, auf das der Würfel zieht)
		var guard := 0
		while belts.has(u) and guard < 64:
			var nx: Vector2i = u + belts[u]
			if nx == t or not can_crate_enter(nx, u):
				break
			u = nx
			guard += 1
			if is_pit(u):
				break
		# Sprungpilz schleudert die Kiste 2 Felder weiter
		var flips := 0
		while mushrooms.has(u) and flips < 8:
			var l := u + d * 2
			if h_at(l) != h_at(u) or not can_crate_enter(l):
				break
			if not ev.has("crate_hops"):
				ev["crate_hops"] = []
			ev["crate_hops"].append(u)
			u = l
			flips += 1
			if is_pit(u):
				break
		var mir: String = mirrors.get(t, "")
		mirrors.erase(t)
		if is_pit(u):
			bridges[u] = true
			ev["sunk"] = true
		elif tele.has(u) and tele[u] != t and not is_pit(tele[u]) and can_crate_enter(tele[u]):
			ev["push_via"] = u
			u = tele[u]
			crates[u] = true
		else:
			crates[u] = true
		ev["push_from"] = t
		ev["push_to"] = u
		if caramel.has(u) and crates.has(u):
			ev["glued"] = true
		if mir != "" and crates.has(u):
			mirrors[u] = mir
	_enter(t, ev)
	_bounce(d, ev)
	while ice.has(player) and _free(player + d, player):
		_enter(player + d, ev)
	# Teleporter: weiter zum Partnerfeld, wenn es frei ist
	if tele.has(player) and _free(tele[player]):
		ev["tele_at"] = ev["path"].size()
		_enter(tele[player], ev)
	# Förderband trägt den Würfel weiter (Schutz gegen Endlos-Kreise)
	var ride := 0
	while belts.has(player) and ride < 64 and _free(player + belts[player], player):
		if not ev.has("belt_at"):
			ev["belt_at"] = ev["path"].size()
		_enter(player + belts[player], ev)
		ride += 1
	if caramel.has(player):
		stuck = true
		ev["stuck"] = true
	if has_ghost():
		_move_ghost(Vector2i(-d.x, d.y), ev)
	return _tide_step(ev, rising, before)


## Sprungpilz: der Würfel hüpft 2 Felder weit, solange der Landeplatz frei ist.
func _bounce(d: Vector2i, ev: Dictionary) -> void:
	var hops := 0
	while mushrooms.has(player) and hops < 8:
		var l := player + d * 2
		if h_at(l) != h_at(player) or not _free(l):
			if hops == 0:
				ev["shroom_stay"] = player
			return
		if not ev.has("hops"):
			ev["hops"] = []
		ev["hops"].append(ev["path"].size())   # Index des Landefelds im Pfad
		_enter(l, ev)
		hops += 1


func has_ghost() -> bool:
	return ghost.x != -99


## Der Geist macht den Schritt gespiegelt mit – wenn das Feld frei ist.
func _move_ghost(gd: Vector2i, ev: Dictionary) -> void:
	var gt := ghost + gd
	ev["ghost_from"] = ghost
	if ground.has(gt) and walkable_base(gt) and not is_pit(gt) and not blockers.has(gt) and not crates.has(gt) 			and not (gates.has(gt) and not gate_open(gt)) and step_ok(ghost, gt):
		ghost = gt
	else:
		ev["ghost_blocked"] = true
	ev["ghost_to"] = ghost


## Nach dem Zug: Gezeiten weiterzählen, bei Flut versinken Kisten auf dem Watt.
func _tide_step(ev: Dictionary, rising: bool, before: Dictionary) -> Dictionary:
	if not watt.is_empty():
		if rising and watt.has(player) and not bridges.has(player):
			restore(before)
			return {"moved": false, "sunk": false, "coin": false, "won": false, "path": [], "coins": [], "broke": [], "fell": [], "tide_block": true}
		var was := tide_high()
		tick += 1
		if tide_high() != was:
			ev["tide"] = tide_high()
			ev["flooded"] = []
			if tide_high():
				for c in crates.keys():
					if watt.has(c):
						crates.erase(c)
						mirrors.erase(c)
						bridges[c] = true
						ev["flooded"].append(c)
	ev["moved"] = true
	ev["won"] = player == exit_pos
	if not lamps.is_empty():
		var was_on := light_on
		_update_light()
		if light_on != was_on:
			ev["light"] = light_on
	return ev


## Leuchten gerade alle Kristalle?
func _update_light() -> void:
	if crystals.is_empty():
		light_on = false
		return
	var lit: Dictionary = trace()["lit"]
	light_on = lit.size() == crystals.size()


## Verfolgt alle Lichtstrahlen. Liefert {"lines": [[Vector2, ...], ...], "levels": [Höhe je Strahl], "lit": {Kristall: true}}.
## Ein Strahl bleibt auf der Höhe seiner Lampe: Klippen und Rampen halten ihn auf.
## Die Punkte sind Feldmitten (Knicke an Spiegeln); das letzte Stück endet an der Kante des Hindernisses.
func trace() -> Dictionary:
	var lit := {}
	var lines: Array = []
	var levels: Array = []
	for lp in lamps:
		var d: Vector2i = lamps[lp]
		var lh := h_at(lp)
		var p: Vector2i = lp
		var pts: Array = [Vector2(lp)]
		var seen := {}
		for step in 400:
			var n := p + d
			var k := Vector4i(n.x, n.y, d.x, d.y)
			if seen.has(k) or n.x < -1 or n.y < -1 or n.x > width or n.y > height:
				pts.append(Vector2(p) + Vector2(d) * 0.5)
				break
			seen[k] = true
			if h_at(n) != lh or ramps.has(n):
				pts.append(Vector2(p) + Vector2(d) * 0.5)
				break
			if crystals.has(n):
				lit[n] = true
				pts.append(Vector2(n) - Vector2(d) * 0.3)
				break
			if mirrors.has(n) and crates.has(n):
				pts.append(Vector2(n))
				d = Vector2i(-d.y, -d.x) if mirrors[n] == "/" else Vector2i(d.y, d.x)
				p = n
				continue
			if _blocks_light(n):
				pts.append(Vector2(p) + Vector2(d) * 0.5)
				break
			p = n
		lines.append(pts)
		levels.append(lh)
	return {"lines": lines, "levels": levels, "lit": lit}


func _blocks_light(n: Vector2i) -> bool:
	if blockers.has(n) or crates.has(n) or player == n:
		return true
	if gates.has(n):
		return gates[n] == LIGHT_GATE or not gate_open(n)
	return false


func snapshot() -> Dictionary:
	return {
		"player": player,
		"crates": crates.duplicate(),
		"coins": coins.duplicate(),
		"bridges": bridges.duplicate(),
		"holes": holes.duplicate(),
		"phase": phase,
		"tick": tick,
		"mirrors": mirrors.duplicate(),
		"light": light_on,
		"stuck": stuck,
		"ghost": ghost,
	}


func restore(s: Dictionary) -> void:
	player = s["player"]
	crates = s["crates"].duplicate()
	coins = s["coins"].duplicate()
	bridges = s["bridges"].duplicate()
	holes = s["holes"].duplicate()
	phase = s["phase"]
	tick = s.get("tick", 0)
	mirrors = s.get("mirrors", {}).duplicate()
	light_on = s.get("light", false)
	stuck = s.get("stuck", false)
	ghost = s.get("ghost", ghost_start)


## Fingerabdruck des Zustands (für die Löser). Ganzzahlen statt Text-
## formatierung – das ist der heißeste Pfad der Breitensuche.
func key() -> String:
	var a := PackedInt32Array()
	a.append(_pi(player))
	_append_sorted(a, crates, -1)
	_append_sorted(a, coins, -2)
	_append_sorted(a, bridges, -3)
	_append_sorted(a, holes, -4)
	if not mirrors.is_empty():
		var m := PackedInt32Array()
		for q in mirrors:
			m.append(_pi(q) * 4 + (1 if mirrors[q] == "/" else 2))
		m.sort()
		a.append_array(m)
		a.append(-5)
	a.append(int(phase) + 2 * int(stuck))
	if has_ghost():
		a.append(_pi(ghost))
	if not watt.is_empty():
		a.append(tick % (TIDE_PERIOD * 2))
	return a.to_byte_array().hex_encode()


static func _pi(p: Vector2i) -> int:
	return (p.x + 512) * 1024 + (p.y + 512)


static func _append_sorted(a: PackedInt32Array, d: Dictionary, sep: int) -> void:
	if d.size() == 1:
		a.append(_pi(d.keys()[0]))
	elif d.size() > 1:
		var t := PackedInt32Array()
		for q in d:
			t.append(_pi(q))
		t.sort()
		a.append_array(t)
	a.append(sep)
