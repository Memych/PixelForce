extends Control

const GPS_DATA_PATH = "res://data/gps.json"
const ENTRANCE_MARKERS_PATH = "res://data/entrance_markers.json"
const ENTRANCES_PATH = "res://data/entrances.json"
const POPUP_VISIBLE_ITEMS := 20

var gps_places: Array = []
var gps_quickjumps: Array = []
var _place_by_name: Dictionary = {}
var _place_by_map: Dictionary = {}
var _place_macros: Dictionary = {}
var _place_show_if: Dictionary = {}

var _all_macros: Dictionary = {}
var _code_to_marker: Dictionary = {}
var _marker_to_entrance_code: Dictionary = {}
var _known_zone_macros: Dictionary = {}
var _macro_closure: Array = []
var _code_to_macros: Dictionary = {}
var _zone_macros: Dictionary = {}
var _canonical: Dictionary = {}
var _skip_markers: Array = []
var _macro_zones: Dictionary = {}

var _by_sub: Dictionary = {}
var _by_reg: Dictionary = {}

var _entrance_markers: Array = []
var _entrance_dest_info: Dictionary = {}
var _adj: Dictionary = {}
var _graph_built: bool = false
var _graph_world: int = 0
var _macro_to_place: Dictionary = {}
var _main_node_cache: Node = null
var _zone_implies: Dictionary = {}
var _last_poll_time: int = 0
var _last_shuffle_hash: int = 0
var _last_settings_fingerprint: String = ""
const POLL_INTERVAL_MS: int = 300
const STATE_SEP := "|"
const MAX_PATH_PREDS := 8

@onready var load_button: Button = %LoadButton
@onready var save_button: Button = %SaveButton
@onready var clear_button: Button = %ClearButton
@onready var from_select: OptionButton = %FromSelect
@onready var to_select: OptionButton = %ToSelect
@onready var world_filter: OptionButton = %WorldFilter
@onready var gps_output: RichTextLabel = %GPSOutput

var _name_to_place: Dictionary = {}

func _direct_or_children(body: Variant) -> Array:
	var out: Array = []
	if not (body is Dictionary): return out
	if body.has("or"):
		for e in body["or"]:
			if e is Dictionary and e.has("macro") and e.size() == 1:
				var c := str(e["macro"]).strip_edges()
				if c != "": out.append(c)
	return out

func _compute_closure() -> void:
	var seen: Dictionary = {}
	var queue: Array = []
	for m in _all_macros.keys():
		queue.append(m)
	for m in _entrance_markers:
		var mn := str(m.get("marker_name", "")).strip_edges()
		if mn == "": continue
		var rule: Dictionary = LogicEvaluator.get_marker_rule_by_name(mn)
		var rule_macros: Dictionary = _collect_macros(rule)
		for c in rule_macros.keys():
			queue.append(c)
	for qj in gps_quickjumps:
		var qj_div: Dictionary = qj.get("div", {})
		var qj_macros: Dictionary = _collect_macros(qj_div)
		for c in qj_macros.keys():
			queue.append(c)
	var head := 0
	while head < queue.size():
		var m: String = str(queue[head])
		head += 1
		if seen.has(m): continue
		seen[m] = true
		var body: Variant = LogicEvaluator.get_macro_body(m)
		if body == null: continue
		var body_macros: Dictionary = _collect_macros(body)
		for c in body_macros.keys():
			if not seen.has(c): queue.append(c)
	_macro_closure = seen.keys()

func _compute_canonical() -> void:
	_canonical.clear()
	for m in _macro_closure:
		_canonical[m] = m
	for z in _all_macros.keys():
		var body: Variant = LogicEvaluator.get_macro_body(z)
		for c in _direct_or_children(body):
			if c == z: continue
			if _zone_macros.has(c): continue
			if _canonical.get(c, c) == c:
				_canonical[c] = z
	for m in _canonical.keys():
		var cur: String = m
		var guard := 0
		while _canonical.get(cur, cur) != cur and guard < 32:
			cur = _canonical[cur]
			guard += 1
		_canonical[m] = cur

func _canon(m: String) -> String:
	return str(_canonical.get(m, m))

func _build_marker_to_code() -> void:
	_marker_to_entrance_code.clear()
	for m in _entrance_markers:
		var mname := str(m.get("marker_name", "")).strip_edges()
		if mname == "": continue
		var codes = m.get("entrance", [])
		var code := ""
		if codes is Array and codes.size() > 0:
			code = str(codes[0]).strip_edges()
		elif codes is String:
			code = str(codes).strip_edges()
		if code != "":
			_marker_to_entrance_code[mname] = code

func _build_macro_code_index() -> void:
	_code_to_macros.clear()
	for m in _macro_closure:
		var body: Variant = LogicEvaluator.get_macro_body(m)
		if body == null: continue
		var codes: Dictionary = _collect_entrances(body)
		for c in codes.keys():
			if not _code_to_macros.has(c): _code_to_macros[c] = []
			var arr: Array = _code_to_macros[c]
			if not arr.has(m): arr.append(m)
			_code_to_macros[c] = arr

func _zones_for_side(side: String) -> Array:
	var s := side.strip_edges()
	if s == "": return []
	var cands: Array = [s]
	var open := s.find("(")
	if open > 0 and s.ends_with(")"):
		var prefix := s.substr(0, open).strip_edges()
		var inner := s.substr(open + 1, s.length() - open - 2).strip_edges()
		cands.append(prefix + " " + inner)
		cands.append(prefix)
	for cand in cands:
		var cl: String = cand.to_lower()
		for g in ["oot", "mm"]:
			var place := ""
			if _by_sub.has(g + "|" + cl):
				place = _by_sub[g + "|" + cl]
			elif _by_reg.has(g + "|" + cl):
				place = _by_reg[g + "|" + cl]
			if place != "":
				var out: Array = []
				var p_macros: Dictionary = _place_macros.get(place, {})
				for z in p_macros.keys():
					out.append(z)
				return out
	return []

func _marker_src(mname: String) -> String:
	for arrow in ["→", "↔"]:
		var idx := mname.find(arrow)
		if idx != -1:
			return mname.substr(0, idx).strip_edges()
	return ""

