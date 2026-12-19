package io.github.bishalsarkar77730.taskpulse

import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Locale

const val TOGETHER = 10 * MINUTE

const val RECENT = 10 * MINUTE

const val SETTLE = 2500L

const val HEARD_BY = 20_000L

const val REMEMBERED = 30 * MINUTE

const val GENERAL = "General"

const val EXPENSE = "expense"
const val BILL = "bill"
const val EMI = "emi"
const val SAVING = "saving"
const val LENT = "lent"

data class SpendItem(val kind: String, val id: String, val name: String, val amount: Double, val paid: List<String>)

data class SpendForm(
    val user: String, val symbol: String, val accounts: List<String>, val account: String,
    val categories: List<String>, val category: String, val items: List<SpendItem> = emptyList(),
    val notes: List<String> = emptyList(), val cards: List<String> = emptyList(),
)

data class SpendOp(
    val id: String, val user: String, val at: Long, val amount: Double,
    val category: String, val account: String, val note: String,
    val kind: String = EXPENSE, val item: String = "",
    val emiMonths: Int = 0, val emiRate: Double = 0.0, val emiFee: Double = 0.0,
)

val EMI_TENURES = listOf(3, 6, 9, 12, 18, 24)

data class EmiPlan(val monthly: Double, val total: Double, val interest: Double)

private fun cents(value: Double) = Math.round(value * 100) / 100.0

fun emiPlan(principal: Double, months: Int, rate: Double): EmiPlan {
    val n = months.coerceAtLeast(1)
    val r = rate / 12 / 100
    val emi = if (r == 0.0) principal / n else principal * r * Math.pow(1 + r, n.toDouble()) / (Math.pow(1 + r, n.toDouble()) - 1)
    val monthly = cents(emi)
    val total = cents(monthly * n)
    return EmiPlan(monthly, total, cents(total - principal))
}

fun emiLine(symbol: String, plan: EmiPlan, months: Int): String =
    "${moneyText(symbol, plan.monthly)} × $months months · total ${moneyText(symbol, plan.total)} " +
        if (plan.interest > 0) "(${moneyText(symbol, plan.interest)} interest)" else "(no interest)"

fun monthsOf(text: String): Int? = text.trim().toIntOrNull()?.takeIf { it in 1..60 }

fun rateOf(text: String): Double? {
    val clean = text.trim().replace(',', '.')
    if (clean.isEmpty()) return 0.0
    return clean.toDoubleOrNull()?.takeIf { it in 0.0..100.0 }
}

fun feeOf(text: String): Double? = if (Regex("""\s*0*[.,]?0*\s*""").matches(text)) 0.0 else amountOf(text)

data class Heard(val app: String, val stamp: String, val at: Long, val amount: Double, val payee: String?)

data class Payment(
    val id: String, val user: String, val at: Long, val amount: Double?, val payee: String? = null,
    val by: List<String> = emptyList(), val done: Boolean = false,
)

fun withHeard(payments: List<Payment>, heard: Heard, user: String, id: String): List<Payment> {
    val report = "${heard.app}|${heard.stamp}"
    fun near(p: Payment) = p.user == user && kotlin.math.abs(heard.at - p.at) <= TOGETHER
    if (payments.any { near(it) && it.amount == heard.amount && report in it.by }) return payments
    val known = payments.find { p -> near(p) && p.amount == heard.amount && p.by.none { it.startsWith("${heard.app}|") } }
        ?: payments.find { near(it) && it.amount == null && !it.done }
        ?: return payments + Payment(id, user, heard.at, heard.amount, heard.payee, listOf(report))
    val filled = known.copy(amount = heard.amount, payee = known.payee ?: heard.payee, by = known.by + report)
    return payments.map { if (it.id == known.id) filled else it }
}

class PinWatch {
    private var pinAt = 0L
    private var paidAt = 0L
    private var leftAt = 0L

