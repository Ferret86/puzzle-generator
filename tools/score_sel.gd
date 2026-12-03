extends SceneTree
## Berechnet den Knobelwert (ohne Münzen) für Level ohne "score" in input/sel_world<N>.gd.
## Aufruf: godot --headless --path . --script res://tools/score_sel.gd -- --worlds=8,11

const Forge := preload("res://scripts/forge.gd")


func _init() -> void:
	var worlds := "8,11"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--worlds="):
			worlds = a.trim_prefix("--worlds=")
	var forge = Forge.new()
	forge.cap = 300000
	forge.quick_cap = 300000
	for ws in worlds.split(","):
		var w := int(ws)
		var all: Array = load("res://input/sel_world%d.gd" % w).LEVELS
		for i in all.size():
			var lv: Dictionary = all[i]
			if lv.has("score"):
				continue
			var r: Dictionary = forge.improve(lv["map"], lv.get("h", []), 0, 9999)
			print("SCORE %d %d %s" % [w, i, str(snappedf(float(r.get("score", -1.0)), 0.1))])
	quit()
