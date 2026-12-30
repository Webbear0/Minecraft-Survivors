extends Node2D
## 客机经验球/稀有掉落纯视觉镜像：静止时仅播放本地动画，吸附事件后朝目标玩家形象移动，不带碰撞与奖励逻辑

const XP_ORB_TEX: Texture2D = preload("res://assets/textures/entities/xp_orb_sheet.png")
const APPLE_TEX: Texture2D = preload("res://assets/textures/items/apple.png")
const EMERALD_TEX: Texture2D = preload("res://assets/textures/items/emerald.png")
const CLOCK_TEX: Texture2D = preload("res://assets/textures/items/freeze_clock.png")
const CHEST_TEX: Texture2D = preload("res://assets/textures/items/chest.png")

var net_id: int = 0
var pickup_kind: String = "xp_orb"
var xp_value: int = 0
var _sprite: Sprite2D = null
var _magnet_target: Node2D = null
var _pull_speed: float = 0.0
var _anim_time: float = 0.0
var _bob_phase: float = 0.0
var _removed: bool = false


func setup(p_net_id: int, p_kind: String, p_xp_value: int = 0) -> void:
	net_id = p_net_id
	pickup_kind = p_kind
	xp_value = p_xp_value
	_bob_phase = randf() * TAU
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_sprite)
	match pickup_kind:
		"xp_orb":
			_sprite.texture = XP_ORB_TEX
			_sprite.hframes = 4
			_update_xp_visual()
		"heal_apple":
			_sprite.texture = APPLE_TEX
			_sprite.scale = Vector2(0.75, 0.75)
		"magnet_emerald":
			_sprite.texture = EMERALD_TEX
			_sprite.scale = Vector2(0.75, 0.75)
		"freeze_clock":
			_sprite.texture = CLOCK_TEX
			_sprite.scale = Vector2(0.85, 0.85)
		"treasure_chest":
			_sprite.texture = CHEST_TEX
			_sprite.scale = Vector2(0.95, 0.95)
		_:
			_sprite.texture = APPLE_TEX
			_sprite.scale = Vector2(0.75, 0.75)
	add_to_group("pickup_visual_mirror")


func update_xp_value(value: int) -> void:
	xp_value = value
	_update_xp_visual()


func _update_xp_visual() -> void:
	if _sprite == null:
		return
	if xp_value >= 12:
		_sprite.modulate = Color(1.0, 0.85, 0.35, 1.0)
		_sprite.scale = Vector2(0.85, 0.85)
	elif xp_value >= 5:
		_sprite.modulate = Color(0.55, 1.0, 1.0, 1.0)
		_sprite.scale = Vector2(0.72, 0.72)
	else:
		_sprite.modulate = Color.WHITE
		_sprite.scale = Vector2(0.60, 0.60)


func start_magnet(target: Node2D) -> void:
	if _removed or target == null:
		return
	_magnet_target = target
	_pull_speed = -45.0 if pickup_kind == "xp_orb" else -30.0


func _process(delta: float) -> void:
	if _sprite == null or _removed:
		return
	if pickup_kind == "xp_orb":
		_anim_time += delta * 8.0
		_sprite.frame = int(_anim_time) % 4
	if _magnet_target != null and is_instance_valid(_magnet_target):
		_pull_speed = minf(340.0 if pickup_kind == "xp_orb" else 320.0, _pull_speed + (560.0 if pickup_kind == "xp_orb" else 520.0) * delta)
		var dir: Vector2 = (_magnet_target.global_position - global_position).normalized()
		global_position += dir * _pull_speed * delta
		_sprite.position.y = 0.0
	else:
		_bob_phase += delta * (4.5 if pickup_kind == "xp_orb" else 4.0)
		_sprite.position.y = sin(_bob_phase) * (1.5 if pickup_kind == "xp_orb" else 2.0)


func play_remove(play_audio: bool = true) -> void:
	if _removed:
		return
	_removed = true
	if play_audio:
		if pickup_kind == "xp_orb":
			AudioManager.play("orb", -10.0, 1.0, 0.14)
		elif pickup_kind == "heal_apple" or pickup_kind == "magnet_emerald":
			AudioManager.play("levelup", -7.0, 1.25, 0.0)
	queue_free()
