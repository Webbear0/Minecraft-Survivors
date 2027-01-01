extends Node
## 双人局域网联机管理器（Autoload）：ENet 房间、UDP 发现、大厅同步与玩家状态转发
## 房主始终为 peer_id = 1，客机为 peer_id = 2，最多只允许 2 人双排。

signal lobby_updated()
signal room_list_updated()
signal connection_state_changed()
signal status_changed(message: String)
signal session_ended(reason: String)

const DEFAULT_PORT: int = 24565
const DISCOVERY_PORT: int = 24566
const MAX_PLAYERS: int = 2
const DISCOVERY_PROTOCOL: int = 1
const DISCOVERY_INTERVAL: float = 1.0
const ROOM_TIMEOUT_MSEC: int = 3500
const PLAYER_STATE_INTERVAL: float = 1.0 / 25.0
const ENEMY_SNAPSHOT_INTERVAL: float = 1.0 / 18.0
const DEFAULT_ROOM_NAME: String = "Minecraft 幸存者 LAN 房间"
const CHARACTER_IDS: Array[String] = ["steve", "alex", "ari", "efe"]
const ARMOR_TIERS: Array[String] = [
	"", "leather", "copper", "chainmail", "gold", "iron", "diamond", "netherite"
]
const ENEMY_KIND_KEY_TO_ID: Dictionary = {
	"zombie": 1,
	"zombie_leather": 2,
	"zombie_gold": 3,
	"zombie_iron": 4,
	"zombie_diamond": 5,
	"skeleton": 6,
	"skeleton_leather": 7,
	"skeleton_gold": 8,
	"skeleton_iron": 9,
	"skeleton_diamond": 10,
	"spider": 11,
	"cave_spider": 12,
	"creeper": 13,
	"enderman": 14,
	"iron_golem": 15,
	"witch": 16,
	"wither_boss": 17,
	"creeper_squad": 18,
	"enderman_squad": 19,
}
const FLAG_ENEMY_FLIP: int = 1
const FLAG_ENEMY_CHARGED: int = 2
const FLAG_ENEMY_ENRAGED: int = 4
const FLAG_ENEMY_FROZEN: int = 8
const FLAG_ENEMY_BURN: int = 16
const FLAG_ENEMY_FLASH: int = 32
const FLAG_ENEMY_SLOW: int = 64
const FLAG_ENEMY_FUSE: int = 128
const ENEMY_SNAPSHOT_CHANNEL: int = 2
const ENEMY_MIRROR_SCRIPT: Script = preload("res://scripts/network/enemy_mirror.gd")
const PICKUP_MIRROR_SCRIPT: Script = preload("res://scripts/network/pickup_mirror.gd")
const DESTRUCTIBLE_PROP_SCENE: PackedScene = preload("res://scenes/world/destructible_prop.tscn")
const SWORD_SLASH_SCENE: PackedScene = preload("res://scenes/projectiles/sword_slash.tscn")
const ARROW_SCENE: PackedScene = preload("res://scenes/projectiles/arrow.tscn")
const BOOMERANG_AXE_SCENE: PackedScene = preload("res://scenes/projectiles/boomerang_axe.tscn")
const FIREBALL_SCENE: PackedScene = preload("res://scenes/projectiles/fireball.tscn")
const POISON_PUDDLE_SCENE: PackedScene = preload("res://scenes/projectiles/poison_puddle.tscn")
const WITCH_POTION_SCENE: PackedScene = preload("res://scenes/projectiles/witch_potion.tscn")
const ENEMY_ARROW_SCENE: PackedScene = preload("res://scenes/projectiles/enemy_arrow.tscn")
const WITHER_SKULL_SCENE: PackedScene = preload("res://scenes/projectiles/wither_skull.tscn")
const EXPLOSION_WAVE_SCRIPT: Script = preload("res://scripts/effects/explosion_wave.gd")
const WARNING_BLAST_SCRIPT: Script = preload("res://scripts/effects/warning_blast.gd")
const WEAPON_VISUAL_CHANNEL: int = 3
const UPGRADE_DURATION: float = 10.0
const CHEST_DURATION: float = 10.0

var is_online: bool = false
var is_host: bool = false
var is_connecting: bool = false
var local_peer_id: int = 1
var remote_peer_id: int = 0
var lobby_players: Dictionary = {}
var map_seed: int = 0
var match_mode: String = "normal"
var room_name: String = DEFAULT_ROOM_NAME

var match_in_progress: bool = false
var last_error: String = ""

var is_scanning: bool = false
var lan_rooms: Dictionary = {}

var _host_port: int = DEFAULT_PORT
var _remote_network_peer_id: int = 0
var _advertisement_id: String = ""
var _discovery_sender: PacketPeerUDP = null
var _discovery_listener: PacketPeerUDP = null
var _advertisement_active: bool = false
var _broadcast_timer: float = 0.0
var _prune_timer: float = 0.0
var _is_resetting: bool = false
var _prefs_saved: bool = false
var _saved_game_mode: String = "normal"
var _saved_selected_character: String = "steve"
var _enemy_snapshot_accum: float = 0.0
var _next_enemy_net_id: int = 1
var _next_pickup_net_id: int = 1
var _next_prop_net_id: int = 1000
var _enemy_mirrors: Dictionary = {}
var _removed_enemy_until: Dictionary = {}
var _pickup_mirrors: Dictionary = {}
var _dynamic_prop_mirrors: Dictionary = {}
var is_upgrade_round_active: bool = false
var _upgrade_options: Dictionary = {}
var _upgrade_selected: Dictionary = {}
var _upgrade_choices: Dictionary = {}
var _upgrade_skipped: Dictionary = {}
var _upgrade_time_left: float = 0.0
var _upgrade_status_accum: float = 0.0
var _upgrade_finalizing: bool = false
var _chest_sessions: Dictionary = {}
var _active_chest_session_id: int = 0
var _next_chest_session: int = 1
var _local_spectating: bool = false
var _death_processed: Dictionary = {}
var _poison_sync_time: Dictionary = {}
var _poison_sync_value: Dictionary = {}
var _poison_sync_dps: Dictionary = {}
var _team_stats_sync_timer: float = 0.0
var _last_team_stats_sig: String = ""
var _last_host_area_mult: float = -1.0
var _suppress_remote_apply_feedback: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	GameState.hp_changed.connect(_on_game_state_hp_changed)
	GameState.inventory_changed.connect(_on_game_state_inventory_changed)
	GameState.stats_changed.connect(_on_game_state_stats_changed)
	GameState.boss_hp_changed.connect(_on_game_state_boss_hp_changed)
	GameState.poison_changed.connect(_on_game_state_poison_changed)
	GameState.trigger_camera_shake.connect(_on_game_state_trigger_camera_shake)
	GameState.spawn_floating_text.connect(_on_game_state_spawn_floating_text)
	GameState.spawn_floating_notice.connect(_on_game_state_spawn_floating_notice)


func _process(delta: float) -> void:
	if is_host and is_online and is_upgrade_round_active:
		_upgrade_time_left = maxf(0.0, _upgrade_time_left - delta)
		_upgrade_status_accum += delta
		if _upgrade_status_accum >= 0.2:
			_upgrade_status_accum = 0.0
			_broadcast_upgrade_status()
		if _upgrade_time_left <= 0.0 and not _upgrade_finalizing:
			_host_finalize_upgrade(true)
	if is_host and is_online and match_in_progress and not is_upgrade_round_active and not _chest_sessions.is_empty():
		_tick_chest_sessions(delta)
	if is_host and is_online and match_in_progress and _has_remote_client():
		_enemy_snapshot_accum += delta
		if _enemy_snapshot_accum >= ENEMY_SNAPSHOT_INTERVAL:
			_enemy_snapshot_accum = fmod(_enemy_snapshot_accum, ENEMY_SNAPSHOT_INTERVAL)
			_send_enemy_snapshot()
		_team_stats_sync_timer -= delta
		if _team_stats_sync_timer <= 0.0:
			_team_stats_sync_timer = 0.2
			_send_team_stats_snapshot(false)
	if _advertisement_active and is_host and is_online and not match_in_progress:
		_broadcast_timer -= delta
		if _broadcast_timer <= 0.0:
			_broadcast_timer = DISCOVERY_INTERVAL
			_send_room_advertisement()
	if _discovery_listener != null:
		var changed: bool = false
		while _discovery_listener.get_available_packet_count() > 0:
			var packet: PackedByteArray = _discovery_listener.get_packet()
			var source_ip: String = _discovery_listener.get_packet_ip()
			if _ingest_room_packet(packet, source_ip):
				changed = true
		if changed:
			room_list_updated.emit()
	if is_scanning:
		_prune_timer += delta
		if _prune_timer >= 1.0:
			_prune_timer = 0.0
			if _prune_expired_rooms():
				room_list_updated.emit()


# ---------------------------------------------------------------------------
# 房间创建、加入与离开
# ---------------------------------------------------------------------------

func create_host(port: int = DEFAULT_PORT, max_clients: int = 1) -> bool:
	if is_online or is_connecting:
		_set_error("当前已在联机房间或正在连接")
		return false
	if port < 1024 or port > 65535:
		_set_error("房主端口必须在 1024~65535 之间")
		return false
	var peer := ENetMultiplayerPeer.new()
	var accepted_clients: int = clampi(max_clients, 1, MAX_PLAYERS - 1)
	var err: int = peer.create_server(port, accepted_clients)
	if err != OK:
		_set_error("创建房间失败：%s" % error_string(err))
		return false
	_save_singleplayer_preferences()
	multiplayer.multiplayer_peer = peer
	is_online = true
	is_host = true
	is_connecting = false
	match_in_progress = false
	local_peer_id = 1
	remote_peer_id = 0
	_remote_network_peer_id = 0
	map_seed = 0
	if match_mode == "fast" and not GameState.is_mode_unlocked("fast"):
		match_mode = "normal"
	_host_port = port
	_advertisement_id = "%d-%d" % [Time.get_ticks_usec(), randi()]
	last_error = ""
	stop_lan_discovery()
	var host_character: String = _get_host_character()
	room_name = DEFAULT_ROOM_NAME
	lobby_players = {
		1: _make_lobby_entry(1, host_character, false, true)
	}
	_start_advertisement()
	connection_state_changed.emit()
	lobby_updated.emit()
	status_changed.emit("房间已创建：端口 %d，等待 P2 加入" % port)
	return true


func join_host(ip: String = "127.0.0.1", port: int = DEFAULT_PORT) -> bool:
	if is_online or is_connecting:
		_set_error("当前已在联机房间或正在连接")
		return false
	var address: String = ip.strip_edges()
	if address == "":
		_set_error("请输入房主 IP 地址")
		return false
	if port < 1024 or port > 65535:
		_set_error("房主端口必须在 1024~65535 之间")
		return false
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_client(address, port)
	if err != OK:
		_set_error("连接失败：%s" % error_string(err))
		return false
	_save_singleplayer_preferences()
	stop_lan_discovery()
	multiplayer.multiplayer_peer = peer
	is_online = true
	is_host = false
	is_connecting = true
	match_in_progress = false
	local_peer_id = 0
	remote_peer_id = 1
	_remote_network_peer_id = 1
	map_seed = 0
	_host_port = port
	lobby_players.clear()
	last_error = ""
	connection_state_changed.emit()
	status_changed.emit("正在连接房主 %s:%d" % [address, port])
	return true


func leave_session() -> void:
	stop_lan_discovery()
	_reset_session_state("")


func _reset_session_state(reason: String) -> void:
	if _is_resetting:
		return
	_is_resetting = true
	_close_network_peer()
	_stop_advertisement()
	stop_lan_discovery()
	_clear_network_entities()
	_enemy_snapshot_accum = 0.0
	_next_enemy_net_id = 1
	_next_pickup_net_id = 1
	_next_prop_net_id = 1000
	is_upgrade_round_active = false
	_upgrade_options.clear()
	_upgrade_selected.clear()
	_upgrade_choices.clear()
	_upgrade_skipped.clear()
	_upgrade_time_left = 0.0
	_upgrade_finalizing = false
	_chest_sessions.clear()
	_active_chest_session_id = 0
	_local_spectating = false
	_death_processed.clear()
	_poison_sync_time.clear()
	_poison_sync_value.clear()
	_poison_sync_dps.clear()
	_team_stats_sync_timer = 0.0
	_last_team_stats_sig = ""
	_last_host_area_mult = -1.0
	_suppress_remote_apply_feedback = false
	GameState.set_active_peer_scope(GameState.DEFAULT_PEER_ID)
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
	is_online = false
	is_host = false
	is_connecting = false
	match_in_progress = false
	local_peer_id = 1
	remote_peer_id = 0
	_remote_network_peer_id = 0
	lobby_players.clear()
	map_seed = 0
	match_mode = "normal"
	room_name = DEFAULT_ROOM_NAME
	_restore_singleplayer_preferences()
	_is_resetting = false
	connection_state_changed.emit()
	lobby_updated.emit()
	if reason != "":
		status_changed.emit(reason)
		session_ended.emit(reason)


