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
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.TextView
import android.widget.Toast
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
        val emi: Boolean = false, val tenure: Int = 12, val custom: String = "", val rate: String = "", val fee: String = "",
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
    private var notes = listOf<String>()
    private var suggested: String? = null
    private var cards = listOf<String>()
    private var symbol = ""
    private var emi = false
    private var tenure = 12
    private lateinit var custom: EditText
    private lateinit var rate: EditText
    private lateinit var fee: EditText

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
        notes = form.notes
        note.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(text: Editable) = showTab()
            override fun beforeTextChanged(text: CharSequence, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(text: CharSequence, start: Int, before: Int, count: Int) = Unit
        })
        note.setOnKeyListener { _, code, event -> code == KeyEvent.KEYCODE_TAB && event.action == KeyEvent.ACTION_DOWN && useSuggestion() }
        findViewById<View>(R.id.spend_note_tab).setOnClickListener { useSuggestion() }
        showSaved()
        kind = saved?.kind ?: EXPENSE
        item = form.items.find { it.id == saved?.item && it.kind == kind }
        category = choose(R.id.spend_categories, "category", form.categories, saved?.category ?: form.category) {
            category = it
            noteError(null)
            hint()
        }
        account = choose(R.id.spend_accounts, "account", form.accounts, saved?.account ?: form.account) {
            account = it
            showCard()
        }
        findViewById<View>(R.id.spend_from).visibility = if (form.accounts.size < 2) View.GONE else View.VISIBLE
        cards = form.cards
        symbol = form.symbol
        buildEmi(saved)
        amount.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(text: Editable) {
                compare(form)
                emiLine()
            }
            override fun beforeTextChanged(text: CharSequence, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(text: CharSequence, start: Int, before: Int, count: Int) = Unit
        })
        showKind(form)
        suggest(suggestion(form.items, payment.payee, known, month), form)
        if (!SpendStore.pinTipShown()) Toast.makeText(this, "Tip: long-press an account or category to pin it first", Toast.LENGTH_LONG).show()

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

    private fun buildEmi(saved: Draft?) {
        custom = findViewById(R.id.spend_emi_custom)
        rate = findViewById(R.id.spend_emi_rate)
        fee = findViewById(R.id.spend_emi_fee)
        emi = saved?.emi ?: false
        tenure = if (saved == null) 12 else saved.tenure
        custom.setText(saved?.custom.orEmpty())
        rate.setText(saved?.rate.orEmpty())
        fee.setText(saved?.fee.orEmpty())
        fill(R.id.spend_pay, listOf(false, true), { if (it) "Convert to EMI" else "Pay in full" }, emi, onChange = {
            emi = it
            showCard()
        })
        fill(R.id.spend_tenure, EMI_TENURES + 0, { if (it == 0) "Custom" else "$it months" }, tenure, onChange = {
            tenure = it
            showCard()
        })
        listOf(custom, rate, fee).forEach {
            it.addTextChangedListener(object : TextWatcher {
                override fun afterTextChanged(text: Editable) = emiLine()
                override fun beforeTextChanged(text: CharSequence, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(text: CharSequence, start: Int, before: Int, count: Int) = Unit
            })
        }
    }

    private val onCard get() = kind == EXPENSE && account in cards

    private fun showCard() {
        findViewById<View>(R.id.spend_card).visibility = if (account in cards) View.VISIBLE else View.GONE
        findViewById<View>(R.id.spend_emi).visibility = if (emi) View.VISIBLE else View.GONE
        custom.visibility = if (tenure == 0) View.VISIBLE else View.GONE
        emiError(null)
        emiLine()
    }

    private fun months() = if (tenure == 0) monthsOf(custom.text.toString()) else tenure

    private fun emiLine() {
        if (!::custom.isInitialized) return
        val principal = amountOf(amount.text.toString())
        val months = months()
        val yearly = rateOf(rate.text.toString())
        findViewById<TextView>(R.id.spend_emi_line).text =
            if (principal == null || months == null || yearly == null) "" else emiLine(symbol, emiPlan(principal, months, yearly), months)
    }

    private fun emiError(text: String?) = findViewById<TextView>(R.id.spend_emi_error).run {
        this.text = text
        visibility = if (text == null) View.GONE else View.VISIBLE
    }

    private fun choose(id: Int, pin: String, options: List<String>, chosen: String, onChange: (String) -> Unit): String {
        val first = chosen.takeIf { it in options } ?: options.first()
        fill(id, listOf(first) + (options - first), { it }, first, onChange, pin)
        return first
    }

    private fun <T> fill(
        id: Int,
        given: List<T>,
        label: (T) -> String,
        chosen: T?,
        onChange: (T) -> Unit,
        pin: String? = null,
        key: (T) -> String = { "$it" },
    ) {
        val group = findViewById<RadioGroup>(id)
        val pinned = pin?.let { SpendStore.pins(it) }.orEmpty()
        val options = if (pin == null) given else pinnedFirst(given, pinned, key)
        group.setOnCheckedChangeListener(null)
        group.removeAllViews()
        val ids = options.map { option ->
            val button = layoutInflater.inflate(R.layout.spend_choice, group, false) as RadioButton
            button.id = View.generateViewId()
            button.isSaveEnabled = false
            button.text = label(option)
            if (pin != null) {
                val on = key(option) in pinned
                button.setCompoundDrawablesRelativeWithIntrinsicBounds(if (on) R.drawable.spend_pin else 0, 0, 0, 0)
                button.compoundDrawablePadding = (6 * resources.displayMetrics.density).toInt()
                button.contentDescription = if (on) "${label(option)}, pinned" else null
                button.setOnLongClickListener {
                    val current = options.getOrNull(group.indexOfChild(group.findViewById(group.checkedRadioButtonId)))
                    val now = SpendStore.pin(pin, key(option))
                    fill(id, given, label, current ?: chosen, onChange, pin, key)
                    Toast.makeText(this, if (now) "${label(option)} is pinned first" else "${label(option)} is unpinned", Toast.LENGTH_SHORT).show()
                    true
                }
            }
            group.addView(button)
            button.id
        }
        val at = options.indexOf(chosen)
        if (at >= 0) group.check(ids[at]) else group.clearCheck()
        group.setOnCheckedChangeListener { _, checked -> options.getOrNull(ids.indexOf(checked))?.let(onChange) }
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
        fill(R.id.spend_kinds, kinds, { names.getValue(it) }, kind, {
            kind = it
            item = null
            show(form)
        }, "kind")
        show(form)
    }

    private fun show(form: SpendForm) {
        fun visible(id: Int, on: Boolean) {
            findViewById<View>(id).visibility = if (on) View.VISIBLE else View.GONE
        }
        val plain = kind == EXPENSE || kind == LENT
        visible(R.id.spend_expense, kind == EXPENSE)
        visible(R.id.spend_noting, plain)
        visible(R.id.spend_saved_row, kind == EXPENSE)
        visible(R.id.spend_items, !plain)
        say(null)
        noteError(null)
        findViewById<TextView>(R.id.spend_note_label).text = if (kind == LENT) "Lent to" else "Description"
        if (kind == LENT && note.text.isBlank()) note.run { setText(payee); setSelection(text.length) }
        if (kind == EXPENSE && payee.isNotEmpty() && note.text.toString() == payee) note.setText("")
        hint()
        showCard()
        if (plain) return
        fill(R.id.spend_items, itemsFor(form.items, kind, month), { label(it, form.symbol) }, item, {
            if (month in it.paid) separately(it, form) else {
                item = it
                planned(form)
            }
        }, "item_$kind", { it.id })
        planned(form)
    }

    private fun hint() {
        val (text, real) = noteHint(kind, category, payee, notes)
        note.hint = text
        suggested = text.takeIf { real }
        showTab()
    }

    private fun showTab() {
        findViewById<View>(R.id.spend_note_tab).visibility =
            if (suggested != null && note.text.isEmpty()) View.VISIBLE else View.GONE
    }

    private fun useSuggestion(): Boolean {
        val text = suggested ?: return false
        if (note.text.isNotEmpty()) return false
        fillNote(text)
        return true
    }

    private fun fillNote(text: String) {
        note.setText(text)
        note.setSelection(note.text.length)
        noteError(null)
    }

    private fun showSaved() {
        val row = findViewById<LinearLayout>(R.id.spend_saved)
        row.removeAllViews()
        notes.forEach { saved ->
            row.addView(
                chip(row, saved).apply {
                    setOnClickListener { fillNote(saved) }
                    setOnLongClickListener { forget(saved).let { true } }
                },
            )
        }
        row.addView(
            chip(row, "+ Save").apply {
                contentDescription = "Save this description"
                setOnClickListener { keepNote() }
            },
        )
    }

    private fun chip(row: LinearLayout, text: String) =
        (layoutInflater.inflate(R.layout.spend_saved_chip, row, false) as TextView).also { it.text = text }

    private fun keepNote() {
        val text = note.text.toString().trim()
        val problem = when {
            text.isEmpty() -> "Type a description first, then save it."
            hasNote(notes, text) -> "\"$text\" is saved already."
            notes.size >= SAVED_NOTES_MOST -> "You can keep up to $SAVED_NOTES_MOST descriptions. Remove one first."
            else -> null
        }
        if (problem != null) return Toast.makeText(this, problem, Toast.LENGTH_SHORT).show()
        editNotes(ADD_NOTE, text)
    }

    private fun forget(saved: String) {
        AlertDialog.Builder(this).setTitle("Remove \"$saved\"?")
            .setMessage("It goes from your saved descriptions. What you noted before stays as it is.")
            .setPositiveButton("Remove") { _, _ -> editNotes(REMOVE_NOTE, saved) }
            .setNegativeButton("Keep", null).show()
    }

    private fun editNotes(op: String, text: String) {
        notes = SpendStore.editNote(op, text)
        showSaved()
        hint()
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
        val split = onCard && emi
        val months = if (split) months() else 0
        val yearly = if (split) rateOf(rate.text.toString()) else 0.0
        val charge = if (split) feeOf(fee.text.toString()) else 0.0
        val emiProblem = when {
            months == null -> "Choose 1 to 60 months."
            yearly == null -> "Enter an interest rate from 0 to 100."
            charge == null -> "Enter a fee of zero or more."
            else -> null
        }
        emiError(emiProblem)
        if (emiProblem != null) return reveal(findViewById(R.id.spend_emi_error))
        val id = payment.id
        SpendStore.note(
            payment,
            SpendOp(
                id, payment.user, payment.at, value, if (kind == EXPENSE) category else "", account,
                item?.name ?: about.ifEmpty { suggested ?: payee }, kind, item?.id.orEmpty(), months ?: 0, yearly ?: 0.0, charge ?: 0.0,
            ),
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
            draft = Draft(
                payment.id, amount.text.toString(), note.text.toString(), kind, item?.id, category, account,
                emi, tenure, custom.text.toString(), rate.text.toString(), fee.text.toString(),
            )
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
