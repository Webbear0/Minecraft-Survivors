extends CanvasLayer
## 胜负结算界面：Process Mode = Always，展示生存时长、击杀数、构筑武器与一键重开

@onready var dim_bg: ColorRect = $Root/DimBg
@onready var panel: PanelContainer = $Root/Center/Panel
@onready var title_label: Label = $Root/Center/Panel/VBox/TitleLabel
@onready var summary_label: Label = $Root/Center/Panel/VBox/SummaryLabel
@onready var diamonds_label: Label = $Root/Center/Panel/VBox/DiamondsRow/DiamondsLabel
@onready var retry_btn: Button = $Root/Center/Panel/VBox/BtnRow/RetryButton
@onready var menu_btn: Button = $Root/Center/Panel/VBox/BtnRow/MenuButton

var _network_death_shown: bool = false
var _network_final: bool = false
var _network_context: bool = false


func _ready() -> void:
	visible = false
	McUiHelper.style_button(retry_btn)
	McUiHelper.style_button(menu_btn)

	retry_btn.pressed.connect(_on_retry)
	menu_btn.pressed.connect(_on_menu)
	GameState.game_finished.connect(_on_game_finished)


func _on_game_finished(victory: bool) -> void:
	var preserve_network_context: bool = _network_context
	_network_death_shown = false
	_network_final = NetworkManager.is_online or preserve_network_context
	_network_context = _network_final
	retry_btn.text = "结束并返回主菜单" if _network_final else "再来一局"
	retry_btn.disabled = false
	menu_btn.text = "退出房间" if _network_final else "返回主菜单"
	if victory:
		dim_bg.color = Color(0.05, 0.14, 0.08, 0.65)
		panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.08, 0.11, 0.10, 0.96), Color(0.98, 0.85, 0.25)))
		title_label.text = "黎明已至 · 生存胜利！"
		title_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		AudioManager.play("levelup", -2.0, 1.0, 0.0)
	else:
		dim_bg.color = Color(0.32, 0.03, 0.03, 0.62)
		panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.12, 0.08, 0.08, 0.96), Color(0.85, 0.25, 0.25)))
		title_label.text = "你死了！（Game Over）"
		title_label.add_theme_color_override("font_color", Color(1.0, 0.32, 0.32))

	var weapon_names: Array[String] = []
	for wid: String in GameState.weapons.keys():
		var lv: int = GameState.weapons[wid]
		if lv > 0:
			var disp: Dictionary = GameState.get_item_display_info("weapon", wid, lv)
			if GameState.is_evolution_weapon(wid):
				weapon_names.append("%s [超武]" % disp["name"])
			else:
				weapon_names.append("%s Lv.%d" % [disp["name"], lv])

	var cdef: Dictionary = GameState.get_character_def()
	var mode_text: String = "快速模式 (10:00)" if GameState.is_fast_mode() else "标准模式 (20:00)"
	var weapons_text: String = "、".join(weapon_names) if not weapon_names.is_empty() else "无"
	var unlock_line: String = ""
	if victory and not GameState.last_run_unlocks.is_empty():
		unlock_line = "\n本局新解锁：%s" % "、".join(GameState.last_run_unlocks)
	summary_label.text = "出战角色：%s（%s）  |  %s\n存活时间：%s / %s\n最终等级：Lv.%d  |  击杀：%d 只  |  累计伤害：%d\n装备武器：%s%s" % [
		cdef["name"],
		cdef["title"],
		mode_text,
		GameState.format_time(GameState.elapsed_time),
		GameState.format_time(GameState.get_match_duration()),
		GameState.level,
		GameState.kills,
		GameState.total_damage,
		weapons_text,
		unlock_line
	]
	diamonds_label.text = "本局获得钻石：+%d（当前总计：%d）" % [GameState.run_diamonds, GameState.diamonds]

	if not _network_final:
		get_tree().paused = true
	visible = true
	retry_btn.grab_focus()


func show_network_death(_peer_id: int) -> void:
	if GameState.is_game_over:
		return
	_network_death_shown = true
	_network_final = false
	_network_context = true
	dim_bg.color = Color(0.12, 0.04, 0.04, 0.72)
	panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.12, 0.07, 0.07, 0.96), Color(0.86, 0.28, 0.28)))
	title_label.text = "你已阵亡"
	title_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.36))
	var weapon_names: Array[String] = []
	for wid: String in GameState.weapons.keys():
		var lv: int = int(GameState.weapons[wid])
		if lv > 0:
			var disp: Dictionary = GameState.get_item_display_info("weapon", wid, lv)
			if GameState.is_evolution_weapon(wid):
				weapon_names.append("%s [超武]" % disp["name"])
			else:
				weapon_names.append("%s Lv.%d" % [disp["name"], lv])
	var weapons_text: String = "、".join(weapon_names) if not weapon_names.is_empty() else "无"
	summary_label.text = "你已阵亡，队友仍在战斗。\n存活时间：%s  |  最终等级：Lv.%d  |  击杀：%d 只\n装备武器：%s\n点击下方按钮可切换为观战队友，或退出房间。" % [
		GameState.format_time(GameState.elapsed_time),
		GameState.level,
		GameState.kills,
		weapons_text,
	]
	diamonds_label.text = "阵亡不会中断队友的战斗；最终奖励以全队结算为准"
	retry_btn.text = "观战队友"
	retry_btn.disabled = NetworkManager.get_alive_teammate_peer() <= 0
	menu_btn.text = "退出房间"
	visible = true
	if not retry_btn.disabled:
		retry_btn.grab_focus()
	else:
		menu_btn.grab_focus()


func _on_retry() -> void:
	if _network_context or NetworkManager.is_online:
		if NetworkManager.is_online and _network_death_shown and not GameState.is_game_over:
			var target_peer: int = NetworkManager.get_alive_teammate_peer()
			if target_peer > 0 and NetworkManager.start_local_spectating(target_peer):
				_network_death_shown = false
				visible = false
			return
		if NetworkManager.is_online:
			NetworkManager.leave_session()
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
		return
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_menu() -> void:
	if NetworkManager.is_online:
		NetworkManager.leave_session()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