func _fail_session(reason: String) -> void:
	if _is_resetting:
		return
	_reset_session_state(reason)


func _close_network_peer() -> void:
	var active_peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if active_peer != null and active_peer is ENetMultiplayerPeer:
		(active_peer as ENetMultiplayerPeer).close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _set_error(message: String) -> void:
	last_error = message
	status_changed.emit(message)


func _save_singleplayer_preferences() -> void:
	if _prefs_saved:
		return
	_saved_game_mode = GameState.game_mode
	_saved_selected_character = GameState.selected_character
	_prefs_saved = true


func _restore_singleplayer_preferences() -> void:
	GameState.network_mode_override = false
	GameState.player_configs.clear()
	if not _prefs_saved:
		return
	if GameState.game_mode != _saved_game_mode:
		GameState.game_mode = _saved_game_mode
		GameState.game_mode_changed.emit(GameState.game_mode)
	GameState.get_player_data(GameState.DEFAULT_PEER_ID).selected_character = _saved_selected_character
	_prefs_saved = false


func _on_peer_connected(peer_id: int) -> void:
	if not is_host or _is_resetting:
		return
	if match_in_progress or lobby_players.size() >= MAX_PLAYERS:
		return
	_remote_network_peer_id = peer_id
	remote_peer_id = 2
	lobby_players[2] = _make_lobby_entry(2, "steve", false, false)
	_broadcast_lobby_state()
	status_changed.emit("P2 已加入房间，等待选择角色并准备")


func _on_peer_disconnected(peer_id: int) -> void:
	if _is_resetting:
		return
	if is_host:
		if peer_id != _remote_network_peer_id:
			return
		_remote_network_peer_id = 0
		if lobby_players.has(2):
			lobby_players.erase(2)
		remote_peer_id = 0
		if match_in_progress:
			_host_handle_client_left_match()
			return
		_broadcast_lobby_state()
		status_changed.emit("P2 已离开房间")


func _on_connected_to_server() -> void:
	if is_host:
		return
	is_connecting = false
	is_online = true
	local_peer_id = 2
	remote_peer_id = 1
	_remote_network_peer_id = 1
	var local_character: String = _get_local_preferred_character()
	var local_profile: Dictionary = _build_guest_profile_snapshot()
	var guest_data = GameState.get_player_data(local_peer_id)
	guest_data.selected_character = local_character
	guest_data.meta_upgrades = (local_profile["meta_upgrades"] as Dictionary).duplicate(true)
	guest_data.equipped_ranged = str(local_profile["equipped_ranged"])
	_rpc_client_register.rpc_id(1, local_character, local_profile)
	connection_state_changed.emit()
	status_changed.emit("已连接房主，正在同步房间")


func _on_connection_failed() -> void:
	_fail_session("连接失败：请检查房主 IP、端口与防火墙 UDP 24565")


func _on_server_disconnected() -> void:
	_fail_session("房主已离开，局域网联机已结束")


# ---------------------------------------------------------------------------
# 大厅状态与准备
# ---------------------------------------------------------------------------

func _make_lobby_entry(peer_id: int, character_id: String, ready_value: bool, host_flag: bool) -> Dictionary:
	return {
		"peer_id": peer_id,
		"display_name": "P1" if peer_id == 1 else "P2",
		"character_id": character_id,
		"ready": ready_value,
		"is_host": host_flag,
	}


func _get_host_character() -> String:
	var candidate: String = str(GameState.get_player_data(1).selected_character)
	if not GameState.is_character_unlocked(candidate):
		return "steve"
	return candidate


func _get_local_preferred_character() -> String:
	var candidate: String = str(GameState.selected_character)
	if is_host:
		return candidate if GameState.is_character_unlocked(candidate) else "steve"
	return candidate


func _build_guest_profile_snapshot() -> Dictionary:
	# 客机的单机档案在建立联机前位于 peer_id=1；开局前复制到 P2，避免客机局内与 Host 模拟都丢失铁匠铺升级。
	var profile = GameState.get_player_data(GameState.DEFAULT_PEER_ID)
	return {
		"meta_upgrades": (profile.meta_upgrades as Dictionary).duplicate(true),
		"equipped_ranged": str(profile.equipped_ranged),
	}


func _sanitize_guest_profile(profile: Dictionary) -> Dictionary:
	var raw_meta_value: Variant = profile.get("meta_upgrades", {})
	var raw_meta: Dictionary = raw_meta_value as Dictionary if raw_meta_value is Dictionary else {}
	var clean_meta: Dictionary = {}
	for key_value: Variant in GameState.get_player_data(2).meta_upgrades.keys():
		var key: String = str(key_value)
		var raw_flag: Variant = raw_meta.get(key, false)
		clean_meta[key] = raw_flag if raw_flag is bool else false
	var raw_ranged: Variant = profile.get("equipped_ranged", "bow")
	var clean_ranged: String = "crossbow" if bool(clean_meta.get("unlock_crossbow", false)) and raw_ranged is String and raw_ranged == "crossbow" else "bow"
	return {"meta_upgrades": clean_meta, "equipped_ranged": clean_ranged}


func set_match_mode(mode: String) -> bool:
	var normalized: String = "fast" if mode == "fast" else "normal"
	if is_online and not is_host:
		return false
	if normalized == "fast" and not GameState.is_mode_unlocked("fast"):
		status_changed.emit("快速模式需先通关标准模式解锁")
		return false
	match_mode = normalized
	if is_host:
		_broadcast_lobby_state()
	else:
		lobby_updated.emit()
	return true


func set_local_character(character_id: String) -> bool:
	if not is_online or is_connecting:
		return false
	if not CHARACTER_IDS.has(character_id):
		return false
	if not GameState.is_character_unlocked(character_id):
		return false
	if is_host:
		if not lobby_players.has(local_peer_id):
			return false
		var host_entry: Dictionary = lobby_players[local_peer_id]
		if bool(host_entry.get("ready", false)):
			return false
		host_entry["character_id"] = character_id
		GameState.get_player_data(local_peer_id).selected_character = character_id
		_broadcast_lobby_state()
		return true
	if lobby_players.has(local_peer_id) and bool((lobby_players[local_peer_id] as Dictionary).get("ready", false)):
		return false
	GameState.get_player_data(local_peer_id).selected_character = character_id
	_rpc_client_set_character.rpc_id(1, character_id)
	return true


func set_local_ready(ready_value: bool) -> bool:
	if not is_online or is_connecting or match_in_progress:
		return false
	if is_host:
		if not lobby_players.has(local_peer_id):
			return false
		lobby_players[local_peer_id]["ready"] = ready_value
		_broadcast_lobby_state()
		return true
	_rpc_client_set_ready.rpc_id(1, ready_value)
	return true


func can_host_start() -> bool:
	if not is_host or not is_online or match_in_progress:
		return false
	if not lobby_players.has(1) or not lobby_players.has(2):
		return false
	return bool((lobby_players[1] as Dictionary).get("ready", false)) and bool((lobby_players[2] as Dictionary).get("ready", false))


func start_match() -> bool:
	if not can_host_start():
		return false
	var configs: Array[Dictionary] = []
	for peer_id: int in [1, 2]:
		configs.append({
			"peer_id": peer_id,
			"character_id": str((lobby_players[peer_id] as Dictionary).get("character_id", "steve")),
		})
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	map_seed = rng.randi_range(1, 2147483646)
	_stop_advertisement()
	_rpc_begin_match.rpc_id(_remote_network_peer_id, map_seed, match_mode, configs)
	_begin_match_local(map_seed, match_mode, configs)
	return true


func _begin_match_local(seed_value: int, mode_value: String, configs: Array) -> void:
	map_seed = seed_value
	match_mode = "fast" if mode_value == "fast" else "normal"
	match_in_progress = true
	_stop_advertisement()
	_clear_network_entities()
	_enemy_snapshot_accum = 0.0
	_next_enemy_net_id = 1
	_next_pickup_net_id = 1
	_next_prop_net_id = 1000
	is_upgrade_round_active = false
	_upgrade_options.clear()
	_upgrade_selected.clear()
	_upgrade_choices.clear()
	_upgrade_skipped.clear()
	_upgrade_finalizing = false
	_chest_sessions.clear()
	_active_chest_session_id = 0
	_next_chest_session = 1
	_local_spectating = false
	_death_processed.clear()
	_poison_sync_time.clear()
	_poison_sync_value.clear()
	_poison_sync_dps.clear()
	_team_stats_sync_timer = 0.0
	_last_team_stats_sig = ""
	_last_host_area_mult = -1.0
	_suppress_remote_apply_feedback = false
	GameState.set_active_peer_scope(GameState.DEFAULT_PEER_ID if is_host else local_peer_id)
	GameState.network_mode_override = true
	GameState.game_mode = match_mode
	GameState.player_configs.clear()
	for cfg_value: Variant in configs:
		if not (cfg_value is Dictionary):
			continue
		var cfg: Dictionary = cfg_value as Dictionary
		var peer_id: int = int(cfg.get("peer_id", GameState.DEFAULT_PEER_ID))
		var character_id: String = str(cfg.get("character_id", "steve"))
		if not CHARACTER_IDS.has(character_id):
			character_id = "steve"
		GameState.player_configs.append({
			"peer_id": peer_id,
			"character_id": character_id,
		})
	GameState.game_mode_changed.emit(GameState.game_mode)
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
		tree.change_scene_to_file("res://scenes/world/game_world.tscn")


func _broadcast_lobby_state() -> void:
	var payload: Dictionary = {
		"players": lobby_players.duplicate(true),
		"mode": match_mode,
		"room_name": room_name,
	}
	if is_host and _remote_network_peer_id > 0:
		_rpc_sync_lobby_state.rpc_id(_remote_network_peer_id, payload)
	lobby_updated.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_lobby_state(payload: Dictionary) -> void:
	if is_host:
		return
	var raw_players: Variant = payload.get("players", {})
	lobby_players = (raw_players as Dictionary).duplicate(true) if raw_players is Dictionary else {}
	match_mode = "fast" if str(payload.get("mode", "normal")) == "fast" else "normal"
	room_name = str(payload.get("room_name", DEFAULT_ROOM_NAME))
	lobby_updated.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_register(character_id: String, profile: Dictionary) -> void:
	if not is_host:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != _remote_network_peer_id or match_in_progress:
		return
	if not lobby_players.has(2):
		lobby_players[2] = _make_lobby_entry(2, "steve", false, false)
	var valid_character: String = character_id if CHARACTER_IDS.has(character_id) else "steve"
	var clean_profile: Dictionary = _sanitize_guest_profile(profile)
	var guest_data = GameState.get_player_data(2)
	guest_data.meta_upgrades = (clean_profile["meta_upgrades"] as Dictionary).duplicate(true)
	guest_data.equipped_ranged = str(clean_profile["equipped_ranged"])
	lobby_players[2]["character_id"] = valid_character
	lobby_players[2]["ready"] = false
	_broadcast_lobby_state()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_set_character(character_id: String) -> void:
	if not is_host:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != _remote_network_peer_id or not lobby_players.has(2) or match_in_progress:
		return
	if not CHARACTER_IDS.has(character_id):
		return
	if bool((lobby_players[2] as Dictionary).get("ready", false)):
		return
	lobby_players[2]["character_id"] = character_id
	_broadcast_lobby_state()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_set_ready(ready_value: bool) -> void:
	if not is_host:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != _remote_network_peer_id or not lobby_players.has(2) or match_in_progress:
		return
	lobby_players[2]["ready"] = ready_value
	_broadcast_lobby_state()


@rpc("authority", "call_remote", "reliable")
func _rpc_begin_match(seed_value: int, mode_value: String, configs: Array) -> void:
	if is_host:
		return
	_begin_match_local(seed_value, mode_value, configs)


# ---------------------------------------------------------------------------
# 玩家走位、翻转、动画与穿甲外观的轻量状态同步
# ---------------------------------------------------------------------------

func report_local_player_state(peer_id: int, state: Dictionary) -> void:
	if not is_online or is_connecting:
		return
	if peer_id != local_peer_id:
		return
	var clean: Dictionary = _sanitize_player_state(peer_id, state)
	if clean.is_empty():
		return
	if is_host:
		if _remote_network_peer_id > 0:
			_rpc_server_player_state.rpc_id(_remote_network_peer_id, clean)
	else:
		_rpc_client_submit_player_state.rpc_id(1, clean)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _rpc_client_submit_player_state(payload: Dictionary) -> void:
	if not is_host or not is_online:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != _remote_network_peer_id or remote_peer_id != 2:
		return
	if int(payload.get("peer_id", 0)) != 2:
		return
	var clean: Dictionary = _sanitize_player_state(2, payload)
	if clean.is_empty():
		return
	_apply_player_state(2, clean)
	_rpc_server_player_state.rpc_id(_remote_network_peer_id, clean)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rpc_server_player_state(payload: Dictionary) -> void:
	if is_host or not is_online:
		return
	var peer_id: int = int(payload.get("peer_id", 0))
	if peer_id == local_peer_id or peer_id != remote_peer_id:
		return
	_apply_player_state(peer_id, payload)


