extends CharacterBody2D
## 玩家控制角色（Steve）：8 向归一化移动、帧动画、相机震屏、受击无敌帧与两段式拾取检测

const BASE_SPEED: float = 82.0
const INVINCIBLE_DURATION: float = 0.65
const SPEAR_DASH_POST_INVINCIBLE: float = 0.20
const SPEAR_DOUBLE_TAP_WINDOW_MS: int = 360
const SPEAR_CHORD_LEAD_MS: int = 80
const SPEAR_STEER_WINDOW_MS: int = 85
const CLIENT_SPEAR_READY_FLASH: float = 0.42
const SPEAR_MOVE_ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
const EXPLOSION_WAVE_SCRIPT: Script = preload("res://scripts/effects/explosion_wave.gd")
const SHIELD_TEX: Texture2D = preload("res://assets/textures/items/shield.png")
const ARMOR_SHEETS: Dictionary = {
	"leather": preload("res://assets/textures/entities/armor_leather_sheet.png"),
	"copper": preload("res://assets/textures/entities/armor_copper_sheet.png"),
	"chainmail": preload("res://assets/textures/entities/armor_chainmail_sheet.png"),
	"gold": preload("res://assets/textures/entities/armor_gold_sheet.png"),
	"iron": preload("res://assets/textures/entities/armor_iron_sheet.png"),
	"diamond": preload("res://assets/textures/entities/armor_diamond_sheet.png"),
	"netherite": preload("res://assets/textures/entities/armor_netherite_sheet.png"),
}

var owner_peer_id: int = 1
var is_local_controlled: bool = true
var _is_host_pickup_proxy: bool = false
var facing_dir: Vector2 = Vector2.RIGHT
var facing_x: float = 1.0  # 记录最后水平朝向（1.0=右, -1.0=左），供铁剑左右挥砍使用
var move_input_dir: Vector2 = Vector2.ZERO
var is_actively_moving: bool = false
var _walk_time: float = 0.0
var _knockback: Vector2 = Vector2.ZERO
var _is_invincible: bool = false
var _is_totem_shield: bool = false
var _is_dash_shield: bool = false
var _is_block_shield: bool = false
var _invincible_timer: float = 0.0
var _shield_cd_timer: float = 0.0
var _shield_flash_timer: float = 0.0
var _proj_swift_timer: float = 0.0
var _enchant_notice_cd: float = 0.0
var _dash_timer: float = 0.0
var _dash_dir: Vector2 = Vector2.RIGHT
var _dash_speed: float = 0.0
var _shake_strength: float = 0.0
var _night_light: PointLight2D = null
var _state_send_timer: float = 0.0
var _local_armor_tier: String = ""
var _spear_tap_ms: Dictionary = {}
var _last_client_dash_ms: int = -99999
var _client_dash_chord_until_ms: int = 0
var _client_dash_steer_axes: Vector2 = Vector2.ZERO
var _client_spear_dash_cd: float = 0.0
var _client_spear_dash_cd_total: float = 0.1
var _client_spear_ready_flash: float = 0.0
var _remote_initialized: bool = false
var _remote_prev_pos: Vector2 = Vector2.ZERO
var _remote_target_pos: Vector2 = Vector2.ZERO
var _remote_interp_elapsed: float = 0.0
var _remote_interp_duration: float = 0.05
var _remote_is_dashing: bool = false

@onready var sprite: Sprite2D = $Sprite2D
@onready var armor_sprite: Sprite2D = $Sprite2D/ArmorSprite
@onready var camera: Camera2D = $Camera2D
@onready var hurtbox: Area2D = $Hurtbox
@onready var magnet_shape: CollisionShape2D = $MagnetArea/CollisionShape2D
@onready var collect_area: Area2D = $CollectArea
@onready var hp_bar_fill: ColorRect = $MiniHpBar/Fill


func _enter_tree() -> void:
	var local_peer_id: int = GameState.DEFAULT_PEER_ID
	if NetworkManager.is_online and NetworkManager.local_peer_id > 0:
		local_peer_id = NetworkManager.local_peer_id
	is_local_controlled = owner_peer_id == local_peer_id
	var mount := get_node_or_null("WeaponMount")
	if mount != null and mount.get("owner_peer_id") != null:
		mount.set("owner_peer_id", owner_peer_id)
		if mount.get("active") != null:
			var weapons_authority: bool = is_local_controlled
			if NetworkManager.is_online:
				weapons_authority = NetworkManager.is_host
			mount.set("active", weapons_authority)