func _marker_dst(mname: String) -> String:
	for arrow in ["→", "↔"]:
		var idx := mname.find(arrow)
		if idx != -1:
			return mname.substr(idx + 1).strip_edges()
	return ""



func _ready() -> void:
	add_to_group("gps_tab")
	_load_gps_data()
	_load_entrance_data()
	_build_code_to_marker()
	_build_marker_to_code()
	_compute_closure()
	_build_macro_code_index()
	_compute_canonical()
	_compute_macro_zones()
	_compute_zone_implies()
	_connect_signals()
	_populate_place_fields()
	_init_world_filter()
	for ob in [from_select, to_select, world_filter]:
		_guard_popup_keys(ob)
	_build_graph()
	_graph_world = _world()
	visibility_changed.connect(_on_visibility_changed)
	load_button.tooltip_text = "Load spoiler log or tracker save (F1)"
	save_button.tooltip_text = "Save tracker state (F2)"
	clear_button.tooltip_text = "Reset all progress (F3)"
	call_deferred("_recompute_route")
	_connect_change_signals()
	_update_hashes()

func _connect_change_signals() -> void:
	var mn = _main()
	var signal_names := [
		"tracker_changed", "state_changed", "items_changed",
		"settings_changed", "reachability_changed", "reach_updated",
		"data_changed", "entrance_shuffle_changed", "log_changed",
		"world_changed", "updated"
	]
	if mn:
		for sig in signal_names:
			if mn.has_signal(sig):
				var cb := Callable(self, "_on_external_change")
				if not mn.is_connected(sig, cb):
					mn.connect(sig, cb)
	var tracker := get_tree().get_first_node_in_group("item_tracker")
	if tracker:
		for sig in signal_names:
			if tracker.has_signal(sig):
				var cb := Callable(self, "_on_external_change")
				if not tracker.is_connected(sig, cb):
					tracker.connect(sig, cb)

func _on_external_change(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null, _e: Variant = null) -> void:
	call_deferred("_smart_recompute")

func _update_hashes() -> void:
	var mn = _main()

	if mn and mn.has_method("get_entrance_shuffle"):
		var sh = mn.get_entrance_shuffle()
		if sh is Dictionary:
			_last_shuffle_hash = hash(sh)

	_last_settings_fingerprint = _settings_fingerprint()

func _smart_recompute() -> void:
	if not is_visible_in_tree():
		return

	var need_rebuild := false
	var need_fields := false

	if not _graph_built or _graph_world != _world():
		need_rebuild = true

	var mn = _main()

	var current_shuffle_hash := 0
	if mn and mn.has_method("get_entrance_shuffle"):
		var sh = mn.get_entrance_shuffle()
		if sh is Dictionary:
			current_shuffle_hash = hash(sh)

	if current_shuffle_hash != _last_shuffle_hash:
		_last_shuffle_hash = current_shuffle_hash
		need_rebuild = true

	var current_fp := _settings_fingerprint()
	if current_fp != _last_settings_fingerprint:
		_last_settings_fingerprint = current_fp
		need_rebuild = true
		need_fields = true

	if need_rebuild:
		_graph_world = -1
		_build_graph()
		_graph_world = _world()

	if need_fields:
		_populate_place_fields()

	_recompute_route()

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var now := Time.get_ticks_msec()
	if now - _last_poll_time >= POLL_INTERVAL_MS:
		_last_poll_time = now
		_smart_recompute()

func _connect_signals() -> void:
	if load_button: load_button.pressed.connect(_on_load_pressed)
	if save_button: save_button.pressed.connect(_on_save_pressed)
	if clear_button: clear_button.pressed.connect(_on_clear_pressed)
	if from_select: from_select.item_selected.connect(func(_i: int) -> void: _recompute_route())
	if to_select: to_select.item_selected.connect(func(_i: int) -> void: _recompute_route())
	if world_filter: world_filter.item_selected.connect(func(_i: int) -> void:
		_graph_world = -1
		_build_graph()
		_graph_world = _world()
		_recompute_route()
	)

func _is_allowed_key(k: int) -> bool:
	return k == KEY_F1 or k == KEY_F2 or k == KEY_F3 or (k >= KEY_1 and k <= KEY_6)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if not key_event.pressed or key_event.echo:
			return
		if _is_allowed_key(key_event.keycode):
			return
		var focus_owner := get_viewport().gui_get_focus_owner()
		var is_typing := focus_owner != null and (
			focus_owner is LineEdit or
			focus_owner is TextEdit or
			focus_owner is SpinBox
		)
		if is_typing:
			return
		get_viewport().set_input_as_handled()

func _guard_popup_keys(ob: OptionButton) -> void:
	if ob == null: return
	var pm := ob.get_popup()
	pm.allow_search = false
	var cb := Callable(self, "_on_popup_window_input").bind(pm)
	if not pm.window_input.is_connected(cb):
		pm.window_input.connect(cb)

func _on_popup_window_input(event: InputEvent, pm: Window) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not _is_allowed_key(ke.keycode):
			pm.set_input_as_handled()

func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_init_world_filter()
		_last_poll_time = 0
		_smart_recompute()

func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path): return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return null
	var t := f.get_as_text()
	f.close()
	if t.is_empty(): return null
	return JSON.parse_string(t)

