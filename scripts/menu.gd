extends Control

const PrivacyDialogScene = preload("res://scenes/privacy_dialog.tscn")
const MenuPopups = preload("res://scripts/menu_popups.gd")
const DAILY_REWARD := 10

static var _support_shown := false
static var _update_shown := false

var _popups := MenuPopups.new()
var _update_available := false
var _privacy_dialog_open := false
var _coin_animation: Tween

@onready var store_button: Button = $Margin/VBox/Extras/StoreButton
@onready var reward_button: Button = $Margin/VBox/Extras/RewardButton
@onready var play_button: Button = $Margin/VBox/PlayButton
@onready var daily_button: Button = $Margin/VBox/DailyButton
@onready var settings_button: Button = $Margin/VBox/SettingsButton
@onready var chapter_label: Label = $Margin/VBox/ChapterPanel/ChapterLabel
@onready var mascot: TextureRect = $Margin/VBox/Mascot
@onready var brand_title: Label = $Margin/VBox/BrandTitle
@onready var coin_hud: PanelContainer = $CoinHUD
@onready var coin_icon: TextureRect = $CoinHUD/Wallet/Coin
@onready var coin_balance: Label = $CoinHUD/Wallet/Balance

func _ready() -> void:
	add_child(_popups)
	_popups.closed.connect(_show_home_prompt, CONNECT_DEFERRED)
	BillingManager.purchase_delivered.connect(_on_purchase_delivered)
	_refresh_coin_balance()
	store_button.icon = MenuPopups.COIN_ICON
	store_button.pressed.connect(_popups.show_store)
	reward_button.pressed.connect(_offer_daily_reward)
	_refresh_daily_reward()
	var version_label: Label = $Margin/VBox/VersionLabel
	version_label.text = "Version %s" % ProjectSettings.get_setting("application/config/version", "")
	_apply_game_styles()
	play_button.pressed.connect(_start_play)
	daily_button.pressed.connect(_start_daily)
	settings_button.pressed.connect(_open_settings)
	chapter_label.text = "9 GAME TYPES  •  DAILY CHALLENGES"
	_animate_entrance()
	_start_idle_motion()
	if not GameState.privacy_accepted or GameState.show_privacy_on_start:
		_show_privacy_policy()
	if GameState.privacy_accepted and DailyReminder.consume_open_daily_request():
		print("[DailyReminder] Opening today's exercises from notification")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/daily_challenge.tscn")

	elif GameState.privacy_accepted:
		_start_update_check()

func _start_update_check() -> void:
	if not _privacy_dialog_open and Engine.has_singleton("DailyMindServices") and not _update_shown:
		var services := Engine.get_singleton("DailyMindServices")
		services.app_update_available.connect(_on_update_available, CONNECT_ONE_SHOT)
		services.check_for_update()
	_show_home_prompt.call_deferred()

func _on_update_available() -> void:
	_update_available = true
	_show_home_prompt()

func _show_home_prompt() -> void:
	if not GameState.privacy_accepted or _privacy_dialog_open or _popups.visible:
		return
	if _update_available and not _update_shown:
		_update_shown = true
		_popups.show_update()
	elif GameState.played_this_launch and not _support_shown:
		_support_shown = true
		_popups.show_support(["rate", "share", "coffee"].pick_random())

func _refresh_daily_reward() -> void:
	reward_button.disabled = not GameState.can_claim_daily_reward()
	reward_button.text = "Reward Claimed" if reward_button.disabled else "Daily Reward"

func _offer_daily_reward() -> void:
	if GameState.can_claim_daily_reward():
		_popups.confirm("Daily Reward", "Claim today's %d coins." % DAILY_REWARD, "Claim", _claim_daily_reward)

func _claim_daily_reward() -> void:
	if GameState.claim_daily_reward(DAILY_REWARD):
		_refresh_daily_reward()
		_animate_coins()

func _on_purchase_delivered(_product_id: String, coins: int) -> void:
	if coins > 0:
		_animate_coins()

func _refresh_coin_balance() -> void:
	coin_balance.text = str(GameState.coins)