func _ready() -> void:
	add_to_group("player")
	var player_data = GameState.get_player_data(owner_peer_id)
	var cdef: Dictionary = GameState.get_character_def(player_data.selected_character)
	var sheet_path: String = cdef.get("sheet", "")
	if sheet_path != "" and ResourceLoader.exists(sheet_path):
		sprite.texture = load(sheet_path)
	_setup_peer_label()

	if is_local_controlled:
		hurtbox.area_entered.connect(_on_hurtbox_area_entered)
		hurtbox.body_entered.connect(_on_hurtbox_body_entered)
		$MagnetArea.area_entered.connect(_on_magnet_area_entered)
		collect_area.area_entered.connect(_on_collect_area_entered)
		GameState.stats_changed.connect(_update_magnet_radius)
		GameState.inventory_changed.connect(_update_armor_visual)
		GameState.hp_changed.connect(_on_hp_changed)
		GameState.trigger_camera_shake.connect(_add_camera_shake)
		GameState.totem_activated.connect(_on_totem_activated)
		_update_magnet_radius()
		_update_armor_visual()
		_on_hp_changed(player_data.hp, player_data.max_hp)
	else:
		collision_layer = 0
		collision_mask = 0
		hurtbox.set_deferred("monitoring", false)
		var magnet_area := get_node_or_null("MagnetArea") as Area2D
		if NetworkManager.is_online and NetworkManager.is_host and owner_peer_id == 2:
			# 房主端为远端 P2 代理磁吸/拾取检测，只处理团队掉落，不启用输入、攻击或受击。
			_is_host_pickup_proxy = true
			hurtbox.area_entered.connect(_on_hurtbox_area_entered)
			hurtbox.body_entered.connect(_on_hurtbox_body_entered)
			hurtbox.set_deferred("monitoring", true)
			GameState.hp_changed.connect(_on_hp_changed)
			GameState.totem_activated.connect(_on_totem_activated)
			if magnet_area != null:
				magnet_area.area_entered.connect(_on_magnet_area_entered)
				magnet_area.set_deferred("monitoring", true)
			collect_area.area_entered.connect(_on_collect_area_entered)
			collect_area.set_deferred("monitoring", true)
			_update_magnet_radius()
		else:
			collect_area.set_deferred("monitoring", false)
			if magnet_area != null:
				magnet_area.set_deferred("monitoring", false)
		_remote_prev_pos = global_position
		_remote_target_pos = global_position
	_setup_night_light()
	camera.enabled = is_local_controlled
	if is_local_controlled:
		camera.make_current()
	var lim: int = int(GameState.MAP_HALF_PX)
	camera.limit_left = -lim
	camera.limit_top = -lim
	camera.limit_right = lim
	camera.limit_bottom = lim


func _setup_night_light() -> void:
	_night_light = PointLight2D.new()
	_night_light.texture = GameState.get_soft_light_texture()
	_night_light.texture_scale = 2.6
	_night_light.color = Color(1.0, 0.92, 0.78)
	_night_light.blend_mode = Light2D.BLEND_MODE_ADD
	_night_light.energy = 0.0
	add_child(_night_light)


func _physics_process(delta: float) -> void:
	if not is_local_controlled:
		if _is_host_pickup_proxy:
			_tick_host_proxy_timers(delta)
		return
	if GameState.is_game_over or not bool(GameState.get_player_data(owner_peer_id).is_alive):
		is_actively_moving = false
		move_input_dir = Vector2.ZERO
		_dash_timer = 0.0
		velocity = Vector2.ZERO
		return

	var input_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if input_vec.length_squared() > 0.01:
		is_actively_moving = true
		move_input_dir = input_vec.normalized()
		if _dash_timer <= 0.0:
			facing_dir = move_input_dir
			if absf(input_vec.x) > 0.05:
				facing_x = signf(input_vec.x)
				sprite.flip_h = facing_x < 0.0
		_walk_time += delta * 10.0
		sprite.frame = int(_walk_time) % 4
	else:
		is_actively_moving = false
		move_input_dir = Vector2.ZERO
		if _dash_timer <= 0.0:
			_walk_time = 0.0
			sprite.frame = 0

	if _proj_swift_timer > 0.0:
		_proj_swift_timer = maxf(0.0, _proj_swift_timer - delta)
	if _enchant_notice_cd > 0.0:
		_enchant_notice_cd = maxf(0.0, _enchant_notice_cd - delta)
	if _client_spear_dash_cd > 0.0:
		_client_spear_dash_cd = maxf(0.0, _client_spear_dash_cd - delta)
		if _client_spear_dash_cd <= 0.0:
			_client_spear_ready_flash = CLIENT_SPEAR_READY_FLASH
		queue_redraw()
	elif _client_spear_ready_flash > 0.0:
		_client_spear_ready_flash = maxf(0.0, _client_spear_ready_flash - delta)
		queue_redraw()

	if _dash_timer > 0.0:
		_dash_timer = maxf(0.0, _dash_timer - delta)
		_knockback = Vector2.ZERO
		velocity = _dash_dir * _dash_speed
		sprite.frame = 1
	else:
		_knockback = _knockback.move_toward(Vector2.ZERO, 260.0 * delta)
		var swift_boost: float = 1.15 if _proj_swift_timer > 0.0 else 1.0
		var player_data = GameState.get_player_data(owner_peer_id)
		velocity = input_vec * (BASE_SPEED * float(player_data.speed_mult) * swift_boost) + _knockback
	_sync_armor_pose()
	move_and_slide()

	if _is_invincible:
		_invincible_timer -= delta
		if _is_totem_shield:
			sprite.modulate = Color(1.0, 0.92, 0.30, 0.88) if int(_invincible_timer * 20.0) % 2 == 0 else Color.WHITE
		elif _is_dash_shield:
			sprite.modulate = Color(0.75, 0.96, 1.0, 0.92) if (_dash_timer > 0.0 or int(_invincible_timer * 18.0) % 2 == 0) else Color.WHITE
		elif _is_block_shield:
			sprite.modulate = Color(0.82, 0.95, 1.0, 0.96)
		else:
			sprite.modulate = Color(1.0, 0.45, 0.45, 0.75) if int(_invincible_timer * 20.0) % 2 == 0 else Color.WHITE
		if _invincible_timer <= 0.0:
			_is_invincible = false
			_is_totem_shield = false
			_is_dash_shield = false
			_is_block_shield = false
			sprite.modulate = Color(0.68, 1.0, 0.58, 1.0) if float(GameState.get_player_data(owner_peer_id).poison_timer) > 0.0 else Color.WHITE
			_check_overlapping_enemies()
	else:
		if hurtbox.has_overlapping_bodies():
			_check_overlapping_enemies()
		if float(GameState.get_player_data(owner_peer_id).poison_timer) > 0.0:
			sprite.modulate = Color(0.68, 1.0, 0.58, 1.0)
		elif _proj_swift_timer > 0.0:
			sprite.modulate = Color(0.82, 0.96, 1.0, 1.0)
		elif sprite.modulate != Color.WHITE:
			sprite.modulate = Color.WHITE
	_send_network_state(delta)


