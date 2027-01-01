extends CanvasLayer
## 局域网双人联机大厅：创建/发现房间、IP 直连、双人角色与准备状态、房主开始双排

signal lobby_closed()

const CHAR_ORDER: Array[String] = ["steve", "alex", "ari", "efe"]

@onready var main_panel: PanelContainer = $Root/Center/Panel
@onready var status_label: Label = $Root/Center/Panel/VBox/Header/StatusLabel
@onready var close_btn: Button = $Root/Center/Panel/VBox/Header/CloseButton
@onready var standard_mode_btn: Button = $Root/Center/Panel/VBox/ModeRow/StandardModeBtn
@onready var fast_mode_btn: Button = $Root/Center/Panel/VBox/ModeRow/FastModeBtn
@onready var mode_hint_label: Label = $Root/Center/Panel/VBox/ModeRow/ModeHintLabel
@onready var home_panel: PanelContainer = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel
@onready var create_host_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel/HomeVBox/CreateHostButton
@onready var refresh_rooms_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel/HomeVBox/LanTitleRow/RefreshRoomsButton
@onready var room_list: ItemList = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel/HomeVBox/RoomList
@onready var join_selected_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel/HomeVBox/JoinSelectedButton
@onready var ip_line_edit: LineEdit = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel/HomeVBox/DirectRow/IpLineEdit
@onready var direct_join_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/HomePanel/HomeVBox/DirectRow/DirectJoinButton
@onready var room_panel: PanelContainer = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel
@onready var room_title_label: Label = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/RoomTitleLabel
@onready var room_info_label: Label = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/RoomInfoLabel
@onready var players_label: Label = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/PlayersLabel
@onready var room_hint_label: Label = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/RoomHintLabel
@onready var ready_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/RoomButtons/ReadyButton
@onready var start_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/RoomButtons/StartButton
@onready var leave_room_btn: Button = $Root/Center/Panel/VBox/Body/LeftColumn/RoomPanel/RoomVBox/RoomButtons/LeaveRoomButton
@onready var right_column: PanelContainer = $Root/Center/Panel/VBox/Body/RightColumn
@onready var char_title_label: Label = $Root/Center/Panel/VBox/Body/RightColumn/RightVBox/CharTitleLabel
@onready var char_hint_label: Label = $Root/Center/Panel/VBox/Body/RightColumn/RightVBox/CharHintLabel
@onready var char_grid: GridContainer = $Root/Center/Panel/VBox/Body/RightColumn/RightVBox/CharGrid
@onready var selected_char_label: Label = $Root/Center/Panel/VBox/Body/RightColumn/RightVBox/SelectedCharLabel

var _char_buttons: Dictionary = {}
var _room_entries: Array[Dictionary] = []
var _selected_room_id: String = ""
var _status_message: String = ""


func _ready() -> void:
	visible = false
	_style_panel()
	_connect_buttons()
	_build_character_buttons()
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.room_list_updated.connect(_on_room_list_updated)
	NetworkManager.status_changed.connect(_on_network_status_changed)
	NetworkManager.connection_state_changed.connect(_on_connection_state_changed)
	NetworkManager.session_ended.connect(_on_session_ended)
	GameState.unlocks_changed.connect(_on_unlocks_changed)
	_refresh_all()


func _style_panel() -> void:
	main_panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.07, 0.085, 0.11, 0.98), Color(0.38, 0.86, 0.55)))
	home_panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.10, 0.12, 0.15, 0.95), Color(0.32, 0.56, 0.42)))
	room_panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.10, 0.12, 0.15, 0.95), Color(0.36, 0.64, 0.92)))
	right_column.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.10, 0.11, 0.14, 0.95), Color(0.58, 0.52, 0.28)))
	var buttons: Array[Button] = [
		close_btn, standard_mode_btn, fast_mode_btn, create_host_btn, refresh_rooms_btn,
		join_selected_btn, direct_join_btn, ready_btn, start_btn, leave_room_btn
	]
	for btn: Button in buttons:
		McUiHelper.style_button(btn)


