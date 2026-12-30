extends Node2D
## 客机敌怪纯视觉镜像：由集中快照驱动位置插值、状态变色、贴图切换与电弧/血条，不运行 AI、物理或奖励逻辑

const KIND_SPECS: Dictionary = {
	1: {"key": "zombie", "texture": "res://assets/textures/entities/zombie_sheet.png"},
	2: {"key": "zombie_leather", "texture": "res://assets/textures/entities/zombie_leather_sheet.png"},
	3: {"key": "zombie_gold", "texture": "res://assets/textures/entities/zombie_gold_sheet.png"},
	4: {"key": "zombie_iron", "texture": "res://assets/textures/entities/zombie_iron_sheet.png"},
	5: {"key": "zombie_diamond", "texture": "res://assets/textures/entities/zombie_diamond_sheet.png"},
	6: {"key": "skeleton", "texture": "res://assets/textures/entities/skeleton_sheet.png"},
	7: {"key": "skeleton_leather", "texture": "res://assets/textures/entities/skeleton_leather_sheet.png"},
	8: {"key": "skeleton_gold", "texture": "res://assets/textures/entities/skeleton_gold_sheet.png"},
	9: {"key": "skeleton_iron", "texture": "res://assets/textures/entities/skeleton_iron_sheet.png"},
	10: {"key": "skeleton_diamond", "texture": "res://assets/textures/entities/skeleton_diamond_sheet.png"},
	11: {"key": "spider", "texture": "res://assets/textures/entities/spider_sheet.png", "sprite_scale": 0.92},
	12: {"key": "cave_spider", "texture": "res://assets/textures/entities/cave_spider_sheet.png", "sprite_scale": 0.84},
	13: {"key": "creeper", "texture": "res://assets/textures/entities/creeper_sheet.png", "charged_texture": "res://assets/textures/entities/creeper_charged_sheet.png"},
	14: {"key": "enderman", "texture": "res://assets/textures/entities/enderman_sheet.png"},
	15: {"key": "iron_golem", "texture": "res://assets/textures/entities/iron_golem_sheet.png", "sprite_scale": 1.15, "elite": true, "bar_width": 24.0, "bar_y": -21.0, "bar_color": Color(0.55, 0.92, 0.65)},
	16: {"key": "witch", "texture": "res://assets/textures/entities/witch_sheet.png", "sprite_scale": 1.25, "elite": true, "bar_width": 22.0, "bar_y": -24.0, "bar_color": Color(0.85, 0.22, 0.95)},
	17: {"key": "wither_boss", "texture": "res://assets/textures/entities/wither_boss_sheet.png", "sprite_scale": 1.8, "boss": true, "bar_width": 76.0, "bar_y": -38.0, "bar_color": Color(0.90, 0.35, 1.0)},
	18: {"key": "creeper_squad", "texture": "res://assets/textures/entities/creeper_sheet.png", "charged_texture": "res://assets/textures/entities/creeper_charged_sheet.png", "root_scale": 1.24, "elite": true, "bar_width": 24.0, "bar_y": -25.0, "bar_color": Color(0.95, 0.38, 0.88)},
	19: {"key": "enderman_squad", "texture": "res://assets/textures/entities/enderman_sheet.png", "root_scale": 1.18, "elite": true, "bar_width": 22.0, "bar_y": -24.0, "bar_color": Color(0.85, 0.42, 1.0)},
}

const FLAG_FLIP: int = 1
const FLAG_CHARGED: int = 2
const FLAG_ENRAGED: int = 4
const FLAG_FROZEN: int = 8
const FLAG_BURN: int = 16
const FLAG_FLASH: int = 32
const FLAG_SLOW: int = 64
const FLAG_FUSE: int = 128
const INTERP_TIME: float = 1.0 / 18.0
const NORMAL_FUSE_TIME: float = 1.0
const CHARGED_FUSE_TIME: float = 0.55