func _tick_host_proxy_timers(delta: float) -> void:
	if _proj_swift_timer > 0.0:
		_proj_swift_timer = maxf(0.0, _proj_swift_timer - delta)
	if _enchant_notice_cd > 0.0:
		_enchant_notice_cd = maxf(0.0, _enchant_notice_cd - delta)
	if _shield_cd_timer > 0.0:
		_shield_cd_timer = maxf(0.0, _shield_cd_timer - delta)
	if _shield_flash_timer > 0.0:
		_shield_flash_timer = maxf(0.0, _shield_flash_timer - delta)
	if _dash_timer > 0.0:
		_dash_timer = maxf(0.0, _dash_timer - delta)
	if _is_invincible:
		_invincible_timer -= delta
		if _invincible_timer <= 0.0:
			_invincible_timer = 0.0
			_is_invincible = false
			_is_totem_shield = false
			_is_dash_shield = false
			_is_block_shield = false
			_check_overlapping_enemies()


func _process(delta: float) -> void:
	if not bool(GameState.get_player_data(owner_peer_id).is_alive):
		return
	if _night_light != null:
		_night_light.energy = 0.42 * GameState.get_night_intensity()
	if not is_local_controlled:
		_update_remote_interpolation(delta)
		return
	_refresh_local_armor_tier()
	if _shield_cd_timer > 0.0:
		_shield_cd_timer = maxf(0.0, _shield_cd_timer - delta)
	if _shield_flash_timer > 0.0:
		_shield_flash_timer = maxf(0.0, _shield_flash_timer - delta)
	if GameState.get_passive_level("shield") > 0 or _shield_flash_timer > 0.0:
		queue_redraw()
	if _shake_strength > 0.05:
		camera.offset = Vector2(
			randf_range(-_shake_strength, _shake_strength),
			randf_range(-_shake_strength, _shake_strength)
		)
		_shake_strength = lerpf(_shake_strength, 0.0, 12.0 * delta)
	else:
		_shake_strength = 0.0
		camera.offset = Vector2.ZERO


func _add_camera_shake(intensity: float) -> void:
	if GameState.get_active_peer_scope() != owner_peer_id:
		return
	_shake_strength = maxf(_shake_strength, intensity)


func _update_magnet_radius() -> void:
	if magnet_shape.shape is CircleShape2D:
		var player_data = GameState.get_player_data(owner_peer_id)
		(magnet_shape.shape as CircleShape2D).radius = 48.0 * float(player_data.pickup_radius_mult)


func _update_armor_visual() -> void:
	_local_armor_tier = GameState.get_armor_tier_for_player(owner_peer_id)
	_apply_armor_tier(_local_armor_tier)


func _refresh_local_armor_tier() -> void:
	var tier: String = GameState.get_armor_tier_for_player(owner_peer_id)
	if tier != _local_armor_tier:
		_local_armor_tier = tier
		_apply_armor_tier(tier)


