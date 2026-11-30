extends RefCounted
## Knifflig-Maß für Level (benutzt von tools/rate.gd und tools/generate.gd).
## Kern-Idee: Ein Level ist "zu simpel", wenn man es schafft, obwohl jede Kiste
## nur geradeaus (immer in dieselbe Richtung) geschoben werden darf.

const BoardScript := preload("res://scripts/board.gd")
const CAP := 150000


static func rate(map: Array, hrows: Array = [], cap := CAP) -> Dictionary:
	var fast := solve(map, hrows, false, false, cap)
	if fast == "?":
		fast = ""
	var info := push_info(map, hrows, fast)
	return {
		"fast": fast,
		"straight": solve(map, hrows, false, true, cap) != "",
		"straight_all": solve(map, hrows, true, true, cap) != "",
		"pushes": info["pushes"],
		"turns": info["turns"],
	}


## Stöße und Richtungswechsel einer Kiste entlang einer Zugfolge.
static func push_info(map: Array, hrows: Array, sol: String) -> Dictionary:
	var b = BoardScript.new()
	b.load_map(map, hrows)
	var dirs := {}
	var pushes := 0
	var turns := 0
	for ch in sol:
		var d: Vector2i = b.MOVES[ch]
		var ev: Dictionary = b.try_move(d)
		if ev.has("push_from"):
			pushes += 1
			var from: Vector2i = ev["push_from"]
			if dirs.has(from) and dirs[from] != d:
				turns += 1
			dirs.erase(from)
			if b.crates.has(ev["push_to"]):
				dirs[ev["push_to"]] = d
	return {"pushes": pushes, "turns": turns}


## Breitensuche. straight = Kisten dürfen nur in ihrer ersten Schubrichtung weiter.
## Liefert "" wenn unlösbar und "?" wenn die Suchgrenze erreicht wurde
## (dann gilt ein Level vorsichtshalber als "geradeaus lösbar").
static func solve(map: Array, hrows: Array, need_all: bool, straight: bool, cap := CAP) -> String:
	var b = BoardScript.new()
	b.load_map(map, hrows)
	var snaps: Array = [b.snapshot()]
	var locks: Array = [{}]
	var paths: Array = [""]
	var seen := {b.key(): true}
	var head := 0
	while head < snaps.size():
		var snap: Dictionary = snaps[head]
		var lock: Dictionary = locks[head]
		var path: String = paths[head]
		head += 1
		for letter in b.moves():
			b.restore(snap)
			var d: Vector2i = b.MOVES[letter]
			var ev: Dictionary = b.try_move(d)
			if not ev["moved"]:
				continue
			var nl := lock
			if straight and ev.has("push_from"):
				var from: Vector2i = ev["push_from"]
				if lock.has(from) and lock[from] != d:
					continue
				nl = lock.duplicate()
				nl.erase(from)
				if b.crates.has(ev["push_to"]):
					nl[ev["push_to"]] = d
			if ev["won"]:
				if not need_all or b.coins.is_empty():
					return path + letter
				continue
			var k: String = b.key()
			if straight:
				var ks: Array = []
				for p in nl:
					ks.append("%d,%d:%d,%d" % [p.x, p.y, nl[p].x, nl[p].y])
				ks.sort()
				k += "|" + ",".join(PackedStringArray(ks))
			if seen.has(k):
				continue
			seen[k] = true
			snaps.append(b.snapshot())
			locks.append(nl)
			paths.append(path + letter)
		if seen.size() > cap:
			return "?"
	return ""