var net_id: int = 0
var kind_id: int = 0
var is_boss: bool = false
var is_elite: bool = false
var elite_kind: String = ""
var is_provoked: bool = false
var _is_enraged: bool = false
var _spec: Dictionary = {}
var _flags: int = 0
var _has_state: bool = false
var _prev_pos: Vector2 = Vector2.ZERO
var _target_pos: Vector2 = Vector2.ZERO
var _interp_elapsed: float = 0.0
var _anim_time: float = 0.0
var _bob_time: float = 0.0
var _arc_phase: float = 0.0
var _moving: bool = false
var _sprite: Sprite2D = null
var _hp_bg: ColorRect = null
var _hp_fill: ColorRect = null
var _hp_width: float = 0.0
var _base_sprite_scale: Vector2 = Vector2.ONE
var _fuse_active: bool = false
var _fuse_left: float = 0.0
var _fuse_duration: float = NORMAL_FUSE_TIME
var _fuse_flash_elapsed: float = 0.0
var _boss_dying: bool = false

static var _texture_cache: Dictionary = {}


static func _get_cached_texture(texture_path: String) -> Texture2D:
	if texture_path == "":
		return null
	if _texture_cache.has(texture_path):
		return _texture_cache[texture_path] as Texture2D
	var tex: Texture2D = load(texture_path) as Texture2D
	_texture_cache[texture_path] = tex
	return tex


func setup(p_net_id: int, p_kind_id: int) -> void:
	net_id = p_net_id
	kind_id = p_kind_id
	_spec = KIND_SPECS.get(kind_id, KIND_SPECS[1]) as Dictionary
	is_boss = bool(_spec.get("boss", false))
	is_elite = bool(_spec.get("elite", false))
	elite_kind = "boss" if is_boss else (str(_spec.get("key", "")) if is_elite else "")
	var root_scale: float = float(_spec.get("root_scale", 1.0))
	scale = Vector2(root_scale, root_scale)
	if bool(_spec.get("boss", false)):
		z_index = 5
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.texture = _get_cached_texture(str(_spec.get("texture", "")))
	_sprite.hframes = 4
	_sprite.scale = Vector2.ONE * float(_spec.get("sprite_scale", 1.0))
	_base_sprite_scale = _sprite.scale
	add_child(_sprite)
	_setup_hp_bar()
	add_to_group("enemy_visual_mirror")


func _setup_hp_bar() -> void:
	if not (bool(_spec.get("elite", false)) or bool(_spec.get("boss", false))):
		return
	_hp_width = float(_spec.get("bar_width", 24.0))
	var bar_y: float = float(_spec.get("bar_y", -22.0))
	_hp_bg = ColorRect.new()
	_hp_bg.position = Vector2(-_hp_width * 0.5, bar_y)
	_hp_bg.size = Vector2(_hp_width, 3.0)
	_hp_bg.color = Color(0.12, 0.05, 0.05, 0.85)
	_hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bg)
	_hp_fill = ColorRect.new()
	_hp_fill.position = Vector2.ZERO
	_hp_fill.size = Vector2(_hp_width, 3.0)
	_hp_fill.color = _spec.get("bar_color", Color(0.95, 0.30, 0.85)) as Color
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bg.add_child(_hp_fill)