func _load_gps_data() -> void:
	_known_zone_macros.clear()
	_macro_to_place.clear()
	gps_places.clear()
	gps_quickjumps.clear()
	_place_by_name.clear()
	_place_by_map.clear()
	_place_macros.clear()
	_place_show_if.clear()
	_all_macros.clear()
	_zone_macros.clear()
	_by_sub.clear()
	_by_reg.clear()
	var parsed = _load_json(GPS_DATA_PATH)
	if not (parsed is Dictionary): return
	gps_places = parsed.get("place", [])
	gps_quickjumps = parsed.get("quickjump", [])
	for p in gps_places:
		var nm := str(p.get("name", "")).strip_edges()
		if nm == "": continue
		_place_by_name[nm] = p
		var show_if = p.get("show_if", {})
		if show_if is Dictionary and not show_if.is_empty():
			_place_show_if[nm] = show_if
		var pm: Dictionary = _collect_macros(p.get("div", {}))
		_place_macros[nm] = pm
		for m in pm.keys():
			_zone_macros[m] = true
			_all_macros[m] = true
			_known_zone_macros[m] = true
			if not _macro_to_place.has(m):
				_macro_to_place[m] = nm
		var maps := _get_place_maps(p)
		for mp in maps:
			if not _place_by_map.has(mp): _place_by_map[mp] = []
			var map_arr: Array = _place_by_map[mp]
			map_arr.append(nm)
			_place_by_map[mp] = map_arr
			var parts: PackedStringArray = mp.split("|")
			if parts.size() >= 3:
				var g := str(parts[0]).strip_edges().to_lower()
				var r := str(parts[1]).strip_edges().to_lower()
				var s := str(parts[2]).strip_edges().to_lower()
				_by_sub[g + "|" + s] = nm
				_by_reg[g + "|" + r] = nm
	var div_macros: Dictionary = {}
	if LogicEvaluator.has_method("get_div_macros"):
		div_macros = LogicEvaluator.get_div_macros()
	elif "_div_macros" in LogicEvaluator:
		div_macros = LogicEvaluator._div_macros
		
	for m in div_macros.keys():
		var macro_name := str(m).strip_edges()
		if macro_name == "": continue
		
		_zone_macros[macro_name] = true
		_all_macros[macro_name] = true

func _load_entrance_data() -> void:
	_entrance_markers.clear()
	_entrance_dest_info.clear()
	var em = _load_json(ENTRANCE_MARKERS_PATH)
	if em is Array:
		for row in em:
			if row is Dictionary: _entrance_markers.append(row)
	var en = _load_json(ENTRANCES_PATH)
	if en is Array:
		for row in en:
			if not (row is Array) or row.size() < 5: continue
			var g := str(row[0]).strip_edges()
			var r := str(row[1]).strip_edges()
			var s := str(row[2]).strip_edges()
			var codes = row[3]
			if codes is Array:
				for c in codes:
					var cc := str(c).strip_edges()
					if cc == "": continue
					if not _entrance_dest_info.has(cc): _entrance_dest_info[cc] = []
					var dest_arr: Array = _entrance_dest_info[cc]
					dest_arr.append({"game": g, "region": r, "name": s})
					_entrance_dest_info[cc] = dest_arr

func _build_code_to_marker() -> void:
	_code_to_marker.clear()
	for m in _entrance_markers:
		var mname := str(m.get("marker_name", "")).strip_edges()
		if mname == "": continue
		var ent_arr = m.get("entrance", [])
		if ent_arr is Array:
			for c in ent_arr:
				var cc := str(c).strip_edges()
				if cc != "" and not _code_to_marker.has(cc):
					_code_to_marker[cc] = mname

func _collect_entrances(v: Variant, out: Dictionary = {}) -> Dictionary:
	if v is Dictionary:
		if v.has("entrance"):
			var ev: Variant = v["entrance"]
			if ev is String:
				var s: String = str(ev).strip_edges()
				if s != "": out[s] = true
			elif ev is Array:
				for item in ev:
					if item is String:
						var s2: String = str(item).strip_edges()
						if s2 != "": out[s2] = true
					elif item is Dictionary and item.has("code"):
						var s3: String = str(item["code"]).strip_edges()
						if s3 != "": out[s3] = true
		for k in v:
			if k != "entrance":
				_collect_entrances(v[k], out)
	elif v is Array:
		for item in v:
			_collect_entrances(item, out)
	return out

func _collect_macros(v: Variant, out: Dictionary = {}) -> Dictionary:
	if v is Dictionary:
		if v.has("macro"):
			out[str(v["macro"]).strip_edges()] = true
		for k in v:
			_collect_macros(v[k], out)
	elif v is Array:
		for item in v:
			_collect_macros(item, out)
	return out

