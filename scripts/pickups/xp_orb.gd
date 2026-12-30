extends Area2D
## MC 经验球：两段式磁吸拾取（外圈触发弹跳加速追踪，内圈触碰完成拾取）

@export var xp_value: int = 2

var _magnet_target: Node2D = null
var _pull_speed: float = 0.0
var _collected: bool = false
var _anim_time: float = 0.0
var _bob_phase: float = 0.0
var net_id: int = 0

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	add_to_group("xp_orb")
	_bob_phase = randf() * TAU
	_update_visual()
	if NetworkManager.is_online and NetworkManager.is_host:
		call_deferred("_register_network_pickup")


func _register_network_pickup() -> void:
	if net_id > 0 or not NetworkManager.is_online or not NetworkManager.is_host:
		return
	NetworkManager.register_host_pickup(self, "xp_orb", xp_value)


func setup(value: int) -> void:
	xp_value = value
	if is_inside_tree():
		_update_visual()
	if NetworkManager.is_online and NetworkManager.is_host:
		if net_id > 0:
			NetworkManager.notify_pickup_xp_changed(net_id, xp_value)
		elif is_inside_tree():
			_register_network_pickup()


func _update_visual() -> void:
	if xp_value >= 12:
		sprite.modulate = Color(1.0, 0.85, 0.35, 1.0)
		sprite.scale = Vector2(0.85, 0.85)
	elif xp_value >= 5:
		sprite.modulate = Color(0.55, 1.0, 1.0, 1.0)
		sprite.scale = Vector2(0.72, 0.72)
	else:
		sprite.modulate = Color.WHITE
		sprite.scale = Vector2(0.60, 0.60)


func _process(delta: float) -> void:
	_anim_time += delta * 8.0
	sprite.frame = int(_anim_time) % 4

	if _magnet_target != null and is_instance_valid(_magnet_target):
		_pull_speed = minf(340.0, _pull_speed + 560.0 * delta)
		var dir := (_magnet_target.global_position - global_position).normalized()
		global_position += dir * _pull_speed * delta
	else:
		_bob_phase += delta * 4.5
		sprite.position.y = sin(_bob_phase) * 1.5


func start_magnet(target: Node2D, force: bool = false) -> void:
	if _collected or target == null:
		return
	if _magnet_target != null and not force:
		return
	_magnet_target = target
	_pull_speed = -45.0  # 先微弱外弹一瞬间再回吸，提升拾取手感
	if net_id > 0 and NetworkManager.is_online and NetworkManager.is_host:
		NetworkManager.notify_pickup_magnet(net_id, GameState.get_player_peer_id(target))


func collect(_collector_peer_id: int = 1) -> void:
	if _collected:
		return
	if NetworkManager.is_online and not NetworkManager.is_host:
		return
	_collected = true
	if net_id > 0 and NetworkManager.is_online and NetworkManager.is_host:
		NetworkManager.notify_pickup_removed(net_id, "xp_orb")
	remove_from_group("xp_orb")
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	AudioManager.play("orb", -10.0, 1.0, 0.14)
	GameState.add_xp(xp_value, _collector_peer_id)
	queue_free()