func _sanitize_player_state(peer_id: int, state: Dictionary) -> Dictionary:
	if not lobby_players.has(peer_id):
		return {}
	var x_value: Variant = state.get("x", 0.0)
	var y_value: Variant = state.get("y", 0.0)
	var dir_x_value: Variant = state.get("facing_dir_x", 1.0)
	var dir_y_value: Variant = state.get("facing_dir_y", 0.0)
	var face_x_value: Variant = state.get("facing_x", 1.0)
	if not _is_finite_number(x_value) or not _is_finite_number(y_value):
		return {}
	if not _is_finite_number(dir_x_value) or not _is_finite_number(dir_y_value):
		return {}
	if not _is_finite_number(face_x_value):
		return {}
	var x: float = float(x_value)
	var y: float = float(y_value)
	var dir_x: float = clampf(float(dir_x_value), -1.0, 1.0)
	var dir_y: float = clampf(float(dir_y_value), -1.0, 1.0)
	var face_x: float = float(face_x_value)
	var bound: float = float(GameState.MAP_HALF_PX - 8.0)
	var armor_value: Variant = state.get("armor_tier", "")
	var armor_tier: String = armor_value if armor_value is String else ""
	if not ARMOR_TIERS.has(armor_tier):
		armor_tier = ""
	var flip_value: Variant = state.get("flip", false)
	var moving_value: Variant = state.get("moving", false)
	var dashing_value: Variant = state.get("dashing", false)
	var frame_value: Variant = state.get("frame", 0)
	var frame_value_int: int = clampi(int(frame_value), 0, 3) if _is_finite_number(frame_value) else 0
	return {
		"peer_id": peer_id,
		"x": clampf(x, -bound, bound),
		"y": clampf(y, -bound, bound),
		"facing_x": 1.0 if face_x >= 0.0 else -1.0,
		"facing_dir_x": dir_x,
		"facing_dir_y": dir_y,
		"flip": flip_value if flip_value is bool else false,
		"frame": frame_value_int,
		"moving": moving_value if moving_value is bool else false,
		"dashing": dashing_value if dashing_value is bool else false,
		"armor_tier": armor_tier,
	}


func _is_finite_number(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number: float = float(value)
	return not is_nan(number) and not is_inf(number)


func _safe_int(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return int(value)
	if value is float and _is_finite_number(value):
		return int(value)
	return fallback


func _apply_player_state(peer_id: int, state: Dictionary) -> void:
	var player: Node2D = GameState.get_player_node(peer_id)
	if player != null and player.has_method("apply_remote_state"):
		player.call("apply_remote_state", state)


# ---------------------------------------------------------------------------
# Host 权威敌怪、掉落物、可破坏物与团队进度同步
# ---------------------------------------------------------------------------

func _has_remote_client() -> bool:
	return is_online and is_host and remote_peer_id == 2 and not multiplayer.get_peers().is_empty()


func has_remote_client() -> bool:
	return _has_remote_client()


func _clear_network_entities() -> void:
	for mirror_value: Variant in _enemy_mirrors.values():
		if mirror_value is Node and is_instance_valid(mirror_value):
			(mirror_value as Node).queue_free()
	_enemy_mirrors.clear()
	_removed_enemy_until.clear()
	for pickup_value: Variant in _pickup_mirrors.values():
		if pickup_value is Node and is_instance_valid(pickup_value):
			(pickup_value as Node).queue_free()
	_pickup_mirrors.clear()
	for prop_value: Variant in _dynamic_prop_mirrors.values():
		if prop_value is Node and is_instance_valid(prop_value):
			(prop_value as Node).queue_free()
	_dynamic_prop_mirrors.clear()


func register_host_enemy(enemy: Node2D, kind_key: String) -> int:
	if not is_online or not is_host or enemy == null:
		return 0
	var existing_value: Variant = enemy.get("net_id")
	if existing_value != null and int(existing_value) > 0:
		return int(existing_value)
	var kind_id: int = int(ENEMY_KIND_KEY_TO_ID.get(kind_key, 1))
	var net_id: int = _next_enemy_net_id
	_next_enemy_net_id += 1
	enemy.set("net_id", net_id)
	enemy.set("net_kind_id", kind_id)
	if kind_key == "wither_boss" and _has_remote_client():
		_rpc_boss_spawn.rpc_id(_remote_network_peer_id, net_id, int(enemy.get("max_hp")), int(enemy.get("hp")))
	return net_id


func _send_enemy_snapshot() -> void:
	if not is_host or not is_online or not _has_remote_client():
		return
	var valid_enemies: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group("enemy"):
		if not (node is Node2D) or not is_instance_valid(node):
			continue
		if node.get("is_dead") == true:
			continue
		var net_id_value: Variant = node.get("net_id")
		if net_id_value == null or int(net_id_value) <= 0:
			continue
		valid_enemies.append(node as Node2D)
	if valid_enemies.size() > 65000:
		valid_enemies.resize(65000)
	var buffer := StreamPeerBuffer.new()
	buffer.put_u16(valid_enemies.size())
	for enemy: Node2D in valid_enemies:
		var max_hp_value: Variant = enemy.get("max_hp")
		var hp_value: Variant = enemy.get("hp")
		var hp_ratio: float = 0.0
		if max_hp_value != null and hp_value != null and float(max_hp_value) > 0.0:
			hp_ratio = clampf(float(hp_value) / float(max_hp_value), 0.0, 1.0)
		buffer.put_u32(int(enemy.get("net_id")))
		buffer.put_u16(int(enemy.get("net_kind_id")))
		buffer.put_float(enemy.global_position.x)
		buffer.put_float(enemy.global_position.y)
		buffer.put_float(hp_ratio)
		buffer.put_u8(_build_enemy_flags(enemy))
	_rpc_enemy_snapshot.rpc_id(_remote_network_peer_id, buffer.data_array)


func _build_enemy_flags(enemy: Node2D) -> int:
	var flags: int = 0
	var sprite := enemy.get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null and sprite.flip_h:
		flags |= FLAG_ENEMY_FLIP
	if enemy.get("is_charged") == true:
		flags |= FLAG_ENEMY_CHARGED
	if enemy.get("_is_enraged") == true or enemy.get("is_provoked") == true:
		flags |= FLAG_ENEMY_ENRAGED
	if GameState.enemy_freeze_timer > 0.0:
		flags |= FLAG_ENEMY_FROZEN
	var burn_value: Variant = enemy.get("_burn_timer")
	if burn_value != null and float(burn_value) > 0.0:
		flags |= FLAG_ENEMY_BURN
	var flash_value: Variant = enemy.get("_flash_timer")
	if flash_value != null and float(flash_value) > 0.0:
		flags |= FLAG_ENEMY_FLASH
	var slow_value: Variant = enemy.get("_slow_timer")
	if slow_value != null and float(slow_value) > 0.0:
		flags |= FLAG_ENEMY_SLOW
	if enemy.get("_ignited") == true:
		flags |= FLAG_ENEMY_FUSE
	return flags


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_enemy_snapshot(packet: PackedByteArray) -> void:
	if is_host or not is_online:
		return
	var container: Node = get_tree().get_first_node_in_group("enemies_container")
	if container == null:
		return
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = packet
	if buffer.get_size() < 2:
		return
	var count: int = int(buffer.get_u16())
	if count > 512:
		return
	var seen: Dictionary = {}
	var now_ms: int = Time.get_ticks_msec()
	for removed_id_value: Variant in _removed_enemy_until.keys():
		if int(_removed_enemy_until[removed_id_value]) <= now_ms:
			_removed_enemy_until.erase(removed_id_value)
	for _i: int in range(count):
		if buffer.get_available_bytes() < 19:
			break
		var net_id: int = int(buffer.get_u32())
		var kind_id: int = int(buffer.get_u16())
		var x: float = float(buffer.get_float())
		var y: float = float(buffer.get_float())
		var hp_ratio: float = float(buffer.get_float())
		var flags: int = int(buffer.get_u8())
		if net_id <= 0:
			continue
		if _removed_enemy_until.has(net_id):
			continue
		seen[net_id] = true
		var mirror: Node2D = _enemy_mirrors.get(net_id, null) as Node2D
		if mirror != null and (not is_instance_valid(mirror) or int(mirror.get("kind_id")) != kind_id):
			if is_instance_valid(mirror):
				mirror.queue_free()
			mirror = null
		if mirror == null:
			mirror = ENEMY_MIRROR_SCRIPT.new() as Node2D
			if mirror == null:
				continue
			mirror.name = "EnemyMirror_%d" % net_id
			container.add_child(mirror)
			mirror.call("setup", net_id, kind_id)
			_enemy_mirrors[net_id] = mirror
		mirror.call("apply_snapshot", x, y, hp_ratio, flags)
	for existing_id: Variant in _enemy_mirrors.keys():
		if not seen.has(int(existing_id)):
			var old_mirror: Node2D = _enemy_mirrors[existing_id] as Node2D
			if old_mirror != null and is_instance_valid(old_mirror):
				old_mirror.queue_free()
			_enemy_mirrors.erase(existing_id)


func register_host_pickup(pickup: Node2D, kind: String, xp_value: int = 0) -> int:
	if not is_online or not is_host or pickup == null:
		return 0
	var existing_value: Variant = pickup.get("net_id")
	if existing_value != null and int(existing_value) > 0:
		return int(existing_value)
	var net_id: int = _next_pickup_net_id
	_next_pickup_net_id += 1
	pickup.set("net_id", net_id)
	if _has_remote_client():
		_rpc_pickup_spawn.rpc_id(_remote_network_peer_id, kind, net_id, pickup.global_position.x, pickup.global_position.y, xp_value)
	return net_id


func notify_pickup_xp_changed(net_id: int, value: int) -> void:
	if _has_remote_client():
		_rpc_pickup_update_xp.rpc_id(_remote_network_peer_id, net_id, value)


func notify_pickup_magnet(net_id: int, target_peer_id: int) -> void:
	if _has_remote_client():
		_rpc_pickup_magnet.rpc_id(_remote_network_peer_id, net_id, target_peer_id)


func notify_pickup_removed(net_id: int, kind: String) -> void:
	if _has_remote_client():
		_rpc_pickup_remove.rpc_id(_remote_network_peer_id, net_id, kind)


@rpc("authority", "call_remote", "reliable")
func _rpc_pickup_spawn(kind: String, net_id: int, x: float, y: float, xp_value: int) -> void:
	if is_host or not is_online:
		return
	_spawn_pickup_mirror(net_id, kind, Vector2(x, y), xp_value)


func _spawn_pickup_mirror(net_id: int, kind: String, pos: Vector2, xp_value: int) -> void:
	var container: Node = get_tree().get_first_node_in_group("pickups_container")
	if container == null:
		return
	if _pickup_mirrors.has(net_id):
		var old_mirror: Node = _pickup_mirrors[net_id] as Node
		if old_mirror != null and is_instance_valid(old_mirror):
			old_mirror.queue_free()
		_pickup_mirrors.erase(net_id)
	var mirror: Node2D = PICKUP_MIRROR_SCRIPT.new() as Node2D
	if mirror == null:
		return
	mirror.name = "PickupMirror_%d" % net_id
	container.add_child(mirror)
	mirror.global_position = pos
	mirror.call("setup", net_id, kind, xp_value)
	_pickup_mirrors[net_id] = mirror


@rpc("authority", "call_remote", "reliable")
func _rpc_pickup_update_xp(net_id: int, value: int) -> void:
	if is_host or not is_online:
		return
	var mirror: Node = _pickup_mirrors.get(net_id, null) as Node
	if mirror != null and is_instance_valid(mirror):
		mirror.call("update_xp_value", value)


@rpc("authority", "call_remote", "reliable")
func _rpc_pickup_magnet(net_id: int, target_peer_id: int) -> void:
	if is_host or not is_online:
		return
	var mirror: Node = _pickup_mirrors.get(net_id, null) as Node
	if mirror == null or not is_instance_valid(mirror):
		return
	var target: Node2D = GameState.get_player_node(target_peer_id)
	if target != null:
		mirror.call("start_magnet", target)


@rpc("authority", "call_remote", "reliable")
func _rpc_pickup_remove(net_id: int, _kind: String) -> void:
	if is_host or not is_online:
		return
	var mirror: Node = _pickup_mirrors.get(net_id, null) as Node
	if mirror != null and is_instance_valid(mirror):
		mirror.call("play_remove", true)
	_pickup_mirrors.erase(net_id)


func broadcast_team_progress() -> void:
	if not is_host or not is_online or not _has_remote_client():
		return
	_rpc_sync_team_progress.rpc_id(_remote_network_peer_id, GameState.level, GameState.xp, GameState.xp_to_next, GameState._xp_frac_acc)


func _send_team_stats_snapshot(force: bool) -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	var signature: String = "%d:%d:%d" % [GameState.kills, GameState.total_damage, GameState.run_diamonds]
	if not force and signature == _last_team_stats_sig:
		return
	_last_team_stats_sig = signature
	_rpc_sync_team_stats.rpc_id(_remote_network_peer_id, GameState.kills, GameState.total_damage, GameState.run_diamonds)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_team_stats(kills_value: int, total_damage_value: int, run_diamonds_value: int) -> void:
	if is_host or not is_online:
		return
	GameState.kills = maxi(0, kills_value)
	GameState.total_damage = maxi(0, total_damage_value)
	GameState.run_diamonds = maxi(0, run_diamonds_value)
	GameState.stats_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_team_progress(level_value: int, xp_value: int, next_value: int, frac_value: float) -> void:
	if is_host or not is_online:
		return
	GameState.level = level_value
	GameState.xp = xp_value
	GameState.xp_to_next = next_value
	GameState._xp_frac_acc = frac_value
	GameState.xp_changed.emit(GameState.xp, GameState.xp_to_next, GameState.level)


func notify_enemy_freeze(duration: float) -> void:
	if _has_remote_client():
		_rpc_enemy_freeze.rpc_id(_remote_network_peer_id, duration)


@rpc("authority", "call_remote", "reliable")
func _rpc_enemy_freeze(duration: float) -> void:
	if is_host or not is_online:
		return
	var applied: float = maxf(0.0, duration)
	GameState.enemy_freeze_timer = maxf(GameState.enemy_freeze_timer, applied)
	GameState.enemy_freeze_changed.emit(GameState.enemy_freeze_timer)
	AudioManager.play("freeze", -4.0, 1.0, 0.04)


func notify_enemy_arrow(from_pos: Vector2, dir: Vector2, speed_value: float = 135.0) -> void:
	if not _has_remote_client():
		return
	_rpc_enemy_arrow.rpc_id(_remote_network_peer_id, from_pos, dir, speed_value)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_enemy_arrow(from_pos: Vector2, dir: Vector2, speed_value: float) -> void:
	if is_host or not is_online:
		return
	var container: Node = get_tree().get_first_node_in_group("projectiles_container")
	if container == null:
		return
	var arrow: Area2D = ENEMY_ARROW_SCENE.instantiate() as Area2D
	if arrow == null:
		return
	arrow.set("visual_only", true)
	arrow.setup(dir, 0)
	arrow.set("speed", speed_value)
	arrow.global_position = from_pos
	container.add_child(arrow)


func allocate_prop_net_id() -> int:
	var net_id: int = _next_prop_net_id
	_next_prop_net_id += 1
	return net_id


func register_host_prop_spawn(prop: Node2D, net_id: int) -> void:
	if not is_online or not is_host or prop == null or net_id <= 0:
		return
	if _has_remote_client():
		_rpc_prop_spawn.rpc_id(_remote_network_peer_id, net_id, str(prop.get("prop_kind")), prop.global_position.x, prop.global_position.y)


@rpc("authority", "call_remote", "reliable")
func _rpc_prop_spawn(net_id: int, kind: String, x: float, y: float) -> void:
	if is_host or not is_online:
		return
	var container: Node = get_tree().get_first_node_in_group("pickups_container")
	if container == null:
		return
	var prop: StaticBody2D = DESTRUCTIBLE_PROP_SCENE.instantiate() as StaticBody2D
	if prop == null:
		return
	prop.name = "PropMirror_%d" % net_id
	prop.global_position = Vector2(x, y)
	container.add_child(prop)
	prop.call("setup", kind)
	prop.call("configure_network", net_id, false, true)
	_dynamic_prop_mirrors[net_id] = prop


func notify_prop_broken(net_id: int) -> void:
	if net_id <= 0 or not _has_remote_client():
		return
	_rpc_prop_broken.rpc_id(_remote_network_peer_id, net_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_prop_broken(net_id: int) -> void:
	if is_host or not is_online:
		return
	var dynamic_prop: Node = _dynamic_prop_mirrors.get(net_id, null) as Node
	if dynamic_prop != null and is_instance_valid(dynamic_prop):
		dynamic_prop.call("apply_network_break")
		_dynamic_prop_mirrors.erase(net_id)
		return
	for prop_value: Node in get_tree().get_nodes_in_group("destructible"):
		if not is_instance_valid(prop_value):
			continue
		var prop_id_value: Variant = prop_value.get("net_id")
		if prop_id_value != null and int(prop_id_value) == net_id:
			if prop_value.has_method("apply_network_break"):
				prop_value.call("apply_network_break")
			break


# ---------------------------------------------------------------------------
# 阶段 3：Host 权威武器表现事件、共享升级、宝箱与死亡观战
# ---------------------------------------------------------------------------

func send_weapon_visual(event_type: String, payload: Dictionary, sfx_key: String = "", sfx_db: float = 0.0, sfx_pitch: float = 1.0, sfx_gap: float = 0.0) -> void:
	if not is_host or not is_online or not _has_remote_client():
		return
	if sfx_key != "":
		payload["sfx"] = {"key": sfx_key, "db": sfx_db, "pitch": sfx_pitch, "gap": sfx_gap}
	_rpc_weapon_visual.rpc_id(_remote_network_peer_id, event_type, payload)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_weapon_visual(event_type: String, payload: Dictionary) -> void:
	if is_host or not is_online:
		return
	var container: Node = get_tree().get_first_node_in_group("projectiles_container")
	if container == null:
		return
	var origin := Vector2(float(payload.get("x", 0.0)), float(payload.get("y", 0.0)))
	var owner_peer: int = int(payload.get("owner_peer_id", 1))
	match event_type:
		"slash":
			var slash: Area2D = SWORD_SLASH_SCENE.instantiate() as Area2D
			slash.set("visual_only", true)
			var dir := Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0)))
			slash.setup(dir, 0, float(payload.get("radius", 36.0)), false, _visual_texture(str(payload.get("texture", ""))), payload.get("color", Color.WHITE) as Color, float(payload.get("half_angle", 44.0)), 0.0, 0.0, 4)
			slash.global_position = origin
			container.add_child(slash)
		"arrow":
			var arrow: Area2D = ARROW_SCENE.instantiate() as Area2D
			arrow.set("visual_only", true)
			var dir := Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0)))
			arrow.setup(dir, 0, int(payload.get("pierce", 1)), bool(payload.get("bolt_mode", false)), int(payload.get("exp_dmg", 0)), float(payload.get("exp_rad", 0.0)), float(payload.get("burn_dur", 0.0)), 4)
			arrow.global_position = origin
			container.add_child(arrow)
		"axe":
			var axe: Area2D = BOOMERANG_AXE_SCENE.instantiate() as Area2D
			axe.set("visual_only", true)
			var dir := Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0)))
			axe.setup(dir, 0, float(payload.get("range", 180.0)), float(payload.get("speed", 240.0)), float(payload.get("scale", 0.92)), _visual_texture(str(payload.get("texture", ""))), payload.get("color", Color.WHITE) as Color, 0.0, 0.0, 4)
			axe.global_position = origin
			container.add_child(axe)
		"fireball":
			var fb: Area2D = FIREBALL_SCENE.instantiate() as Area2D
			fb.set("visual_only", true)
			fb.set("speed", float(payload.get("speed", 195.0)))
			var dir := Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0)))
			fb.setup(dir, 0, float(payload.get("radius", 32.0)), float(payload.get("ember_dur", 0.75)), 0, bool(payload.get("is_meteor", false)))
			fb.set("_visual_stop_distance", float(payload.get("stop_distance", -1.0)))
			fb.global_position = origin
			container.add_child(fb)
		"puddle":
			var puddle: Area2D = POISON_PUDDLE_SCENE.instantiate() as Area2D
			puddle.set("visual_only", true)
			puddle.setup(origin, Vector2(float(payload.get("to_x", 0.0)), float(payload.get("to_y", 0.0))), 0, float(payload.get("radius", 30.0)), float(payload.get("duration", 3.2)), float(payload.get("tick", 0.42)), float(payload.get("slow", 0.72)), int(payload.get("stacks", 4)), bool(payload.get("dragon", false)), 0)
			container.add_child(puddle)
		"mace":
			var slam := MaceSlamVfx.new()
			slam.visual_only = true
			slam.setup(Vector2(float(payload.get("target_x", origin.x)), float(payload.get("target_y", origin.y))), 0, float(payload.get("radius", 40.0)), float(payload.get("center_ratio", 0.50)), 0.0, bool(payload.get("starfall", false)))
			container.add_child(slam)
		"sonic":
			var beam := SonicBoomBeam.new()
			beam.visual_only = true
			beam.setup(origin, Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0))), float(payload.get("length", 240.0)), float(payload.get("width", 34.0)), 0, 0.0, float(payload.get("charge", 0.16)), bool(payload.get("soul", false)))
			container.add_child(beam)
		"spear":
			var spear_owner: Node2D = GameState.get_player_node(owner_peer)
			if spear_owner == null:
				return
			var thrust := SpearThrust.new()
			thrust.visual_only = true
			thrust.setup(spear_owner, Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0))), float(payload.get("reach", 58.0)), float(payload.get("width", 20.0)), 0, 0.0, _visual_texture(str(payload.get("texture", ""))), payload.get("color", Color.WHITE) as Color, 0.0, 4, bool(payload.get("is_dash", false)), float(payload.get("duration", 0.16)))
			thrust.global_position = spear_owner.global_position
			container.add_child(thrust)
		"trident":
			var trident_owner: Node2D = GameState.get_player_node(owner_peer)
			if trident_owner == null:
				return
			var trident := TridentProjectile.new()
			trident.visual_only = true
			trident.setup(trident_owner, Vector2(float(payload.get("dir_x", 1.0)), float(payload.get("dir_y", 0.0))), float(payload.get("speed", 330.0)), float(payload.get("range", 215.0)), 0, 0.0, float(payload.get("storm_chance", 0.0)), 0)
			trident.global_position = origin
			container.add_child(trident)
	var sfx_value: Variant = payload.get("sfx", null)
	if sfx_value is Dictionary:
		var sfx: Dictionary = sfx_value as Dictionary
		AudioManager.play(str(sfx.get("key", "")), float(sfx.get("db", 0.0)), float(sfx.get("pitch", 1.0)), float(sfx.get("gap", 0.0)))