func _apply_armor_tier(tier: String) -> void:
	if tier == "" or not ARMOR_SHEETS.has(tier):
		armor_sprite.visible = false
		armor_sprite.texture = null
		return
	var tex: Texture2D = ARMOR_SHEETS.get(tier, null) as Texture2D
	armor_sprite.texture = tex
	armor_sprite.visible = (tex != null)
	_sync_armor_pose()


func _sync_armor_pose() -> void:
	armor_sprite.frame = sprite.frame
	armor_sprite.flip_h = sprite.flip_h


func _setup_peer_label() -> void:
	if not NetworkManager.is_online and GameState.player_configs.size() < 2:
		return
	var label := Label.new()
	label.name = "PeerLabel"
	label.text = "P%d" % owner_peer_id
	label.position = Vector2(-12.0, -32.0)
	label.size = Vector2(24.0, 12.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 20
	label.add_theme_font_size_override("font_size", 8)
	label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.72) if owner_peer_id == 1 else Color(0.55, 0.86, 1.0))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 3)
	add_child(label)


func _send_network_state(delta: float) -> void:
	if not NetworkManager.is_online:
		return
	_state_send_timer -= delta
	if _state_send_timer > 0.0:
		return
	_state_send_timer = NetworkManager.PLAYER_STATE_INTERVAL
	NetworkManager.report_local_player_state(owner_peer_id, _build_network_state())


func _input(event: InputEvent) -> void:
	if not is_local_controlled or NetworkManager.is_host or not NetworkManager.is_online:
		return
	if get_tree().paused or GameState.is_game_over or GameState.is_modal_open():
		return
	if _dash_timer > 0.0 and Time.get_ticks_msec() > _client_dash_chord_until_ms:
		return
	if not bool(GameState.get_player_data(owner_peer_id).is_alive):
		return
	if GameState.get_weapon_level("spear", owner_peer_id) <= 0:
		return
	for act: StringName in SPEAR_MOVE_ACTIONS:
		if event.is_action_pressed(act, false):
			var now_ms: int = Time.get_ticks_msec()
			if now_ms <= _client_dash_chord_until_ms:
				var act_vec: Vector2 = _action_to_vec(act)
				var applied: bool = false
				if act_vec.x != 0.0 and _client_dash_steer_axes.x == 0.0:
					_client_dash_steer_axes.x = act_vec.x
					applied = true
				elif act_vec.y != 0.0 and _client_dash_steer_axes.y == 0.0:
					_client_dash_steer_axes.y = act_vec.y
					applied = true
				if applied:
					_client_dash_chord_until_ms = 0
					_spear_tap_ms.clear()
					NetworkManager.request_spear_steer(_client_dash_steer_axes.normalized())
					return
			var prev_ms: int = int(_spear_tap_ms.get(act, -99999))
			_spear_tap_ms[act] = now_ms
			if now_ms - prev_ms <= SPEAR_DOUBLE_TAP_WINDOW_MS and now_ms - _last_client_dash_ms > 250 and _client_spear_dash_cd <= 0.0:
				var held: Vector2 = _resolve_client_dash_dir(act, now_ms)
				_last_client_dash_ms = now_ms
				_spear_tap_ms.clear()
				if absf(held.x) < 0.1 or absf(held.y) < 0.1:
					_client_dash_steer_axes = Vector2(
						signf(held.x) if absf(held.x) >= 0.1 else 0.0,
						signf(held.y) if absf(held.y) >= 0.1 else 0.0
					)
					_client_dash_chord_until_ms = now_ms + SPEAR_STEER_WINDOW_MS
				else:
					_client_dash_steer_axes = Vector2.ZERO
					_client_dash_chord_until_ms = 0
				NetworkManager.request_spear_dash(held.normalized())
			return


func _action_to_vec(act: StringName) -> Vector2:
	match act:
		&"move_left":
			return Vector2.LEFT
		&"move_right":
			return Vector2.RIGHT
		&"move_up":
			return Vector2.UP
		&"move_down":
			return Vector2.DOWN
	return Vector2.ZERO


func _resolve_client_dash_dir(tapped_act: StringName, now_ms: int) -> Vector2:
	var held_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var base_vec: Vector2 = _action_to_vec(tapped_act)
	var comb_x: float = held_vec.x if absf(held_vec.x) > 0.1 else base_vec.x
	var comb_y: float = held_vec.y if absf(held_vec.y) > 0.1 else base_vec.y
	var ortho_actions: Array[StringName] = [&"move_up", &"move_down"]
	if absf(base_vec.x) <= 0.1:
		ortho_actions = [&"move_left", &"move_right"]
	var best_ms: int = -99999
	var best_act: StringName = &""
	for oa: StringName in ortho_actions:
		var oms: int = int(_spear_tap_ms.get(oa, -99999))
		if now_ms - oms <= SPEAR_CHORD_LEAD_MS and oms > best_ms:
			best_ms = oms
			best_act = oa
	if best_act != &"":
		var ovec: Vector2 = _action_to_vec(best_act)
		if ovec.x != 0.0 and absf(comb_x) < 0.1:
			comb_x = ovec.x
		if ovec.y != 0.0 and absf(comb_y) < 0.1:
			comb_y = ovec.y
	var result := Vector2(comb_x, comb_y)
	return result.normalized() if result.length_squared() > 0.01 else Vector2.RIGHT


