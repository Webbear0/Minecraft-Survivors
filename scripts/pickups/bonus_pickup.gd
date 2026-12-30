extends Area2D
## 稀有掉落物（普通苹果回血 / 绿宝石全图磁吸经验 / 寒冰时钟冻结）

@export_enum("heal_apple", "magnet_emerald", "freeze_clock") var pickup_kind: String = "heal_apple"

var _magnet_target: Node2D = null
var _pull_speed: float = 0.0
var _collected: bool = false
var _bob_phase: float = 0.0
var net_id: int = 0

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	_bob_phase = randf() * TAU
	if NetworkManager.is_online and NetworkManager.is_host:
		call_deferred("_register_network_pickup")


func _register_network_pickup() -> void:
	if net_id > 0 or not NetworkManager.is_online or not NetworkManager.is_host:
		return
	NetworkManager.register_host_pickup(self, pickup_kind, 0)


func _process(delta: float) -> void:
	if _magnet_target != null and is_instance_valid(_magnet_target):
		_pull_speed = minf(320.0, _pull_speed + 520.0 * delta)
		var dir := (_magnet_target.global_position - global_position).normalized()
		global_position += dir * _pull_speed * delta
	else:
		_bob_phase += delta * 4.0
		sprite.position.y = sin(_bob_phase) * 2.0


func start_magnet(target: Node2D, force: bool = false) -> void:
	if _collected or target == null:
		return
	if _magnet_target != null and not force:
		return
	_magnet_target = target
	_pull_speed = -30.0
	if net_id > 0 and NetworkManager.is_online and NetworkManager.is_host:
		NetworkManager.notify_pickup_magnet(net_id, GameState.get_player_peer_id(target))


func collect(collector_peer_id: int = 1) -> void:
	if _collected:
		return
	if NetworkManager.is_online and not NetworkManager.is_host:
		return
	_collected = true
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	if net_id > 0 and NetworkManager.is_online and NetworkManager.is_host:
		NetworkManager.notify_pickup_removed(net_id, pickup_kind)

	if pickup_kind == "heal_apple":
		AudioManager.play("levelup", -7.0, 1.25, 0.0)
		if collector_peer_id == GameState.DEFAULT_PEER_ID:
			GameState.heal(4)
		else:
			GameState.heal_player_for(collector_peer_id, 4)
		GameState.spawn_floating_notice.emit(global_position, "+4", Color(0.4, 1.0, 0.45), "res://assets/textures/ui/heart_full.png")
	elif pickup_kind == "magnet_emerald":
		AudioManager.play("levelup", -7.0, 1.25, 0.0)
		var player: Node2D = GameState.get_player_node(collector_peer_id)
		if player == null:
			player = GameState.get_nearest_alive_player(global_position)
		if player != null:
			for orb in get_tree().get_nodes_in_group("xp_orb"):
				if is_instance_valid(orb) and orb.has_method("start_magnet"):
					if NetworkManager.is_online:
						orb.start_magnet(player, true)
					else:
						orb.start_magnet(player)
		GameState.spawn_floating_text.emit(global_position, "全图吸取!", Color(0.35, 1.0, 0.85))
	elif pickup_kind == "freeze_clock":
		GameState.trigger_enemy_freeze(3.0)
		GameState.spawn_floating_notice.emit(global_position, "全屏冻结 3 秒!", Color(0.55, 0.92, 1.0), "res://assets/textures/items/freeze_clock.png")

	queue_free()
