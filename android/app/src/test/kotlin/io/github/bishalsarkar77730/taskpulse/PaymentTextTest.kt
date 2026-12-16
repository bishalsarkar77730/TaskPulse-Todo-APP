package io.github.bishalsarkar77730.taskpulse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PaymentTextTest {
    private fun app(text: String, title: String? = null) = paidIn(title, text, false)
    private fun bank(text: String, title: String? = "AX-HDFCBK-S") = paidIn(title, text, true)

    private fun check(expected: List<Triple<String, Double, String?>>, read: (String) -> Paid?) {
        for ((text, amount, payee) in expected) assertEquals(text, Paid(amount, payee), read(text))
    }

    private fun none(vararg texts: String) {
        for (text in texts) {
            assertNull(text, app(text))
            assertNull(text, bank(text))
        }
    }

    @Test fun `payment apps saying that money went out`() = check(
        listOf(
            Triple("You paid ₹250 to Ravi Kumar", 250.0, "Ravi Kumar"),
            Triple("You've paid ₹1,00,000.00 to Mr. Das using HDFC Bank", 100000.0, "Mr. Das"),
            Triple("Paid Rs. 1,250.50", 1250.5, null),
            Triple("Paid ₹99 to Swiggy via UPI", 99.0, "Swiggy"),
            Triple("₹40 paid to Chai Point. Tap to see details", 40.0, "Chai Point"),
            Triple("₹500 has been successfully sent to Asha", 500.0, "Asha"),
            Triple("Payment of ₹320 to Big Bazaar is successful", 320.0, "Big Bazaar"),
            Triple("You paid ₹250 to Ravi. You won a scratch card worth ₹20 cashback", 250.0, "Ravi"),
            Triple("₹250 paid successfully", 250.0, null),
        ),
    ) { app(it) }

    @Test fun `to a contact, a phone number or a UPI ID`() = check(
        listOf(
            Triple("Paid ₹500 to Rahul Sharma", 500.0, "Rahul Sharma"),
            Triple("Paid ₹500 to 98xxxxxx10", 500.0, "98xxxxxx10"),
            Triple("Paid ₹500 to 9830012310", 500.0, "9830012310"),
            Triple("₹500 sent to +91 98300 12310 successfully", 500.0, "+91 98300 12310"),
            Triple("Paid ₹500 to rahul@okaxis", 500.0, "rahul@okaxis"),
            Triple("You have successfully transferred ₹75 to 9830012345@ybl", 75.0, "9830012345@ybl"),
            Triple("You paid ₹1,200 to Maa", 1200.0, "Maa"),
        ),
    ) { app(it) }

    @Test fun `the title counts too`() {
        assertEquals(Paid(250.0, "Ravi"), app("to Ravi", "Payment successful: ₹250"))
        assertEquals(Paid(250.0, "Zomato"), app("₹250 paid to Zomato", "Payment Successful"))
        assertEquals(Paid(60.0, "Metro"), app("Metro\nPaid ₹60 to Metro", "PhonePe"))
    }

    @Test fun `banks' messages about a payment`() = check(
        listOf(
            Triple("Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 12/12/26\nRef 634512345678\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808", 250.0, "SWIGGY"),
            Triple("Amt Sent Rs.90.00 From HDFC Bank A/C *1234 To Ravi Kumar On 12-12 Ref 6345", 90.0, "Ravi Kumar"),
            Triple("Money Transfer:Rs 250.00 from HDFC Bank A/c **1234 on 12-12-26 to SWIGGY UPI: 634512345678 Not you? Call 18002586161", 250.0, "SWIGGY"),
            Triple("Dear UPI user A/C X1234 debited by 250.0 on date 12Dec26 trf to RAVI KUMAR Refno 634512345678. If not u? call 1800111109. -SBI", 250.0, "RAVI KUMAR"),
            Triple("Your A/C XXXXX1234 has a debit by transfer of Rs 1,000.00 on 12/12/26. Avl Bal Rs 5,000.00.-SBI", 1000.0, null),
            Triple("ICICI Bank Acct XX123 debited for Rs 250.00 on 12-Dec-26; SWIGGY credited. UPI:634512345678. Call 18002662 for dispute.", 250.0, "SWIGGY"),
            Triple("INR 99.00 debited\nA/c no. XX1234\n12-12-26, 14:20:11\nUPI/P2M/634512345678/ZOMATO\nNot you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank", 99.0, "ZOMATO"),
            Triple("INR 500.00 debited\nA/c no. XX1234\n12-12-26, 14:20:11\nUPI/P2A/634512345678/RAHUL SHARMA\nNot you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank", 500.0, "RAHUL SHARMA"),
            Triple("Sent Rs.250.00 from Kotak Bank AC X1234 to swiggy@ybl on 12-12-26.UPI Ref 634512345678. Not you, https://kotak.com/KBANKT/Fraud", 250.0, "swiggy@ybl"),
            Triple("Your a/c no. XX1234 is debited for Rs.250.00 on 12-12-2026 and a/c XX9876 credited (UPI Ref no 634512345678)-Canara Bank", 250.0, null),
            Triple("An amount of INR 250.00 has been DEBITED to your account XXX123 on 12/12/2026 towards UPI. Total Avail.bal INR 5,000.00", 250.0, null),
            Triple("Rs.250.00 Dr. from A/C XXXXXX1234 and Cr. to swiggy@ybl. Ref:634512345678. AvlBal:Rs5000.00(2026:12:12 14:20:11)", 250.0, "swiggy@ybl"),
            Triple("A/c *1234 Debited for Rs:250.00 on 12-12-2026 14:20:11 by Mob Bk ref no 634512345678 Avl Bal Rs:5000.00.-Union Bank", 250.0, null),
            Triple("Ac XX1234 Debited with Rs.35.00 thru UPI:634512345678. Bal 5000.00 CR", 35.0, null),
            Triple("A/c XX12 debited by Rs 250 on 12Dec. UPI Ref 634512345678", 250.0, null),
            Triple("A/c XX12 debited on 12-12-26 for Rs 250 UPI Ref 634512345678", 250.0, null),
            Triple("Rs.450.00 spent on your SBI Credit Card ending 1234 at SWIGGY on 12-12-26 via UPI (Ref No. 634512345678)", 450.0, "SWIGGY"),
            Triple("Rs 199.00 debited from A/c XX12 for UPI mandate to Netflix on 12-12-26. Never share OTP or PIN with anyone", 199.0, "Netflix"),
        ),
    ) { bank(it) }

    @Test fun `money that came in`() = none(
        "Ravi Kumar paid you ₹250",
        "Ravi sent you ₹250",
        "Ravi sent ₹250",
        "₹250 sent by Ravi",
        "₹250 paid by Ravi",
        "You received ₹250 from Ravi",
        "Received Rs.250.00 in your Kotak Bank AC X1234 from ravi@ybl on 12-12-26. UPI Ref:634512345678",
        "Rs.250.00 credited to HDFC Bank A/c XX1234 on 12-12-26 from VPA ravi@ybl (UPI 634512345678)",
        "Dear SBI User, your A/c X1234-credited by Rs.250 on 12Dec26 transfer from RAVI Ref No 6345",
        "Your A/c XX12 is credited with Rs 250 and a/c XX98 debited by Rs 250 UPI Ref 6345",
        "₹250 has been transferred to your account by Ravi",
        "Refund of ₹250 from Swiggy has been sent to your bank account",
        "Rs 250 debited on 12-12 has been reversed to your A/c XX12. UPI Ref 6345",
        "₹20 cashback credited",
        "You paid ₹20 cashback",
    )

    @Test fun `requests, reminders and what is to come`() = none(
        "Ravi requested ₹250",
        "Ravi has requested ₹250 from you. Pay now",
        "Payment request of ₹250 from Swiggy",
        "Collect request: Rs 250 to be paid to swiggy@ybl from A/c XX12",
        "Your electricity bill of ₹1,200 is due on 15 Dec. Pay now",
        "Rs 199 will be debited from your A/c XX12 on 15-12-26 for Netflix UPI mandate",
        "Your UPI AutoPay of ₹199 is scheduled for tomorrow",
        "Have you paid ₹250 to Ravi?",
        "You haven't paid ₹250 to Ravi yet",
        "Once you have paid ₹250, upload the receipt",
        "Reminder: you paid ₹250 to Ravi",
    )

    @Test fun `payments that didn't happen`() = none(
        "Your payment of ₹250 to Swiggy failed",
        "₹250 paid to Swiggy failed. If debited, it will be refunded in 3 days",
        "Payment of Rs 250 to Swiggy was unsuccessful",
        "Your UPI transaction of Rs 250 on A/c XX12 is declined due to insufficient balance",
        "Payment pending: ₹250 sent to Ravi",
        "Your payment of ₹250 is processing",
        "Rs 250 was not debited from A/c XX12. UPI Ref 6345",
    )

    @Test fun `codes, balances, offers and reports`() = none(
        "123456 is your OTP for paying Rs 250 to Swiggy. A/c XX12. Do not share",
        "OTP is 123456 for txn of INR 250.00 debited from A/c XX12",
        "Use OTP 123456. Sent Rs 250 to a/c XX12",
        "Avl Bal in A/c XX1234 is Rs 5,000.00 as on 12-12-26",
        "Available balance: ₹5,000",
        "Pay ₹250 with UPI and get ₹50 cashback",
        "Get up to ₹100! You paid ₹250 to Swiggy, pay again and win",
        "You paid ₹12,000 this month. See where it went",
        "Your statement for November: ₹12,000 paid",
        "Recharge now from ₹199",
        "",
    )

    @Test fun `text messages that aren't a UPI payment`() {
        for (text in listOf(
            "Sent Rs 250 bro",
            "Rs.2000 withdrawn from ATM at MG Road from A/c XX12",
            "Rs 5,000.00 debited from A/c XX12 for EMI of loan 1234",
            "Rs 17.70 debited from A/c XX12 towards SMS charges",
            "INR 20,000.00 debited from A/c XX12 by NEFT to Ravi",
            "Rs 900 spent on your HDFC Bank Credit Card xx1234 at AMAZON",
            "A/c XX12 debited by Rs 1,500 ACH D- LIC OF INDIA",
        )) assertNull(text, bank(text))
        assertNull(bank("Sent Rs 250 from my bank account to Raju", "+91 98300 12345"))
        assertEquals(Paid(5000.0, "HDFC Credit Card"), app("You paid ₹5,000 to HDFC Credit Card"))
    }
}
