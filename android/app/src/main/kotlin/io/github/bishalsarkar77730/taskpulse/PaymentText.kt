package io.github.bishalsarkar77730.taskpulse

data class Paid(val amount: Double, val payee: String?)

private fun rule(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)

private const val NUMBER = """(\d[\d,]*(?:\.\d{1,2})?)"""
private const val SUM = """(?:₹|\brs\.?|\binr\.?|\brupees)\s*:?\s*$NUMBER"""
private const val WENT = """(?:paid|sent|transferred)"""

private val outgoing = listOf(
    rule("""(?:^|[.!:;\n|]\s*|\byou(?:['’]ve|\s+have)?\s+(?:just\s+|successfully\s+)?|\bsuccessfully\s+|\bamt\.?\s+|\bmoney\s+)$WENT\s+(?:successfully\s*:?\s*)?$SUM"""),
    rule("""$SUM\s+(?:(?:has|have)\s+been\s+|was\s+|is\s+)?(?:successfully\s+)?(?:$WENT|debited|deducted|spent|dr\.?\s+from)\b(?!\s+by\s+(?!you\b|upi\b))"""),
    rule("""\bdebited\s*(?:(?:by|for|with|of)\s+)?(?:(?:amount|amt)\s+(?:of\s+)?)?:?\s*$SUM"""),
    rule("""\bdebited\s+(?:by|for|with)\s+$NUMBER(?!\S*[-/])"""),
    rule("""\bdebited\s+on\s+\S+(?:\s+\S+)?\s+(?:by|for|with)\s+$SUM"""),
    rule("""\bdebit(?:\s+by\s+transfer)?\s+of\s+$SUM"""),
    rule("""\bmoney\s+transfer\s*:\s*$SUM"""),
    rule("""\b(?:payment|transaction|transfer)\s+of\s+$SUM[^\n]*?\b(?:successful|successfully|completed|made|done)\b"""),
    rule("""\b(?:payment|transaction|transfer)\s+(?:was\s+|is\s+)?(?:successful|success|completed|done)\W+(?:of\s+|for\s+)?$SUM"""),
    rule("""$SUM\s+(?:payment|transfer)\b[^\n]*?\bsuccessful"""),
)

private val never = listOf(
    rule("""\b(?:fail(?:ed|ure|s)?|declined|unsuccessful|rejected|revers(?:ed|al)|refund(?:ed)?|cancell?ed|pending|processing|in\s+progress|insufficient|expired|timed\s+out)\b"""),
    rule("""\b(?:will|would|shall|to|can|may|must|should|could)\s+(?:not\s+)?be\s+(?:\w+\s+)?(?:debited|deducted|paid|sent|made|transferred|credited|charged)"""),
    rule("""(?:\bnot|n['’]t)\s+(?:been\s+)?(?:debited|deducted|paid|sent|processed|completed|successful)"""),
    rule("""\b(?:due|overdue|reminder|upcoming|scheduled|statement|summary)\b|\b(?:payment|collect|money)\s+request"""),
    rule("""\b(?:have|did|if|once|when|after|until|unless|before)\s+you(?:\s+have|['’]ve)?\s+(?:already\s+)?$WENT"""),
    rule("""\bone[\s-]time\s+pass|\botp\s*(?:is|for|:)|\bis\s+(?:\w+\s+){0,3}otp\b|\buse\s+otp|verification\s+code"""),
    rule("""\breceived\b(?!\s+by)|\b$WENT\s+you\b|\bto\s+you\b|\b(?:$WENT|credited)\b[^.\n]{0,40}\bto\s+your\s+(?:a/?c|acc|bank|wallet|upi)"""),
    rule("""\b(?:this|last|past)\s+(?:week|month|year)\b"""),
)

private val offerBefore = rule("""\b(?:offers?|cashback|win|won|earn|rewards?|coupon|voucher|get|up\s?to|credited)\b""")
private val offerAfter = rule("""^\s*(?:\w+\s+)?(?:cashback|rewards?|voucher|coupon)\b""")

private val aboutAccount = rule("""\b(?:a/?c|acct?|account|upi|vpa|bank|ref(?:no)?)\b""")
private val byUpi = rule("""\b(?:upi|vpa)\b|@[a-z]""")
private val otherWay = rule(
    """\b(?:atm|withdrawn|withdrawal|nach|ach|ecs|emi|neft|rtgs|imps|cheque|chq|charges?|card|standing\s+instruction|autopay|fastag)\b""",
)
private val phoneNumber = Regex("""\+?[\d\s()-]{10,}""")

private val help = rule("""\b(?:not\s+(?:you|u|done)|if\s+not|call|dial|sms|click)\b""")
private val payees = listOf(
    rule("""\b(?:to|at|towards)\s+(?:vpa\s+)?([^\n;,(]{2,60}?)(?=\s+(?:on|via|from|using|through|thru|ref|refno|rrn|upi|is|was|has|successful|successfully|for|with|by|dated)\b|(?<!\bmr|\bmrs|\bms|\bdr|\bm/s)\.(?:\s|$)|\s*[\n;,(]|\s*$)"""),
    rule(""";\s*([^;.\n]{2,60}?)\s+credited"""),
    rule("""\bupi/p2[am]/\d+/([^/\n]{2,60})"""),
)
private val noName = rule("""^(?:a/?c|acct?|account|your?|ur|bank|block|report|know|the|upi|vpa)\b""")

fun paidIn(title: String?, text: String, fromBank: Boolean): Paid? {
    val all = listOfNotNull(title, text).joinToString("\n").replace(Regex("""[^\S\n]+"""), " ").trim()
    if (fromBank) {
        if (title != null && phoneNumber.matches(title.trim())) return null
        if (!aboutAccount.containsMatchIn(text) || otherWay.containsMatchIn(all) && !byUpi.containsMatchIn(all)) return null
    }
    if (never.any { it.containsMatchIn(all) }) return null
    val match = outgoing.firstNotNullOfOrNull { it.find(all) } ?: return null
    if (offerBefore.containsMatchIn(all.substring(0, match.range.first))) return null
    val after = all.substring(match.range.last + 1)
    if (offerAfter.containsMatchIn(after)) return null
    val amount = amountOf(match.groupValues[1].replace(",", "")) ?: return null
    return Paid(amount, payeeIn(match.value.substringAfter(match.groupValues[1]) + after))
}

private fun payeeIn(after: String): String? {
    val text = help.find(after)?.let { after.substring(0, it.range.first) } ?: after
    return payees.firstNotNullOfOrNull { rule ->
        rule.findAll(text).map { it.groupValues[1].trim(' ', '.', '-', ':', '!') }
            .firstOrNull { name -> (name.count { it.isLetter() } >= 2 || name.count { it.isDigit() } >= 10) && !noName.containsMatchIn(name) }
    }
}
