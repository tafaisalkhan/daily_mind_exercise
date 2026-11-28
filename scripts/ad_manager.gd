extends Node
## AdManager - Google AdMob integration (Poing AdMob Plugin v5)
## Banner (top & bottom toggled), Interstitial (every 3 levels)

# Google Official Test Ad Unit IDs (production IDs are loaded from gitignored res://admob_secrets.gd)
const ADMOB_APP_ID: String = "ca-app-pub-3940256099942544~3347511713"
const BANNER_AD_ID: String = "ca-app-pub-3940256099942544/6300978111"
const INTERSTITIAL_AD_ID: String = "ca-app-pub-3940256099942544/1033173712"
const REWARDED_AD_ID: String = "ca-app-pub-3940256099942544/5224354917"
const REWARDED_INTERSTITIAL_AD_ID: String = "ca-app-pub-3940256099942544/5354046379"

# Official Google AdMob Test Ad Unit IDs (100% Fill Rate on all test builds)
const TEST_BANNER_AD_ID: String = "ca-app-pub-3940256099942544/6300978111"
const TEST_INTERSTITIAL_AD_ID: String = "ca-app-pub-3940256099942544/1033173712"

static var instance: Node
static var is_initialized: bool = false
var _plugin_available: bool = false
var no_fill_this_launch := false
var gameplay_active := false
var is_showing_fullscreen_ad := false
var _banner_top_requested := false
var _banner_bottom_requested := false
var _banner_top_loaded := false
var _banner_bottom_loaded := false
var _completed_levels := 0
var _interstitial_due := false
var _interstitial_times: Array[int] = []

const INTERSTITIAL_EVERY_N_LEVELS := 3
const MIN_INTERSTITIAL_INTERVAL_MS := 120_000
const MAX_INTERSTITIALS_PER_HOUR := 10
const REWARDED_CACHE_MS := 55 * 60 * 1000

signal rewarded_readiness_changed
signal rewarded_video_completed
signal rewarded_video_unavailable(message: String)
signal rewarded_interstitial_completed
signal rewarded_interstitial_unavailable(message: String)

# Cached loaded ad objects
var _banner_view_top = null
var _banner_view_bottom = null
var _interstitial_ad = null
var _rewarded_ad: RewardedAd
var _showing_rewarded_ad: RewardedAd
var _rewarded_loaded_at := 0

# REQUIRED: Keep callbacks alive so Godot doesn't garbage collect them!
var _init_listener = null
var _banner_top_cb = null
var _banner_bottom_cb = null
var _interstitial_cb = null
var _rewarded_cb: RewardedAdLoadCallback

var banner_id: String = BANNER_AD_ID
var interstitial_id: String = INTERSTITIAL_AD_ID
var rewarded_id: String = REWARDED_AD_ID
var rewarded_interstitial_id: String = REWARDED_INTERSTITIAL_AD_ID

func _enter_tree() -> void:
	instance = self

func _load_local_ad_ids() -> void:
	if ResourceLoader.exists("res://admob_secrets.gd"):
		var secrets = load("res://admob_secrets.gd")
		if secrets != null:
			if "BANNER_AD_ID" in secrets and not str(secrets.BANNER_AD_ID).is_empty():
				banner_id = str(secrets.BANNER_AD_ID)
			if "INTERSTITIAL_AD_ID" in secrets and not str(secrets.INTERSTITIAL_AD_ID).is_empty():
				interstitial_id = str(secrets.INTERSTITIAL_AD_ID)
			if "REWARDED_AD_ID" in secrets and not str(secrets.REWARDED_AD_ID).is_empty():
				rewarded_id = str(secrets.REWARDED_AD_ID)
			print("[AdManager] Loaded local AdMob IDs from res://admob_secrets.gd")

func _ready() -> void:
	get_tree().scene_changed.connect(_on_scene_changed)
	no_fill_this_launch = not ProjectSettings.get_setting("monetization/ads_enabled", false)
	if OS.get_name() != "Android" or no_fill_this_launch:
		return
	_load_local_ad_ids()
	for unit_id in [banner_id, interstitial_id, rewarded_id]:
		if not unit_id.begins_with("ca-app-pub-") or unit_id.begins_with("ca-app-pub-3940256099942544/"):
			no_fill_this_launch = true
			return
	_plugin_available = Engine.has_singleton("PoingGodotAdMob")
	_init_admob.call_deferred()

func _on_scene_changed() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var active := scene.scene_file_path.get_file() in [
		"main.tscn", "game_type_level.tscn", "balloon_match.tscn",
		"sentence_train.tscn", "bird_memory.tscn", "bird_catch_bugs.tscn"
	]
	if active:
		GameState.played_this_launch = true
	set_gameplay_active(active)
	if not active:
		show_due_interstitial()
		show_banner()

func show_interstitial() -> void:
	show_due_interstitial()

