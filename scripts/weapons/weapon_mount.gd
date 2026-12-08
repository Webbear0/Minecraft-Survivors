extends Node2D
## 模块化武器挂点容器：根据 GameState.weapons 动态激活并刷新各武器等级

var _weapon_nodes: Dictionary = {}


func _ready() -> void:
	GameState.weapons_changed.connect(_sync_weapons)
	_sync_weapons()


func _sync_weapons() -> void:
	# 清理已被替换或移除的旧武器节点
	for existing_wid: String in _weapon_nodes.keys():
		if GameState.get_weapon_level(existing_wid) <= 0:
			var old_node: Node = _weapon_nodes[existing_wid]
			if is_instance_valid(old_node):
				old_node.set_process(false)
				old_node.set_process_input(false)
				if old_node.has_method("clear_pending_bursts"):
					old_node.clear_pending_bursts()
				old_node.queue_free()
			_weapon_nodes.erase(existing_wid)

	for wid: String in GameState.weapons.keys():
		var lv: int = GameState.get_weapon_level(wid)
		if lv > 0 and not _weapon_nodes.has(wid):
			var node: Node = _create_weapon_node(wid)
			if node != null:
				add_child(node)
				_weapon_nodes[wid] = node
		if _weapon_nodes.has(wid) and _weapon_nodes[wid].has_method("set_weapon_level"):
			_weapon_nodes[wid].set_weapon_level(lv)


func _create_weapon_node(wid: String) -> Node:
	var script_map: Dictionary = {
		"sword": "res://scripts/weapons/sword_weapon.gd",
		"ranged": "res://scripts/weapons/ranged_weapon.gd",
		"axe": "res://scripts/weapons/axe_weapon.gd",
		"spear": "res://scripts/weapons/spear_weapon.gd",
		"fireball": "res://scripts/weapons/fireball_weapon.gd",
		"poison_potion": "res://scripts/weapons/potion_weapon.gd",
		"blaze_aura": "res://scripts/weapons/blaze_aura_weapon.gd",
		"trident": "res://scripts/weapons/trident_weapon.gd",
		"mace": "res://scripts/weapons/mace_weapon.gd",
		"sonic_boom": "res://scripts/weapons/sonic_boom_weapon.gd",
		"evo_inferno_meteor": "res://scripts/weapons/evo_inferno_meteor_weapon.gd",
		"evo_soul_resonance": "res://scripts/weapons/evo_soul_resonance_weapon.gd",
		"evo_dragon_breath": "res://scripts/weapons/evo_dragon_breath_weapon.gd",
		"evo_storm_trident": "res://scripts/weapons/evo_storm_trident_weapon.gd",
		"evo_starfall_mace": "res://scripts/weapons/evo_starfall_mace_weapon.gd"
	}
	var path: String = script_map.get(wid, "")
	if path == "" or not ResourceLoader.exists(path):
		return null
	var script_res: Script = load(path)
	var weapon_node := Node2D.new()
	weapon_node.name = wid.capitalize().replace(" ", "")
	weapon_node.set_script(script_res)
	return weapon_node