func start_client_spear_dash_feedback(dir: Vector2, dash_speed: float, duration: float, cooldown: float) -> void:
	if not is_local_controlled:
		return
	if start_spear_dash(dir, dash_speed, duration, true):
		_client_spear_dash_cd = maxf(0.0, cooldown)
		_client_spear_dash_cd_total = maxf(0.1, cooldown)
		_client_spear_ready_flash = 0.0
		queue_redraw()


func apply_network_death() -> void:
	velocity = Vector2.ZERO
	_knockback = Vector2.ZERO
	move_input_dir = Vector2.ZERO
	is_actively_moving = false
	_dash_timer = 0.0
	_client_spear_dash_cd = 0.0
	_client_spear_ready_flash = 0.0
	_client_dash_chord_until_ms = 0
	queue_redraw()
	_invincible_timer = 0.0
	_is_invincible = false
	_is_totem_shield = false
	_is_dash_shield = false
	_is_block_shield = false
	var mount := get_node_or_null("WeaponMount")
	if mount != null and mount.has_method("set_active"):
		mount.call("set_active", false)
	for child: Node in get_children():
		if String(child.name).begins_with("VisualWeapon_"):
			child.queue_free()
	collision_layer = 0
	collision_mask = 0
	hurtbox.set_deferred("monitoring", false)
	hurtbox.collision_layer = 0
	hurtbox.collision_mask = 0
	collect_area.set_deferred("monitoring", false)
	collect_area.collision_layer = 0
	collect_area.collision_mask = 0
	var magnet_area := get_node_or_null("MagnetArea") as Area2D
	if magnet_area != null:
		magnet_area.set_deferred("monitoring", false)
		magnet_area.collision_layer = 0
		magnet_area.collision_mask = 0
	if _night_light != null:
		_night_light.energy = 0.0
	sprite.modulate = Color(0.42, 0.42, 0.48, 0.82)
	var mini_bar := get_node_or_null("MiniHpBar") as CanvasItem
	if mini_bar != null:
		mini_bar.visible = false


func enter_spectate_teammate(target: Node2D) -> void:
	if target == null or not is_instance_valid(target):
		return
	camera.enabled = false
	var target_camera := target.get_node_or_null("Camera2D") as Camera2D
	if target_camera == null:
		return
	target_camera.enabled = true
	target_camera.position_smoothing_enabled = true
	target_camera.position_smoothing_speed = 9.0
	target_camera.make_current()
	var target_peer: int = int(target.get("owner_peer_id")) if target.get("owner_peer_id") != null else 1
	var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree().current_scene != null else null
	if hud != null and hud.has_method("show_spectator_label"):
		hud.call("show_spectator_label", target_peer)


func _build_network_state() -> Dictionary:
	var dir: Vector2 = facing_dir if facing_dir.length_squared() > 0.0001 else Vector2(facing_x, 0.0)
	dir = dir.normalized()
	return {
		"peer_id": owner_peer_id,
		"x": global_position.x,
		"y": global_position.y,
		"facing_x": facing_x,
		"facing_dir_x": dir.x,
		"facing_dir_y": dir.y,
		"flip": sprite.flip_h,
		"frame": sprite.frame,
		"moving": is_actively_moving,
		"dashing": is_dashing(),
		"armor_tier": _local_armor_tier,
	}


func apply_remote_state(state: Dictionary) -> void:
	if is_local_controlled:
		return
	var target_pos := Vector2(float(state.get("x", global_position.x)), float(state.get("y", global_position.y)))
	if not _remote_initialized:
		global_position = target_pos
		_remote_prev_pos = target_pos
		_remote_target_pos = target_pos
		_remote_initialized = true
	else:
		_remote_prev_pos = global_position
		_remote_target_pos = target_pos
		_remote_interp_elapsed = 0.0
	facing_x = float(state.get("facing_x", facing_x))
	var dir_x: float = float(state.get("facing_dir_x", facing_x))
	var dir_y: float = float(state.get("facing_dir_y", 0.0))
	var dir := Vector2(dir_x, dir_y)
	if dir.length_squared() > 0.0001:
		facing_dir = dir.normalized()
	else:
		facing_dir = Vector2(facing_x, 0.0)
	is_actively_moving = bool(state.get("moving", false))
	move_input_dir = facing_dir if is_actively_moving else Vector2.ZERO
	_remote_is_dashing = bool(state.get("dashing", false))
	sprite.flip_h = bool(state.get("flip", sprite.flip_h))
	sprite.frame = clampi(int(state.get("frame", 0)), 0, 3)
	_apply_armor_tier(str(state.get("armor_tier", "")))
	_sync_armor_pose()


