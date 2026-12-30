extends CanvasLayer
## 升级三选一面板：Process Mode = Always，弹出时冻结主世界，支持点击与 1/2/3 快捷键选择

@onready var root: Control = $Root
@onready var main_panel: PanelContainer = $Root/Center/Panel
@onready var cards_row: HBoxContainer = $Root/Center/Panel/VBox/CardsRow
@onready var reroll_btn: Button = $Root/Center/Panel/VBox/ActionRow/RerollButton
@onready var skip_btn: Button = $Root/Center/Panel/VBox/ActionRow/SkipButton
@onready var timer_label: Label = $Root/Center/Panel/VBox/TimerLabel
@onready var status_label: Label = $Root/Center/Panel/VBox/StatusLabel

var _options: Array = []
var _input_guard: float = 0.0
var _network_mode: bool = false
var _self_done: bool = false
var _other_done: bool = false
var _time_left: float = 0.0
var _rerolls_left: int = 0
var _skips_left: int = 0


func _ready() -> void:
	visible = false
	main_panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.08, 0.09, 0.11, 0.96), Color(0.95, 0.82, 0.28)))
	McUiHelper.style_button(reroll_btn)
	McUiHelper.style_button(skip_btn)
	reroll_btn.pressed.connect(_on_reroll_pressed)
	skip_btn.pressed.connect(_on_skip_pressed)
	timer_label.visible = false
	status_label.visible = false
	GameState.level_up_requested.connect(_on_level_up_requested)
	GameState.game_finished.connect(_on_game_finished)


func _on_game_finished(_v: bool) -> void:
	visible = false


func _process(delta: float) -> void:
	if visible and _input_guard > 0.0:
		_input_guard -= delta
	if visible and _network_mode:
		_time_left = maxf(0.0, _time_left - delta)
		_refresh_network_status()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _input_guard > 0.0:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_1 and _options.size() >= 1:
			_choose_option(0)
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_2 and _options.size() >= 2:
			_choose_option(1)
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_3 and _options.size() >= 3:
			_choose_option(2)
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_5 or ke.keycode == KEY_KP_5:
			_on_reroll_pressed()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_6 or ke.keycode == KEY_KP_6:
			_on_skip_pressed()
			get_viewport().set_input_as_handled()


func _on_level_up_requested(options: Array) -> void:
	if GameState.is_game_over or options.is_empty():
		GameState.notify_modal_closed("upgrade")
		return
	_options = options
	_network_mode = false
	_self_done = false
	_other_done = false
	timer_label.visible = false
	status_label.visible = false
	_input_guard = 0.22
	_rebuild_cards()
	_refresh_action_buttons()
	get_tree().paused = true
	visible = true


func _refresh_action_buttons() -> void:
	if _network_mode:
		reroll_btn.text = "[5] 重骰选项 (%d)" % _rerolls_left
		reroll_btn.disabled = _self_done or _rerolls_left <= 0
		skip_btn.text = "[6] 跳过并回血 +4 (%d)" % _skips_left
		skip_btn.disabled = _self_done or _skips_left <= 0
	else:
		reroll_btn.text = "[5] 重骰选项 (%d/1)" % GameState.rerolls_left
		reroll_btn.disabled = GameState.rerolls_left <= 0
		skip_btn.text = "[6] 跳过并回血 +4 (%d/1)" % GameState.skips_left
		skip_btn.disabled = GameState.skips_left <= 0


func _on_reroll_pressed() -> void:
	if not visible or _input_guard > 0.0:
		return
	if _network_mode:
		if _self_done or _rerolls_left <= 0:
			return
		NetworkManager.request_upgrade_reroll()
		return
	if GameState.rerolls_left <= 0:
		return
	var new_opts: Array = GameState.use_reroll(_options)
	if not new_opts.is_empty():
		_options = new_opts
		_input_guard = 0.15
		_rebuild_cards()
		_refresh_action_buttons()


func _on_skip_pressed() -> void:
	if not visible or _input_guard > 0.0:
		return
	if _network_mode:
		if _self_done or _skips_left <= 0:
			return
		NetworkManager.submit_upgrade_skip()
		return
	if GameState.skips_left <= 0:
		return
	if GameState.use_skip():
		visible = false
		GameState.notify_modal_closed("upgrade")


func _rebuild_cards() -> void:
	for c in cards_row.get_children():
		cards_row.remove_child(c)
		c.queue_free()

	for i in range(_options.size()):
		var opt: Dictionary = _options[i]
		var card := _build_card(i, opt)
		cards_row.add_child(card)


