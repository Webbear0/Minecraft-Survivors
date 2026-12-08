extends EnemyBase
## 苦力怕：接近玩家触发 1.15s 引信（Tween 膨胀闪烁），引爆后对敌我双面造成大范围爆炸伤害

const EXPLOSION_WAVE_SCRIPT: Script = preload("res://scripts/effects/explosion_wave.gd")
const FUSE_TIME: float = 1.0
const TRIGGER_RADIUS: float = 30.0
const CANCEL_RADIUS: float = 64.0
const EXPLOSION_RADIUS: float = 60.0
const EXPLOSION_PLAYER_DAMAGE: int = 6
const EXPLOSION_ENEMY_DAMAGE: int = 45

var _ignited: bool = false
var _fuse_timer: float = FUSE_TIME
var _fuse_tween: Tween = null


func _compute_move_velocity(to_player: Vector2, dist: float, delta: float) -> Vector2:
	if _ignited:
		if dist > CANCEL_RADIUS:
			_cancel_fuse()
			return to_player.normalized() * move_speed
		_fuse_timer -= delta
		# 引爆抖动感
		sprite.position = Vector2(randf_range(-1.2, 1.2), randf_range(-1.2, 1.2))
		if _fuse_timer <= 0.0:
			_detonate()
		return Vector2.ZERO

	if dist <= TRIGGER_RADIUS:
		_start_fuse()
		return Vector2.ZERO
	return to_player.normalized().rotated(_wander_bias * 0.5) * move_speed


func _start_fuse() -> void:
	_ignited = true
	_fuse_timer = FUSE_TIME
	AudioManager.play("creeper_fuse", -3.0, 1.0, 0.03)
	if _fuse_tween != null:
		_fuse_tween.kill()
	_fuse_tween = create_tween()
	_fuse_tween.set_parallel(true)
	_fuse_tween.tween_property(sprite, "scale", Vector2(1.48, 1.48), FUSE_TIME).set_trans(Tween.TRANS_SINE)
	# 高频白光脉冲提示即将引爆
	var flash_seq := create_tween()
	flash_seq.set_loops(6)
	flash_seq.tween_property(sprite, "modulate", Color(2.4, 2.4, 2.4, 1.0), 0.09)
	flash_seq.tween_property(sprite, "modulate", Color.WHITE, 0.09)
	_fuse_tween.tween_subtween(flash_seq)


func _cancel_fuse() -> void:
	_ignited = false
	_fuse_timer = FUSE_TIME
	AudioManager.stop_key("creeper_fuse")
	if _fuse_tween != null:
		_fuse_tween.kill()
		_fuse_tween = null
	sprite.scale = Vector2.ONE
	sprite.position = Vector2.ZERO
	_restore_tint()


func _on_freeze_state_changed(frozen: bool) -> void:
	if _fuse_tween != null and _fuse_tween.is_valid():
		if frozen:
			_fuse_tween.pause()
		else:
			_fuse_tween.play()


func _restore_tint() -> void:
	if GameState.enemy_freeze_timer > 0.0:
		sprite.modulate = Color(0.55, 0.92, 1.45, 1.0)
		return
	if _ignited:
		return
	super._restore_tint()


func _die(last_hit_dmg: int, cause: String = "killed") -> void:
	if _ignited:
		AudioManager.stop_key("creeper_fuse")
	if _fuse_tween != null:
		_fuse_tween.kill()
	super._die(last_hit_dmg, cause)


func _detonate() -> void:
	if is_dead or not is_inside_tree():
		return
	is_dead = true
	if _fuse_tween != null:
		_fuse_tween.kill()

	var radius: float = EXPLOSION_RADIUS * (1.15 if is_elite else 1.0)
	var p_dmg: int = EXPLOSION_PLAYER_DAMAGE + (1 if is_elite else 0)
	AudioManager.play("explode", -2.0, 1.0, 0.08)
	GameState.trigger_camera_shake.emit(8.5)

	var effects := get_tree().get_first_node_in_group("effects_container")
	if effects == null:
		effects = get_tree().current_scene
	if effects != null:
		var wave := Node2D.new()
		wave.set_script(EXPLOSION_WAVE_SCRIPT)
		wave.global_position = global_position
		wave.z_index = 25
		effects.add_child(wave)
		wave.setup(radius)

	var r2: float = radius * radius
	if _player != null and is_instance_valid(_player):
		if global_position.distance_squared_to(_player.global_position) <= r2:
			if _player.has_method("apply_explosion_damage"):
				_player.apply_explosion_damage(p_dmg, global_position)

	# 爆炸同时伤及并炸飞周围其它怪物
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if enemy == self or not is_instance_valid(enemy) or enemy.get("is_dead") == true:
			continue
		if global_position.distance_squared_to(enemy.global_position) <= r2:
			if enemy.has_method("take_damage"):
				var push: Vector2 = (enemy.global_position - global_position).normalized() * 145.0
				enemy.take_damage(EXPLOSION_ENEMY_DAMAGE, push, Color(1.0, 0.6, 0.2), "explosion")

	died.emit(self, global_position, "detonate")
	queue_free()