func apply_snapshot(x: float, y: float, hp_ratio: float, flags: int) -> void:
	var was_charged: bool = (_flags & FLAG_CHARGED) != 0
	var new_pos := Vector2(x, y)
	if not _has_state:
		global_position = new_pos
		_prev_pos = new_pos
		_target_pos = new_pos
		_has_state = true
	else:
		_prev_pos = global_position
		_target_pos = new_pos
		_interp_elapsed = 0.0
		_moving = _prev_pos.distance_squared_to(_target_pos) > 0.25
	if _hp_fill != null and _hp_width > 0.0:
		_hp_fill.size.x = _hp_width * clampf(hp_ratio, 0.0, 1.0)
	var has_fuse: bool = (flags & FLAG_FUSE) != 0
	var is_charged: bool = (flags & FLAG_CHARGED) != 0
	if has_fuse:
		if not _fuse_active:
			_fuse_active = true
			_fuse_duration = CHARGED_FUSE_TIME if is_charged else NORMAL_FUSE_TIME
			_fuse_left = _fuse_duration
			_fuse_flash_elapsed = 0.0
		elif is_charged and not was_charged:
			_fuse_duration = CHARGED_FUSE_TIME
			_fuse_left = minf(_fuse_left, CHARGED_FUSE_TIME)
	elif _fuse_active:
		_cancel_fuse_visual()
	_flags = flags
	_apply_flags_and_texture()
	if _fuse_active:
		_apply_fuse_visual()
	if int(flags) == 0 and _sprite != null and _sprite.modulate != Color.WHITE:
		_sprite.modulate = Color.WHITE


func _apply_flags_and_texture() -> void:
	if _sprite == null:
		return
	_is_enraged = (_flags & FLAG_ENRAGED) != 0
	is_provoked = _is_enraged and elite_kind == "iron_golem"
	var charged: bool = (_flags & FLAG_CHARGED) != 0
	var texture_path: String = str(_spec.get("texture", ""))
	if charged and _spec.has("charged_texture"):
		texture_path = str(_spec["charged_texture"])
	var expected_texture: Texture2D = _get_cached_texture(texture_path)
	if _sprite.texture != expected_texture:
		_sprite.texture = expected_texture
	_sprite.flip_h = (_flags & FLAG_FLIP) != 0
	if _sprite.frame > 3:
		_sprite.frame = 0
	if (_flags & FLAG_FLASH) != 0:
		_sprite.modulate = Color(1.8, 0.55, 0.55, 1.0)
	elif (_flags & FLAG_FROZEN) != 0:
		_sprite.modulate = Color(0.55, 0.92, 1.45, 1.0)
	elif (_flags & FLAG_BURN) != 0:
		_sprite.modulate = Color(1.32, 0.78, 0.45, 1.0)
	elif (_flags & FLAG_SLOW) != 0:
		_sprite.modulate = Color(0.55, 1.0, 0.55, 1.0)
	elif (_flags & FLAG_ENRAGED) != 0:
		if bool(_spec.get("boss", false)):
			_sprite.modulate = Color(0.95, 1.05, 1.45, 1.0)
		else:
			_sprite.modulate = Color(1.15, 0.85, 0.85, 1.0)
	else:
		_sprite.modulate = Color.WHITE
	if kind_id == 15 and _hp_fill != null:
		_hp_fill.color = Color(0.95, 0.25, 0.25, 1.0) if (_flags & FLAG_ENRAGED) != 0 else Color(0.55, 0.92, 0.65, 1.0)


func _cancel_fuse_visual() -> void:
	_fuse_active = false
	_fuse_left = 0.0
	_fuse_flash_elapsed = 0.0
	if _sprite != null:
		_sprite.scale = _base_sprite_scale
		_sprite.position = Vector2.ZERO


func _apply_fuse_visual() -> void:
	if _sprite == null or not _fuse_active or (_flags & FLAG_FROZEN) != 0:
		return
	var elapsed: float = _fuse_duration - _fuse_left
	var t: float = clampf(elapsed / maxf(0.05, _fuse_duration), 0.0, 1.0)
	var charged: bool = (_flags & FLAG_CHARGED) != 0
	var target_scale: float = 1.56 if charged else 1.48
	_sprite.scale = _base_sprite_scale * lerpf(1.0, target_scale, t)
	_sprite.position = Vector2(sin(_fuse_flash_elapsed * 45.0) * 1.2, cos(_fuse_flash_elapsed * 53.0) * 1.2)
	var step: float = 0.06 if charged else 0.09
	var flash_on: bool = _fuse_left <= 0.0 or fmod(elapsed, step * 2.0) < step
	if flash_on:
		_sprite.modulate = Color(1.4, 2.5, 2.8, 1.0) if charged else Color(2.4, 2.4, 2.4, 1.0)
	else:
		_sprite.modulate = Color.WHITE