func _build_graph() -> void:
	_adj.clear()
	_name_to_place.clear()
	_graph_built = false

	var mn = _main()
	var shuffle: Dictionary = {}
	if mn and mn.has_method("get_entrance_shuffle"):
		var all_sh = mn.get_entrance_shuffle()
		if all_sh is Dictionary:
			shuffle = all_sh.get(_world(), {})

	_skip_markers.clear()
	for m in _entrance_markers:
		var mname := str(m.get("marker_name", "")).strip_edges()
		if mname == "": continue
		var rule: Dictionary = LogicEvaluator.get_marker_rule_by_name(mname)
		if rule.is_empty(): continue

		var codes: Array = []
		var ent_raw = m.get("entrance", [])
		if ent_raw is String: ent_raw = [ent_raw]
		if ent_raw is Array:
			for c0 in ent_raw:
				var cc := str(c0).strip_edges()
				if cc != "": codes.append(cc)

		var src_macros: Array = []
		var rule_macros: Dictionary = _collect_macros(rule)
		for rm in rule_macros.keys():
			for cz in _src_zones_of(str(rm).strip_edges()):
				if not src_macros.has(cz): src_macros.append(cz)

		var dst_macros: Array = []
		var first_code := ""
		for c in codes:
			if first_code == "": first_code = c
			var actual_code: String = str(shuffle.get(c, c))
			var code_macros: Array = _code_to_macros.get(actual_code, [])
			for M in code_macros:
				var ed := _canon(str(M))
				if _known_zone_macros.has(ed) and not dst_macros.has(ed):
					dst_macros.append(ed)
			if dst_macros.is_empty():
				var dests: Array = _entrance_dest_info.get(actual_code, [])
				for d in dests:
					var dst_map := "%s|%s|%s" % [
						str(d.get("game", "")).strip_edges(),
						str(d.get("region", "")).strip_edges(),
						str(d.get("name", "")).strip_edges()
					]
					var place_maps: Array = _place_by_map.get(dst_map, [])
					for tn in place_maps:
						var place_macros: Dictionary = _place_macros.get(tn, {})
						for pm2 in place_macros.keys():
							var ed2 := _canon(str(pm2))
							if _known_zone_macros.has(ed2) and not dst_macros.has(ed2):
								dst_macros.append(ed2)

		if src_macros.is_empty() or dst_macros.is_empty():
			_skip_markers.append("%s src=%d dst=%d codes=%d" % [mname, src_macros.size(), dst_macros.size(), codes.size()])
			continue
		for sm in src_macros:
			for dm in dst_macros:
				if sm == dm: continue
				_add_edge(sm, {"kind": "marker", "to": dm, "marker": mname, "code": first_code})

	for qj in gps_quickjumps:
		var qname := str(qj.get("name", "")).strip_edges()
		if qname == "": continue
		var qtype := str(qj.get("type", "")).strip_edges()
		var code: String = ""
		if LogicEvaluator.has_method("get_quick_jump_code"):
			code = str(LogicEvaluator.get_quick_jump_code(qname)).strip_edges()
		if code == "": continue
		var shuffled := _remap_lost_woods(code)
		shuffled = str(shuffle.get(shuffled, shuffled))
		var dests: Array = _entrance_dest_info.get(shuffled, [])
		for d in dests:
			var dst_map := "%s|%s|%s" % [
				str(d.get("game", "")).strip_edges(),
				str(d.get("region", "")).strip_edges(),
				str(d.get("name", "")).strip_edges()
			]
			var dst_macros: Array = []
			var qj_code_macros: Array = _code_to_macros.get(shuffled, [])
			for mm in qj_code_macros:
				var ed := _canon(str(mm))
				if _known_zone_macros.has(ed) and not dst_macros.has(ed): dst_macros.append(ed)
			if dst_macros.is_empty():
				var place_maps: Array = _place_by_map.get(dst_map, [])
				for tn in place_maps:
					var place_macros: Dictionary = _place_macros.get(tn, {})
					for pm2 in place_macros.keys():
						var ed2 := _canon(str(pm2))
						if _known_zone_macros.has(ed2) and not dst_macros.has(ed2): dst_macros.append(ed2)
			for dm in dst_macros:
				if qtype == "teleport":
					_add_edge("__ANY__", {"kind": "qj", "to": dm, "name": qname})
				elif qtype == "fixed":
					var src_fixed: Array = []
					var qj_div_macros: Dictionary = _collect_macros(qj.get("div", {}))
					for smm in qj_div_macros.keys():
						for cz in _src_zones_of(str(smm).strip_edges()):
							if not src_fixed.has(cz): src_fixed.append(cz)
					for sm in src_fixed:
						for dm2 in dst_macros:
							if sm == dm2: continue
							_add_edge(sm, {"kind": "qj", "to": dm2, "name": qname, "fixed": true})

	for B in _all_macros.keys():
		if _canon(B) != B: continue
		var body: Variant = LogicEvaluator.get_macro_body(B)
		if body == null: continue
		var conjs: Array = _dnf(body)
		for K in conjs:
			var has_ent := false
			for lit in K:
				if lit is Dictionary and lit.has("entrance"):
					has_ent = true
					break
			if has_ent: continue
			for lit in K:
				if not (lit is Dictionary and lit.has("macro")): continue
				var A0 := _canon(str(lit["macro"]).strip_edges())
				if A0 == "" or A0 == B: continue
				var sources: Array
				if _zone_macros.has(A0):
					sources = [A0]
				else:
					sources = Array(_zone_implies.get(A0, []))
				for A in sources:
					if A == B: continue
					if not _zone_macros.has(A): continue
					var cond: Array = []
					for l2 in K:
						if l2 != lit: cond.append(l2)
					_add_walk_edge(A, B, cond)

	_graph_built = true

func _remap_lost_woods(code: String) -> String:
	const ALTERED = [
		"OOT_LOST_WOODS_FROM_LOST_WOODS_NORTH",
		"OOT_LOST_WOODS_FROM_LOST_WOODS_EAST",
		"OOT_LOST_WOODS_FROM_LOST_WOODS_SOUTH",
		"OOT_LOST_WOODS_FROM_LOST_WOODS_WEST"
	]
	const MAIN = "OOT_KOKIRI_FOREST_FROM_LOST_WOODS"

	var alter := _setting_matches_value(_get_setting_value("alterLostWoodsExits"), true)

	if not alter and code in ALTERED:
		return MAIN

	return code

func _add_edge(from_k: String, e: Dictionary) -> void:
	from_k = _canon(from_k)
	e["to"] = _canon(str(e.get("to", "")))
	if from_k == "" or from_k == str(e.get("to", "")): return
	if not _adj.has(from_k): _adj[from_k] = []
	for x in _adj[from_k]:
		if x.get("to", "") == e.get("to", "") and x.get("kind", "") == e.get("kind", "") \
				and x.get("marker", "") == e.get("marker", "") \
				and x.get("name", "") == e.get("name", "") \
				and x.get("code", "") == e.get("code", "") \
				and x.get("fixed", false) == e.get("fixed", false):
			return
	var adj_arr: Array = _adj[from_k]
	adj_arr.append(e)
	_adj[from_k] = adj_arr

func _add_walk_edge(from_k: String, to_k: String, cond: Array) -> void:
	from_k = _canon(from_k)
	to_k = _canon(to_k)
	if from_k == "" or to_k == "" or from_k == to_k: return
	if not _adj.has(from_k): _adj[from_k] = []
	for x in _adj[from_k]:
		if x.get("kind", "") == "walk" and x.get("to", "") == to_k:
			var conds_arr: Array = x.get("conds", [])
			conds_arr.append(cond)
			x["conds"] = conds_arr
			return
	var adj_arr: Array = _adj[from_k]
	adj_arr.append({"kind": "walk", "to": to_k, "conds": [cond]})
	_adj[from_k] = adj_arr

func _edge_available(e: Dictionary, world: int) -> bool:
	match str(e.get("kind", "")):
		"marker":
			return LogicEvaluator.is_marker_reachable(str(e.get("marker", "")), world)
		"qj":
			return LogicEvaluator.is_quick_jump_reachable(str(e.get("name", "")), world)
		"walk":
			var cs: Array = e.get("conds", [])
			if cs.is_empty():
				return true
			for cond in cs:
				if _conj_true(cond, world):
					return true
			return false
	return false

