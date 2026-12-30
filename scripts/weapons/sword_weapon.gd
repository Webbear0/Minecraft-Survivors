extends WeaponBase
## 主剑武器：沿面朝水平左/右挥砍，Lv.2 解锁反方向补斩，外观与属性按 木/金→石/铜→铁→钻→下界合金 演化

const SLASH_SCENE: PackedScene = preload("res://scenes/projectiles/sword_slash.tscn")

const COOLDOWNS: Array[float] = [1.05, 0.96, 0.88, 0.80, 0.72]
const DAMAGES: Array[float] = [11.0, 13.0, 17.0, 23.0, 34.0]
const RADII: Array[float] = [36.0, 42.0, 48.0, 54.0, 62.0]
const KNOCKBACKS: Array[float] = [90.0, 105.0, 120.0, 135.0, 150.0]


func _get_cooldown() -> float:
	var idx: int = mini(weapon_level - 1, COOLDOWNS.size() - 1)
	var tier: Dictionary = GameState.get_sword_tier_info(weapon_level, owner_peer_id)
	var eff_mult: float = 0.72 if owner_has_enchant("sword", "efficiency") else 1.0
	return COOLDOWNS[idx] * float(tier.get("cd_scale", 1.0)) * get_owner_cooldown_mult() * eff_mult


func _try_fire() -> bool:
	var idx: int = mini(weapon_level - 1, DAMAGES.size() - 1)
	var tier: Dictionary = GameState.get_sword_tier_info(weapon_level, owner_peer_id)
	var dmg: int = calc_damage(DAMAGES[idx] + float(tier.get("dmg_bonus", 0)))
	var has_sweep: bool = owner_has_enchant("sword", "sweeping")
	var has_fire: bool = owner_has_enchant("sword", "fire_aspect")
	var radius: float = calc_area((RADII[idx] + (4.0 if (owner_has_shop_upgrade("weapon_t2_copper") and weapon_level >= 2) else 0.0)) * (1.35 if has_sweep else 1.0))
	var half_ang: float = 92.0 if has_sweep else 44.0
	var knock: float = KNOCKBACKS[idx]
	var tex: Texture2D = load(tier["icon"] as String)
	var col: Color = Color(1.0, 0.56, 0.22) if has_fire else (tier["color"] as Color)
	var b_dur: float = 3.0 if has_fire else 0.0

	var dir_x: float = _get_player_facing_x()
	_spawn_horizontal_slash(Vector2(dir_x, 0.0), dmg, radius, knock, tex, col, half_ang, b_dur)

	if weapon_level >= 2:
		var back_dir := Vector2(-dir_x, 0.0)
		schedule_burst(0.12, func() -> void:
			if is_inside_tree() and not GameState.is_game_over:
				_spawn_horizontal_slash(back_dir, dmg, radius, knock, tex, col, half_ang, b_dur)
		)
	return true


func _get_player_facing_x() -> float:
	var player: Node2D = get_owner_player()
	if player != null and player.get("facing_x") != null:
		return float(player.get("facing_x"))
	return 1.0


func _spawn_horizontal_slash(dir: Vector2, dmg: int, radius: float, knock: float, tex: Texture2D, col: Color, half_ang: float = 44.0, b_dur: float = 0.0) -> void:
	var container := get_projectiles_container()
	if container == null:
		return
	var slash: Area2D = SLASH_SCENE.instantiate()
	slash.global_position = global_position + dir * 4.0
	slash.setup(dir, dmg, radius, false, tex, col, half_ang, knock, b_dur, 4)
	container.add_child(slash)
	AudioManager.play("sweep", -8.0, 1.12, 0.08)
	NetworkManager.send_weapon_visual("slash", {
		"owner_peer_id": owner_peer_id,
		"x": slash.global_position.x, "y": slash.global_position.y,
		"dir_x": dir.x, "dir_y": dir.y,
		"radius": radius, "half_angle": half_ang,
		"texture": tex.resource_path, "color": col,
	}, "sweep", -8.0, 1.12, 0.08)
