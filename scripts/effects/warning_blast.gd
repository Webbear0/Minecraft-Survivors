extends Node2D
## 范围预警轰炸节点：地面先绘制倒计时收缩警示圆，到达时引爆并对圈内玩家造成范围伤害

const EXPLOSION_WAVE_SCRIPT: Script = preload("res://scripts/effects/explosion_wave.gd")

var blast_radius: float = 42.0
var delay_time: float = 0.95
var damage: int = 5
var ring_color: Color = Color(0.85, 0.25, 1.0)
var _elapsed: float = 0.0
var _detonated: bool = false


func setup(radius: float, delay: float, dmg: int, col: Color = Color(0.85, 0.25, 1.0)) -> void:
	blast_radius = radius
	delay_time = delay
	damage = dmg
	ring_color = col


func _process(delta: float) -> void:
	if _detonated:
		return
	if GameState.is_game_over:
		queue_free()
		return
	if GameState.enemy_freeze_timer > 0.0:
		return

	_elapsed += delta
	queue_redraw()
	if _elapsed >= delay_time:
		_detonate()


func _draw() -> void:
	var t: float = clampf(_elapsed / maxf(0.05, delay_time), 0.0, 1.0)
	draw_circle(Vector2.ZERO, blast_radius, Color(ring_color.r, ring_color.g, ring_color.b, 0.14 + 0.14 * t))
	draw_arc(Vector2.ZERO, blast_radius, 0.0, TAU, 28, Color(ring_color.r, ring_color.g, ring_color.b, 0.88), 2.0)
	draw_circle(Vector2.ZERO, blast_radius * t, Color(ring_color.r, ring_color.g, ring_color.b, 0.28 * t))


func _detonate() -> void:
	_detonated = true
	AudioManager.play("explode", -7.0, 1.15, 0.08)
	GameState.trigger_camera_shake.emit(4.5)

	var effects := get_tree().get_first_node_in_group("effects_container")
	if effects == null:
		effects = get_tree().current_scene
	if effects != null:
		var wave := Node2D.new()
		wave.set_script(EXPLOSION_WAVE_SCRIPT)
		wave.global_position = global_position
		wave.z_index = 25
		effects.add_child(wave)
		wave.setup(blast_radius, Color(0.82, 0.35, 1.0), Color(1.0, 0.55, 1.0))

	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player != null and is_instance_valid(player):
		if global_position.distance_squared_to(player.global_position) <= blast_radius * blast_radius:
			if player.has_method("apply_explosion_damage"):
				player.apply_explosion_damage(damage, global_position)
	queue_free()