func _connect_buttons() -> void:
	close_btn.pressed.connect(_on_close_pressed)
	standard_mode_btn.pressed.connect(_on_standard_mode_pressed)
	fast_mode_btn.pressed.connect(_on_fast_mode_pressed)
	create_host_btn.pressed.connect(_on_create_host_pressed)
	refresh_rooms_btn.pressed.connect(_on_refresh_rooms_pressed)
	join_selected_btn.pressed.connect(_on_join_selected_pressed)
	direct_join_btn.pressed.connect(_on_direct_join_pressed)
	ip_line_edit.text_submitted.connect(_on_ip_submitted)
	room_list.item_selected.connect(_on_room_selected)
	room_list.item_activated.connect(_on_room_activated)
	ready_btn.pressed.connect(_on_ready_pressed)
	start_btn.pressed.connect(_on_start_pressed)
	leave_room_btn.pressed.connect(_on_leave_room_pressed)


func _build_character_buttons() -> void:
	for child in char_grid.get_children():
		char_grid.remove_child(child)
		child.queue_free()
	_char_buttons.clear()
	for cid: String in CHAR_ORDER:
		var cdef: Dictionary = GameState.get_character_def(cid)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(280, 88)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 14)
		btn.add_theme_constant_override("icon_max_width", 46)
		var atlas := AtlasTexture.new()
		atlas.atlas = load(str(cdef.get("sheet", ""))) as Texture2D
		atlas.region = Rect2(0.0, 0.0, 24.0, 24.0)
		btn.icon = atlas
		McUiHelper.style_button(btn)
		btn.pressed.connect(_on_character_button_pressed.bind(cid))
		char_grid.add_child(btn)
		_char_buttons[cid] = btn


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		_on_close_pressed()
		get_viewport().set_input_as_handled()


func open_lobby() -> void:
	visible = true
	_status_message = ""
	if not NetworkManager.is_online and not NetworkManager.is_connecting:
		NetworkManager.start_lan_discovery()
	_refresh_all()
	if NetworkManager.is_online and not NetworkManager.is_connecting:
		if NetworkManager.is_host:
			ready_btn.grab_focus()
		elif NetworkManager.can_host_start():
			start_btn.grab_focus()
		else:
			ready_btn.grab_focus()
	elif NetworkManager.is_connecting:
		leave_room_btn.grab_focus()
	else:
		create_host_btn.grab_focus()


func close_lobby() -> void:
	if NetworkManager.is_online or NetworkManager.is_connecting or NetworkManager.is_scanning:
		NetworkManager.leave_session()
	visible = false
	_status_message = ""
	lobby_closed.emit()


func _on_close_pressed() -> void:
	close_lobby()


func _on_create_host_pressed() -> void:
	if NetworkManager.create_host(NetworkManager.DEFAULT_PORT, 1):
		_refresh_all()
	else:
		_refresh_all()


func _on_refresh_rooms_pressed() -> void:
	_selected_room_id = ""
	_status_message = "正在刷新局域网房间列表..."
	NetworkManager.refresh_lan_discovery()
	_refresh_all()


func _on_room_selected(index: int) -> void:
	if index < 0 or index >= _room_entries.size():
		_selected_room_id = ""
		join_selected_btn.disabled = true
		return
	var entry: Dictionary = _room_entries[index]
	_selected_room_id = str(entry.get("room_id", ""))
	join_selected_btn.disabled = false
	var address: String = str(entry.get("address", ""))
	var port: int = int(entry.get("port", NetworkManager.DEFAULT_PORT))
	ip_line_edit.text = "%s:%d" % [address, port]


func _on_room_activated(index: int) -> void:
	_on_room_selected(index)
	_on_join_selected_pressed()


func _on_join_selected_pressed() -> void:
	var entry: Dictionary = {}
	for candidate: Dictionary in _room_entries:
		if str(candidate.get("room_id", "")) == _selected_room_id:
			entry = candidate
			break
	if entry.is_empty():
		_status_message = "请先在局域网房间列表中选择一个房间"
		_refresh_status()
		return
	if NetworkManager.join_host(str(entry.get("address", "")), int(entry.get("port", NetworkManager.DEFAULT_PORT))):
		_refresh_all()


func _on_direct_join_pressed() -> void:
	_try_direct_join(ip_line_edit.text)


func _on_ip_submitted(new_text: String) -> void:
	_try_direct_join(new_text)