func _animate_coins() -> void:
	var start := size * 0.5
	var target := get_global_transform().affine_inverse() * coin_icon.get_global_rect().get_center()
	for index in range(7):
		var coin := TextureRect.new()
		coin.texture = MenuPopups.COIN_ICON
		coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		coin.z_index = 102
		coin.size = Vector2(32, 32)
		coin.position = start - coin.size * 0.5
		add_child(coin)
		var spread := Vector2.from_angle(TAU * index / 7.0) * 34.0
		var flight := coin.create_tween()
		flight.tween_property(coin, "position", coin.position + spread, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		flight.tween_property(coin, "position", target - coin.size * 0.5, 0.33).set_delay(index * 0.045).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		flight.tween_callback(coin.queue_free)
	if _coin_animation and _coin_animation.is_running():
		_coin_animation.kill()
	_coin_animation = create_tween()
	_coin_animation.tween_interval(0.49)
	_coin_animation.tween_callback(_refresh_coin_balance)
	_coin_animation.tween_callback(AudioManager.play_coin)

func _show_privacy_policy() -> void:
	var dialog := PrivacyDialogScene.instantiate()
	_privacy_dialog_open = true
	dialog.accepted.connect(func():
		_privacy_dialog_open = false
		_start_update_check()
	, CONNECT_DEFERRED)
	add_child(dialog)

func _start_play() -> void:
	get_tree().change_scene_to_file("res://scenes/game_type_select.tscn")

func _start_daily() -> void:
	_popups.confirm("Daily Challenge", "Try today's three brain games.", "Play", _open_daily)

func _open_daily() -> void:
	get_tree().change_scene_to_file("res://scenes/daily_challenge.tscn")

func _open_settings() -> void:
	get_tree().change_scene_to_file("res://scenes/settings.tscn")

func _apply_game_styles() -> void:
	_style_button_3d(store_button, Color("#ffd67a"), Color("#996321"), Color("#302046"))
	_style_button_3d(reward_button, Color("#79eadc"), Color("#27aeb4"), Color("#142442"))
	_style_button_3d(play_button, Color("#79eadc"), Color("#27aeb4"), Color("#142442"))
	_style_button_3d(daily_button, Color("#ff9b82"), Color("#b94d72"), Color("#302046"))
	_style_button_3d(settings_button, Color("#434cb0"), Color("#9098eb"), Color.WHITE)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.07, 0.11, 0.37, 0.88)
	panel_style.border_color = Color("#77e4df")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(18)
	panel_style.shadow_color = Color(0.01, 0.01, 0.11, 0.5)
	panel_style.shadow_size = 7
	panel_style.shadow_offset = Vector2(0, 4)
	$Margin/VBox/ChapterPanel.add_theme_stylebox_override("panel", panel_style)
	var wallet_style := panel_style.duplicate() as StyleBoxFlat
	wallet_style.content_margin_left = 12
	wallet_style.content_margin_right = 12
	coin_hud.add_theme_stylebox_override("panel", wallet_style)

func _style_button_3d(button: Button, fill: Color, dark: Color, text_color: Color) -> void:
	button.add_theme_font_override("font", MenuPopups.TITLE_FONT)
	button.add_theme_stylebox_override("normal", _button_style(fill, dark, 9, 7))
	button.add_theme_stylebox_override("hover", _button_style(fill.lightened(0.12), dark, 11, 8))
	button.add_theme_stylebox_override("pressed", _button_style(fill.darkened(0.12), dark, 3, 2))
	button.add_theme_stylebox_override("focus", _button_style(fill, Color("#fff0a6"), 9, 7))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(color_name, text_color)
	button.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.18))
	button.add_theme_constant_override("shadow_offset_x", 2)
	button.add_theme_constant_override("shadow_offset_y", 3)
	button.button_down.connect(_animate_button.bind(button, true))
	button.button_up.connect(_animate_button.bind(button, false))

func _button_style(fill: Color, border: Color, shadow_size: int, shadow_y: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(19)
	style.shadow_color = Color(0.01, 0.01, 0.12, 0.55)
	style.shadow_size = shadow_size
	style.shadow_offset = Vector2(0, shadow_y)
	style.anti_aliasing = true
	return style

func _animate_button(button: Button, pressed: bool) -> void:
	button.pivot_offset = button.size * 0.5
	var tween := create_tween()
	tween.tween_property(button, "scale", Vector2(0.97, 0.97) if pressed else Vector2.ONE, 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _animate_entrance() -> void:
	mascot.modulate.a = 0.0
	mascot.scale = Vector2(0.88, 0.88)
	mascot.pivot_offset = mascot.size * 0.5
	brand_title.modulate.a = 0.0
	for button in [play_button, daily_button, settings_button]:
		button.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(brand_title, "modulate:a", 1.0, 0.45)
	tween.tween_property(mascot, "modulate:a", 1.0, 0.55).set_delay(0.12)
	tween.tween_property(mascot, "scale", Vector2.ONE, 0.7).set_delay(0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(play_button, "modulate:a", 1.0, 0.4).set_delay(0.42)
	tween.tween_property(daily_button, "modulate:a", 1.0, 0.4).set_delay(0.55)
	tween.tween_property(settings_button, "modulate:a", 1.0, 0.4).set_delay(0.68)

func _start_idle_motion() -> void:
	await get_tree().create_timer(1.0).timeout
	if not is_inside_tree():
		return
	var tween := create_tween().set_loops()
	tween.tween_property(mascot, "modulate", Color(1.08, 1.08, 1.08, 1), 1.1).set_trans(Tween.TRANS_SINE)
	tween.tween_property(mascot, "modulate", Color.WHITE, 1.1).set_trans(Tween.TRANS_SINE)