func request_rewarded_hint(on_reward: Callable, _on_unavailable: Callable) -> void:
	# Gameplay hints remain a normal game action.
	if on_reward.is_valid():
		on_reward.call()

func _init_admob() -> void:
	if not _plugin_available:
		return
	_init_listener = OnInitializationCompleteListener.new()
	_init_listener.on_initialization_complete = func(_status: InitializationStatus) -> void:
		print("[AdManager] MobileAds native initialization complete!")
		is_initialized = true
		if _banner_top_requested:
			_load_banner_top()
		if _banner_bottom_requested:
			_load_banner_bottom()
		_load_interstitial()
		_load_rewarded()
	
	MobileAds.initialize(_init_listener)
	print("[AdManager] MobileAds.initialize() requested")

# =================== BANNER (TOP & BOTTOM) ===================

func _load_banner_top() -> void:
	if not is_initialized or _ads_suppressed() or gameplay_active or _banner_view_top != null:
		return

	_banner_view_top = AdView.new(banner_id, AdSize.BANNER, AdPosition.TOP)
	_banner_view_top.hide()
	_banner_top_cb = AdListener.new()
	_banner_top_cb.on_ad_loaded = func():
		_banner_top_loaded = true
		if _banner_view_top and _banner_top_requested and not gameplay_active and not _ads_suppressed():
			_banner_view_top.show()
	_banner_top_cb.on_ad_failed_to_load = func(error: LoadAdError):
		_discard_banner(true)
		_handle_load_failure(error)
	_banner_view_top.ad_listener = _banner_top_cb
	_banner_view_top.load_ad(AdRequest.new())

func _load_banner_bottom() -> void:
	if not is_initialized or _ads_suppressed() or gameplay_active or _banner_view_bottom != null:
		return

	_banner_view_bottom = AdView.new(banner_id, AdSize.BANNER, AdPosition.BOTTOM)
	_banner_view_bottom.hide()
	_banner_bottom_cb = AdListener.new()
	_banner_bottom_cb.on_ad_loaded = func():
		_banner_bottom_loaded = true
		if _banner_view_bottom and _banner_bottom_requested and not gameplay_active and not _ads_suppressed():
			_banner_view_bottom.show()
	_banner_bottom_cb.on_ad_failed_to_load = func(error: LoadAdError):
		_discard_banner(false)
		_handle_load_failure(error)
	_banner_view_bottom.ad_listener = _banner_bottom_cb
	_banner_view_bottom.load_ad(AdRequest.new())

func show_banner_top() -> void:
	_banner_top_requested = true
	if not _plugin_available or _ads_suppressed() or gameplay_active:
		return
	if _banner_view_top == null:
		if is_initialized:
			_load_banner_top()
	elif _banner_top_loaded:
		_banner_view_top.show()

func hide_banner_top() -> void:
	_banner_top_requested = false
	if _banner_view_top and _banner_view_top.has_method("hide"):
		_banner_view_top.hide()

func show_banner_bottom() -> void:
	_banner_bottom_requested = true
	if not _plugin_available or _ads_suppressed() or gameplay_active:
		return
	if _banner_view_bottom == null:
		if is_initialized:
			_load_banner_bottom()
	elif _banner_bottom_loaded:
		_banner_view_bottom.show()

func hide_banner_bottom() -> void:
	_banner_bottom_requested = false
	if _banner_view_bottom and _banner_view_bottom.has_method("hide"):
		_banner_view_bottom.hide()

func show_banner() -> void:
	if GameState.ads_removed:
		return
	show_banner_bottom()

func hide_banner() -> void:
	hide_banner_top()
	hide_banner_bottom()

func _discard_banner(top: bool) -> void:
	var view = _banner_view_top if top else _banner_view_bottom
	if view:
		view.hide()
		view.destroy()
	if top:
		_banner_top_loaded = false
		_banner_view_top = null
	else:
		_banner_bottom_loaded = false
		_banner_view_bottom = null

func remove_all_ads() -> void:
	hide_banner()
	_discard_banner(true)
	_discard_banner(false)
	if _interstitial_ad:
		_interstitial_ad.destroy()
		_interstitial_ad = null
	if _rewarded_ad:
		_rewarded_ad.destroy()
		_rewarded_ad = null
	rewarded_readiness_changed.emit()
	print("[AdManager] All ads removed and cached views destroyed.")

# =================== INTERSTITIAL ===================

func _load_interstitial() -> void:
	if not is_initialized or _ads_suppressed():
		return

	var loader := InterstitialAdLoader.new()
	_interstitial_cb = InterstitialAdLoadCallback.new()

	_interstitial_cb.on_ad_loaded = func(ad: InterstitialAd) -> void:
		if _ads_suppressed():
			ad.destroy()
			return
		_interstitial_ad = ad
		print("[AdManager] Interstitial Ad loaded!")
		ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func():
			is_showing_fullscreen_ad = false
			_interstitial_ad = null
			_load_interstitial()
		ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_err):
			is_showing_fullscreen_ad = false
			_interstitial_ad = null
			_load_interstitial()

	_interstitial_cb.on_ad_failed_to_load = _handle_load_failure

	loader.load(interstitial_id, AdRequest.new(), _interstitial_cb)

