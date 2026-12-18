import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/services/bank_sms.dart';

final _at = DateTime(2026, 12, 16, 9, 30);

SmsDebit? _parse(String text, {String sender = 'VM-HDFCBK', DateTime? at}) =>
    parseBankSms('1', text, sender: sender, at: at ?? _at);

void _debit(
  String text, {
  required double amount,
  String? merchant,
  String? digits,
  DateTime? date,
  bool? card,
  String sender = 'VM-HDFCBK',
}) {
  final found = _parse(text, sender: sender);
  expect(found, isNotNull, reason: text);
  expect(found!.amount, amount, reason: text);
  expect(found.merchant, merchant, reason: text);
  expect(found.digits, digits, reason: text);
  expect(found.date, date ?? DateTime(2026, 12, 15), reason: text);
  if (card != null) expect(found.card, card, reason: text);
}

void main() {
  group('HDFC', () {
    test('credit card spend', () {
      _debit(
        'Spent Rs.1,250.00 On HDFC Bank Card 1234 At SWIGGY On 2026-12-15:20:31:45.Not You? '
        'To Block+Reissue Call 18002586161/SMS BLOCK CC 1234 to 7308080808',
        amount: 1250,
        merchant: 'SWIGGY',
        digits: '1234',
        card: true,
      );
    });

    test('older card format', () {
      _debit(
        'Thank you for using your HDFC Bank Credit Card ending 4321 for Rs 450.00 at AMAZON on 15-12-2026 '
        '20:31:45. Authorization code:- 123456',
        amount: 450,
        merchant: 'AMAZON',
        digits: '4321',
        card: true,
      );
    });

    test('UPI sent, line by line', () {
      _debit(
        'Sent Rs.450.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 15/12/26\nRef 434512345678\nNot You?\n'
        'Call 18002586161/SMS BLOCK UPI to 7308080808',
        amount: 450,
        merchant: 'SWIGGY',
        digits: '1234',
        card: false,
      );
    });

    test('money sent to a VPA', () {
      _debit(
        'Money Sent - INR 250.00 From HDFC Bank A/c **1234 on 15-12-26 To VPA swiggy@icici Ref No 434512345678. '
        'Not you? Call 18002586161',
        amount: 250,
        merchant: 'swiggy',
        digits: '1234',
      );
    });

    test('account debited by UPI', () {
      _debit(
        'Rs.500 debited from a/c **1234 on 15-12-26 to VPA zomato@hdfcbank (UPI Ref No 434512345678). '
        'Not you? Call on 18002586161 to report',
        amount: 500,
        merchant: 'zomato',
        digits: '1234',
      );
    });
  });

  group('SBI', () {
    test('UPI debit without a currency sign', () {
      _debit(
        'Dear UPI user A/C X1234 debited by 450.0 on date 15Dec26 trf to SWIGGY Refno 434512345678. '
        'If not u? call 1800111109. -SBI',
        amount: 450,
        merchant: 'SWIGGY',
        digits: '1234',
        sender: 'AD-SBIUPI',
      );
    });

    test('credit card spend', () {
      _debit(
        'Rs.1,250.00 spent on your SBI Credit Card ending 5678 at AMAZON on 15/12/26. Trxn. not done by you? '
        'Report at https://sbicard.com/Dispute',
        amount: 1250,
        merchant: 'AMAZON',
        digits: '5678',
        card: true,
        sender: 'JD-SBICRD',
      );
    });

    test('debit by transfer keeps the transaction amount, not the balance', () {
      _debit(
        'Your A/C XXXXX1234 has a debit by transfer of Rs 500.00 on 15/12/26. Avl Bal Rs 10,000.00.-SBI',
        amount: 500,
        digits: '1234',
        sender: 'BZ-SBIINB',
      );
    });

    test('UPI to another account', () {
      _debit(
        'Your a/c no. XXXXXXXX1234 is debited for Rs.300.00 on 15-12-26 and credited to a/c no. XXXXXXXX5678 '
        '(UPI Ref no 434512345678).',
        amount: 300,
        digits: '1234',
        sender: 'VK-SBIINB',
      );
    });
  });

  group('ICICI', () {
    test('card spend with limit after it', () {
      _debit(
        'INR 1,250.00 spent using ICICI Bank Card XX1234 on 15-Dec-26 on AMAZON. Avl Limit: INR 2,34,567.00. '
        'If not you, call 1800 2662/SMS BLOCK 1234 to 9215676766.',
        amount: 1250,
        merchant: 'AMAZON',
        digits: '1234',
        card: true,
        sender: 'VM-ICICIT',
      );
    });

    test('UPI with three masked digits', () {
      _debit(
        'ICICI Bank Acct XX123 debited for Rs 450.00 on 15-Dec-26; SWIGGY credited. UPI:434512345678. '
        'Call 18002662 for dispute. SMS BLOCK 123 to 9215676766.',
        amount: 450,
        merchant: 'SWIGGY',
        digits: '123',
        sender: 'VM-ICICIB',
      );
    });
  });

  group('Axis', () {
    test('card spend, line by line', () {
      _debit(
        'Spent INR 1,250\nAxis Bank Card no. XX1234\n15-12-26 20:31:45 IST\nAMAZON\nAvl Limit: INR 2,34,567\n'
        'Not you? SMS BLOCK 1234 to 919951860002',
        amount: 1250,
        merchant: 'AMAZON',
        digits: '1234',
        card: true,
        sender: 'AX-AXISBK',
      );
    });

    test('UPI merchant payment', () {
      _debit(
        'INR 450.00 debited\nA/c no. XX1234\n15-12-26, 20:31:45\nUPI/P2M/434512345678/SWIGGY\n'
        'Not you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank',
        amount: 450,
        merchant: 'SWIGGY',
        digits: '1234',
        sender: 'AX-AXISBK',
      );
    });

    test('UPI to a person', () {
      _debit(
        'Debit INR 450.00 A/c no. XX1234 15-12-26 20:31:45 UPI/P2A/434512345678/RAHUL KUMAR SMS BLOCKUPI Cust ID to '
        '919951860002, if not you - Axis Bank',
        amount: 450,
        merchant: 'RAHUL KUMAR',
        digits: '1234',
        sender: 'AX-AXISBK',
      );
    });
  });

  group('Kotak', () {
    test('UPI sent', () {
      _debit(
        'Sent Rs.450.00 from Kotak Bank AC X1234 to swiggy@icici on 15-12-26.UPI Ref 434512345678. '
        'Not you, https://kotak.com/KBANKT/Fraud',
        amount: 450,
        merchant: 'swiggy',
        digits: '1234',
        sender: 'VM-KOTAKB',
      );
    });

    test('credit card spend', () {
      _debit(
        'Rs.1250.00 spent on Kotak Credit Card x1234 at AMAZON on 15/12/2026. Avl limit Rs 50,000.00. '
        'Not you? Call 18602662666',
        amount: 1250,
        merchant: 'AMAZON',
        digits: '1234',
        card: true,
        sender: 'VM-KOTAKB',
      );
    });
  });

  group('dates', () {
    test('falls back to the message time when the text has no date', () {
      final found = _parse('Rs 99 spent on your HDFC Bank Card 1234 at UBER.');
      expect(found!.date, DateTime(2026, 12, 16));
      expect(found.merchant, 'UBER');
    });

    test('ignores dates far from the message time', () {
      final found = _parse('Rs 99 spent on HDFC Bank Card 1234 at UBER on 15-12-2019.');
      expect(found!.date, DateTime(2026, 12, 16));
    });

    test('word dates without a year use the message year', () {
      final found = _parse('Rs 99 debited from A/c XX1234 on 15 Dec to VPA uber@axis.');
      expect(found!.date, DateTime(2026, 12, 15));
    });
  });

  group('not a debit', () {
    for (final (name, text) in [
      (
        'UPI credit',
        'Rs.5,000.00 credited to HDFC Bank A/c XX1234 on 15-12-26 by a/c linked to VPA rahul@okaxis '
            '(UPI Ref No 434512345678).',
      ),
      ('salary credit', 'Your A/c XX1234 is credited with INR 25,000.00 on 01-12-26 by NEFT-SALARY. Avl Bal INR 40,000.'),
      (
        'credit from a person',
        'Dear Customer, Acct XX123 is credited with Rs 500.00 on 15-Dec-26 from RAHUL. UPI:434512345678-ICICI Bank.',
      ),
      ('money received', 'Received Rs.500.00 in your Kotak Bank AC X1234 from rahul@okaxis on 15-12-26.'),
      ('debit card credited', 'Your Debit Card XX1234 has been credited with Rs 200 on 15-12-26.'),
      (
        'OTP',
        '123456 is the OTP for txn of INR 1,250.00 at AMAZON on HDFC Bank card ending 1234. Valid till 20:35. '
            'Do not share OTP for security reasons.',
      ),
      ('OTP before a spend', 'OTP for your transaction of Rs.450 at SWIGGY is 482913. Do not share it with anyone - SBI Card'),
      ('cashback promo', 'Get flat Rs.500 cashback on spends of Rs.5000 with your HDFC Bank Credit Card. T&C apply'),
      ('loan promo', 'Pre-approved personal loan of Rs 5,00,000 is ready for you. Paid instantly to your account!'),
      ('offer with spent', 'Spent Rs.2000 this weekend? Win vouchers worth Rs 500 with ICICI Bank Card. Hurry!'),
      (
        'declined',
        'Your txn of INR 1,250.00 at AMAZON on ICICI Bank Card XX1234 has been declined due to insufficient balance.',
      ),
      (
        'failed',
        'Transaction of Rs.450.00 from A/c X1234 to SWIGGY failed. Amount if debited will be refunded within 5 days.',
      ),
      ('reversed', 'Rs 450.00 debited earlier from A/c XX1234 has been reversed on 15-12-26.'),
      ('balance alert', 'Avl Bal in A/c XX1234 as on 15-12-26 is INR 25,000.00. -Axis Bank'),
      ('balance enquiry', 'Your A/c XX1234 balance is Rs 10,000.00 as of 15-Dec.'),
      (
        'statement',
        'Your HDFC Bank Credit Card XX1234 statement: Total due Rs.12,400.00, min due Rs.620. Pay by 25-12-2026.',
      ),
      ('card bill paid', 'Payment of Rs 12,400.00 received towards your SBI Card ending 1234. Thank you.'),
      ('future auto debit', 'Rs 649 will be debited from your card XX1234 for Netflix on 20-12-26 for e-mandate.'),
      ('money request', 'rahul@okaxis has requested money Rs 500 from you. Pay by approving with UPI PIN.'),
      ('ATM withdrawal', 'Rs 2000 withdrawn at ATM from A/c XX1234 on 15-12-26.'),
      ('no amount', 'Your A/c XX1234 was debited. Call us if not done by you.'),
    ]) {
      test(name, () => expect(_parse(text), isNull, reason: text));
    }

    test('a debit forwarded from a phone number', () {
      expect(_parse('Rs 500 debited from A/c XX1234 to VPA a@b', sender: '+91 98765 43210'), isNull);
    });
  });
}