func _update_remote_interpolation(delta: float) -> void:
	if not _remote_initialized:
		return
	_remote_interp_elapsed = minf(_remote_interp_duration, _remote_interp_elapsed + delta)
	var t: float = clampf(_remote_interp_elapsed / maxf(0.001, _remote_interp_duration), 0.0, 1.0)
	global_position = _remote_prev_pos.lerp(_remote_target_pos, t)
	if _remote_is_dashing:
		sprite.modulate = Color(0.75, 0.96, 1.0, 0.96)
	elif sprite.modulate != Color.WHITE:
		sprite.modulate = Color.WHITE


func _on_hp_changed(current_hp: int, max_hp: int) -> void:
	if GameState.get_active_peer_scope() != owner_peer_id:
		return
	var ratio: float = clampf(float(current_hp) / maxf(1.0, float(max_hp)), 0.0, 1.0)
	hp_bar_fill.size.x = 16.0 * ratio
	hp_bar_fill.color = Color(0.25, 0.9, 0.3) if ratio > 0.4 else Color(0.95, 0.25, 0.2)


func _on_magnet_area_entered(area: Area2D) -> void:
	if not is_local_controlled and not _is_host_pickup_proxy:
		return
	if area.has_method("start_magnet"):
		area.call_deferred("start_magnet", self)


func _on_collect_area_entered(area: Area2D) -> void:
	if not is_local_controlled and not _is_host_pickup_proxy:
		return
	if area.has_method("collect"):
		area.call_deferred("collect", owner_peer_id)


func _on_hurtbox_body_entered(body: Node2D) -> void:
	if (is_local_controlled or _is_host_pickup_proxy) and not _is_invincible and body.is_in_group("enemy"):
		_handle_enemy_body_hit(body)


func _on_hurtbox_area_entered(area: Area2D) -> void:
	if (is_local_controlled or _is_host_pickup_proxy) and not _is_invincible and area.is_in_group("enemy_attack"):
		var dmg: int = area.get("damage") if area.get("damage") != null else 2
		_apply_hit(dmg, area.global_position, 95.0, "projectile")
		if area.has_method("on_hit_player"):
			area.call_deferred("on_hit_player")


func _check_overlapping_enemies() -> void:
	for body in hurtbox.get_overlapping_bodies():
		if body.is_in_group("enemy"):
			if _handle_enemy_body_hit(body):
				return


func _handle_enemy_body_hit(body: Node2D) -> bool:
	if body.get("is_neutral_golem") == true and body.get("is_provoked") == false:
		return false
	var dmg: int = body.get("contact_damage") if body.get("contact_damage") != null else 2
	var took_hit: bool = _apply_hit(dmg, body.global_position)
	if took_hit and body.get("applies_poison") == true:
		var pdur: float = float(body.get("poison_duration")) if body.get("poison_duration") != null else 4.0
		var pdps: int = int(body.get("poison_damage")) if body.get("poison_damage") != null else 1
		var previous_scope: int = GameState.get_active_peer_scope()
		if previous_scope != owner_peer_id:
			GameState.set_active_peer_scope(owner_peer_id)
		GameState.apply_poison(pdur, pdps)
		GameState.set_active_peer_scope(previous_scope)
	return took_hit or _is_invincible


func apply_explosion_damage(amount: int, source_pos: Vector2) -> void:
	if (not is_local_controlled and not _is_host_pickup_proxy) or _is_invincible:
		return
	_apply_hit(amount, source_pos, 140.0, "explosion")


func is_dashing() -> bool:
	return _dash_timer > 0.0


func start_spear_dash(dir: Vector2, dash_speed: float, duration: float, grant_invincible: bool = true) -> bool:
	if (not is_local_controlled and not _is_host_pickup_proxy) or GameState.is_game_over or duration <= 0.0:
		return false
	var norm_dir: Vector2 = dir.normalized() if dir.length_squared() > 0.01 else facing_dir
	if norm_dir.length_squared() < 0.01:
		norm_dir = Vector2.RIGHT
	_dash_dir = norm_dir
	_dash_speed = maxf(dash_speed, BASE_SPEED)
	_dash_timer = duration
	facing_dir = _dash_dir
	if absf(_dash_dir.x) > 0.05:
		facing_x = signf(_dash_dir.x)
		sprite.flip_h = facing_x < 0.0
	_sync_armor_pose()
	if grant_invincible:
		_is_invincible = true
		_invincible_timer = maxf(_invincible_timer, duration + SPEAR_DASH_POST_INVINCIBLE)
		if not _is_totem_shield:
			_is_dash_shield = true
	return true


func steer_spear_dash(new_dir: Vector2) -> void:
	if _dash_timer <= 0.0 or new_dir.length_squared() < 0.01:
		return
	_dash_dir = new_dir.normalized()
	facing_dir = _dash_dir
	if absf(_dash_dir.x) > 0.05:
		facing_x = signf(_dash_dir.x)
		sprite.flip_h = facing_x < 0.0
	_sync_armor_pose()