func _ads_suppressed() -> bool:
	return GameState.ads_removed or no_fill_this_launch

func _handle_load_failure(error: LoadAdError) -> void:
	if error.code == 3:
		no_fill_this_launch = true
		remove_all_ads.call_deferred()

func set_gameplay_active(active: bool) -> void:
	var changed := gameplay_active != active
	gameplay_active = active
	if active:
		hide_banner()
	if changed:
		rewarded_readiness_changed.emit()

func record_level_completed(completed_level: int) -> void:
	_completed_levels += 1
	_interstitial_due = completed_level > 1 and _completed_levels % INTERSTITIAL_EVERY_N_LEVELS == 0

func show_due_interstitial() -> void:
	if not _interstitial_due:
		return
	_interstitial_due = false
	if not _plugin_available or _ads_suppressed() or gameplay_active or is_showing_fullscreen_ad or not _interstitial_ad:
		return
	var now := Time.get_ticks_msec()
	while not _interstitial_times.is_empty() and now - _interstitial_times[0] >= 3_600_000:
		_interstitial_times.pop_front()
	if _interstitial_times.size() >= MAX_INTERSTITIALS_PER_HOUR:
		return
	if not _interstitial_times.is_empty() and now - _interstitial_times.back() < MIN_INTERSTITIAL_INTERVAL_MS:
		return
	_interstitial_times.append(now)
	is_showing_fullscreen_ad = true
	_interstitial_ad.show()

func is_rewarded_ready() -> bool:
	return _rewarded_ad != null and _showing_rewarded_ad == null and not _ads_suppressed() \
		and not gameplay_active and Time.get_ticks_msec() - _rewarded_loaded_at < REWARDED_CACHE_MS

func _load_rewarded() -> void:
	if not is_initialized or _ads_suppressed() or not Engine.has_singleton("PoingGodotAdMobRewardedAd"):
		return
	_rewarded_cb = RewardedAdLoadCallback.new()
	_rewarded_cb.on_ad_loaded = func(ad: RewardedAd) -> void:
		if _ads_suppressed():
			ad.destroy()
			return
		_rewarded_ad = ad
		_rewarded_loaded_at = Time.get_ticks_msec()
		rewarded_readiness_changed.emit()
		get_tree().create_timer(REWARDED_CACHE_MS / 1000.0).timeout.connect(_expire_rewarded.bind(_rewarded_loaded_at))
	_rewarded_cb.on_ad_failed_to_load = func(_error: LoadAdError) -> void:
		no_fill_this_launch = true
		remove_all_ads.call_deferred()
	RewardedAdLoader.new().load(rewarded_id, AdRequest.new(), _rewarded_cb)

func _expire_rewarded(load_time: int) -> void:
	if _rewarded_ad == null or load_time != _rewarded_loaded_at:
		return
	_rewarded_ad.destroy()
	_rewarded_ad = null
	rewarded_readiness_changed.emit()
	_load_rewarded()

func show_rewarded_video(on_reward: Callable = Callable()) -> bool:
	if not is_rewarded_ready():
		rewarded_video_unavailable.emit("No rewarded ad is available.")
		return false
	var ad := _rewarded_ad
	var ad_instance_id := ad.get_instance_id()
	_rewarded_ad = null
	_showing_rewarded_ad = ad
	is_showing_fullscreen_ad = true
	rewarded_readiness_changed.emit()
	var result := {"earned": false}
	var listener := OnUserEarnedRewardListener.new()
	listener.on_user_earned_reward = func(_item: RewardedItem) -> void:
		result.earned = true
	ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func():
		_finish_rewarded(ad_instance_id, result.earned, on_reward)
	ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_error):
		_finish_rewarded(ad_instance_id, false, on_reward)
	ad.show(listener)
	return true

func _finish_rewarded(ad_instance_id: int, earned: bool, on_reward: Callable) -> void:
	if _showing_rewarded_ad == null or _showing_rewarded_ad.get_instance_id() != ad_instance_id:
		return
	_showing_rewarded_ad.destroy()
	_showing_rewarded_ad = null
	is_showing_fullscreen_ad = false
	if earned:
		if on_reward.is_valid():
			on_reward.call()
		else:
			rewarded_video_completed.emit()
	else:
		rewarded_video_unavailable.emit("The ad ended before a reward was earned.")
	_load_rewarded()

func show_rewarded_interstitial() -> bool:
	rewarded_interstitial_unavailable.emit("Rewarded interstitial is disabled.")
	return false