func _visual_texture(path_value: String) -> Texture2D:
	if path_value == "" or not ResourceLoader.exists(path_value):
		return null
	return load(path_value) as Texture2D


func register_host_sfx(key: String, db: float = 0.0, pitch: float = 1.0, gap: float = 0.0) -> void:
	if _has_remote_client():
		_rpc_network_sfx.rpc_id(_remote_network_peer_id, key, db, pitch, gap)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_network_sfx(key: String, db: float, pitch: float, gap: float) -> void:
	if is_host or not is_online:
		return
	AudioManager.play(key, db, pitch, gap)


func _on_game_state_spawn_floating_text(world_pos: Vector2, text: String, color: Color) -> void:
	if _suppress_remote_apply_feedback:
		return
	if not is_host or not is_online or not _has_remote_client() or not match_in_progress:
		return
	_rpc_floating_text.rpc_id(_remote_network_peer_id, world_pos, text, color)


func _on_game_state_spawn_floating_notice(world_pos: Vector2, text: String, color: Color, icon_path: String) -> void:
	if _suppress_remote_apply_feedback:
		return
	if not is_host or not is_online or not _has_remote_client() or not match_in_progress:
		return
	_rpc_floating_notice.rpc_id(_remote_network_peer_id, world_pos, text, color, icon_path)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_floating_text(world_pos: Vector2, text: String, color: Color) -> void:
	if is_host or not is_online:
		return
	GameState.spawn_floating_text.emit(world_pos, text, color)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_floating_notice(world_pos: Vector2, text: String, color: Color, icon_path: String) -> void:
	if is_host or not is_online:
		return
	GameState.spawn_floating_notice.emit(world_pos, text, color, icon_path)


func _on_game_state_stats_changed() -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	var host_area: float = float(GameState.get_player_data(1).area_mult)
	if absf(host_area - _last_host_area_mult) >= 0.001:
		_last_host_area_mult = host_area
		_rpc_sync_peer_area_mult.rpc_id(_remote_network_peer_id, 1, host_area)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_sync_peer_area_mult(peer_id: int, area_mult_value: float) -> void:
	if is_host or not is_online:
		return
	if peer_id <= 0 or peer_id > MAX_PLAYERS or not _is_finite_number(area_mult_value):
		return
	var clamped_area: float = clampf(area_mult_value, 0.5, 5.0)
	var data = GameState.get_player_data(peer_id)
	data.area_mult = clamped_area
	if peer_id == 1:
		GameState.stats_changed.emit()


func register_host_weapon_visual(peer_id: int, weapon_key: String, level_value: int) -> void:
	if not is_host or not is_online or not _has_remote_client():
		return
	var area_mult_value: float = float(GameState.get_player_data(peer_id).area_mult)
	if peer_id == 1:
		_last_host_area_mult = area_mult_value
	_rpc_sync_persistent_weapon.rpc_id(_remote_network_peer_id, peer_id, weapon_key, level_value, area_mult_value)