func _on_totem_activated(revive_hp: int) -> void:
	if GameState.get_active_peer_scope() != owner_peer_id:
		return
	_is_invincible = true
	_is_totem_shield = true
	_is_dash_shield = false
	_is_block_shield = false
	_invincible_timer = 2.0
	var is_immortal: bool = GameState._consumed_evos.has("evo_immortal_totem") and revive_hp >= GameState.max_hp
	var notice_txt: String = ("金果图腾满血复活! +%d 生命" if is_immortal else "不死图腾复活! +%d 生命") % revive_hp
	var icon_p: String = "res://assets/textures/items/immortal_totem.png" if is_immortal else "res://assets/textures/items/totem.png"
	GameState.spawn_floating_notice.emit(global_position + Vector2(0, -18), notice_txt, Color(1.0, 0.92, 0.30), icon_p)

	# 释放金绿色神圣冲击波震飞周边怪物
	var effects := get_tree().get_first_node_in_group("effects_container")
	if effects == null:
		effects = get_tree().current_scene
	if effects != null:
		var wave := Node2D.new()
		wave.set_script(EXPLOSION_WAVE_SCRIPT)
		wave.global_position = global_position
		wave.z_index = 25
		effects.add_child(wave)
		wave.setup(105.0, Color(0.55, 1.0, 0.45), Color(1.0, 0.88, 0.25))

	var push_r2: float = 110.0 * 110.0
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(enemy) or enemy.get("is_dead") == true:
			continue
		if global_position.distance_squared_to(enemy.global_position) <= push_r2 and enemy.has_method("take_damage"):
			var push_dir: Vector2 = (enemy.global_position - global_position).normalized()
			if push_dir.length_squared() < 0.01:
				push_dir = Vector2.UP
			enemy.take_damage(1, push_dir * 185.0, Color(1.0, 0.92, 0.35), "melee")


func get_shield_dir() -> Vector2:
	if is_actively_moving and move_input_dir.length_squared() > 0.01:
		return move_input_dir.normalized()
	if facing_dir.length_squared() > 0.01:
		return facing_dir.normalized()
	return Vector2.RIGHT


func _try_shield_block(source_pos: Vector2) -> bool:
	var shield_lv: int = GameState.get_passive_level("shield")
	if shield_lv <= 0 or _shield_cd_timer > 0.0:
		return false
	var s_dir: Vector2 = get_shield_dir()
	var delta_vec: Vector2 = source_pos - global_position
	var attack_dir: Vector2 = delta_vec.normalized() if delta_vec.length_squared() > 0.01 else s_dir
	var half_ang: float = GameState.get_shield_half_angle_rad(shield_lv)
	if absf(s_dir.angle_to(attack_dir)) > half_ang:
		return false

	_shield_cd_timer = GameState.SHIELD_COOLDOWN
	_shield_flash_timer = 0.25
	_is_invincible = true
	_is_totem_shield = false
	_is_dash_shield = false
	_is_block_shield = true
	_invincible_timer = maxf(_invincible_timer, 0.22)

	var kb: float = GameState.get_shield_knockback(shield_lv)
	var knock_r2: float = 52.0 * 52.0
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(enemy) or enemy.get("is_dead") == true:
			continue
		if global_position.distance_squared_to(enemy.global_position) <= knock_r2:
			var rel: Vector2 = enemy.global_position - global_position
			var rdir: Vector2 = rel.normalized() if rel.length_squared() > 0.01 else s_dir
			if absf(s_dir.angle_to(rdir)) <= half_ang + 0.35 and enemy.has_method("take_damage"):
				enemy.take_damage(maxi(1, shield_lv * 2), rdir * kb, Color(0.75, 0.90, 1.0), "melee")

	AudioManager.play("shield_block", -3.0, 1.0, 0.06)
	GameState.spawn_floating_notice.emit(global_position + Vector2(0, -18), "盾牌格挡!", Color(0.72, 0.92, 1.0), "res://assets/textures/items/shield.png")
	queue_redraw()
	return true