func _try_direct_join(raw_text: String) -> void:
	var text: String = raw_text.strip_edges()
	if text == "":
		_status_message = "请输入房主 IP，例如 127.0.0.1"
		_refresh_status()
		return
	var address: String = text
	var port: int = NetworkManager.DEFAULT_PORT
	var colon_idx: int = text.rfind(":")
	if colon_idx > 0 and colon_idx < text.length() - 1:
		var port_text: String = text.substr(colon_idx + 1)
		if port_text.is_valid_int():
			address = text.substr(0, colon_idx)
			port = int(port_text)
	if NetworkManager.join_host(address, port):
		_refresh_all()


func _on_ready_pressed() -> void:
	if not NetworkManager.is_online or NetworkManager.is_connecting:
		return
	var localized: bool = false
	if NetworkManager.lobby_players.has(NetworkManager.local_peer_id):
		localized = bool((NetworkManager.lobby_players[NetworkManager.local_peer_id] as Dictionary).get("ready", false))
	NetworkManager.set_local_ready(not localized)
	_refresh_all()


func _on_start_pressed() -> void:
	if NetworkManager.start_match():
		return
	_status_message = "需要 P1 与 P2 都已准备才能开始双排"
	_refresh_all()


func _on_leave_room_pressed() -> void:
	_selected_room_id = ""
	NetworkManager.leave_session()
	_status_message = "已退出房间"
	NetworkManager.start_lan_discovery()
	_refresh_all()


func _on_standard_mode_pressed() -> void:
	NetworkManager.set_match_mode("normal")
	_refresh_all()


func _on_fast_mode_pressed() -> void:
	if not NetworkManager.set_match_mode("fast"):
		_status_message = "快速模式需先通关标准模式解锁" if not GameState.is_mode_unlocked("fast") else "当前无法切换房间模式"
	_refresh_all()


func _on_character_button_pressed(character_id: String) -> void:
	if not NetworkManager.is_online or NetworkManager.is_connecting:
		return
	if not NetworkManager.set_local_character(character_id):
		_status_message = "当前无法更换角色：请先取消准备，或等待房主同步状态"
		_refresh_status()
		return
	_refresh_all()


func _on_lobby_updated() -> void:
	_refresh_all()


func _on_room_list_updated() -> void:
	_refresh_room_list()
	_refresh_status()


func _on_network_status_changed(message: String) -> void:
	_status_message = message
	_refresh_status()


func _on_connection_state_changed() -> void:
	_refresh_all()


func _on_session_ended(reason: String) -> void:
	_status_message = reason
	_refresh_all()


func _on_unlocks_changed() -> void:
	_refresh_characters()


func _refresh_all() -> void:
	_refresh_mode_ui()
	_refresh_room_list()
	_refresh_main_view()
	_refresh_characters()
	_refresh_status()


func _refresh_status() -> void:
	if _status_message != "":
		status_label.text = _status_message
		return
	if NetworkManager.is_connecting:
		status_label.text = "正在连接房主..."
	elif NetworkManager.is_online:
		status_label.text = "已在房间中" if not NetworkManager.match_in_progress else "对局进行中"
	elif NetworkManager.is_scanning:
		status_label.text = "正在搜索局域网房间..."
	else:
		status_label.text = "等待创建或加入房间"


func _refresh_mode_ui() -> void:
	var can_edit_mode: bool = not NetworkManager.is_online or NetworkManager.is_host
	if NetworkManager.is_connecting:
		can_edit_mode = false
	var fast_unlocked: bool = GameState.is_mode_unlocked("fast")
	var is_fast: bool = NetworkManager.match_mode == "fast"
	standard_mode_btn.disabled = not can_edit_mode
	fast_mode_btn.disabled = not can_edit_mode or not fast_unlocked
	standard_mode_btn.text = "标准模式（当前）" if not is_fast else "标准模式（20分钟）"
	fast_mode_btn.text = "快速模式（当前）" if is_fast else ("快速模式（10分钟）" if fast_unlocked else "快速模式（通关标准解锁）")
	standard_mode_btn.modulate = Color(1.0, 0.95, 0.58) if not is_fast else Color.WHITE
	fast_mode_btn.modulate = Color(0.55, 0.96, 1.0) if is_fast else (Color.WHITE if fast_unlocked else Color(0.68, 0.70, 0.75, 0.88))
	if not can_edit_mode:
		mode_hint_label.text = "模式由房主决定，客机不可修改"
	elif not fast_unlocked:
		mode_hint_label.text = "快速模式需先通关标准模式解锁；当前只能选择标准模式"
	else:
		mode_hint_label.text = "仅 2 人双排；创建房间前可先选定模式"
	if NetworkManager.is_online and not NetworkManager.is_host:
		mode_hint_label.text = "当前由房主选择联机模式"


