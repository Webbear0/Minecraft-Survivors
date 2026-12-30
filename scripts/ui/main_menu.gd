extends Control
## MC 风格主菜单：背景平铺、钻石余额显示与开始/商店/退出入口

@onready var start_btn: Button = $CenterBox/Panel/VBox/BtnRow/StartButton
@onready var lobby_btn: Button = $CenterBox/Panel/VBox/BtnRow/LobbyButton
@onready var shop_btn: Button = $CenterBox/Panel/VBox/BtnRow/ShopButton
@onready var settings_btn: Button = $CenterBox/Panel/VBox/BtnRow/SettingsButton
@onready var quit_btn: Button = $CenterBox/Panel/VBox/BtnRow/QuitButton
@onready var normal_mode_btn: Button = $CenterBox/Panel/VBox/ModeRow/NormalModeBtn
@onready var fast_mode_btn: Button = $CenterBox/Panel/VBox/ModeRow/FastModeBtn
@onready var sub_title: Label = $CenterBox/Panel/VBox/SubTitle
@onready var card_panel: PanelContainer = $CenterBox/Panel
@onready var diamonds_lbl: Label = $TopBar/DiamondsLabel
@onready var version_lbl: Label = $VersionLabel
@onready var shop_panel: CanvasLayer = $ShopPanel
@onready var settings_panel: CanvasLayer = $SettingsPanel
@onready var lobby_panel: CanvasLayer = $LobbyPanel


func _ready() -> void:
	get_tree().paused = false
	McUiHelper.style_button(start_btn)
	McUiHelper.style_button(lobby_btn)
	McUiHelper.style_button(shop_btn)
	McUiHelper.style_button(settings_btn)
	McUiHelper.style_button(quit_btn)
	McUiHelper.style_button(normal_mode_btn)
	McUiHelper.style_button(fast_mode_btn)
	card_panel.add_theme_stylebox_override("panel", McUiHelper.make_panel_box(Color(0.09, 0.10, 0.12, 0.92), Color(0.45, 0.72, 0.35)))

	start_btn.pressed.connect(_on_start_pressed)
	lobby_btn.pressed.connect(_on_lobby_pressed)
	shop_btn.pressed.connect(_on_shop_pressed)
	settings_btn.pressed.connect(_on_settings_pressed)
	quit_btn.pressed.connect(_on_quit_pressed)
	normal_mode_btn.pressed.connect(func() -> void: GameState.set_game_mode("normal"))
	fast_mode_btn.pressed.connect(func() -> void: GameState.set_game_mode("fast"))
	shop_panel.shop_closed.connect(func() -> void: start_btn.grab_focus())
	settings_panel.settings_closed.connect(func() -> void: settings_btn.grab_focus())
	lobby_panel.lobby_closed.connect(_on_lobby_closed)
	GameState.diamonds_changed.connect(_on_diamonds_changed)
	GameState.game_mode_changed.connect(_on_game_mode_changed)
	GameState.unlocks_changed.connect(_on_unlocks_changed)

	if OS.has_feature("web"):
		quit_btn.visible = false
	version_lbl.text = "v%s" % str(ProjectSettings.get_setting("application/config/version", "0.0.1"))
	_refresh_diamonds()
	_refresh_mode_ui()
	start_btn.grab_focus()


func _on_diamonds_changed(_v: int) -> void:
	_refresh_diamonds()


func _on_game_mode_changed(_m: String) -> void:
	_refresh_mode_ui()


func _on_unlocks_changed() -> void:
	_refresh_mode_ui()


func _refresh_mode_ui() -> void:
	var fast_unlocked: bool = GameState.is_mode_unlocked("fast")
	var is_fast: bool = GameState.is_fast_mode() and fast_unlocked
	normal_mode_btn.text = ("【已选】" if not is_fast else "") + "标准模式（20分钟昼夜）"
	normal_mode_btn.modulate = Color(1.0, 0.95, 0.55) if not is_fast else Color.WHITE
	fast_mode_btn.disabled = not fast_unlocked
	if fast_unlocked:
		fast_mode_btn.text = ("【已选】" if is_fast else "") + "快速模式（10分钟双倍速）"
		fast_mode_btn.modulate = Color(0.55, 0.96, 1.0) if is_fast else Color.WHITE
		fast_mode_btn.tooltip_text = ""
	else:
		fast_mode_btn.text = "快速模式（通关标准解锁）"
		fast_mode_btn.modulate = Color(0.68, 0.70, 0.75, 0.88)
		fast_mode_btn.tooltip_text = "击败标准模式（20:00）最终 Boss 凋灵后解锁"
	if is_fast:
		sub_title.text = "快速模式 10 分钟体验 2 倍速完整昼夜（通关 +3 钻石）"
	else:
		sub_title.text = "标准模式 20 分钟完整 MC 昼夜（通关 +5 钻石）"


func _refresh_diamonds() -> void:
	diamonds_lbl.text = "%d 钻石" % GameState.diamonds


func _on_start_pressed() -> void:
	if NetworkManager.is_online or NetworkManager.is_connecting:
		NetworkManager.leave_session()
	get_tree().change_scene_to_file("res://scenes/ui/character_select.tscn")


func _on_lobby_pressed() -> void:
	lobby_panel.call("open_lobby")


func _on_lobby_closed() -> void:
	lobby_btn.grab_focus()


func _on_shop_pressed() -> void:
	shop_panel.open_shop()


func _on_settings_pressed() -> void:
	settings_panel.open_settings(false)


func _on_quit_pressed() -> void:
	get_tree().quit()
