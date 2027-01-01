extends CanvasLayer
## 精英宝箱连抽面板：Process Mode = Always，展示随机 1 / 3 / 5 件宝箱奖励

@onready var main_panel: PanelContainer = $Root/Center/Panel
@onready var title_label: Label = $Root/Center/Panel/VBox/TitleLabel
@onready var chest_icon: TextureRect = $Root/Center/Panel/VBox/ChestIcon
@onready var rewards_row: HBoxContainer = $Root/Center/Panel/VBox/RewardsRow
@onready var claim_btn: Button = $Root/Center/Panel/VBox/ActionRow/ClaimButton
@onready var decline_all_btn: Button = $Root/Center/Panel/VBox/ActionRow/DeclineAllButton
@onready var timer_label: Label = $Root/Center/Panel/VBox/TimerLabel

var _input_guard: float = 0.0
var _rewards: Array = []
var _card_tweens: Array[Tween] = []
var _network_mode: bool = false
var _network_session_id: int = 0
var _local_peer: int = 1
var _network_time_left: float = 0.0
var _action_submitted: bool = false
var _suspended_for_upgrade: bool = false


func _ready() -> void:
	visible = false
	main_panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.09, 0.08, 0.12, 0.96), Color(1.0, 0.84, 0.22)))
	McUiHelper.style_button(claim_btn)
	McUiHelper.style_button(decline_all_btn)
	claim_btn.pressed.connect(_on_claim_pressed)
	decline_all_btn.pressed.connect(_on_decline_all_pressed)
	timer_label.visible = false
	GameState.chest_opened.connect(_on_chest_opened)
	GameState.game_finished.connect(_on_game_finished)


func _on_game_finished(_v: bool) -> void:
	_kill_card_tweens()
	_network_mode = false
	_action_submitted = false
	_suspended_for_upgrade = false
	timer_label.visible = false
	visible = false


func _kill_card_tweens() -> void:
	for tw: Tween in _card_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_card_tweens.clear()


func _process(delta: float) -> void:
	if visible and _input_guard > 0.0:
		_input_guard -= delta
	if visible and _network_mode and not _action_submitted:
		_network_time_left = maxf(0.0, _network_time_left - delta)
		timer_label.text = "剩余 %.1f 秒自动全部收下" % _network_time_left
		if _network_time_left <= 0.0:
			_finish_network_action("claim")


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _input_guard > 0.0:
		return
	if event.is_action_pressed("ui_accept"):
		_on_claim_pressed()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_on_decline_all_pressed()
		get_viewport().set_input_as_handled()