func _dnf(v: Variant) -> Array:
	if v is Dictionary:
		if v.has("or"):
			var out: Array = []
			for b in v["or"]:
				out.append_array(_dnf(b))
			return out
		if v.has("and"):
			var acc: Array = [[]]
			for b in v["and"]:
				var sub: Array = _dnf(b)
				var nxt: Array = []
				for ca in acc:
					for cb in sub:
						nxt.append(ca + cb)
				acc = nxt
			return acc
		return [[v]]
	if v is Array:
		var out2: Array = []
		for e in v:
			out2.append_array(_dnf(e))
		return out2
	return [[v]]

func _term_true(lit: Variant, world: int) -> bool:
	if not (lit is Dictionary):
		return true
	return LogicEvaluator._evaluate_logic(lit, world, "any", null, LogicEvaluator.BLUR_NONE)

func _setting_matches_value(actual: Variant, expected: Variant) -> bool:
	if expected == null:
		if actual == null or actual == false:
			return false
		if actual is Array:
			return not (actual as Array).is_empty()
		if actual is PackedStringArray:
			return not (actual as PackedStringArray).is_empty()
		if actual is Dictionary:
			return not (actual as Dictionary).is_empty()
		return true

	if expected is Array:
		for ev in expected:
			if _setting_matches_value(actual, ev):
				return true
		return false

	if expected is Dictionary and expected.has("not"):
		var neg: Variant = expected["not"]
		var neg_arr: Array = neg if neg is Array else [neg]
		for ev in neg_arr:
			if _setting_matches_value(actual, ev):
				return false
		return true

	if actual is Array:
		for av in actual:
			if str(av).strip_edges().to_lower() == str(expected).strip_edges().to_lower():
				return true
		return false

	if actual is PackedStringArray:
		for av in actual:
			if str(av).strip_edges().to_lower() == str(expected).strip_edges().to_lower():
				return true
		return false

	if actual is Dictionary:
		if expected is bool:
			if expected:
				for v in actual.values():
					if v == true:
						return true
				return false
			return actual.is_empty()

		var want := str(expected).strip_edges()
		if want == "":
			return false

		if actual.has(want):
			var v: Variant = actual[want]
			if v is bool:
				return v
			return true

		var lw := want.to_lower()
		for k in actual.keys():
			if str(k).strip_edges().to_lower() == lw:
				var v2: Variant = actual[k]
				if v2 is bool:
					return v2
				return true

		return false

	return str(actual).strip_edges().to_lower() == str(expected).strip_edges().to_lower()

func _conj_true(cond: Array, world: int) -> bool:
	for lit in cond:
		if not _term_true(lit, world):
			return false
	return true

func _populate_place_fields() -> void:
	if from_select == null or to_select == null: return
	var pf := _sel(from_select)
	var pt := _sel(to_select)
	from_select.clear()
	to_select.clear()

	var order: Array = []
	var groups: Dictionary = {}
	for p in gps_places:
		var nm := str(p.get("name", "")).strip_edges()
		if nm == "": continue
		if p.get("hidden", false): continue
		if not _is_place_visible(nm): continue
		var g := _place_game(p)
		var r := _place_region(p)
		var k := g + "|" + r
		if not groups.has(k):
			groups[k] = []
			order.append([g, r, k])
		var grp: Array = groups[k]
		grp.append(nm)
		groups[k] = grp

	var last_game := ""
	for entry in order:
		var g2 := str(entry[0])
		var r2 := str(entry[1])
		if g2 != "" and g2 != last_game:
			from_select.add_separator(g2)
			to_select.add_separator(g2)
			last_game = g2
		if r2 != "":
			from_select.add_separator("  " + r2)
			to_select.add_separator("  " + r2)
		var grp2: Array = groups[entry[2]]
		for nm2 in grp2:
			from_select.add_item(nm2)
			to_select.add_item(nm2)

	if pf != "":
		var i := _find(from_select, pf)
		if i >= 0: from_select.select(i)
	if pt != "":
		var i := _find(to_select, pt)
		if i >= 0: to_select.select(i)

	for ob in [from_select, to_select]:
		if ob.selected < 0 or ob.is_item_separator(ob.selected):
			for i in range(ob.item_count):
				if not ob.is_item_separator(i):
					ob.select(i)
					break

	_limit_popup_height(from_select)
	_limit_popup_height(to_select)

func _get_place_maps(p: Dictionary) -> Array:
	if not p is Dictionary: return []
	var mp_raw = p.get("map", "")
	var maps: Array = []
	if mp_raw is Array:
		for item in mp_raw:
			var s := str(item).strip_edges()
			if s != "": maps.append(s)
	else:
		var s := str(mp_raw).strip_edges()
		if s != "": maps.append(s)
	return maps

func _place_game(p: Dictionary) -> String:
	var maps := _get_place_maps(p)
	if maps.is_empty(): return ""
	var mp := str(maps[0])
	if mp.contains("|"):
		return mp.split("|")[0].strip_edges()
	return ""

func _place_region(p: Dictionary) -> String:
	var maps := _get_place_maps(p)
	if maps.is_empty(): return ""
	var mp := str(maps[0])
	var parts := mp.split("|")
	if parts.size() >= 2:
		return str(parts[1]).strip_edges()
	return ""

func _sel(ob: OptionButton) -> String:
	if ob and ob.selected >= 0:
		return str(ob.get_item_text(ob.selected)).strip_edges()
	return ""

func _find(ob: OptionButton, nm: String) -> int:
	for i in range(ob.item_count):
		if ob.is_item_separator(i): continue
		if str(ob.get_item_text(i)).strip_edges() == nm: return i
	return -1

func _init_world_filter() -> void:
	if world_filter == null: return
	var prev := _world()
	world_filter.clear()
	var n := _worlds_count()
	for i in range(1, n + 1):
		world_filter.add_item("World " + str(i), i - 1)
	if prev >= 1 and prev <= n:
		world_filter.select(prev - 1)
	elif n >= 1:
		world_filter.select(0)

func _worlds_count() -> int:
	var mn = _main()
	if mn and mn.has_method("get_worlds_count"):
		return max(1, int(mn.get_worlds_count()))
	return 1

func _world() -> int:
	if world_filter and world_filter.selected >= 0:
		return world_filter.selected + 1
	return 1

func _on_load_pressed() -> void:
	var mn = _main()
	if mn and mn.has_method("_on_load_pressed"): mn._on_load_pressed()
	call_deferred("_rebuild_and_recompute")