func remove_host_weapon_visual(peer_id: int, weapon_key: String) -> void:
	if not is_host or not is_online or not _has_remote_client():
		return
	_rpc_remove_persistent_weapon.rpc_id(_remote_network_peer_id, peer_id, weapon_key)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_sync_persistent_weapon(peer_id: int, weapon_key: String, level_value: int, area_mult_value: float = 1.0) -> void:
	if is_host or not is_online:
		return
	if _is_finite_number(area_mult_value):
		GameState.get_player_data(peer_id).area_mult = clampf(area_mult_value, 0.5, 5.0)
	var owner_node: Node2D = GameState.get_player_node(peer_id)
	if owner_node == null:
		return
	var visual_name: String = "VisualWeapon_%s" % weapon_key
	var node: Node2D = owner_node.get_node_or_null(visual_name) as Node2D
	if node == null:
		var script_paths: Dictionary = {
			"blaze_aura": "res://scripts/weapons/blaze_aura_weapon.gd",
			"evo_soul_resonance": "res://scripts/weapons/evo_soul_resonance_weapon.gd",
		}
		var script_path: String = str(script_paths.get(weapon_key, ""))
		if script_path == "":
			return
		node = Node2D.new()
		node.name = visual_name
		node.set_script(load(script_path))
		node.set("owner_peer_id", peer_id)
		node.set("visual_only", true)
		node.set("persistent_visual", true)
		owner_node.add_child(node)
	if node.has_method("set_weapon_level"):
		node.call("set_weapon_level", level_value)
	GameState.stats_changed.emit()


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_remove_persistent_weapon(peer_id: int, weapon_key: String) -> void:
	if is_host or not is_online:
		return
	var owner_node: Node2D = GameState.get_player_node(peer_id)
	if owner_node == null:
		return
	var node: Node = owner_node.get_node_or_null("VisualWeapon_%s" % weapon_key)
	if node != null and is_instance_valid(node):
		node.queue_free()


func _get_scene_panel(panel_name: String) -> Node:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return null
	return scene.get_node_or_null(panel_name)


func is_reward_modal_active() -> bool:
	if not is_online or not match_in_progress:
		return false
	return is_upgrade_round_active or not _chest_sessions.is_empty() or _active_chest_session_id > 0


func _close_pause_panel_for_network_reward() -> void:
	var pause_panel: Node = _get_scene_panel("PausePanel")
	if pause_panel != null and bool(pause_panel.get("visible")) and pause_panel.has_method("_close_pause"):
		pause_panel.call("_close_pause")


func _settle_network_reward_pause() -> void:
	if not is_online or not match_in_progress:
		return
	if is_reward_modal_active():
		get_tree().paused = true
		return
	if not GameState.is_modal_open():
		get_tree().paused = false
	GameState.on_network_reward_modal_closed()


func _prepare_network_upgrade_ui() -> void:
	_close_pause_panel_for_network_reward()
	var chest_panel: Node = _get_scene_panel("ChestPanel")
	if chest_panel != null and chest_panel.has_method("suspend_for_upgrade"):
		chest_panel.call("suspend_for_upgrade")


func _resume_network_chest_panel() -> void:
	var chest_panel: Node = _get_scene_panel("ChestPanel")
	if chest_panel != null and chest_panel.has_method("resume_after_upgrade"):
		chest_panel.call("resume_after_upgrade")


# ---------------------------------------------------------------------------
# 阶段 3：共享升级回合（10 秒倒计时、各自选卡/重骰/跳过）
# ---------------------------------------------------------------------------

func _roll_upgrade_for_peer(peer_id: int) -> Array:
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	var options: Array = GameState.roll_upgrade_options(3, GameState.is_all_equipment_maxed(), [], false, "levelup")
	GameState._first_upgrade_pending = false
	GameState.set_active_peer_scope(previous_scope)
	return options


func start_upgrade_round() -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client() or GameState.is_game_over:
		return
	if is_upgrade_round_active:
		return
	is_upgrade_round_active = true
	_upgrade_finalizing = false
	_upgrade_selected = {1: true, 2: true}
	_upgrade_choices.clear()
	_upgrade_skipped = {1: true, 2: true}
	_upgrade_options = {1: [], 2: []}
	var eligible_count: int = 0
	for peer_id: int in [1, 2]:
		if not GameState.is_player_alive(peer_id) or _death_processed.has(peer_id):
			continue
		_upgrade_selected[peer_id] = false
		_upgrade_skipped[peer_id] = false
		_upgrade_options[peer_id] = _roll_upgrade_for_peer(peer_id)
		eligible_count += 1
	if eligible_count == 0:
		is_upgrade_round_active = false
		return
	_upgrade_time_left = UPGRADE_DURATION
	_upgrade_status_accum = 0.0
	_prepare_network_upgrade_ui()
	get_tree().paused = true
	var host_panel: Node = _get_scene_panel("UpgradePanel")
	if not bool(_upgrade_selected.get(1, true)) and host_panel != null and host_panel.has_method("show_network_round"):
		var d1 = GameState.get_player_data(1)
		host_panel.call("show_network_round", _upgrade_options[1], _upgrade_time_left, false, false, int(d1.rerolls_left), int(d1.skips_left))
	if _has_remote_client() and not bool(_upgrade_selected.get(2, true)):
		var d2 = GameState.get_player_data(2)
		_rpc_upgrade_begin.rpc_id(_remote_network_peer_id, _upgrade_options[2], UPGRADE_DURATION, int(d2.rerolls_left), int(d2.skips_left))
	_broadcast_upgrade_status()


func _broadcast_upgrade_status() -> void:
	if not is_host or not is_online or not is_upgrade_round_active:
		return
	var host_panel: Node = _get_scene_panel("UpgradePanel")
	var d1 = GameState.get_player_data(1)
	var d2 = GameState.get_player_data(2)
	var self1: bool = bool(_upgrade_selected.get(1, false))
	var self2: bool = bool(_upgrade_selected.get(2, false))
	if GameState.is_player_alive(1) and not _death_processed.has(1) and host_panel != null and host_panel.has_method("update_network_status"):
		host_panel.call("update_network_status", _upgrade_time_left, self1, self2, int(d1.rerolls_left), int(d1.skips_left))
	if _has_remote_client() and GameState.is_player_alive(2) and not _death_processed.has(2):
		_rpc_upgrade_status.rpc_id(_remote_network_peer_id, self2, self1, _upgrade_time_left, int(d2.rerolls_left), int(d2.skips_left))


@rpc("authority", "call_remote", "reliable")
func _rpc_upgrade_begin(options: Array, duration: float, rerolls_left_value: int, skips_left_value: int) -> void:
	if is_host or not is_online:
		return
	if not GameState.get_player_data(local_peer_id).is_alive:
		return
	is_upgrade_round_active = true
	_upgrade_time_left = duration
	_upgrade_options = {local_peer_id: options.duplicate(true)}
	_upgrade_selected = {local_peer_id: false}
	var data = GameState.get_player_data(local_peer_id)
	data.rerolls_left = rerolls_left_value
	data.skips_left = skips_left_value
	_prepare_network_upgrade_ui()
	var panel: Node = _get_scene_panel("UpgradePanel")
	if panel != null and panel.has_method("show_network_round"):
		panel.call("show_network_round", options, duration, false, false, rerolls_left_value, skips_left_value)
	get_tree().paused = true


@rpc("authority", "call_remote", "reliable")
func _rpc_upgrade_status(self_done: bool, other_done: bool, time_left: float, rerolls_left_value: int, skips_left_value: int) -> void:
	if is_host or not is_online:
		return
	if not GameState.get_player_data(local_peer_id).is_alive:
		return
	_upgrade_time_left = time_left
	var data = GameState.get_player_data(local_peer_id)
	data.rerolls_left = rerolls_left_value
	data.skips_left = skips_left_value
	var panel: Node = _get_scene_panel("UpgradePanel")
	if panel != null and panel.has_method("update_network_status"):
		panel.call("update_network_status", time_left, self_done, other_done, rerolls_left_value, skips_left_value)


@rpc("authority", "call_remote", "reliable")
func _rpc_upgrade_options(options: Array, rerolls_left_value: int, skips_left_value: int) -> void:
	if is_host or not is_online:
		return
	if not GameState.get_player_data(local_peer_id).is_alive:
		return
	_upgrade_options[local_peer_id] = options.duplicate(true)
	var data = GameState.get_player_data(local_peer_id)
	data.rerolls_left = rerolls_left_value
	data.skips_left = skips_left_value
	var panel: Node = _get_scene_panel("UpgradePanel")
	if panel != null and panel.has_method("update_network_options"):
		panel.call("update_network_options", options, rerolls_left_value, skips_left_value)


func submit_upgrade_choice(index: int) -> void:
	if not is_upgrade_round_active:
		return
	if is_host:
		_host_handle_upgrade_choice(local_peer_id, index)
	else:
		_rpc_upgrade_choice.rpc_id(1, index)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_upgrade_choice(index: int) -> void:
	if not is_host or not is_upgrade_round_active:
		return
	if multiplayer.get_remote_sender_id() != _remote_network_peer_id:
		return
	_host_handle_upgrade_choice(2, index)


func _host_handle_upgrade_choice(peer_id: int, index: int) -> void:
	if not GameState.is_player_alive(peer_id):
		return
	if bool(_upgrade_selected.get(peer_id, false)):
		return
	var options: Array = _upgrade_options.get(peer_id, [])
	if index < 0 or index >= options.size():
		return
	_upgrade_selected[peer_id] = true
	_upgrade_choices[peer_id] = (options[index] as Dictionary).duplicate(true)
	_upgrade_skipped[peer_id] = false
	_broadcast_upgrade_status()
	if bool(_upgrade_selected.get(1, false)) and bool(_upgrade_selected.get(2, false)):
		_host_finalize_upgrade(false)


func request_upgrade_reroll() -> void:
	if not is_upgrade_round_active:
		return
	if is_host:
		_host_handle_upgrade_reroll(local_peer_id)
	else:
		_rpc_upgrade_reroll.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_upgrade_reroll() -> void:
	if not is_host or not is_upgrade_round_active:
		return
	if multiplayer.get_remote_sender_id() != _remote_network_peer_id:
		return
	_host_handle_upgrade_reroll(2)


func _host_handle_upgrade_reroll(peer_id: int) -> void:
	if not GameState.is_player_alive(peer_id):
		return
	if bool(_upgrade_selected.get(peer_id, false)):
		return
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	var old_options: Array = _upgrade_options.get(peer_id, [])
	var new_options: Array = GameState.use_reroll(old_options)
	var data = GameState.get_player_data(peer_id)
	var rerolls_value: int = int(data.rerolls_left)
	var skips_value: int = int(data.skips_left)
	GameState.set_active_peer_scope(previous_scope)
	if new_options.is_empty():
		return
	_upgrade_options[peer_id] = new_options.duplicate(true)
	if peer_id == 1:
		var host_panel: Node = _get_scene_panel("UpgradePanel")
		if host_panel != null and host_panel.has_method("update_network_options"):
			host_panel.call("update_network_options", new_options, rerolls_value, skips_value)
	elif _has_remote_client():
		_rpc_upgrade_options.rpc_id(_remote_network_peer_id, new_options, rerolls_value, skips_value)
	_broadcast_upgrade_status()


func submit_upgrade_skip() -> void:
	if not is_upgrade_round_active:
		return
	if is_host:
		_host_handle_upgrade_skip(local_peer_id)
	else:
		_rpc_upgrade_skip.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_upgrade_skip() -> void:
	if not is_host or not is_upgrade_round_active:
		return
	if multiplayer.get_remote_sender_id() != _remote_network_peer_id:
		return
	_host_handle_upgrade_skip(2)


func _host_handle_upgrade_skip(peer_id: int) -> void:
	if not GameState.is_player_alive(peer_id):
		return
	if bool(_upgrade_selected.get(peer_id, false)):
		return
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	var ok: bool = GameState.use_skip()
	GameState.set_active_peer_scope(previous_scope)
	if not ok:
		return
	_upgrade_selected[peer_id] = true
	_upgrade_skipped[peer_id] = true
	_upgrade_choices.erase(peer_id)
	_broadcast_upgrade_status()
	if bool(_upgrade_selected.get(1, false)) and bool(_upgrade_selected.get(2, false)):
		_host_finalize_upgrade(false)


func _build_upgrade_result(peer_id: int) -> Dictionary:
	var data = GameState.get_player_data(peer_id)
	return {
		"peer_id": peer_id,
		"action": "skip" if bool(_upgrade_skipped.get(peer_id, false)) else "pick",
		"option": (_upgrade_choices.get(peer_id, {}) as Dictionary).duplicate(true),
		"rerolls_left": int(data.rerolls_left),
		"skips_left": int(data.skips_left),
	}