func _draw() -> void:
	if _client_spear_dash_cd > 0.0:
		var spear_ratio: float = clampf(1.0 - _client_spear_dash_cd / maxf(0.1, _client_spear_dash_cd_total), 0.0, 1.0)
		var spear_bar_pos := Vector2(-9.0, 17.5)
		draw_rect(Rect2(spear_bar_pos, Vector2(18.0, 2.5)), Color(0.08, 0.10, 0.14, 0.85))
		draw_rect(Rect2(spear_bar_pos, Vector2(18.0 * spear_ratio, 2.5)), Color(0.32, 0.86, 1.0, 0.92))
	elif _client_spear_ready_flash > 0.0:
		var spear_alpha: float = clampf(_client_spear_ready_flash / CLIENT_SPEAR_READY_FLASH, 0.0, 1.0)
		draw_rect(Rect2(Vector2(-9.0, 17.5), Vector2(18.0, 2.5)), Color(0.55, 1.0, 0.72, spear_alpha))
	var shield_lv: int = GameState.get_passive_level("shield")
	if shield_lv <= 0 and _shield_flash_timer <= 0.0:
		return
	var s_dir: Vector2 = get_shield_dir()
	var half_ang: float = GameState.get_shield_half_angle_rad(maxi(1, shield_lv))
	var ready: bool = _shield_cd_timer <= 0.0

	draw_set_transform(Vector2.ZERO, s_dir.angle(), Vector2.ONE)
	if _shield_flash_timer > 0.0:
		var a_f: float = clampf(_shield_flash_timer / 0.25, 0.0, 1.0)
		draw_arc(Vector2.ZERO, 15.0, -half_ang, half_ang, 18, Color(0.92, 0.98, 1.0, 0.92 * a_f), 3.0)
	elif ready:
		draw_arc(Vector2.ZERO, 13.0, -half_ang, half_ang, 18, Color(0.76, 0.90, 1.0, 0.62), 1.8)
		draw_texture_rect(SHIELD_TEX, Rect2(Vector2(7.0, -5.0), Vector2(10.0, 10.0)), false, Color(1.0, 1.0, 1.0, 0.92))
	else:
		draw_arc(Vector2.ZERO, 12.5, -half_ang, half_ang, 16, Color(0.55, 0.60, 0.68, 0.28), 1.2)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if not ready and shield_lv > 0:
		var ratio: float = clampf(1.0 - _shield_cd_timer / GameState.SHIELD_COOLDOWN, 0.0, 1.0)
		draw_rect(Rect2(Vector2(-8.0, -15.5), Vector2(16.0, 2.2)), Color(0.08, 0.10, 0.14, 0.80))
		draw_rect(Rect2(Vector2(-8.0, -15.5), Vector2(16.0 * ratio, 2.2)), Color(0.86, 0.88, 0.95, 0.90))


func _try_armor_enchant_nullify(dmg_kind: String) -> bool:
	var enchant_id: String = ""
	var notice_txt: String = ""
	var notice_col := Color.WHITE
	var pitch: float = 1.15
	if dmg_kind == "projectile" and GameState.has_enchant("armor", "proj_prot"):
		enchant_id = "proj_prot"
		notice_txt = "弹射物无效!"
		notice_col = Color(0.45, 0.84, 1.0)
		pitch = 1.28
		_proj_swift_timer = 1.5
	elif dmg_kind == "explosion" and GameState.has_enchant("armor", "blast_prot"):
		enchant_id = "blast_prot"
		notice_txt = "爆炸无效!"
		notice_col = Color(1.0, 0.72, 0.34)
		pitch = 0.96
	if enchant_id == "":
		return false
	if _enchant_notice_cd <= 0.0:
		_enchant_notice_cd = 0.45
		AudioManager.play("shield_block", -8.0, pitch, 0.06)
		GameState.spawn_floating_notice.emit(global_position + Vector2(0, -18), notice_txt, notice_col, "res://assets/textures/items/book_enchanted.png")
	return true


func _apply_hit(damage: int, source_pos: Vector2, knock_power: float = 95.0, dmg_kind: String = "melee") -> bool:
	if not is_local_controlled and not _is_host_pickup_proxy:
		return false
	var previous_scope: int = GameState.get_active_peer_scope()
	if previous_scope != owner_peer_id:
		GameState.set_active_peer_scope(owner_peer_id)
	var result: bool = _apply_hit_core(damage, source_pos, knock_power, dmg_kind)
	GameState.set_active_peer_scope(previous_scope)
	return result


func _apply_hit_core(damage: int, source_pos: Vector2, knock_power: float = 95.0, dmg_kind: String = "melee") -> bool:
	if GameState.is_game_over or GameState.boss_victory_pending or _is_invincible:
		return false
	if _try_armor_enchant_nullify(dmg_kind):
		return false
	if _try_shield_block(source_pos):
		return false
	_is_invincible = true
	_is_totem_shield = false
	_is_dash_shield = false
	_is_block_shield = false
	_invincible_timer = INVINCIBLE_DURATION
	var push_dir: Vector2 = (global_position - source_pos).normalized()
	if push_dir.length_squared() < 0.01:
		push_dir = Vector2.UP
	_knockback = push_dir * knock_power
	var actual_damage: int = GameState.calc_taken_damage(damage, dmg_kind)
	AudioManager.play("player_hurt", -4.0, 1.0, 0.08)
	GameState.spawn_floating_text.emit(global_position + Vector2(0, -10), "-%d" % actual_damage, Color(1.0, 0.3, 0.3))
	GameState.take_damage(actual_damage)
	return true
