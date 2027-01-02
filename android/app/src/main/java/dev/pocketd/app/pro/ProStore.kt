package dev.pocketd.app.pro

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.time.Period
import dev.pocketd.app.BuildConfig
import dev.pocketd.app.domain.pro.OwnershipCheck
import androidx.core.content.edit

/** One thing the paywall can sell. Prices are the strings Google Play returns; never write one by hand. */
data class Plan(
    val productId: String,
    val price: String,
    val priceMicros: Long,
    val currency: String,
    /** ISO 8601 length of one billing period ("P1M", "P1Y"), or null for a one-time purchase. */
    val period: String?,
    /** Free trial Google Play offers this account, in days. 0 when there is none. */
    val trialDays: Int,
    internal val details: ProductDetails,
    internal val offerToken: String?,
)

sealed interface PlansState {
    data object Loading : PlansState
    data class Ready(val plans: List<Plan>) : PlansState
    /** No Play Store, no network, or the products don't exist in the Play Console yet. */
    data object Unavailable : PlansState
}

enum class PurchaseOutcome { Bought, Pending, Cancelled, Failed }

private val Purchase.ids: List<String> get() = productsList.map { it.productId }

/** Google Play purchases and the Pro entitlement. Create one per process. */
class ProStore(
    context: Context,
    private val subscriptionIds: List<String>,
    private val lifetimeIds: List<String>,
) : PurchasesUpdatedListener {
    private val prefs = context.getSharedPreferences("pro", Context.MODE_PRIVATE)
    private var forced: Boolean? = null
    private var active: List<Purchase> = emptyList()
    private val ownership = OwnershipCheck()

    // The last verified answer, so Pro keeps working offline.
    private val _isPro = MutableStateFlow(prefs.getBoolean("owned", false))
    val isPro: StateFlow<Boolean> = _isPro.asStateFlow()
    /** A cached purchase can keep a feature working offline. Only a successful query can identify a free account. */
    private val _verified = MutableStateFlow<Boolean?>(null)
    val verified = _verified.asStateFlow()
    private val _busy = MutableStateFlow(false)
    val busy = _busy.asStateFlow()

    private val _plans = MutableStateFlow<PlansState>(PlansState.Loading)
    val plans: StateFlow<PlansState> = _plans.asStateFlow()

    private val _outcome = MutableStateFlow<PurchaseOutcome?>(null)
    val outcome: StateFlow<PurchaseOutcome?> = _outcome.asStateFlow()
    fun outcomeShown() { _outcome.value = null }

    private val client = BillingClient.newBuilder(context.applicationContext)
        .setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    init { connect() }

    /** Debug builds only: pretend Pro is owned or not, whatever Google Play says. */
    @Synchronized fun force(pro: Boolean?) {
        if (!BuildConfig.DEBUG) return
        ownership.begin()
        forced = pro
        _isPro.value = pro ?: prefs.getBoolean("owned", false)
        _verified.value = pro
    }

    /** Call when the paywall opens and when the app returns to the foreground. */
    @Synchronized fun refresh() {
        // Returning from Play can foreground the app during checkout. Its own purchase query comes first.
        if (_busy.value) return
        if (!client.isReady) { invalidateOwnership(); return connect() }
        loadPurchases()
        loadPlans()
    }

    @Synchronized private fun invalidateOwnership(): Long {
        val ticket = ownership.begin()
        _verified.value = forced
        return ticket
    }

    private fun disconnected() {
        invalidateOwnership()
        _plans.value = PlansState.Unavailable
        _busy.value = false
    }

    /** "Restore purchases". Google Play already knows what the account owns, so this only asks again. */
    fun restore(done: (Boolean?) -> Unit) {
        if (_busy.value) return
        if (!client.isReady) { invalidateOwnership(); connect(); return done(null) }
        _busy.value = true
        loadPurchases { ok -> _busy.value = false; done(if (ok) _verified.value else null) }
    }

    fun retry() {
        _plans.value = PlansState.Loading
        refresh()
    }

    fun buy(activity: Activity, plan: Plan) {
        if (!_busy.compareAndSet(false, true)) return
        invalidateOwnership()
        val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(plan.details)
        plan.offerToken?.let(item::setOfferToken)
        val flow = BillingFlowParams.newBuilder()
        // Moving between monthly and annual replaces the old subscription instead of adding a second one.
        val current = active.firstOrNull { p -> p.ids.any { it in subscriptionIds } && plan.productId !in p.ids }
        if (plan.period != null && current != null) {
            flow.setSubscriptionUpdateParams(
                BillingFlowParams.SubscriptionUpdateParams.newBuilder().setOldPurchaseToken(current.purchaseToken).build(),
            )
            item.setSubscriptionProductReplacementParams(
                BillingFlowParams.ProductDetailsParams.SubscriptionProductReplacementParams.newBuilder()
                    .setOldProductId(current.ids.first())
                    .setReplacementMode(BillingFlowParams.ProductDetailsParams.SubscriptionProductReplacementParams.ReplacementMode.WITH_TIME_PRORATION)
                    .build(),
            )
        }
        val result = runCatching { client.launchBillingFlow(activity, flow.setProductDetailsParamsList(listOf(item.build())).build()) }.getOrElse {
            _busy.value = false; _outcome.value = PurchaseOutcome.Failed; return
        }
        if (result.responseCode != BillingResponseCode.OK) finish(result, null)
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: List<Purchase>?) = finish(result, purchases)

    private fun finish(result: BillingResult, purchases: List<Purchase>?) {
        val outcome = when (result.responseCode) {
            BillingResponseCode.OK ->
                if (purchases.orEmpty().any { p -> p.purchaseState == Purchase.PurchaseState.PURCHASED && p.ids.any { it in lifetimeIds || it in subscriptionIds } }) PurchaseOutcome.Bought
                else PurchaseOutcome.Pending
            BillingResponseCode.USER_CANCELED -> PurchaseOutcome.Cancelled
            BillingResponseCode.ITEM_ALREADY_OWNED -> PurchaseOutcome.Bought
            else -> PurchaseOutcome.Failed
        }
        loadPurchases { ok ->
            _busy.value = false
            _outcome.value = if (outcome == PurchaseOutcome.Bought && (!ok || _verified.value != true)) PurchaseOutcome.Failed else outcome
        }
    }

    private fun connect() {
        if (client.connectionState == BillingClient.ConnectionState.CONNECTING) return
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                if (result.responseCode == BillingResponseCode.OK) { loadPurchases(); loadPlans() }
                else disconnected()
            }
            override fun onBillingServiceDisconnected() = disconnected()
        })
    }

    private fun loadPlans() {
        val found = mutableListOf<Plan>()
        var waiting = 0
        fun ask(ids: List<String>, type: String) {
            if (ids.isEmpty()) return
            waiting++
            val products = ids.map { QueryProductDetailsParams.Product.newBuilder().setProductId(it).setProductType(type).build() }
            client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(products).build()) { _, result ->
                synchronized(found) {
                    found += result.productDetailsList.mapNotNull(::plan)
                    if (--waiting == 0) {
                        val order = subscriptionIds + lifetimeIds
                        _plans.value = if (found.isEmpty()) PlansState.Unavailable
                        else PlansState.Ready(found.sortedBy { order.indexOf(it.productId) })
                    }
                }
            }
        }
        synchronized(found) {
            ask(subscriptionIds, ProductType.SUBS)
            ask(lifetimeIds, ProductType.INAPP)
        }
    }

    private fun plan(d: ProductDetails): Plan? {
        d.oneTimePurchaseOfferDetails?.let {
            return Plan(d.productId, it.formattedPrice, it.priceAmountMicros, it.priceCurrencyCode, null, 0, d, it.offerToken)
        }
        // Play lists only the offers this account may use. Prefer the one with the longest free trial.
        val offer = d.subscriptionOfferDetails?.maxByOrNull { o -> o.pricingPhases.pricingPhaseList.sumOf(::trialDays) } ?: return null
        val phases = offer.pricingPhases.pricingPhaseList
        val regular = phases.last()
        return Plan(d.productId, regular.formattedPrice, regular.priceAmountMicros, regular.priceCurrencyCode,
            regular.billingPeriod, phases.sumOf(::trialDays), d, offer.offerToken)
    }

    private fun trialDays(phase: ProductDetails.PricingPhase): Int {
        if (phase.priceAmountMicros != 0L) return 0
        val p = runCatching { Period.parse(phase.billingPeriod) }.getOrNull() ?: return 0
        return (p.toTotalMonths() * 30 + p.days).toInt() * maxOf(1, phase.billingCycleCount)
    }

    private fun loadPurchases(done: (Boolean) -> Unit = {}) {
        val ticket = invalidateOwnership()
        val owned = mutableListOf<Purchase>()
        val types = listOfNotNull(ProductType.INAPP.takeIf { lifetimeIds.isNotEmpty() }, ProductType.SUBS.takeIf { subscriptionIds.isNotEmpty() })
        var waiting = types.size
        var failed = false
        for (type in types) {
            client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build()) { result, purchases ->
                synchronized(owned) {
                    if (result.responseCode != BillingResponseCode.OK) failed = true
                    owned += purchases
                    if (--waiting == 0) {
                        done(settle(ticket, owned, complete = !failed))
                    }
                }
            }
        }
    }

    /** Only the current complete query can change access. Pending approvals do not unlock Pro. */
    @Synchronized private fun settle(ticket: Long, purchases: List<Purchase>, complete: Boolean): Boolean {
        val ours = subscriptionIds + lifetimeIds
        val relevant = purchases.filter { p -> p.ids.any { it in ours } }
        val purchased = relevant.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        val unresolved = purchased.size != relevant.size || purchases.any { it.ids.isEmpty() }
        return ownership.accept(ticket, complete, purchased.isNotEmpty(), unresolved) { owns ->
            active = purchased
            // Google refunds a purchase that isn't acknowledged within three days.
            active.filterNot { it.isAcknowledged }.forEach {
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(it.purchaseToken).build()) {}
            }
            prefs.edit { putBoolean("owned", owns) }
            _isPro.value = forced ?: owns
            _verified.value = forced ?: owns
        }
    }
}