func snap_to_position(pos: Vector2) -> void:
	if not _has_state:
		global_position = pos
		_prev_pos = pos
		_target_pos = pos
		_has_state = true
	else:
		global_position = pos
		_prev_pos = pos
		_target_pos = pos
		_interp_elapsed = INTERP_TIME
		_moving = false


func play_boss_death() -> void:
	if _sprite == null:
		queue_free()
		return
	_boss_dying = true
	if _hp_bg != null:
		_hp_bg.visible = false
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_sprite, "modulate", Color(1.8, 0.7, 2.0, 0.0), 1.05)
	tween.tween_property(_sprite, "scale", Vector2(2.35, 2.35), 1.05)
	tween.finished.connect(queue_free)


func _process(delta: float) -> void:
	if not _has_state or _boss_dying:
		return
	_bob_time += delta
	if _fuse_active and (_flags & FLAG_FROZEN) == 0:
		_fuse_left = maxf(0.0, _fuse_left - delta)
		_fuse_flash_elapsed += delta
		_apply_fuse_visual()
	if _interp_elapsed < INTERP_TIME:
		_interp_elapsed = minf(INTERP_TIME, _interp_elapsed + delta)
		var t: float = _interp_elapsed / INTERP_TIME
		global_position = _prev_pos.lerp(_target_pos, t)
	if _moving:
		_anim_time += delta * 9.0
		_sprite.frame = int(_anim_time) % 4
	elif _sprite.frame != 0:
		_sprite.frame = 0
	if bool(_spec.get("boss", false)):
		_sprite.position.y = sin(_bob_time * 3.4) * 3.5
	_arc_phase += delta * 10.0
	if (_flags & FLAG_CHARGED) != 0 or (bool(_spec.get("boss", false)) and (_flags & FLAG_ENRAGED) != 0):
		queue_redraw()


func _draw() -> void:
	if (_flags & FLAG_CHARGED) != 0:
		var r_arc: float = 12.5 + 1.5 * sin(_arc_phase * 0.9)
		var pulse: float = 0.65 + 0.35 * sin(_arc_phase * 1.4)
		draw_arc(Vector2.ZERO, r_arc, _arc_phase * 0.35, _arc_phase * 0.35 + PI * 1.1, 12, Color(0.45, 0.92, 1.0, 0.82 * pulse), 1.4)
		draw_arc(Vector2.ZERO, r_arc, _arc_phase * 0.35 + PI, _arc_phase * 0.35 + PI * 2.1, 12, Color(0.78, 0.98, 1.0, 0.78 * pulse), 1.4)
	if bool(_spec.get("boss", false)) and (_flags & FLAG_ENRAGED) != 0:
		var pulse_b: float = 0.72 + 0.28 * sin(_bob_time * 6.0)
		var r1: float = 25.0 + 1.5 * sin(_bob_time * 4.5)
		draw_circle(Vector2.ZERO, r1, Color(0.28, 0.65, 1.0, 0.16 * pulse_b))
		draw_arc(Vector2.ZERO, r1, 0.0, TAU, 32, Color(0.50, 0.85, 1.0, 0.82 * pulse_b), 2.2)
		draw_arc(Vector2.ZERO, r1 + 4.5, _bob_time * 2.4, _bob_time * 2.4 + PI * 1.45, 20, Color(0.82, 0.96, 1.0, 0.72 * pulse_b), 1.6)
		draw_arc(Vector2.ZERO, r1 + 4.5, _bob_time * 2.4 + PI, _bob_time * 2.4 + PI * 2.45, 20, Color(0.82, 0.96, 1.0, 0.72 * pulse_b), 1.6)
