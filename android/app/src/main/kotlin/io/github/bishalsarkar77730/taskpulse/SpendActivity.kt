package io.github.bishalsarkar77730.taskpulse

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.text.format.DateUtils
import android.util.Log
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class SpendActivity : Activity() {
    companion object {
        private var shown: SpendActivity? = null
        val isOpen get() = shown != null

        private var draft: Draft? = null

        fun intent(context: Context): Intent = Intent(context, SpendActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)

        fun refresh() = shown?.refresh()
    }

    private data class Draft(
        val payment: String, val amount: String, val note: String, val kind: String, val item: String?, val category: String, val account: String,
    )

    private lateinit var amount: EditText
    private lateinit var note: EditText
    private var payment: Payment? = null
    private var month = ""
    private var kind = EXPENSE
    private var item: SpendItem? = null
    private var category = ""
    private var payee = ""
    private var account = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        SpendStore.init(this)
        WorkStore.init(this)
        onBack(::leave)
        showNext()
    }

    private fun showNext() {
        val next = SpendStore.next ?: return finish()
        val form = SpendStore.form ?: return finish()
        payment = next
        try {
            build(next, form)
        } catch (e: Exception) {
            Log.w("Spending", "No form: ${e.javaClass.simpleName}")
            SpendStore.dismiss(next)
            finish()
        }
    }

    private fun refresh() {
        val next = SpendStore.next
        if (next == payment) return
        if (next?.amount == null && next?.id != payment?.id) return finish()
        if (next?.id == payment?.id) keepDraft()
        showNext()
    }

    private fun build(payment: Payment, form: SpendForm) {
        setContentView(R.layout.spend_form)
        val known = payment.amount
        val paidAt = Date(payment.at)
        month = SimpleDateFormat("yyyy-MM", Locale.US).format(paidAt)
        val time = SimpleDateFormat(if (DateUtils.isToday(payment.at)) "h:mm a" else "d MMM, h:mm a", Locale.US).format(paidAt)
        findViewById<TextView>(R.id.spend_title).text = if (known == null) "Did you just pay?" else "What was this payment for?"
        findViewById<TextView>(R.id.spend_about).text =
            if (known == null) "You entered your UPI PIN, at $time or a little earlier." else "${SpendStore.title(payment)}, $time."
        findViewById<TextView>(R.id.spend_symbol).text = form.symbol.trim()
        amount = findViewById(R.id.spend_amount)
        note = findViewById(R.id.spend_note)

        val saved = draft?.takeIf { it.payment == payment.id }
        amount.setText(saved?.amount?.ifBlank { null } ?: known?.let(::plain).orEmpty())
        amount.setSelection(amount.text.length)
        payee = payment.payee.orEmpty()
        note.setText(saved?.note.orEmpty())
        kind = saved?.kind ?: EXPENSE
        item = form.items.find { it.id == saved?.item && it.kind == kind }
        category = choose(R.id.spend_categories, form.categories, saved?.category ?: form.category) {
            category = it
            noteError(null)
            hint()
        }
        account = choose(R.id.spend_accounts, form.accounts, saved?.account ?: form.account) { account = it }
        findViewById<View>(R.id.spend_from).visibility = if (form.accounts.size < 2) View.GONE else View.VISIBLE
        amount.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(text: Editable) = compare(form)
            override fun beforeTextChanged(text: CharSequence, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(text: CharSequence, start: Int, before: Int, count: Int) = Unit
        })
        showKind(form)
        suggest(suggestion(form.items, payment.payee, known, month), form)

        findViewById<View>(R.id.spend_save).setOnClickListener { save(payment) }
        note.setOnEditorActionListener { _, action, _ -> (action == EditorInfo.IME_ACTION_DONE).also { if (it) save(payment) } }
        findViewById<View>(R.id.spend_money).setOnClickListener { openMoney() }
        findViewById<Button>(R.id.spend_not).run {
            if (known == null) {
                text = "No, I only checked"
                setBackgroundResource(R.drawable.screen_quiet)
                setTextColor(getColor(R.color.widget_text))
                setOnClickListener { dismiss(payment) }
            } else {
                text = "This wasn't a payment"
                setOnClickListener { confirm(payment) }
            }
        }

        if (resources.configuration.run { screenHeightDp / fontScale } < 480) {
            val buttons = findViewById<LinearLayout>(R.id.spend_buttons)
            (buttons.parent as LinearLayout).removeView(buttons)
            findViewById<LinearLayout>(R.id.spend_fields).addView(buttons)
        }
        keepClear(findViewById(R.id.spend_root))
        (findViewById<View>(R.id.spend_fields).parent as View).addOnLayoutChangeListener { _, _, top, _, bottom, _, oldTop, _, oldBottom ->
            if (bottom - top < oldBottom - oldTop && note.hasFocus()) revealNote()
        }
        window.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
                if (known == null) WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE else WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN,
        )
        if (known == null) amount.requestFocus()
    }

    private fun plain(amount: Double) = moneyText("", amount).replace(",", "")

    private fun choose(id: Int, options: List<String>, chosen: String, onChange: (String) -> Unit): String {
        val first = chosen.takeIf { it in options } ?: options.first()
        fill(id, listOf(first) + (options - first), { it }, first, onChange)
        return first
    }

    private fun <T> fill(id: Int, options: List<T>, label: (T) -> String, chosen: T?, onChange: (T) -> Unit) {
        val group = findViewById<RadioGroup>(id)
        group.setOnCheckedChangeListener(null)
        group.removeAllViews()
        options.forEachIndexed { i, option ->
            val button = layoutInflater.inflate(R.layout.spend_choice, group, false) as RadioButton
            button.id = i + 1
            button.text = label(option)
            group.addView(button)
        }
        val at = options.indexOf(chosen)
        if (at >= 0) group.check(at + 1) else group.clearCheck()
        group.setOnCheckedChangeListener { _, checked -> options.getOrNull(checked - 1)?.let(onChange) }
    }

    private val names = mapOf(EXPENSE to "Expense", BILL to "Bill", EMI to "EMI", SAVING to "Saving", LENT to "Money lent")
    private fun label(item: SpendItem, symbol: String) =
        "${item.name}, ${moneyText(symbol, item.amount)}" + if (month in item.paid) ", paid this month" else ""

    private fun suggest(found: SpendItem?, form: SpendForm) = findViewById<Button>(R.id.spend_suggestion).run {
        visibility = if (found == null || item != null) View.GONE else View.VISIBLE
        if (found == null) return@run
        text = "${found.name}, ${moneyText(form.symbol, found.amount)}, not paid yet"
        setOnClickListener {
            kind = found.kind
            item = found
            showKind(form)
            planned(form)
            visibility = View.GONE
        }
    }

    private fun showKind(form: SpendForm) {
        val kinds = names.keys.filter { kind -> kind == EXPENSE || kind == LENT || form.items.any { it.kind == kind } }
        fill(R.id.spend_kinds, kinds, { names.getValue(it) }, kind) {
            kind = it
            item = null
            show(form)
        }
        show(form)
    }

    private fun show(form: SpendForm) {
        fun visible(id: Int, on: Boolean) {
            findViewById<View>(id).visibility = if (on) View.VISIBLE else View.GONE
        }
        val plain = kind == EXPENSE || kind == LENT
        visible(R.id.spend_expense, kind == EXPENSE)
        visible(R.id.spend_noting, plain)
        visible(R.id.spend_items, !plain)
        say(null)
        noteError(null)
        findViewById<TextView>(R.id.spend_note_label).text = if (kind == LENT) "Lent to" else "Description"
        if (kind == LENT && note.text.isBlank()) note.run { setText(payee); setSelection(text.length) }
        if (kind == EXPENSE && payee.isNotEmpty() && note.text.toString() == payee) note.setText("")
        hint()
        if (plain) return
        fill(R.id.spend_items, itemsFor(form.items, kind, month), { label(it, form.symbol) }, item) {
            if (month in it.paid) return@fill separately(it, form)
            item = it
            planned(form)
        }
        planned(form)
    }

    private fun hint() {
        note.hint = when {
            kind == LENT -> "Name"
            category == GENERAL -> "What was it for?"
            else -> payee.ifEmpty { "Optional" }
        }
    }

    private fun separately(paid: SpendItem, form: SpendForm) {
        kind = EXPENSE
        item = null
        showKind(form)
        note.run { setText(paid.name); setSelection(text.length) }
        say("${paid.name} is already paid this month, so this is noted as a separate expense.")
    }

    private fun planned(form: SpendForm) {
        if (amount.text.isBlank()) item?.let { amount.setText(plain(it.amount)) }
        compare(form)
    }

    private fun compare(form: SpendForm) {
        val item = item ?: return
        val typed = amountOf(amount.text.toString())
        val plan = moneyText(form.symbol, item.amount)
        say(
            when {
                typed == null || typed == item.amount -> null
                item.kind == EMI -> "$plan is planned, and an EMI always counts as planned. You can change it in Money."
                else -> "$plan is planned. What you paid is noted, and the plan stays as it is."
            },
        )
    }

    private fun say(text: String?) = findViewById<TextView>(R.id.spend_hint).run {
        this.text = text
        visibility = if (text == null) View.GONE else View.VISIBLE
    }

    private fun noteError(text: String?) = findViewById<TextView>(R.id.spend_note_error).run {
        this.text = text
        visibility = if (text == null) View.GONE else View.VISIBLE
    }

    private fun revealNote() = reveal(findViewById<View>(R.id.spend_note_error).takeIf { it.visibility == View.VISIBLE } ?: note)

    private fun reveal(view: View) {
        view.post { view.requestRectangleOnScreen(Rect(0, 0, view.width, view.height + (12 * resources.displayMetrics.density).toInt())) }
    }

    private fun save(payment: Payment) {
        val value = amountOf(amount.text.toString())
        val about = note.text.toString().trim()
        val item = item
        val amountError = findViewById<TextView>(R.id.spend_error)
        amountError.visibility = if (value == null) View.VISIBLE else View.GONE
        val problem = when {
            kind == EXPENSE && needsNote(category, about) -> "Say what it was for."
            kind == LENT && about.isEmpty() -> "Say who you lent it to."
            else -> null
        }
        noteError(problem)
        if (value == null) return amount.requestFocus().let { reveal(amountError) }
        if (problem != null) return note.requestFocus().let { revealNote() }
        if (kind != EXPENSE && kind != LENT && item == null) return say("Choose one of them.")
        val id = payment.id
        SpendStore.note(
            payment,
            SpendOp(id, payment.user, payment.at, value, if (kind == EXPENSE) category else "", account, item?.name ?: about.ifEmpty { payee }, kind, item?.id.orEmpty()),
        )
    }

    private fun dismiss(payment: Payment) = SpendStore.dismiss(payment)

    private fun confirm(payment: Payment) {
        AlertDialog.Builder(this).setTitle("Not a payment?")
            .setMessage("Nothing is written down then. Right for money moved between your own accounts, or if you have noted it in Money already.")
            .setPositiveButton("Don't note it") { _, _ -> dismiss(payment) }
            .setNegativeButton("Go back", null).show()
    }

    private fun openMoney() = startActivity(
        LaunchAction.intent(
            this,
            when (kind) {
                BILL, SAVING -> "money_plans"
                EMI, LENT -> "money_loans"
                else -> "money_expenses"
            },
        ),
    )

    private fun leave() {
        keepDraft()
        goHome()
    }

    private fun keepDraft() {
        val payment = payment ?: return
        if (::amount.isInitialized) {
            draft = Draft(payment.id, amount.text.toString(), note.text.toString(), kind, item?.id, category, account)
        }
    }

    @Deprecated("Newer versions use onBack")
    override fun onBackPressed() = leave()

    override fun onStart() {
        super.onStart()
        shown = this
    }

    override fun onStop() {
        super.onStop()
        if (isChangingConfigurations) return keepDraft()
        if (!isFinishing) keepDraft()
        finish()
        if (shown === this) shown = null
    }
}