    fun opened(at: Long, inside: Boolean, pin: Boolean) {
        if (pin) pinAt = at
        leftAt = if (inside) 0 else if (leftAt == 0L) at else leftAt
    }

    fun paid(at: Long) {
        paidAt = at
    }

    fun asked() {
        pinAt = 0
    }

    fun isDue(now: Long) = pinAt > paidAt && leftAt > 0 && now - leftAt >= HEARD_BY
}

fun isPinPage(screen: String?) = screen?.startsWith("org.npci.upi.security") == true

class Payments {
    var on = false
    var apps = setOf<String>()

    var user: String? = null

    var since = 0L
    var all = listOf<Payment>()

    private var showAt = 0L
    private var pins = PinWatch()
    private var inside = false

    val isActive get() = on && apps.isNotEmpty() && user != null
    val open get() = if (isActive) all.filter { !it.done && it.user == user } else emptyList()
    val next get() = open.run { firstOrNull { it.amount != null } ?: firstOrNull() }
    val mustNote get() = next?.amount != null

    fun set(on: Boolean, apps: Set<String>, now: Long) {
        if (on != this.on) {
            all = emptyList()
            pins = PinWatch()
            showAt = 0
            since = now
        }
        this.on = on
        this.apps = apps
    }

    fun hear(heard: Heard, now: Long, id: String): Boolean {
        val user = user
        if (!isActive || user == null || heard.at < since || now - heard.at > RECENT) return false
        val before = open.map { it.id to it.amount }
        val next = withHeard(all.filter { !it.done || now - it.at < REMEMBERED }, heard, user, id)
        if (next == all) return false
        all = next
        if (open.map { it.id to it.amount } != before) {
            pins.paid(now)
            showAt = now + SETTLE
        }
        return true
    }

    fun opened(app: String, screen: String?, at: Long) {
        if (!isActive) return
        val entered = app in apps && !inside
        inside = app in apps
        pins.opened(at, inside, inside && isPinPage(screen))
        if (entered && mustNote) showAt = at
    }

    fun unlocked(now: Long) {
        all = all.filter { it.amount != null || now - it.at < REMEMBERED }
        if (mustNote) showAt = now
    }

    fun later() {
        showAt = 0
    }

    fun asks(now: Long, id: String): Boolean {
        val user = user
        if (!isActive || user == null || !pins.isDue(now)) return false
        pins.asked()
        if (open.none { it.amount == null }) all = all + Payment(id, user, now, null)
        return true
    }

    fun isDue(now: Long) = mustNote && showAt in 1..now

    fun noted(id: String, amount: Double) {
        all = all.map { if (it.id == id) it.copy(amount = it.amount ?: amount, done = true) else it }
    }

    fun dismiss(id: String) {
        all = all.mapNotNull { if (it.id != id) it else if (it.amount == null) null else it.copy(done = true) }
    }
}

fun needsNote(category: String, note: String) = category == GENERAL && note.isBlank()

fun itemsFor(items: List<SpendItem>, kind: String, month: String) = items.filter { it.kind == kind }.sortedBy { month in it.paid }

private val notWords = Regex("""[^\p{L}\p{N}]+""")
private fun words(text: String) = text.lowercase().split(notWords).filter { word -> word.length > 2 && word.any { it.isLetter() } }.toSet()

fun suggestion(items: List<SpendItem>, payee: String?, amount: Double?, month: String): SpendItem? {
    val unpaid = items.filter { month !in it.paid }
    val name = words(payee.orEmpty())
    val named = unpaid.filter { item -> words(item.name).any { it in name } }
    return named.singleOrNull() ?: named.ifEmpty { unpaid }.filter { amount != null && it.amount == amount }.singleOrNull()
}

fun amountOf(text: String): Double? {
    var digits = text.filterNot { it.isWhitespace() }
    digits = if (Regex("""\d*,\d{1,2}""").matches(digits)) digits.replace(',', '.') else digits.replace(",", "")
    if (!Regex("""\d+\.?\d*|\.\d+""").matches(digits)) return null
    return (Math.round(digits.toDouble() * 100) / 100.0).takeIf { it > 0 && it < 1e12 }
}

