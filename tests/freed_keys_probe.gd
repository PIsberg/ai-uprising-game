extends Node
## Probe: no loop over a dictionary whose keys are nodes can run for ever.
## Godot walks a Dictionary by looking up the key it stands on and going to the next one. Two
## nodes that were freed count as equal, and when the second was made where the first had lain in
## memory their hashes are equal as well: the look-up finds the first, the next one is the second,
## and `for k in d` never ends. The game stands still for good. `d.keys()` is a list and is safe.
##   - the trap itself, so that whoever reads this can see it, and that .keys() is out of it;
##   - every `for x in d` under scripts/, where the same file asks is_instance_valid of a key of d
##     (so its keys are nodes that may go), loops over d.keys().
##   godot --headless --path . --audio-driver Dummy res://tests/freed_keys_probe.tscn

var ok := true

func _check(cond: bool, label: String, detail := "") -> void:
	print("%s%s%s" % ["  ok   " if cond else "  FAIL ", label, "  " + detail if detail else ""])
	if not cond:
		ok = false

func _ready() -> void:
	var endless := 0
	var listed := 0
	for i in 50:
		var d := {}
		for k in 6: # each is made where the last one was
			var n := Node3D.new()
			d[n] = k
			n.free()
		var steps := 0
		for k in d:
			steps += 1
			if steps > d.size():
				endless += 1
				break
		steps = 0
		for k in d.keys():
			steps += 1
		listed += int(steps == d.size())
	print("  the trap: a loop over freed nodes ran past its end in %d of 50 dictionaries" % endless)
	_check(listed == 50, "a loop over keys() ends", "(%d of 50)" % listed)
	var asks := 0
	var bad: PackedStringArray = []
	for path in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(path)
		var found := _node_keyed(text)
		asks += found.size()
		var lines := text.split("\n")
		for i in lines.size():
			var m := _loop.search(lines[i])
			if m and found.has(m.get_string(2)):
				bad.append("%s:%d %s" % [path.trim_prefix("res://"), i + 1, lines[i].strip_edges()])
	_check(asks >= 10, "the scan finds dictionaries keyed by nodes", "(%d)" % asks)
	_check(bad.is_empty(), "none of them is looped over directly", "\n         " + "\n         ".join(bad) if bad.size() else "")
	print("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

var _loop := RegEx.create_from_string("^\\s*for (\\w+)(?:\\s*:\\s*[\\w.]+)? in ([\\w.]+):")
var _over := RegEx.create_from_string("for (\\w+)(?:\\s*:\\s*[\\w.]+)? in ([\\w.]+?)(?:\\.keys\\(\\))?:")

## Names of the dictionaries in this source that hold nodes as keys: it takes one out by a key of
## a loop over them (d[x]) and asks whether x still lives.
func _node_keyed(text: String) -> Dictionary:
	var out := {}
	var lines := text.split("\n")
	for i in lines.size():
		var m := _over.search(lines[i])
		if m == null:
			continue
		var x := m.get_string(1)
		var d := m.get_string(2)
		var body := "\n".join(lines.slice(i + 1, i + 5))
		var is_dict := text.contains("%s[" % d) and RegEx.create_from_string("var %s\\s*(:\\s*Dictionary|:?=\\s*\\{)" % d.get_slice(".", d.get_slice_count(".") - 1)).search(text) != null
		if is_dict and body.contains("is_instance_valid(%s)" % x):
			out[d] = true
	return out

func _scripts(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for s in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir + "/" + s))
	return out
