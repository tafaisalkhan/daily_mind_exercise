extends Control

signal closed

const COIN_ICON := preload("res://assets/generated/reward-coin.png")
const TITLE_FONT := preload("res://assets/fonts/LuckiestGuy-Regular.ttf")
const PLAY_URL := "https://play.google.com/store/apps/details?id=com.dailyexcersize.game"
const MARKET_URL := "market://details?id=com.dailyexcersize.game"

var _content: VBoxContainer
var _status: Label
var _balance: Label
var _product_buttons: Dictionary = {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 100
	hide()
	BillingManager.status_changed.connect(_show_status)
	BillingManager.catalog_changed.connect(_refresh_store)
	BillingManager.purchase_delivered.connect(_purchase_delivered)

func confirm(title: String, detail: String, action: String, callback: Callable) -> void:
	_open(title)
	_content.add_child(_label(detail, 20, Color("#d0eafb")))
	_add_button(action, func():
		_close()
		callback.call()
	)
	_add_button("Later", _close, false).grab_focus()

func show_support(id: String) -> void:
	var ad_note := ""
	if GameState.ads_removed:
		ad_note = "\n\nAds are permanently removed."
	elif AdManager.no_fill_this_launch:
		ad_note = "\n\nNo Ads Today"
	match id:
		"rate":
			confirm("Rate the Game", "Enjoying your daily exercises? Leave a review on Google Play." + ad_note, "Rate", open_play_listing)
		"share":
			confirm("Share the Game", "Invite a friend to try Daily Mind Exercise." + ad_note, "Share", _share_game)
		"coffee":
			_open("Buy a Coffee")
			_content.add_child(_label("Support future Daily Mind Exercise updates." + ad_note, 20, Color("#d0eafb")))
			_product_buttons["cofee"] = _add_button("Buy Coffee", BillingManager.purchase_product.bind("cofee"))
			_add_status()
			_add_button("Later", _close, false).grab_focus()
			_refresh_store()

func show_store() -> void:
	_open("Coin Store")
	_balance = _label("", 21, Color("#ffdb72"))
	_content.add_child(_balance)
	for id: String in BillingManager.COIN_PACKS:
		var button := _add_button("", BillingManager.purchase_product.bind(id))
		button.icon = COIN_ICON
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 34)
		_product_buttons[id] = button
	_add_status()
	_add_button("Back", _close, false).grab_focus()
	_refresh_store()

func show_update() -> void:
	confirm("Update Available", "A newer version of Daily Mind Exercise is available on Google Play.", "Update", open_play_listing)

func open_play_listing() -> void:
	if OS.get_name() != "Android" or OS.shell_open(MARKET_URL) != OK:
		OS.shell_open(PLAY_URL)

func _share_game() -> void:
	var text := "Try Daily Mind Exercise! " + PLAY_URL
	if Engine.has_singleton("DailyMindServices"):
		Engine.get_singleton("DailyMindServices").share_text(text)
	else:
		DisplayServer.clipboard_set(text)
		_open("Link Copied")
		_content.add_child(_label("The game link is ready to paste.", 20, Color("#d0eafb")))
		_add_button("Done", _close, false).grab_focus()

func _open(title: String) -> void:
	_clear()
	var dimmer := ColorRect.new()
	dimmer.color = Color(0.015, 0.025, 0.11, 0.78)
	add_child(dimmer)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	dimmer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 440
	panel.add_theme_stylebox_override("panel", _style(Color("#15234c"), Color("#79eadc")))
	center.add_child(panel)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 12)
	panel.add_child(_content)
	var heading := _label(title, 30, Color("#fff1b8"))
	heading.add_theme_font_override("font", TITLE_FONT)
	_content.add_child(heading)
	show()

func _add_status() -> void:
	_status = _label("", 16, Color("#ffdd9b"))
	_status.hide()
	_content.add_child(_status)

func _show_status(message: String) -> void:
	if visible and is_instance_valid(_status):
		_status.text = message
		_status.show()

func _purchase_delivered(id: String, coins: int) -> void:
	_refresh_store()
	if coins > 0:
		_show_status("%d coins added." % coins)
	elif id == "cofee":
		_show_status("Thanks for supporting the game!")

func _refresh_store() -> void:
	if not visible:
		return
	if is_instance_valid(_balance):
		_balance.text = "%d coins in your wallet" % GameState.coins
	for id: String in _product_buttons:
		var price := BillingManager.price_for(id)
		var caption := "Buy Coffee" if id == "cofee" else "%s Coins" % ["1,000", "2,000", "3,000"][BillingManager.COIN_PACKS.keys().find(id)]
		_product_buttons[id].text = caption if price.is_empty() else "%s  •  %s" % [caption, price]

func _close() -> void:
	hide()
	_clear()
	closed.emit()

func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_product_buttons.clear()
	_status = null
	_balance = null

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _add_button(text: String, callback: Callable, primary := true) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 54
	button.add_theme_font_override("font", TITLE_FONT)
	button.add_theme_font_size_override("font_size", 19)
	var fill := Color("#79eadc") if primary else Color("#434cb0")
	var border := Color("#27aeb4") if primary else Color("#9098eb")
	var ink := Color("#142442") if primary else Color.WHITE
	button.add_theme_stylebox_override("normal", _style(fill, border, false))
	button.add_theme_stylebox_override("hover", _style(fill.lightened(0.1), border, false))
	button.add_theme_stylebox_override("pressed", _style(fill.darkened(0.1), border, false))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	button.pressed.connect(callback)
	_content.add_child(button)
	return button

func _style(fill: Color, border: Color, roomy := true) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(3)
	box.set_corner_radius_all(19)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 20 if roomy else 4
	box.content_margin_bottom = 20 if roomy else 4
	box.shadow_color = Color(0.01, 0.01, 0.12, 0.55)
	box.shadow_size = 7
	box.shadow_offset = Vector2(0, 4)
	return box

func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