func _build_card(index: int, opt: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(235, 296)
	var badge: Dictionary = McUiHelper.describe_option_badge(opt, "[%d] " % (index + 1))
	panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(badge["bg_color"] as Color, badge["border_color"] as Color))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vbox)

	var tag_lbl := Label.new()
	tag_lbl.text = badge["tag_text"] as String
	tag_lbl.add_theme_color_override("font_color", badge["tag_color"] as Color)
	tag_lbl.add_theme_font_size_override("font_size", 15)
	tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(tag_lbl)

	vbox.add_child(McUiHelper.build_option_icon_box(opt, 64.0))

	var name_lbl := Label.new()
	name_lbl.text = opt["name"] as String
	name_lbl.add_theme_font_size_override("font_size", 19)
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
	desc_lbl.custom_minimum_size = Vector2(200, 82)
	desc_lbl.add_theme_font_size_override("font_size", 13)
	desc_lbl.add_theme_color_override("font_color", Color(0.84, 0.86, 0.90))
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(desc_lbl)

	var pick_btn := Button.new()
	pick_btn.text = "选择 (%d)" % (index + 1)
	pick_btn.custom_minimum_size = Vector2(160, 38)
	pick_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	McUiHelper.style_button(pick_btn)
	var chosen_idx: int = index
	pick_btn.pressed.connect(func() -> void: _choose_option(chosen_idx))
	vbox.add_child(pick_btn)

	return panel


func _choose_option(index: int) -> void:
	if not visible or _input_guard > 0.0 or index < 0 or index >= _options.size():
		return
	if _network_mode:
		if _self_done:
			return
		_self_done = true
		_refresh_action_buttons()
		_apply_network_lock()
		_refresh_network_status()
		NetworkManager.submit_upgrade_choice(index)
		return
	var opt: Dictionary = _options[index]
	visible = false
	GameState.apply_upgrade(opt, false)
	GameState.notify_modal_closed("upgrade")


func _set_card_buttons_disabled(node: Node, disabled_value: bool) -> void:
	for child: Node in node.get_children():
		if child is Button:
			(child as Button).disabled = disabled_value
		_set_card_buttons_disabled(child, disabled_value)


func _apply_network_lock() -> void:
	for card: Node in cards_row.get_children():
		if card is CanvasItem:
			(card as CanvasItem).modulate = Color(1.0, 1.0, 1.0, 0.48) if _self_done else Color.WHITE
		_set_card_buttons_disabled(card, _self_done)


func _refresh_network_status() -> void:
	if not _network_mode:
		return
	timer_label.visible = true
	status_label.visible = true
	timer_label.text = "剩余 %.1f 秒自动选择" % _time_left
	var self_text: String = "已选完" if _self_done else "选择中"
	var other_text: String = "已选完" if _other_done else "选择中"
	status_label.text = "你：%s · 队友：%s" % [self_text, other_text]
	if _self_done:
		status_label.text += "  |  等待队友，超时将按当前选择结算"
	elif _other_done:
		status_label.text += "  |  队友已选完，请尽快选择"


func show_network_round(options: Array, time_left: float, self_done: bool, other_done: bool, rerolls_left_value: int, skips_left_value: int) -> void:
	_network_mode = true
	_options = options.duplicate(true)
	_time_left = time_left
	_self_done = self_done
	_other_done = other_done
	_rerolls_left = rerolls_left_value
	_skips_left = skips_left_value
	_input_guard = 0.18
	_rebuild_cards()
	_refresh_action_buttons()
	_apply_network_lock()
	_refresh_network_status()
	visible = true


func update_network_status(time_left: float, self_done: bool, other_done: bool, rerolls_left_value: int, skips_left_value: int) -> void:
	if not _network_mode:
		return
	_time_left = time_left
	_self_done = self_done
	_other_done = other_done
	_rerolls_left = rerolls_left_value
	_skips_left = skips_left_value
	_refresh_action_buttons()
	_apply_network_lock()
	_refresh_network_status()


func update_network_options(options: Array, rerolls_left_value: int, skips_left_value: int) -> void:
	if not _network_mode or _self_done:
		return
	_options = options.duplicate(true)
	_rerolls_left = rerolls_left_value
	_skips_left = skips_left_value
	_input_guard = 0.12
	_rebuild_cards()
	_refresh_action_buttons()
	_apply_network_lock()
	_refresh_network_status()


func hide_network_round() -> void:
	_network_mode = false
	_self_done = false
	_other_done = false
	visible = false
