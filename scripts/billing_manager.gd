extends Node

const REMOVE_ADS_PRODUCT := "remove_ads"
const COIN_PACKS := {"coins_1000": 1000, "coins_2000": 2000, "coins_3000": 3000}
const COFFEE_PRODUCT := "cofee"
const BASE_USD_PRICES := {
	REMOVE_ADS_PRODUCT: "$4.99",
	COFFEE_PRODUCT: "$1.99",
	"coins_1000": "$0.99",
	"coins_2000": "$1.29",
	"coins_3000": "$1.99",
}

signal status_changed(message: String)
signal ads_removed_changed(removed: bool)
signal catalog_changed
signal purchase_delivered(product_id: String, coins: int)

var _client: BillingClient
var _products: Dictionary = {}
var _purchasing := false
var _restore_requested := false
var _consuming: Dictionary = {}

func _ready() -> void:
	if OS.get_name() != "Android" or not Engine.has_singleton("GodotGooglePlayBilling"):
		return
	_client = BillingClient.new()
	add_child(_client)
	_client.connected.connect(_on_connected)
	_client.disconnected.connect(_on_disconnected)
	_client.connect_error.connect(func(_code: int, message: String): status_changed.emit(message))
	_client.query_product_details_response.connect(_on_product_details)
	_client.query_purchases_response.connect(_on_purchases)
	_client.on_purchase_updated.connect(_on_purchase_updated)
	_client.consume_purchase_response.connect(_on_consumed)
	_client.start_connection()

func _query_catalog() -> void:
	_client.query_product_details(PackedStringArray(["remove_ads", "cofee", "coins_1000", "coins_2000", "coins_3000"]), BillingClient.ProductType.INAPP)

func _offer_for(id: String) -> Dictionary:
	var product: Dictionary = _products.get(id, {})
	var offers: Array = product.get("one_time_purchase_offer_details_list", [])
	return offers.front() if not offers.is_empty() else {}

func price_for(id: String) -> String:
	var localized_price := str(_offer_for(id).get("formatted_price", ""))
	return BASE_USD_PRICES.get(id, "") if localized_price.is_empty() else localized_price

func purchase_remove_ads() -> void:
	purchase_product(REMOVE_ADS_PRODUCT)

func purchase_product(id: String) -> void:
	if _purchasing or (id == REMOVE_ADS_PRODUCT and GameState.ads_removed):
		return
	if _client == null:
		status_changed.emit("Purchases are available through Google Play on Android.")
		return
	if not _client.is_ready():
		_client.start_connection()
		status_changed.emit("Connecting to Google Play. Try again in a moment.")
		return
	if not _products.has(id):
		_query_catalog()
		status_changed.emit("This item is not available in Google Play yet.")
		return
	var offer := _offer_for(id)
	var result := _client.purchase(id, str(offer.get("purchase_option_id", "")), str(offer.get("offer_id", "")))
	_purchasing = int(result.get("response_code", -1)) == BillingClient.BillingResponseCode.OK
	if not _purchasing:
		status_changed.emit(str(result.get("debug_message", "Could not start purchase.")))

func restore_purchases() -> void:
	if _client == null or not _client.is_ready():
		status_changed.emit("Connect to Google Play to restore purchases.")
		return
	_restore_requested = true
	status_changed.emit("Checking purchases…")
	_client.query_purchases(BillingClient.ProductType.INAPP)

func _on_connected() -> void:
	_query_catalog()
	_client.query_purchases(BillingClient.ProductType.INAPP)

func _on_disconnected() -> void:
	_purchasing = false
	_products.clear()
	_consuming.clear()
	catalog_changed.emit()

func _on_product_details(response: Dictionary) -> void:
	if int(response.get("response_code", -1)) != BillingClient.BillingResponseCode.OK:
		return
	_products.clear()
	for product: Dictionary in response.get("product_details", []):
		_products[str(product.get("product_id", ""))] = product
	catalog_changed.emit()

func _on_purchases(response: Dictionary) -> void:
	var report_restore := _restore_requested
	_restore_requested = false
	if int(response.get("response_code", -1)) != BillingClient.BillingResponseCode.OK:
		status_changed.emit(str(response.get("debug_message", "Could not check purchases.")))
		return
	for purchase: Dictionary in response.get("purchases", []):
		_process_purchase(purchase, true)
	if report_restore:
		status_changed.emit("Ads are permanently removed." if GameState.ads_removed else "No Remove Ads purchase found.")

func _on_purchase_updated(response: Dictionary) -> void:
	_purchasing = false
	var code := int(response.get("response_code", -1))
	if code == BillingClient.BillingResponseCode.USER_CANCELED:
		return
	if code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED:
		restore_purchases()
		return
	if code != BillingClient.BillingResponseCode.OK:
		status_changed.emit(str(response.get("debug_message", "Purchase failed.")))
		return
	for purchase: Dictionary in response.get("purchases", []):
		_process_purchase(purchase, false)

func _process_purchase(purchase: Dictionary, restoring: bool) -> void:
	if int(purchase.get("purchase_state", -1)) != BillingClient.PurchaseState.PURCHASED:
		if not restoring:
			status_changed.emit("Payment is pending in Google Play.")
		return
	var token := str(purchase.get("purchase_token", ""))
	if token.is_empty():
		return
	var ids: Array = Array(purchase.get("product_ids", PackedStringArray()))
	if REMOVE_ADS_PRODUCT in ids:
		var already_owned := GameState.ads_removed
		if not already_owned:
			GameState.ads_removed = true
			if GameState.save_progress() != OK:
				GameState.ads_removed = false
				status_changed.emit("Could not save your purchase. Try Restore Purchases.")
				return
			AdManager.remove_all_ads()
			ads_removed_changed.emit(true)
		if not bool(purchase.get("is_acknowledged", false)):
			_client.acknowledge_purchase(token)
		return
	var recognized := false
	var coins := 0
	for id: String in ids:
		if id == COFFEE_PRODUCT or COIN_PACKS.has(id):
			recognized = true
			coins += int(COIN_PACKS.get(id, 0)) * maxi(1, int(purchase.get("quantity", 1)))
	if not recognized:
		return
	var key := token.sha256_text()
	if not GameState.delivered_purchase_tokens.has(key):
		GameState.delivered_purchase_tokens.append(key)
		GameState.coins += coins
		if GameState.save_progress() != OK:
			GameState.delivered_purchase_tokens.pop_back()
			GameState.coins -= coins
			status_changed.emit("Could not save your purchase. Try Restore Purchases.")
			return
		purchase_delivered.emit(str(ids.front()), coins)
	if not _consuming.has(token):
		_consuming[token] = true
		_client.consume_purchase(token)

func _on_consumed(response: Dictionary) -> void:
	var token := str(response.get("purchase_token", ""))
	if token.is_empty():
		_consuming.clear()
	else:
		_consuming.erase(token)