func _host_finalize_upgrade(_timed_out: bool) -> void:
	if _upgrade_finalizing or not is_host or not is_upgrade_round_active:
		return
	_upgrade_finalizing = true
	for peer_id: int in [1, 2]:
		if not GameState.is_player_alive(peer_id):
			_upgrade_selected[peer_id] = true
			_upgrade_skipped[peer_id] = true
			_upgrade_choices.erase(peer_id)
			continue
		if bool(_upgrade_selected.get(peer_id, false)):
			continue
		var options: Array = _upgrade_options.get(peer_id, [])
		if not options.is_empty():
			_upgrade_selected[peer_id] = true
			_upgrade_choices[peer_id] = (options[0] as Dictionary).duplicate(true)
			_upgrade_skipped[peer_id] = false
		else:
			var previous_scope: int = GameState.get_active_peer_scope()
			GameState.set_active_peer_scope(peer_id)
			GameState.use_skip()
			GameState.set_active_peer_scope(previous_scope)
			_upgrade_selected[peer_id] = true
			_upgrade_skipped[peer_id] = true
			_upgrade_choices.erase(peer_id)
	for peer_id: int in [1, 2]:
		if not GameState.is_player_alive(peer_id) or bool(_upgrade_skipped.get(peer_id, false)) or not _upgrade_choices.has(peer_id):
			continue
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(peer_id)
		if peer_id == 2:
			_suppress_remote_apply_feedback = true
		GameState.apply_upgrade(_upgrade_choices[peer_id] as Dictionary, false)
		_suppress_remote_apply_feedback = false
		GameState.set_active_peer_scope(previous_scope)
	if _has_remote_client() and GameState.is_player_alive(2):
		_rpc_upgrade_finish.rpc_id(_remote_network_peer_id, _build_upgrade_result(2))
		var peer2_data = GameState.get_player_data(2)
		_rpc_player_vitals.rpc_id(_remote_network_peer_id, 2, int(peer2_data.hp), int(peer2_data.max_hp), int(peer2_data.absorption_hp), bool(peer2_data.is_alive))
		_rpc_sync_player_passives.rpc_id(_remote_network_peer_id, (peer2_data.passives as Dictionary).duplicate(), bool(peer2_data.consumed_totem), (peer2_data.consumed_evos as Dictionary).duplicate())
	var panel: Node = _get_scene_panel("UpgradePanel")
	if panel != null and panel.has_method("hide_network_round"):
		panel.call("hide_network_round")
	is_upgrade_round_active = false
	_upgrade_time_left = 0.0
	_upgrade_finalizing = false
	GameState.set_active_peer_scope(GameState.DEFAULT_PEER_ID)
	_resume_network_chest_panel()
	_settle_network_reward_pause()
	if not GameState.is_game_over and GameState.xp >= GameState.xp_to_next:
		call_deferred("_start_next_upgrade_after_finalize")


func _start_next_upgrade_after_finalize() -> void:
	if not is_host or not is_online or GameState.is_game_over or is_upgrade_round_active:
		return
	GameState.add_xp(0)


@rpc("authority", "call_remote", "reliable")
func _rpc_upgrade_finish(result: Dictionary) -> void:
	if is_host or not is_online:
		return
	var peer_id: int = local_peer_id
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	var local_alive: bool = bool(GameState.get_player_data(peer_id).is_alive)
	if local_alive and str(result.get("action", "pick")) == "pick":
		var option_value: Variant = result.get("option", {})
		if option_value is Dictionary and not (option_value as Dictionary).is_empty():
			GameState.apply_upgrade(option_value as Dictionary, false)
	# 跳过的 +4 回血由 Host 结算并经生命同步 RPC 覆盖到客机，避免客机重复回血。
	var data = GameState.get_player_data(peer_id)
	data.rerolls_left = int(result.get("rerolls_left", data.rerolls_left))
	data.skips_left = int(result.get("skips_left", data.skips_left))
	GameState.set_active_peer_scope(previous_scope)
	is_upgrade_round_active = false
	_upgrade_time_left = 0.0
	var panel: Node = _get_scene_panel("UpgradePanel")
	if panel != null and panel.has_method("hide_network_round"):
		panel.call("hide_network_round")
	_resume_network_chest_panel()
	_settle_network_reward_pause()


# ---------------------------------------------------------------------------
# 阶段 3：宝箱独立奖励（10 秒超时自动全部收下）
# ---------------------------------------------------------------------------

func start_chest_round() -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	if is_upgrade_round_active or not _chest_sessions.is_empty() or _active_chest_session_id > 0:
		return
	var rewards_by_peer: Dictionary = {}
	var claimed_by_peer: Dictionary = {}
	var eligible_count: int = 0
	for peer_id: int in [1, 2]:
		if not GameState.is_player_alive(peer_id) or _death_processed.has(peer_id):
			rewards_by_peer[peer_id] = []
			claimed_by_peer[peer_id] = "dead"
			continue
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(peer_id)
		rewards_by_peer[peer_id] = GameState._roll_chest_rewards().duplicate(true)
		GameState.set_active_peer_scope(previous_scope)
		eligible_count += 1
	if eligible_count == 0:
		return
	var session_id: int = _next_chest_session
	_next_chest_session += 1
	_chest_sessions[session_id] = {"rewards": rewards_by_peer, "claimed": claimed_by_peer, "time_left": CHEST_DURATION + 1.0}
	_active_chest_session_id = session_id
	_close_pause_panel_for_network_reward()
	var host_panel: Node = _get_scene_panel("ChestPanel")
	if not claimed_by_peer.has(1) and host_panel != null and host_panel.has_method("show_network_chest"):
		host_panel.call("show_network_chest", session_id, rewards_by_peer[1], CHEST_DURATION, 1)
	if _has_remote_client() and not claimed_by_peer.has(2):
		_rpc_show_chest.rpc_id(_remote_network_peer_id, session_id, rewards_by_peer[2], CHEST_DURATION)
	# 与联机升级一致：双方冻结世界，直到 Host 收齐（或超时补齐）双方选择。
	get_tree().paused = true


@rpc("authority", "call_remote", "reliable")
func _rpc_show_chest(session_id: int, rewards: Array, duration: float) -> void:
	if is_host or not is_online or is_upgrade_round_active:
		return
	if not GameState.get_player_data(local_peer_id).is_alive:
		return
	_active_chest_session_id = session_id
	_close_pause_panel_for_network_reward()
	var panel: Node = _get_scene_panel("ChestPanel")
	if panel != null and panel.has_method("show_network_chest"):
		panel.call("show_network_chest", session_id, rewards, duration, local_peer_id)
	get_tree().paused = true


func submit_chest_action(session_id: int, action: String) -> void:
	if is_host:
		_host_apply_chest_action(session_id, 1, action)
	elif is_online:
		_rpc_chest_action.rpc_id(1, session_id, action)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_chest_action(session_id: int, action: String) -> void:
	if not is_host or not is_online:
		return
	if multiplayer.get_remote_sender_id() != _remote_network_peer_id:
		return
	if action != "claim" and action != "decline":
		return
	_host_apply_chest_action(session_id, 2, action)


func _host_apply_chest_action(session_id: int, peer_id: int, action: String) -> void:
	if not is_host or not _chest_sessions.has(session_id):
		return
	if action != "claim" and action != "decline" and action != "auto_claim":
		return
	if not GameState.is_player_alive(peer_id):
		return
	var session: Dictionary = _chest_sessions[session_id] as Dictionary
	if (session["claimed"] as Dictionary).has(peer_id):
		return
	(session["claimed"] as Dictionary)[peer_id] = action
	if action == "claim" or action == "auto_claim":
		var rewards: Array = ((session["rewards"] as Dictionary).get(peer_id, []) as Array)
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(peer_id)
		if peer_id == 2:
			_suppress_remote_apply_feedback = true
		for reward: Variant in rewards:
			if reward is Dictionary:
				GameState.apply_upgrade(reward as Dictionary, false)
		_suppress_remote_apply_feedback = false
		GameState.set_active_peer_scope(previous_scope)
	var claimed: Dictionary = session["claimed"] as Dictionary
	if claimed.has(1) and claimed.has(2):
		_finish_chest_session(session_id)


func _finish_chest_session(session_id: int) -> void:
	if not is_host or not _chest_sessions.has(session_id):
		return
	var session: Dictionary = _chest_sessions[session_id] as Dictionary
	var claimed: Dictionary = session["claimed"] as Dictionary
	var automatic_rewards: Array = []
	if str(claimed.get(2, "")) == "auto_claim":
		automatic_rewards = ((session["rewards"] as Dictionary).get(2, []) as Array).duplicate(true)
	_chest_sessions.erase(session_id)
	if _active_chest_session_id == session_id:
		_active_chest_session_id = 0
	var chest_panel: Node = _get_scene_panel("ChestPanel")
	if chest_panel != null and chest_panel.has_method("dismiss_network_session"):
		chest_panel.call("dismiss_network_session", session_id)
	if _has_remote_client():
		_rpc_finish_chest_session.rpc_id(_remote_network_peer_id, session_id, automatic_rewards)
	_settle_network_reward_pause()


func _tick_chest_sessions(delta: float) -> void:
	var expired_ids: Array = []
	for session_id_value: Variant in _chest_sessions.keys():
		var session: Dictionary = _chest_sessions[session_id_value] as Dictionary
		var remaining: float = maxf(0.0, float(session.get("time_left", CHEST_DURATION + 1.0)) - delta)
		session["time_left"] = remaining
		if remaining <= 0.0:
			expired_ids.append(int(session_id_value))
	for session_id: int in expired_ids:
		if not _chest_sessions.has(session_id):
			continue
		var session: Dictionary = _chest_sessions[session_id] as Dictionary
		var claimed: Dictionary = session["claimed"] as Dictionary
		for peer_id: int in [1, 2]:
			if not _chest_sessions.has(session_id):
				break
			if not claimed.has(peer_id):
				_host_apply_chest_action(session_id, peer_id, "auto_claim")
		if _chest_sessions.has(session_id):
			_finish_chest_session(session_id)


func _close_local_chest_session(session_id: int, automatic_rewards: Array = []) -> void:
	if _active_chest_session_id != session_id:
		return
	_active_chest_session_id = 0
	var chest_panel: Node = _get_scene_panel("ChestPanel")
	if chest_panel != null and chest_panel.has_method("finish_remote_session"):
		chest_panel.call("finish_remote_session", session_id, automatic_rewards)
	_settle_network_reward_pause()


@rpc("authority", "call_remote", "reliable")
func _rpc_finish_chest_session(session_id: int, automatic_rewards: Array) -> void:
	if is_host or not is_online:
		return
	_close_local_chest_session(session_id, automatic_rewards)


# ---------------------------------------------------------------------------
# 阶段 3：玩家生命同步、阵亡、观战与最终结算
# ---------------------------------------------------------------------------

func _on_game_state_hp_changed(_current_hp: int, _max_hp: int) -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	var peer_id: int = GameState.get_active_peer_scope()
	var data = GameState.get_player_data(peer_id)
	_rpc_player_vitals.rpc_id(_remote_network_peer_id, peer_id, int(data.hp), int(data.max_hp), int(data.absorption_hp), bool(data.is_alive))


func _on_game_state_trigger_camera_shake(intensity: float) -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	if GameState.get_active_peer_scope() != 2 or is_nan(intensity) or is_inf(intensity):
		return
	_rpc_player_camera_shake.rpc_id(_remote_network_peer_id, 2, clampf(intensity, 0.0, 30.0))


@rpc("authority", "call_remote", "reliable")
func _rpc_player_camera_shake(peer_id: int, intensity: float) -> void:
	if is_host or not is_online or peer_id != local_peer_id:
		return
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	GameState.trigger_camera_shake.emit(clampf(intensity, 0.0, 30.0))
	GameState.set_active_peer_scope(previous_scope)


func _on_game_state_inventory_changed() -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	if GameState.get_active_peer_scope() != 2 or is_upgrade_round_active or _suppress_remote_apply_feedback:
		return
	var data2 = GameState.get_player_data(2)
	_rpc_sync_player_passives.rpc_id(_remote_network_peer_id, (data2.passives as Dictionary).duplicate(), bool(data2.consumed_totem), (data2.consumed_evos as Dictionary).duplicate())


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_player_passives(passives_value: Dictionary, consumed_totem: bool, consumed_evos: Dictionary) -> void:
	if is_host or not is_online:
		return
	var peer_id: int = local_peer_id
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	var data = GameState.get_player_data(peer_id)
	data.passives = passives_value.duplicate()
	data.consumed_totem = consumed_totem
	data.consumed_evos = consumed_evos.duplicate()
	GameState._recalc_passives(peer_id)
	GameState.inventory_changed.emit()
	GameState.stats_changed.emit()
	GameState.set_active_peer_scope(previous_scope)