func _rebuild_and_recompute() -> void:
	_graph_world = -1
	_build_graph()
	_graph_world = _world()
	_populate_place_fields()
	_update_hashes()
	_recompute_route()

func _on_save_pressed() -> void:
	var mn = _main()
	if mn and mn.has_method("_on_save_pressed"): mn._on_save_pressed()

func _on_clear_pressed() -> void:
	var mn = _main()
	if mn and mn.has_method("_on_clear_pressed"): mn._on_clear_pressed()
	call_deferred("_recompute_route")

func set_from_by_map_key(game: String, region: String, subregion: String) -> void:
	if from_select == null: return
	var mk := "%s|%s|%s" % [game.strip_edges(), region.strip_edges(), subregion.strip_edges()]
	var place_maps: Array = _place_by_map.get(mk, [])
	for nm in place_maps:
		var i := _find(from_select, nm)
		if i >= 0 and from_select.selected != i:
			from_select.select(i)
			_recompute_route()
			return

func _recompute_route() -> void:
	if gps_output == null or not is_visible_in_tree(): return
	var mn = _main()
	var has_log: bool = (mn != null) and mn.has_method("get_log_data") and not mn.get_log_data().is_empty()
	if not has_log:
		gps_output.text = "[color=#888888]Load a spoiler log or tracker save[/color]"
		return
	if from_select == null or to_select == null or from_select.selected < 0 or to_select.selected < 0:
		gps_output.text = "[color=#888888]Select From and To points[/color]"
		return
	var fn := _sel(from_select)
	var tn := _sel(to_select)
	if fn == tn:
		gps_output.text = "[color=#80ff80]You are already at: %s[/color]" % fn
		return
	var world := _world()
	if not LogicEvaluator.is_reach_prepared(world):
		gps_output.text = "[color=#888888]Logic is still computing…[/color]"
		return
	if not _graph_built:
		_build_graph()

	var goal_macros: Array = []
	var tn_macros: Dictionary = _place_macros.get(tn, {})
	for g in tn_macros.keys():
		var cg := _canon(str(g))
		if _zone_macros.has(cg) and not goal_macros.has(cg): goal_macros.append(cg)
	var start_macros: Array = []
	var fn_macros: Dictionary = _place_macros.get(fn, {})
	for s in fn_macros.keys():
		var cs := _canon(str(s))
		if _zone_macros.has(cs) and not start_macros.has(cs): start_macros.append(cs)
	if goal_macros.is_empty() or start_macros.is_empty():
		gps_output.text = "[color=#ff6666]No route available yet[/color]"
		return

	var to_ok := false
	for m in goal_macros:
		if LogicEvaluator.evaluate_macro(str(m), world):
			to_ok = true
			break
	if not to_ok:
		gps_output.text = "[color=#ff6666]No route available yet[/color]"
		return

	var raw_chains: Array = _find_all_shortest_visible_paths(start_macros, goal_macros, world, fn)

	if raw_chains.is_empty():
		gps_output.text = "[color=#ff6666]No route available yet[/color]"
		return

	if raw_chains.size() == 1 and raw_chains[0].is_empty():
		gps_output.text = "[color=#80ff80]You are already in the same area: %s[/color]" % tn
		return

	var rendered_chains: Array = []
	var seen_keys: Dictionary = {}

	for ch in raw_chains:
		var collapsed := _collapse_chain(ch)
		var lines := _render_chain_lines(collapsed, fn)

		if lines.is_empty():
			continue

		var key := "\n".join(lines)
		if seen_keys.has(key):
			continue

		seen_keys[key] = true
		rendered_chains.append(lines)

	if rendered_chains.is_empty():
		gps_output.text = "[color=#80ff80]You are already in the same area: %s[/color]" % tn
		return

	var blocks := PackedStringArray()
	for j in range(rendered_chains.size()):
		if rendered_chains.size() > 1:
			blocks.append("[color=#888888]— Route %d —[/color]" % (j + 1))
		blocks.append("\n".join(rendered_chains[j]))

	gps_output.text = "\n\n".join(blocks)

func _label_for_macro(m: String) -> String:
	var place: String = str(_macro_to_place.get(m, ""))
	if place != "":
		return place
	return m