func _refresh_room_list() -> void:
	_room_entries = NetworkManager.get_sorted_lan_rooms()
	room_list.clear()
	var select_index: int = -1
	for i in range(_room_entries.size()):
		var entry: Dictionary = _room_entries[i]
		var mode_text: String = "快速" if str(entry.get("mode", "normal")) == "fast" else "标准"
		var room_id: String = str(entry.get("room_id", ""))
		var line: String = "%s  |  %s  |  %d/%d 人  |  %s:%d" % [
			str(entry.get("room_name", "局域网房间")),
			mode_text,
			int(entry.get("players", 1)),
			int(entry.get("max_players", 2)),
			str(entry.get("address", "")),
			int(entry.get("port", NetworkManager.DEFAULT_PORT)),
		]
		room_list.add_item(line)
		if room_id != "" and room_id == _selected_room_id:
			select_index = i
	if select_index >= 0:
		room_list.select(select_index)
		join_selected_btn.disabled = false
	else:
		join_selected_btn.disabled = true
		if room_list.item_count == 0:
			_selected_room_id = ""


func _refresh_main_view() -> void:
	var in_connecting: bool = NetworkManager.is_connecting
	var in_room: bool = NetworkManager.is_online and not in_connecting
	home_panel.visible = not in_connecting and not in_room
	room_panel.visible = in_connecting or in_room
	if in_connecting:
		_show_connecting_view()
		return
	if not in_room:
		return
	var mode_text: String = "快速模式（10分钟）" if NetworkManager.match_mode == "fast" else "标准模式（20分钟）"
	var role_text: String = "房主" if NetworkManager.is_host else "客机"
	room_title_label.text = "联机房间"
	room_info_label.text = "房间：%s\n模式：%s  |  你的身份：%s（P%d）" % [
		NetworkManager.room_name, mode_text, role_text, NetworkManager.local_peer_id
	]
	players_label.text = _build_players_text()
	var local_entry: Dictionary = {}
	if NetworkManager.lobby_players.has(NetworkManager.local_peer_id):
		local_entry = NetworkManager.lobby_players[NetworkManager.local_peer_id] as Dictionary
	var local_ready: bool = bool(local_entry.get("ready", false))
	ready_btn.visible = true
	ready_btn.disabled = local_entry.is_empty() or NetworkManager.match_in_progress
	ready_btn.text = "取消准备" if local_ready else "准备"
	start_btn.visible = NetworkManager.is_host
	start_btn.disabled = not NetworkManager.can_host_start()
	leave_room_btn.text = "退出房间"
	room_hint_label.text = _build_room_hint(local_entry)


func _show_connecting_view() -> void:
	room_title_label.text = "正在连接房主..."
	room_info_label.text = "目标端口：%d\n连接建立后由房主同步房间、角色与准备状态。" % NetworkManager.DEFAULT_PORT
	players_label.text = "P1（房主）：等待同步\nP2（客机，你）：连接中..."
	room_hint_label.text = "请确认房主已创建房间，并检查 Windows 防火墙是否放行 UDP 24565。"
	ready_btn.visible = false
	start_btn.visible = false
	leave_room_btn.text = "取消连接"


func _build_players_text() -> String:
	var lines: Array[String] = []
	for peer_id: int in [1, 2]:
		var role_text: String = "房主" if peer_id == 1 else "客机"
		if not NetworkManager.lobby_players.has(peer_id):
			lines.append("P%d（%s）：等待加入..." % [peer_id, role_text])
			continue
		var entry: Dictionary = NetworkManager.lobby_players[peer_id] as Dictionary
		var character_id: String = str(entry.get("character_id", "steve"))
		var character_name: String = str((GameState.CHARACTER_DEFS.get(character_id, {}) as Dictionary).get("name", character_id))
		var local_mark: String = "（你）" if peer_id == NetworkManager.local_peer_id else ""
		var ready_text: String = "已准备" if bool(entry.get("ready", false)) else "未准备"
		lines.append("P%d（%s）%s：%s  |  %s" % [peer_id, role_text, local_mark, character_name, ready_text])
	return "\n".join(lines)