@rpc("authority", "call_remote", "reliable")
func _rpc_player_vitals(peer_id: int, hp_value: int, max_hp_value: int, absorption_value: int, alive_value: bool) -> void:
	if is_host or not is_online:
		return
	var data = GameState.get_player_data(peer_id)
	data.hp = hp_value
	data.max_hp = max_hp_value
	data.absorption_hp = absorption_value
	data.is_alive = alive_value
	var previous_scope: int = GameState.get_active_peer_scope()
	GameState.set_active_peer_scope(peer_id)
	# 本地 HUD 只响应 local_peer_id 的生命信号；远端玩家的迷你血条则按 owner_peer_id 响应。
	GameState.hp_changed.emit(hp_value, max_hp_value)
	GameState.set_active_peer_scope(previous_scope)


func _mark_peer_dead_in_upgrade(peer_id: int) -> void:
	if not is_upgrade_round_active or not _upgrade_selected.has(peer_id):
		return
	_upgrade_selected[peer_id] = true
	_upgrade_skipped[peer_id] = true
	_upgrade_choices.erase(peer_id)
	if peer_id == 1:
		var upgrade_panel: Node = _get_scene_panel("UpgradePanel")
		if upgrade_panel != null and upgrade_panel.has_method("hide_network_round"):
			upgrade_panel.call("hide_network_round")
	_broadcast_upgrade_status()
	if bool(_upgrade_selected.get(1, false)) and bool(_upgrade_selected.get(2, false)) and not _upgrade_finalizing:
		_host_finalize_upgrade(true)


func _mark_peer_dead_in_chest(peer_id: int) -> void:
	if _chest_sessions.is_empty():
		return
	var completed_ids: Array[int] = []
	for session_id_value: Variant in _chest_sessions.keys():
		var session: Dictionary = _chest_sessions[session_id_value] as Dictionary
		var claimed: Dictionary = session["claimed"] as Dictionary
		if claimed.has(peer_id):
			continue
		claimed[peer_id] = "dead"
		if claimed.has(1) and claimed.has(2):
			completed_ids.append(int(session_id_value))
	for session_id: int in completed_ids:
		_finish_chest_session(session_id)
	if peer_id == 1:
		var chest_panel: Node = _get_scene_panel("ChestPanel")
		if chest_panel != null and chest_panel.has_method("dismiss_current_network_session"):
			chest_panel.call("dismiss_current_network_session")


func handle_player_died(peer_id: int) -> void:
	if not is_host or not is_online or not match_in_progress:
		return
	if _death_processed.has(peer_id):
		return
	_death_processed[peer_id] = true
	var data = GameState.get_player_data(peer_id)
	data.is_alive = false
	var player_node: Node = GameState.get_player_node(peer_id)
	if player_node != null and player_node.has_method("apply_network_death"):
		player_node.call("apply_network_death")
	if _has_remote_client():
		_rpc_player_died.rpc_id(_remote_network_peer_id, peer_id)
	_mark_peer_dead_in_upgrade(peer_id)
	_mark_peer_dead_in_chest(peer_id)
	if peer_id == local_peer_id:
		_show_local_death_panel(peer_id)
	var alive_players: Array = GameState.get_all_alive_players()
	if alive_players.is_empty():
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(GameState.DEFAULT_PEER_ID)
		GameState.finish_game(false)
		GameState.set_active_peer_scope(previous_scope)


@rpc("authority", "call_remote", "reliable")
func _rpc_player_died(peer_id: int) -> void:
	if is_host or not is_online:
		return
	var data = GameState.get_player_data(peer_id)
	data.is_alive = false
	var player_node: Node = GameState.get_player_node(peer_id)
	if player_node != null and player_node.has_method("apply_network_death"):
		player_node.call("apply_network_death")
	if peer_id == local_peer_id:
		var upgrade_panel: Node = _get_scene_panel("UpgradePanel")
		if upgrade_panel != null and upgrade_panel.has_method("hide_network_round"):
			upgrade_panel.call("hide_network_round")
		var chest_panel: Node = _get_scene_panel("ChestPanel")
		if chest_panel != null and chest_panel.has_method("dismiss_current_network_session"):
			chest_panel.call("dismiss_current_network_session")
		_show_local_death_panel(peer_id)


func _show_local_death_panel(peer_id: int) -> void:
	var panel: Node = _get_scene_panel("ResultPanel")
	if panel != null and panel.has_method("show_network_death"):
		panel.call("show_network_death", peer_id)


func start_local_spectating(target_peer_id: int) -> bool:
	var local_peer: int = local_peer_id if is_online else 1
	if not GameState.is_player_alive(target_peer_id) or target_peer_id == local_peer:
		return false
	var local_node: Node = GameState.get_player_node(local_peer)
	var target_node: Node = GameState.get_player_node(target_peer_id)
	if local_node == null or target_node == null or not local_node.has_method("enter_spectate_teammate"):
		return false
	local_node.call("enter_spectate_teammate", target_node)
	_local_spectating = true
	return true


func get_alive_teammate_peer() -> int:
	var local_peer: int = local_peer_id if is_online else 1
	for candidate: int in [1, 2]:
		if candidate != local_peer and GameState.is_player_alive(candidate):
			return candidate
	return 0


func on_host_match_finished(victory: bool) -> void:
	if not is_host or not is_online:
		return
	if _has_remote_client():
		_send_team_stats_snapshot(true)
		_rpc_network_match_finished.rpc_id(_remote_network_peer_id, victory)


@rpc("authority", "call_remote", "reliable")
func _rpc_network_match_finished(victory: bool) -> void:
	if is_host or not is_online:
		return
	if not GameState.is_game_over:
		GameState.finish_game(victory)


# ---------------------------------------------------------------------------
# 阶段 3：Efe 长矛客户端双击请求 Host 权威冲锋
# ---------------------------------------------------------------------------

func request_spear_dash(dir: Vector2) -> void:
	if not is_online or is_host or is_connecting:
		return
	if GameState.is_game_over or not GameState.get_player_data(local_peer_id).is_alive:
		return
	_rpc_client_spear_dash.rpc_id(1, dir.normalized())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_spear_dash(dir: Vector2) -> void:
	if not is_host or not is_online or not match_in_progress:
		return
	if multiplayer.get_remote_sender_id() != _remote_network_peer_id:
		return
	if is_nan(dir.x) or is_inf(dir.x) or is_nan(dir.y) or is_inf(dir.y) or dir.length_squared() < 0.0001:
		return
	var dash_dir: Vector2 = dir.normalized()
	var player_node: Node = GameState.get_player_node(2)
	if player_node == null:
		return
	var mount: Node = player_node.get_node_or_null("WeaponMount")
	if mount == null:
		return
	var nodes_value: Variant = mount.get("_weapon_nodes")
	if not (nodes_value is Dictionary):
		return
	var weapon: Variant = (nodes_value as Dictionary).get("spear", null)
	if weapon != null and is_instance_valid(weapon) and weapon.has_method("trigger_spear_dash"):
		weapon.call("trigger_spear_dash", dash_dir)


func request_spear_steer(dir: Vector2) -> void:
	if not is_online or is_host or is_connecting:
		return
	if GameState.is_game_over or not GameState.get_player_data(local_peer_id).is_alive:
		return
	if is_nan(dir.x) or is_inf(dir.x) or is_nan(dir.y) or is_inf(dir.y) or dir.length_squared() < 0.0001:
		return
	_rpc_client_spear_steer.rpc_id(1, dir.normalized())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_spear_steer(dir: Vector2) -> void:
	if not is_host or not is_online or not match_in_progress:
		return
	if multiplayer.get_remote_sender_id() != _remote_network_peer_id:
		return
	if is_nan(dir.x) or is_inf(dir.x) or is_nan(dir.y) or is_inf(dir.y) or dir.length_squared() < 0.0001:
		return
	var player_node: Node = GameState.get_player_node(2)
	if player_node == null:
		return
	var mount: Node = player_node.get_node_or_null("WeaponMount")
	if mount == null:
		return
	var nodes_value: Variant = mount.get("_weapon_nodes")
	if not (nodes_value is Dictionary):
		return
	var weapon: Variant = (nodes_value as Dictionary).get("spear", null)
	if weapon != null and is_instance_valid(weapon) and weapon.has_method("steer_remote_dash"):
		weapon.call("steer_remote_dash", dir.normalized())


func notify_spear_dash_started(owner: int, dir: Vector2, speed_value: float, duration_value: float, cooldown_value: float = 0.0) -> void:
	if not is_host or not is_online or not _has_remote_client() or owner != 2:
		return
	_rpc_spear_dash_started.rpc_id(_remote_network_peer_id, dir, speed_value, duration_value, cooldown_value)


@rpc("authority", "call_remote", "reliable")
func _rpc_spear_dash_started(dir: Vector2, speed_value: float, duration_value: float, cooldown_value: float) -> void:
	if is_host or not is_online:
		return
	var local_node: Node = GameState.get_player_node(local_peer_id)
	if local_node != null and local_node.has_method("start_client_spear_dash_feedback"):
		local_node.call("start_client_spear_dash_feedback", dir, speed_value, duration_value, cooldown_value)


# ---------------------------------------------------------------------------
# 阶段 4：五大精英与凋灵 Boss 事件同步、断线托管
# ---------------------------------------------------------------------------

func _spawn_network_wave(pos: Vector2, radius: float, fill_color: Color, edge_color: Color, z_value: int = 25) -> void:
	var effects: Node = get_tree().get_first_node_in_group("effects_container")
	if effects == null:
		effects = get_tree().current_scene
	if effects == null:
		return
	var wave := Node2D.new()
	wave.set_script(EXPLOSION_WAVE_SCRIPT)
	wave.global_position = pos
	wave.z_index = z_value
	effects.add_child(wave)
	wave.call("setup", radius, fill_color, edge_color)


func notify_creeper_explosion(net_id: int, pos: Vector2, radius: float, charged: bool) -> void:
	if not _has_remote_client():
		return
	_rpc_creeper_explosion.rpc_id(_remote_network_peer_id, net_id, pos, radius, charged)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_creeper_explosion(net_id: int, pos: Vector2, radius: float, charged: bool) -> void:
	if is_host or not is_online:
		return
	var mirror: Node = _enemy_mirrors.get(net_id, null) as Node
	if net_id > 0:
		_removed_enemy_until[net_id] = Time.get_ticks_msec() + 500
	if mirror != null and is_instance_valid(mirror):
		_enemy_mirrors.erase(net_id)
		mirror.queue_free()
	if charged:
		_spawn_network_wave(pos, radius, Color(0.32, 0.86, 1.0), Color(0.75, 0.98, 1.0), 25)
	else:
		_spawn_network_wave(pos, radius, Color(1.0, 0.72, 0.25), Color(1.0, 0.35, 0.1), 25)
	AudioManager.play("explode", -1.0 if charged else -2.0, 0.88 if charged else 1.0, 0.08)
	GameState.trigger_camera_shake.emit(11.5 if charged else 8.5)


func notify_witch_potion(from_pos: Vector2, to_pos: Vector2, radius: float, duration: float, fly_time: float) -> void:
	if not _has_remote_client():
		return
	_rpc_witch_potion.rpc_id(_remote_network_peer_id, from_pos, to_pos, radius, duration, fly_time)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_witch_potion(from_pos: Vector2, to_pos: Vector2, radius: float, duration: float, fly_time: float) -> void:
	if is_host or not is_online:
		return
	var container: Node = get_tree().get_first_node_in_group("projectiles_container")
	if container == null:
		container = get_tree().current_scene
	if container == null:
		return
	var pot: Node2D = WITCH_POTION_SCENE.instantiate() as Node2D
	if pot == null:
		return
	pot.set("visual_only", true)
	container.add_child(pot)
	pot.call("setup", from_pos, to_pos, 0, radius, duration)
	pot.set("fly_time", fly_time)


func notify_enemy_teleport(net_id: int, old_pos: Vector2, new_pos: Vector2) -> void:
	if not _has_remote_client() or net_id <= 0:
		return
	_rpc_enemy_teleport.rpc_id(_remote_network_peer_id, net_id, old_pos, new_pos)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_enemy_teleport(net_id: int, old_pos: Vector2, new_pos: Vector2) -> void:
	if is_host or not is_online:
		return
	var mirror: Node = _enemy_mirrors.get(net_id, null) as Node
	if mirror != null and is_instance_valid(mirror) and mirror.has_method("snap_to_position"):
		mirror.call("snap_to_position", new_pos)
	_spawn_network_wave(old_pos, 20.0, Color(0.72, 0.25, 1.0), Color(0.95, 0.55, 1.0), 24)
	_spawn_network_wave(new_pos, 22.0, Color(0.82, 0.35, 1.0), Color(1.0, 0.65, 1.0), 24)
	AudioManager.play("enderman_teleport", -6.0, 1.0, 0.1)