fun moneyText(symbol: String, amount: Double): String =
    symbol + DecimalFormat(if (amount == Math.rint(amount)) "#,##0" else "#,##0.00", DecimalFormatSymbols(Locale.US)).format(amount)

fun withoutTaken(ops: List<SpendOp>, taken: List<SpendOp>): List<SpendOp> = ops - taken.toSet()

@Suppress("UNCHECKED_CAST")
private fun Any?.map() = this as? Map<String, Any?> ?: throw IllegalArgumentException("not a map")

private fun Any?.text() = this as? String ?: throw IllegalArgumentException("not text")
private fun Any?.texts() = (this as? List<*>).orEmpty().map { it.text() }

private fun Any?.time() = (this as? Number)?.toLong() ?: throw IllegalArgumentException("no time")
private fun Any?.number() = (this as? Number)?.toDouble() ?: throw IllegalArgumentException("no number")

fun spendFormOf(value: Any?): SpendForm = value.map().let {
    SpendForm(
        it["user"].text(), it["symbol"].text(), it["accounts"].texts(), it["account"].text(), it["categories"].texts(), it["category"].text(),
        (it["items"] as? List<*>).orEmpty().map { item ->
            item.map().run { SpendItem(get("kind").text(), get("id").text(), get("name").text(), get("amount").number(), get("paid").texts()) }
        },
        tidyNotes((it["notes"] as? List<*>).orEmpty().filterIsInstance<String>()),
        (it["cards"] as? List<*>).orEmpty().filterIsInstance<String>(),
    ).also { form -> require(form.categories.isNotEmpty() && form.accounts.isNotEmpty()) { "nothing to choose" } }
}

fun SpendForm.toMap() = mapOf(
    "user" to user, "symbol" to symbol, "accounts" to accounts, "account" to account, "categories" to categories, "category" to category,
    "items" to items.map { mapOf("kind" to it.kind, "id" to it.id, "name" to it.name, "amount" to it.amount, "paid" to it.paid) },
    "notes" to notes, "cards" to cards,
)

fun spendOpOf(value: Any?): SpendOp = value.map().let {
    SpendOp(
        it["id"].text(), it["user"].text(), it["at"].time(), it["amount"].number(), it["category"].text(), it["account"].text(),
        it["note"].text(), it["kind"] as? String ?: EXPENSE, it["item"] as? String ?: "",
        (it["emi_months"] as? Number)?.toInt() ?: 0, (it["emi_rate"] as? Number)?.toDouble() ?: 0.0,
        (it["emi_fee"] as? Number)?.toDouble() ?: 0.0,
    )
}

fun SpendOp.toMap() = mapOf(
    "id" to id, "user" to user, "at" to at, "amount" to amount, "category" to category, "account" to account, "note" to note,
    "kind" to kind, "item" to item, "emi_months" to emiMonths, "emi_rate" to emiRate, "emi_fee" to emiFee,
)

fun paymentOf(value: Any?): Payment = value.map().let {
    Payment(
        it["id"].text(), it["user"].text(), it["at"].time(), (it["amount"] as? Number)?.toDouble(), it["payee"] as? String,
        it["by"].texts(), it["done"] == true,
    )
}

fun Payment.toMap() = mapOf("id" to id, "user" to user, "at" to at, "amount" to amount, "payee" to payee, "by" to by, "done" to done)

const val PINS_MOST = 12

fun <T> pinnedFirst(options: List<T>, pinned: List<String>, key: (T) -> String): List<T> {
    val byKey = options.associateBy(key)
    val front = pinned.mapNotNull { byKey[it] }.distinct()
    return front + options.filter { it !in front }
}

fun togglePin(pinned: List<String>, key: String): List<String> =
    if (key in pinned) pinned - key else (pinned + key).takeLast(PINS_MOST)