func _build_room_hint(local_entry: Dictionary) -> String:
	if local_entry.is_empty():
		return "等待房主同步大厅状态..."
	var host_ready: bool = false
	var guest_ready: bool = false
	if NetworkManager.lobby_players.has(1):
		host_ready = bool((NetworkManager.lobby_players[1] as Dictionary).get("ready", false))
	if NetworkManager.lobby_players.has(2):
		guest_ready = bool((NetworkManager.lobby_players[2] as Dictionary).get("ready", false))
	if not NetworkManager.lobby_players.has(2):
		return "等待 P2 加入。P2 加入后双方各自选择角色并点击准备。"
	if not host_ready or not guest_ready:
		return "需要 P1 与 P2 都处于已准备状态，房主才能点击开始双排。"
	if NetworkManager.is_host:
		return "双方已就绪，点击开始双排即可生成地图种子并同步进入 128x128 竞技场。"
	return "双方已就绪，等待房主点击开始双排。"


func _get_local_character_for_ui() -> String:
	if NetworkManager.is_online and NetworkManager.local_peer_id > 0:
		if NetworkManager.lobby_players.has(NetworkManager.local_peer_id):
			return str((NetworkManager.lobby_players[NetworkManager.local_peer_id] as Dictionary).get("character_id", "steve"))
		return str(GameState.get_player_data(NetworkManager.local_peer_id).selected_character)
	if NetworkManager.is_connecting:
		return str(GameState.selected_character)
	return str(GameState.get_player_data(GameState.DEFAULT_PEER_ID).selected_character)


func _refresh_characters() -> void:
	var selected_id: String = _get_local_character_for_ui()
	var local_entry: Dictionary = {}
	if NetworkManager.is_online and NetworkManager.local_peer_id > 0 and NetworkManager.lobby_players.has(NetworkManager.local_peer_id):
		local_entry = NetworkManager.lobby_players[NetworkManager.local_peer_id] as Dictionary
	var local_ready: bool = bool(local_entry.get("ready", false))
	var can_select: bool = NetworkManager.is_online and not NetworkManager.is_connecting and not local_entry.is_empty() and not local_ready and not NetworkManager.match_in_progress
	if NetworkManager.is_online and NetworkManager.local_peer_id > 0:
		char_title_label.text = "选择你的角色（你：P%d）" % NetworkManager.local_peer_id
	else:
		char_title_label.text = "选择你的角色"
	if not NetworkManager.is_online:
		char_hint_label.text = "创建或加入房间后，可选择已解锁的角色；准备后不可更换。"
	elif NetworkManager.is_connecting:
		char_hint_label.text = "连接成功后由房主同步房间，再从已解锁角色中选择。"
	elif local_ready:
		char_hint_label.text = "你已准备；如需更换角色，请先点击「取消准备」。"
	else:
		char_hint_label.text = "可选择已解锁的角色；未解锁角色显示为灰色。"

	for cid: String in CHAR_ORDER:
		if not _char_buttons.has(cid):
			continue
		var btn: Button = _char_buttons[cid] as Button
		var cdef: Dictionary = GameState.get_character_def(cid)
		var unlocked: bool = GameState.is_character_unlocked(cid)
		var is_selected: bool = cid == selected_id
		var starter_id: String = str(cdef.get("starter_weapon", "sword"))
		var starter_info: Dictionary = GameState.get_item_display_info("weapon", starter_id, 1)
		var state_text: String = "可切换"
		if not unlocked:
			state_text = "未解锁：%s" % GameState.get_character_unlock_hint(cid)
		elif is_selected:
			state_text = "当前选择（已准备）" if local_ready else "当前选择"
		elif local_ready:
			state_text = "取消准备后可更换"
		elif not can_select:
			state_text = "加入房间后可选择"
		btn.text = "%s · %s\n初始：%s\n%s" % [
			str(cdef.get("name", cid)), str(cdef.get("title", "")), str(starter_info.get("name", "")), state_text
		]
		btn.disabled = not can_select or not unlocked
		if is_selected:
			btn.modulate = Color(1.0, 0.96, 0.62)
		elif unlocked:
			btn.modulate = Color.WHITE
		else:
			btn.modulate = Color(0.62, 0.65, 0.70, 0.85)

	var selected_def: Dictionary = GameState.get_character_def(selected_id)
	selected_char_label.text = "当前角色：%s（%s）\n%s" % [
		str(selected_def.get("name", selected_id)),
		str(selected_def.get("title", "")),
		str(selected_def.get("desc", "")),
	]