func _render_chain_lines(chain: Array, start_label: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	var last_label := start_label

	for e in chain:
		var to := str(e.get("to", ""))
		if to == "":
			continue

		var kind := str(e.get("kind", ""))
		var label := _label_for_macro(to)
		if label == "":
			continue

		var prefix := ""
		match kind:
			"marker":
				prefix = str(e.get("marker", ""))
				if prefix == "":
					prefix = str(e.get("code", ""))
			"qj":
				prefix = str(e.get("name", ""))
			"walk":
				prefix = ""

		if kind == "walk" and label == last_label:
			continue

		var line: String
		if prefix == "":
			line = "- [color=#ffd966]%s[/color]" % label
		else:
			line = "[color=#7fd0ff]%s[/color] - [color=#ffd966]%s[/color]" % [prefix, label]

		out.append(line)
		last_label = label

	return out

func _state_key(node: String, label: String) -> String:
	return node + STATE_SEP + label


func _state_parts(key: String) -> PackedStringArray:
	return key.split(STATE_SEP, false, 2)


func _edge_signature(e: Dictionary) -> String:
	return "%s|%s|%s|%s|%s|%s" % [
		str(e.get("kind", "")),
		str(e.get("to", "")),
		str(e.get("marker", "")),
		str(e.get("name", "")),
		str(e.get("code", "")),
		str(e.get("fixed", false))
	]


func _visible_step(e: Dictionary, last_label: String) -> Array:
	var kind := str(e.get("kind", ""))
	var to := str(e.get("to", ""))
	var label := _label_for_macro(to)

	if kind == "walk":
		# Скрытый внутренний макрос — не даёт строку в выводе.
		if not _known_zone_macros.has(to):
			return [0, last_label]

		# Если имя карты повторяется подряд, render_chain_lines её скроет.
		if label == last_label:
			return [0, last_label]

		return [1, label]

	# marker / qj всегда выводятся отдельной строкой.
	return [1, label]


func _heap_item_less(a: Array, b: Array) -> bool:
	var ac := int(a[0])
	var bc := int(b[0])
	if ac != bc:
		return ac < bc
	return str(a[1]) < str(b[1])


func _heap_push(heap: Array, cost: int, key: String) -> void:
	heap.append([cost, key])

	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if _heap_item_less(heap[i], heap[p]):
			var tmp: Array = heap[i]
			heap[i] = heap[p]
			heap[p] = tmp
			i = p
		else:
			break


func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()

	if not heap.is_empty():
		heap[0] = last

		var i := 0
		while true:
			var l := i * 2 + 1
			var r := l + 1
			var smallest := i

			if l < heap.size() and _heap_item_less(heap[l], heap[smallest]):
				smallest = l

			if r < heap.size() and _heap_item_less(heap[r], heap[smallest]):
				smallest = r

			if smallest == i:
				break

			var tmp: Array = heap[i]
			heap[i] = heap[smallest]
			heap[smallest] = tmp
			i = smallest

	return top


func _find_all_shortest_visible_paths(
	start_macros: Array,
	goal_macros: Array,
	world: int,
	start_label: String
) -> Array:
	if start_macros.is_empty() or goal_macros.is_empty():
		return []

	var goal_set: Dictionary = {}
	for g in goal_macros:
		goal_set[str(g)] = true

	for sm in start_macros:
		if goal_set.has(str(sm)):
			return [[]]

	var available_any_edges: Array = []
	for e in (_adj.get("__ANY__", []) as Array):
		if _edge_available(e, world):
			available_any_edges.append(e)

	var dist: Dictionary = {}
	var preds: Dictionary = {}
	var start_keys: Dictionary = {}
	var heap: Array = []

	for sm in start_macros:
		var key := _state_key(str(sm), start_label)
		dist[key] = 0
		preds[key] = []
		start_keys[key] = true
		_heap_push(heap, 0, key)

	var goal_cost := -1
	var goal_keys: Array = []

	while not heap.is_empty():
		var item := _heap_pop(heap)
		var cost := int(item[0])
		var key := str(item[1])

		if not dist.has(key):
			continue
		if cost > int(dist[key]):
			continue

		var parts := _state_parts(key)
		var node := str(parts[0])
		var last_label := str(parts[1]) if parts.size() > 1 else start_label

		if goal_cost >= 0 and cost > goal_cost:
			break

		if goal_set.has(node):
			if goal_cost < 0:
				goal_cost = cost

			if cost == goal_cost and not goal_keys.has(key):
				goal_keys.append(key)

			continue

		var all_edges: Array = []

		for e in (_adj.get(node, []) as Array):
			all_edges.append(e)

		for e in available_any_edges:
			all_edges.append(e)

		for e in all_edges:
			var nxt := str(e.get("to", ""))
			if nxt == "":
				continue

			if not _edge_available(e, world):
				continue

			var step := _visible_step(e, last_label)
			var add_cost := int(step[0])
			var next_label := str(step[1])
			var next_cost := cost + add_cost
			var next_key := _state_key(nxt, next_label)

			if not dist.has(next_key) or next_cost < int(dist[next_key]):
				dist[next_key] = next_cost
				preds[next_key] = [[key, e]]
				_heap_push(heap, next_cost, next_key)

			elif next_cost == int(dist[next_key]):
				if start_keys.has(next_key):
					continue

				if not preds.has(next_key):
					preds[next_key] = []

				var arr: Array = preds[next_key]
				if arr.size() >= MAX_PATH_PREDS:
					continue

				var sig := _edge_signature(e)
				var dup := false

				for pr in arr:
					var pe: Dictionary = pr[1]
					if str(pr[0]) == key and _edge_signature(pe) == sig:
						dup = true
						break

				if not dup:
					arr.append([key, e])
					preds[next_key] = arr

	if goal_cost < 0 or goal_keys.is_empty():
		return []

	var results: Array = []
	const CAP := 16

	var stack: Array = []
	for gk in goal_keys:
		stack.append([gk, [], {gk: true}])

	while not stack.is_empty() and results.size() < CAP:
		var it: Array = stack.pop_back()
		var cur_key := str(it[0])
		var chain: Array = it[1]
		var visited: Dictionary = it[2]

		var prs: Array = preds.get(cur_key, [])

		if prs.is_empty():
			results.append(chain)
			continue

		for pr in prs:
			var pk := str(pr[0])
			if visited.has(pk):
				continue

			var pparts := _state_parts(pk)
			var edge: Dictionary = (pr[1] as Dictionary).duplicate()
			edge["from"] = str(pparts[0])

			var next_chain: Array = chain.duplicate()
			next_chain.push_front(edge)

			var next_visited: Dictionary = visited.duplicate()
			next_visited[pk] = true

			stack.append([pk, next_chain, next_visited])

	return results

func _main() -> Node:
	if _main_node_cache == null or not is_instance_valid(_main_node_cache):
		_main_node_cache = get_tree().get_first_node_in_group("main_scene")
	return _main_node_cache

func _limit_popup_height(ob: OptionButton) -> void:
	if ob == null: return
	var pm := ob.get_popup()
	var cb := Callable(self, "_apply_popup_limit").bind(ob)
	if not pm.about_to_popup.is_connected(cb):
		pm.about_to_popup.connect(cb)
	_apply_popup_limit(ob)

func _apply_popup_limit(ob: OptionButton) -> void:
	var pm := ob.get_popup()
	var f := pm.get_theme_font("font")
	var fs := pm.get_theme_font_size("font_size")
	var vsep := pm.get_theme_constant("v_separation")
	var sb := pm.get_theme_stylebox("panel")
	var item_h := int(f.get_height(fs)) + vsep
	var pad := int(sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM))
	var h := item_h * POPUP_VISIBLE_ITEMS + pad + vsep
	var w := int(pm.get_contents_minimum_size().x) + 8
	pm.max_size = Vector2i.ZERO
	pm.max_size = Vector2i(maxi(w, 64), h)