func _on_game_state_poison_changed(remaining: float) -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	var peer_id: int = GameState.get_active_peer_scope()
	var data = GameState.get_player_data(peer_id)
	var dps: int = int(data.poison_dps)
	var now_ms: int = Time.get_ticks_msec()
	var last_time: int = int(_poison_sync_time.get(peer_id, 0))
	var last_value: float = float(_poison_sync_value.get(peer_id, -1.0))
	var last_dps: int = int(_poison_sync_dps.get(peer_id, -1))
	var should_send: bool = remaining <= 0.0 or last_dps != dps or absf(remaining - last_value) >= 0.08 or now_ms - last_time >= 120
	if not should_send:
		return
	_poison_sync_time[peer_id] = now_ms
	_poison_sync_value[peer_id] = remaining
	_poison_sync_dps[peer_id] = dps
	_rpc_player_poison.rpc_id(_remote_network_peer_id, peer_id, remaining, dps)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_player_poison(peer_id: int, remaining: float, dps: int) -> void:
	if is_host or not is_online:
		return
	var data = GameState.get_player_data(peer_id)
	data.poison_timer = maxf(0.0, remaining)
	data.poison_tick_timer = 0.0
	data.poison_dps = maxi(1, dps)
	if peer_id == local_peer_id:
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(peer_id)
		GameState.poison_changed.emit(data.poison_timer)
		GameState.set_active_peer_scope(previous_scope)


func _on_game_state_boss_hp_changed(current_hp: int, max_hp: int) -> void:
	if not is_host or not is_online or not match_in_progress or not _has_remote_client():
		return
	_rpc_boss_hp.rpc_id(_remote_network_peer_id, current_hp, max_hp)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_boss_spawn(net_id: int, max_hp: int, hp_value: int) -> void:
	if is_host or not is_online:
		return
	GameState.boss_active = true
	var mirror: Node = _enemy_mirrors.get(net_id, null) as Node
	GameState.boss_spawned.emit(mirror)
	GameState.boss_hp_changed.emit(hp_value, max_hp)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_boss_hp(current_hp: int, max_hp: int) -> void:
	if is_host or not is_online:
		return
	if current_hp <= 0:
		GameState.boss_active = false
	GameState.boss_hp_changed.emit(current_hp, max_hp)


func notify_boss_barrage(origin: Vector2, base_dir: Vector2, enraged: bool) -> void:
	if not _has_remote_client():
		return
	_rpc_boss_barrage.rpc_id(_remote_network_peer_id, origin, base_dir, enraged)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_boss_barrage(origin: Vector2, aim_dir: Vector2, enraged: bool) -> void:
	if is_host or not is_online:
		return
	var container: Node = get_tree().get_first_node_in_group("projectiles_container")
	if container == null:
		container = get_tree().current_scene
	if container == null:
		return
	var base_dir: Vector2 = aim_dir if aim_dir.length_squared() > 0.001 else Vector2.RIGHT
	var offsets_deg: Array = [-32.0, -16.0, 0.0, 16.0, 32.0] if enraged else [-18.0, 0.0, 18.0]
	var spd: float = 132.0 if enraged else 115.0
	for deg_value: Variant in offsets_deg:
		var shoot_dir: Vector2 = base_dir.rotated(deg_to_rad(float(deg_value)))
		var skull: Area2D = WITHER_SKULL_SCENE.instantiate() as Area2D
		if skull == null:
			continue
		skull.set("visual_only", true)
		skull.global_position = origin + shoot_dir * 14.0
		container.add_child(skull)
		skull.call("setup", shoot_dir, 0, spd)
	AudioManager.play("wither_shoot", -6.0, 1.0, 0.06)


func notify_boss_warning_blasts(points: Array, radius: float, delay: float, color: Color) -> void:
	if not _has_remote_client() or points.is_empty():
		return
	_rpc_boss_warning_blasts.rpc_id(_remote_network_peer_id, points, radius, delay, color)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_boss_warning_blasts(points: Array, radius: float, delay: float, color: Color) -> void:
	if is_host or not is_online:
		return
	var effects: Node = get_tree().get_first_node_in_group("effects_container")
	if effects == null:
		effects = get_tree().current_scene
	if effects == null:
		return
	for point_value: Variant in points:
		if not (point_value is Vector2):
			continue
		var pos: Vector2 = point_value as Vector2
		var blast := Node2D.new()
		blast.set_script(WARNING_BLAST_SCRIPT)
		blast.set("visual_only", true)
		effects.add_child(blast)
		blast.global_position = pos
		blast.z_index = -1
		blast.call("setup", radius, delay, 0, color)


func notify_boss_defeated(net_id: int, pos: Vector2, max_hp: int) -> void:
	if not _has_remote_client():
		return
	_rpc_boss_defeated.rpc_id(_remote_network_peer_id, net_id, pos, max_hp)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_boss_defeated(net_id: int, pos: Vector2, max_hp: int) -> void:
	if is_host or not is_online or GameState.is_game_over:
		return
	GameState.begin_boss_victory_transition()
	GameState.boss_active = false
	GameState.boss_hp_changed.emit(0, max_hp)
	var mirror: Node = _enemy_mirrors.get(net_id, null) as Node
	if net_id > 0:
		_removed_enemy_until[net_id] = Time.get_ticks_msec() + 500
	if mirror != null and is_instance_valid(mirror):
		_enemy_mirrors.erase(net_id)
		if mirror.has_method("play_boss_death"):
			mirror.call("play_boss_death")
		else:
			mirror.queue_free()
	_spawn_network_wave(pos, 105.0, Color(0.75, 0.28, 1.0), Color(1.0, 0.72, 1.0), 26)
	AudioManager.play("wither_death", -4.0, 1.0, 0.03)
	GameState.trigger_camera_shake.emit(10.0)


func _host_handle_client_left_match() -> void:
	var data2 = GameState.get_player_data(2)
	data2.is_alive = false
	var player_node: Node = GameState.get_player_node(2)
	if player_node != null and is_instance_valid(player_node):
		if player_node.has_method("apply_network_death"):
			player_node.call("apply_network_death")
		player_node.remove_from_group("player")
		player_node.queue_free()
	if GameState.get_active_peer_scope() == 2:
		GameState.set_active_peer_scope(1)
	if is_upgrade_round_active:
		_upgrade_selected[2] = true
		_upgrade_skipped[2] = true
		_upgrade_choices.erase(2)
		if not _upgrade_finalizing:
			_broadcast_upgrade_status()
			if bool(_upgrade_selected.get(1, false)):
				_host_finalize_upgrade(true)
	if not _chest_sessions.is_empty():
		var completed_ids: Array[int] = []
		for session_id_value: Variant in _chest_sessions.keys():
			var session: Dictionary = _chest_sessions[session_id_value] as Dictionary
			var claimed: Dictionary = session["claimed"] as Dictionary
			if not claimed.has(2):
				claimed[2] = "disconnected"
			if claimed.has(1):
				completed_ids.append(int(session_id_value))
		for session_id: int in completed_ids:
			_finish_chest_session(session_id)
	var host_player: Node2D = GameState.get_player_node(1)
	if host_player != null:
		GameState.spawn_floating_text.emit(host_player.global_position + Vector2(0, -26), "队友已离线，可继续单人完成对局", Color(1.0, 0.84, 0.42))
	var hud: Node = _get_scene_panel("HUD")
	if hud != null and hud.has_method("show_network_notice"):
		hud.call("show_network_notice", "队友已离线，可继续单人完成对局")
	status_changed.emit("队友已离线，你将继续单人完成对局")
	if not GameState.is_game_over and GameState.get_all_alive_players().is_empty():
		GameState.set_active_peer_scope(1)
		GameState.finish_game(false)


# ---------------------------------------------------------------------------
# PacketPeerUDP 局域网发现：房主每 1 秒广播，客机监听 24566 并维护房间列表
# ---------------------------------------------------------------------------

func start_lan_discovery() -> void:
	if is_online or is_connecting:
		return
	if _discovery_listener != null:
		is_scanning = true
		return
	var listener := PacketPeerUDP.new()
	var err: int = listener.bind(DISCOVERY_PORT, "0.0.0.0")
	if err != OK:
		_set_error("无法监听局域网发现端口 %d：%s" % [DISCOVERY_PORT, error_string(err)])
		return
	listener.set_broadcast_enabled(true)
	_discovery_listener = listener
	is_scanning = true
	_prune_timer = 0.0


func stop_lan_discovery() -> void:
	if _discovery_listener != null:
		_discovery_listener.close()
		_discovery_listener = null
	if is_scanning or not lan_rooms.is_empty():
		lan_rooms.clear()
		room_list_updated.emit()
	is_scanning = false


func refresh_lan_discovery() -> void:
	lan_rooms.clear()
	room_list_updated.emit()
	if not is_online and not is_connecting:
		start_lan_discovery()


func get_sorted_lan_rooms() -> Array[Dictionary]:
	var rooms: Array[Dictionary] = []
	for room_value: Variant in lan_rooms.values():
		if room_value is Dictionary:
			rooms.append((room_value as Dictionary).duplicate(true))
	rooms.sort_custom(Callable(self, "_sort_room_by_name"))
	return rooms


func _sort_room_by_name(a: Dictionary, b: Dictionary) -> bool:
	return str(a.get("room_name", "")) < str(b.get("room_name", ""))


func _start_advertisement() -> void:
	_stop_advertisement()
	var sender := PacketPeerUDP.new()
	var err: int = sender.bind(0, "0.0.0.0")
	if err != OK:
		return
	sender.set_broadcast_enabled(true)
	_discovery_sender = sender
	_advertisement_active = true
	_broadcast_timer = DISCOVERY_INTERVAL


func _stop_advertisement() -> void:
	_advertisement_active = false
	if _discovery_sender != null:
		_discovery_sender.close()
		_discovery_sender = null


func _send_room_advertisement() -> void:
	if _discovery_sender == null or not _advertisement_active:
		return
	var payload: Dictionary = {
		"protocol": DISCOVERY_PROTOCOL,
		"room_id": _advertisement_id,
		"room_name": room_name,
		"mode": match_mode,
		"players": lobby_players.size(),
		"max_players": MAX_PLAYERS,
		"port": _host_port,
	}
	var packet: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	for target_ip: String in ["255.255.255.255", "127.0.0.1"]:
		if _discovery_sender.set_dest_address(target_ip, DISCOVERY_PORT) == OK:
			_discovery_sender.put_packet(packet)


func _ingest_room_packet(packet: PackedByteArray, source_ip: String) -> bool:
	var parsed: Variant = JSON.parse_string(packet.get_string_from_utf8())
	if not (parsed is Dictionary):
		return false
	var info: Dictionary = parsed as Dictionary
	if _safe_int(info.get("protocol", 0), 0) != DISCOVERY_PROTOCOL:
		return false
	var port: int = _safe_int(info.get("port", DEFAULT_PORT), DEFAULT_PORT)
	if port < 1024 or port > 65535:
		return false
	var room_id_value: Variant = info.get("room_id", "")
	var room_id: String = (room_id_value as String).left(64) if room_id_value is String else ""
	var key: String = room_id if room_id != "" else "%s:%d" % [source_ip, port]
	var now_ms: int = Time.get_ticks_msec()
	var room_name_value: Variant = info.get("room_name", "局域网房间")
	var room_name: String = (room_name_value as String).left(48) if room_name_value is String else "局域网房间"
	var mode_value: Variant = info.get("mode", "normal")
	var record: Dictionary = {
		"room_id": room_id,
		"room_name": room_name,
		"mode": "fast" if mode_value is String and mode_value == "fast" else "normal",
		"players": clampi(_safe_int(info.get("players", 1), 1), 0, MAX_PLAYERS),
		"max_players": clampi(_safe_int(info.get("max_players", MAX_PLAYERS), MAX_PLAYERS), 1, MAX_PLAYERS),
		"address": source_ip,
		"port": port,
		"last_seen": now_ms,
	}
	var changed: bool = false
	if not lan_rooms.has(key):
		lan_rooms[key] = record
		changed = true
	else:
		var old: Dictionary = lan_rooms[key]
		var old_addr: String = str(old.get("address", ""))
		if old_addr == "127.0.0.1" and source_ip != "127.0.0.1":
			record["address"] = source_ip
			lan_rooms[key] = record
			changed = true
		else:
			if old_addr != "127.0.0.1" and source_ip == "127.0.0.1":
				record["address"] = old_addr
			for field: String in ["room_name", "mode", "players", "max_players", "address", "port"]:
				if old.get(field) != record.get(field):
					changed = true
					break
			old["last_seen"] = now_ms
			if changed:
				old["room_name"] = record["room_name"]
				old["mode"] = record["mode"]
				old["players"] = record["players"]
				old["max_players"] = record["max_players"]
				old["address"] = record["address"]
				old["port"] = record["port"]
	return changed


func _prune_expired_rooms() -> bool:
	var now_ms: int = Time.get_ticks_msec()
	var expired: Array[String] = []
	for key_value: Variant in lan_rooms.keys():
		var room: Dictionary = lan_rooms[key_value]
		if now_ms - int(room.get("last_seen", 0)) > ROOM_TIMEOUT_MSEC:
			expired.append(str(key_value))
	for key: String in expired:
		lan_rooms.erase(key)
	return not expired.is_empty()