func _on_chest_opened(rewards: Array) -> void:
	if GameState.is_game_over or rewards.is_empty():
		GameState.notify_modal_closed("chest")
		return
	_input_guard = 0.32
	_network_mode = false
	_suspended_for_upgrade = false
	timer_label.visible = false
	_rewards = rewards.duplicate()
	title_label.text = "秘境宝箱开启 · 获得 %d 件宝物！" % _rewards.size()
	claim_btn.text = "全部收下 (%d) [空格]" % _rewards.size()
	_rebuild_reward_cards(_rewards)

	get_tree().paused = true
	visible = true
	claim_btn.grab_focus()

	# 宝箱开箱弹跳动画 + 逐张弹出卡片特效
	_kill_card_tweens()
	chest_icon.scale = Vector2(0.5, 0.5)
	var chest_tween := create_tween()
	chest_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	chest_tween.tween_property(chest_icon, "scale", Vector2(1.18, 1.18), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	chest_tween.tween_property(chest_icon, "scale", Vector2.ONE, 0.12)
	_card_tweens.append(chest_tween)

	var cards: Array[Node] = rewards_row.get_children()
	for i in range(cards.size()):
		var card := cards[i] as Control
		card.modulate.a = 0.0
		var tw := create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_interval(0.12 * float(i))
		tw.tween_callback(func() -> void: AudioManager.play("twinkle", -5.0, 1.0 + 0.06 * float(i), 0.0))
		tw.tween_property(card, "modulate:a", 1.0, 0.22)
		_card_tweens.append(tw)


func _rebuild_reward_cards(rewards: Array) -> void:
	for c in rewards_row.get_children():
		rewards_row.remove_child(c)
		c.queue_free()

	for i in range(rewards.size()):
		rewards_row.add_child(_build_reward_card(i, rewards[i] as Dictionary))


func _build_reward_card(index: int, opt: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(174, 236)
	var badge: Dictionary = McUiHelper.describe_option_badge(opt, "[%d] " % (index + 1))
	panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(badge["bg_color"] as Color, badge["border_color"] as Color))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vbox)

	var tag_lbl := Label.new()
	tag_lbl.text = badge["tag_text"] as String
	tag_lbl.add_theme_color_override("font_color", badge["tag_color"] as Color)
	tag_lbl.add_theme_font_size_override("font_size", 13)
	tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(tag_lbl)

	vbox.add_child(McUiHelper.build_option_icon_box(opt, 56.0))

	var name_lbl := Label.new()
	name_lbl.text = opt["name"] as String
	name_lbl.add_theme_font_size_override("font_size", 16)
	var title_col: Color = Color.WHITE
	if opt.get("type", "") == "enchant":
		title_col = opt.get("enchant_color", Color.WHITE)
	elif opt.get("type", "") == "evolution":
		title_col = Color(1.0, 0.84, 0.28)
	name_lbl.add_theme_color_override("font_color", title_col)
	name_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	name_lbl.add_theme_constant_override("outline_size", 3)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(name_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = opt["desc"] as String
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.custom_minimum_size = Vector2(148, 72)
	desc_lbl.add_theme_font_size_override("font_size", 12)
	desc_lbl.add_theme_color_override("font_color", Color(0.84, 0.86, 0.90))
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(desc_lbl)

	return panel


func _on_claim_pressed() -> void:
	if not visible or _input_guard > 0.0:
		return
	if _network_mode:
		_finish_network_action("claim")
		return
	_kill_card_tweens()
	for reward in _rewards:
		GameState.apply_upgrade(reward as Dictionary, false)
	visible = false
	GameState.notify_modal_closed("chest")


func _on_decline_all_pressed() -> void:
	if not visible or _input_guard > 0.0:
		return
	if _network_mode:
		_finish_network_action("decline")
		return
	_kill_card_tweens()
	visible = false
	GameState.notify_modal_closed("chest")


func show_network_chest(session_id: int, rewards: Array, duration: float, local_peer_id: int) -> void:
	if GameState.is_game_over or rewards.is_empty():
		return
	_network_mode = true
	_network_session_id = session_id
	_local_peer = local_peer_id
	_network_time_left = duration
	_action_submitted = false
	_suspended_for_upgrade = false
	_input_guard = 0.30
	_rewards = rewards.duplicate(true)
	title_label.text = "秘境宝箱开启 · 获得 %d 件宝物！（独立奖励）" % _rewards.size()
	timer_label.text = "剩余 %.1f 秒自动全部收下" % _network_time_left
	timer_label.visible = true
	claim_btn.text = "全部收下 (%d) [空格]" % _rewards.size()
	claim_btn.disabled = false
	decline_all_btn.disabled = false
	_kill_card_tweens()
	_rebuild_reward_cards(_rewards)
	chest_icon.scale = Vector2.ONE
	visible = true
	claim_btn.grab_focus()
	var chest_tween := create_tween()
	chest_tween.tween_property(chest_icon, "scale", Vector2(1.12, 1.12), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	chest_tween.tween_property(chest_icon, "scale", Vector2.ONE, 0.10)
	_card_tweens.append(chest_tween)


func _finish_network_action(action: String) -> void:
	if not _network_mode or _action_submitted:
		return
	_action_submitted = true
	claim_btn.disabled = true
	decline_all_btn.disabled = true
	timer_label.text = "已提交，等待队友结算..."
	if action == "claim" and NetworkManager.is_online and not NetworkManager.is_host:
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(_local_peer)
		for reward: Variant in _rewards:
			if reward is Dictionary:
				GameState.apply_upgrade(reward as Dictionary, false)
		GameState.set_active_peer_scope(previous_scope)
	_kill_card_tweens()
	NetworkManager.submit_chest_action(_network_session_id, action)
	# 本地提交后保持面板与暂停，直到 Host 确认整轮结束；避免一方先选完后世界提前恢复。


func suspend_for_upgrade() -> void:
	if not _network_mode or _action_submitted or not visible:
		return
	_suspended_for_upgrade = true
	visible = false


func resume_after_upgrade() -> void:
	if not _suspended_for_upgrade:
		return
	_suspended_for_upgrade = false
	if _network_mode and not _action_submitted and not GameState.is_game_over and is_inside_tree():
		_input_guard = maxf(_input_guard, 0.12)
		visible = true
		claim_btn.grab_focus()


func dismiss_network_session(session_id: int) -> void:
	if not _network_mode or _network_session_id != session_id:
		return
	_kill_card_tweens()
	_network_mode = false
	_suspended_for_upgrade = false
	_action_submitted = false
	timer_label.visible = false
	claim_btn.disabled = false
	decline_all_btn.disabled = false
	visible = false


func finish_remote_session(session_id: int, automatic_rewards: Array) -> void:
	if not _network_mode or _network_session_id != session_id:
		return
	# 只有客机尚未在本地提交时，Host 超时代选才需要在此补发；正常提交已由客机本地应用。
	if not _action_submitted and not automatic_rewards.is_empty():
		var previous_scope: int = GameState.get_active_peer_scope()
		GameState.set_active_peer_scope(_local_peer)
		for reward: Variant in automatic_rewards:
			if reward is Dictionary:
				GameState.apply_upgrade(reward as Dictionary, false)
		GameState.set_active_peer_scope(previous_scope)
	_input_guard = 0.0
	dismiss_network_session(session_id)


func dismiss_current_network_session() -> void:
	if _network_mode:
		dismiss_network_session(_network_session_id)