func _compute_macro_zones() -> void:
	_macro_zones.clear()
	for m in _macro_closure:
		if _zone_macros.has(m): continue
		var body: Variant = LogicEvaluator.get_macro_body(m)
		if body == null: continue
		var zs: Array = []
		var body_macros: Dictionary = _collect_macros(body)
		for ref in body_macros.keys():
			var r := _canon(str(ref).strip_edges())
			if r == m: continue
			if _zone_macros.has(r) and not zs.has(r): zs.append(r)
		if not zs.is_empty():
			_macro_zones[m] = zs

func _compute_zone_implies() -> void:
	_zone_implies.clear()
	for m in _macro_closure:
		if _zone_macros.has(m): continue
		var body: Variant = LogicEvaluator.get_macro_body(m)
		if body == null: continue
		var conjs: Array = _dnf(body)
		for K in conjs:
			if K.size() != 1: continue
			var lit: Variant = K[0]
			if not (lit is Dictionary and lit.has("macro")): continue
			var r := _canon(str(lit["macro"]).strip_edges())
			if r == m: continue
			if not _zone_implies.has(m): _zone_implies[m] = []
			var impl_arr: Array = _zone_implies[m]
			if not impl_arr.has(r): impl_arr.append(r)
			_zone_implies[m] = impl_arr
	for m in _zone_implies.keys():
		var stack: Array = Array(_zone_implies[m]).duplicate()
		var seen: Dictionary = {}
		var out: Array = []
		while not stack.is_empty():
			var x: String = str(stack.pop_back())
			if seen.has(x): continue
			seen[x] = true
			if _zone_macros.has(x):
				if not out.has(x): out.append(x)
			else:
				var next_impl: Array = _zone_implies.get(x, [])
				for y in next_impl:
					stack.append(y)
		_zone_implies[m] = out

func _src_zones_of(macro_name: String) -> Array:
	var es := _canon(macro_name)
	if _zone_macros.has(es):
		return [es]
	var out: Array = []
	var m_zones: Array = _macro_zones.get(macro_name, [])
	for z in m_zones:
		if not out.has(z): out.append(z)
	return out

func _collapse_chain(chain: Array) -> Array:
	if chain.is_empty():
		return []
	var kept: Array = []
	var seg_start: String = str(chain[0].get("from", ""))
	for e in chain:
		var kind := str(e.get("kind", ""))
		var to := str(e.get("to", ""))
		if kind == "walk" and not _known_zone_macros.has(to):
			continue
		var ve: Dictionary = (e as Dictionary).duplicate()
		ve["from"] = seg_start
		kept.append(ve)
		seg_start = to
	return kept

func _is_place_visible(nm: String) -> bool:
	var cond: Dictionary = _place_show_if.get(nm, {})
	if cond.is_empty():
		return true

	var setting := str(cond.get("setting", "")).strip_edges()
	if setting == "":
		return true

	var expected: Variant = cond.get("value", null)
	return _setting_matches_value(_get_setting_value(setting), expected)

func _is_per_world_dict(d: Dictionary) -> bool:
	if d.is_empty():
		return false
	for k in d.keys():
		var ks := str(k).strip_edges()
		if not ks.is_valid_int():
			return false
	return true


func _unwrap_world_value(raw: Variant, world: int) -> Variant:
	if not (raw is Dictionary):
		return raw

	var d: Dictionary = raw
	if not _is_per_world_dict(d):
		return raw

	if d.has(world):
		return d[world]

	var ws := str(world)
	if d.has(ws):
		return d[ws]

	if d.size() == 1:
		return d.values()[0]

	if d.has(1):
		return d[1]

	if d.has("1"):
		return d["1"]

	return null

func _get_setting_value(setting: String) -> Variant:
	var mn = _main()
	if mn == null or not mn.has_method("get_current_settings"):
		return null

	var s = mn.get_current_settings()
	if not (s is Dictionary):
		return null

	return _get_setting_value_from_dict(s, setting, _world())

func _get_setting_value_from_dict(s: Dictionary, setting: String, world: int) -> Variant:
	if s.has(setting):
		return _unwrap_world_value(s[setting], world)

	var ls := setting.to_lower()
	for k in s.keys():
		if str(k).strip_edges().to_lower() == ls:
			return _unwrap_world_value(s[k], world)

	for container_key in ["options", "settings", "values", "current", "data", "world", "players"]:
		var c: Variant = s.get(container_key, null)
		if c is Dictionary:
			var cd: Dictionary = c
			if cd.has(setting):
				return _unwrap_world_value(cd[setting], world)
			for k in cd.keys():
				if str(k).strip_edges().to_lower() == ls:
					return _unwrap_world_value(cd[k], world)

	return null

func _variant_to_sig(v: Variant) -> String:
	if v == null:
		return "null"

	if v is bool:
		return "true" if (v as bool) else "false"

	if v is Array:
		var items := PackedStringArray()
		for x in v:
			items.append(str(x))
		items.sort()
		return "[" + ",".join(items) + "]"

	if v is PackedStringArray:
		var items2 := PackedStringArray()
		for x in v:
			items2.append(str(x))
		items2.sort()
		return "[" + ",".join(items2) + "]"

	if v is Dictionary:
		var kv := PackedStringArray()
		for k in v.keys():
			kv.append("%s=%s" % [str(k), _variant_to_sig(v[k])])
		kv.sort()
		return "{" + ",".join(kv) + "}"

	return str(v)


func _settings_fingerprint() -> String:
	var mn = _main()
	if mn == null or not mn.has_method("get_current_settings"):
		return ""

	var s = mn.get_current_settings()
	if not (s is Dictionary):
		return ""

	var world := _world()
	var keys: Array = []

	for cond_variant in _place_show_if.values():
		if not (cond_variant is Dictionary):
			continue
		var cond: Dictionary = cond_variant
		var st := str(cond.get("setting", "")).strip_edges()
		if st != "" and not keys.has(st):
			keys.append(st)

	# Настройки, которые могут влиять на граф/поведение GPS.
	for extra in ["alterLostWoodsExits", "jpLayouts"]:
		if not keys.has(extra):
			keys.append(extra)

	keys.sort()

	var parts := PackedStringArray()
	for k in keys:
		var v = _get_setting_value_from_dict(s, str(k), world)
		parts.append("%s=%s" % [str(k), _variant_to_sig(v)])

	parts.sort()
	return "|".join(parts)
