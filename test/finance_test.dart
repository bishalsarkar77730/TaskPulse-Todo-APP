import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/repository.dart';

import 'support.dart';

const december = '2026-12';
const months = ['2026-10', '2026-11', december, '2027-01'];

dynamic clean(dynamic value) => switch (value) {
      Map() => {
          for (final e in value.entries)
            if (e.key != 'user_id' && e.key != 'updated_at') '${e.key}': clean(e.value)
        },
      List() => [for (final v in value) clean(v)],
      (final a, final b) => [a, b],
      _ => value,
    };

/// Where two values differ, or null. Stored records must be identical, down to
/// whole numbers versus decimals; calculated numbers may differ in the last digits.
String? difference(dynamic ours, dynamic theirs, {required bool exact, String at = ''}) {
  if (ours is Map && theirs is Map) {
    for (final key in {...ours.keys, ...theirs.keys}) {
      if (!ours.containsKey(key) || !theirs.containsKey(key)) {
        return '$at/$key: only on the ${ours.containsKey(key) ? 'phone' : 'desktop'}';
      }
      final found = difference(ours[key], theirs[key], exact: exact, at: '$at/$key');
      if (found != null) return found;
    }
    return null;
  }
  if (ours is List && theirs is List && ours.length == theirs.length) {
    for (var i = 0; i < ours.length; i++) {
      final found = difference(ours[i], theirs[i], exact: exact, at: '$at/$i');
      if (found != null) return found;
    }
    return null;
  }
  final same = ours is num && theirs is num
      ? exact
          ? ours == theirs && (ours is int) == (theirs is int)
          : (ours - theirs).abs() < 1e-6
      : ours == theirs;
  return same ? null : '$at: phone $ours, desktop $theirs';
}

/// Runs the desktop's steps on the phone's controller.
class Replay {
  Replay(this.db) {
    fin = FinanceController(db,
        onLimitExceeded: events.add,
        clock: () => DateTime(2026, 12, 16, 10),
        createId: () => 'id-${'${++_ids}'.padLeft(4, '0')}');
  }

  final AppDatabase db;
  late final FinanceController fin;
  final events = <Json>[];
  var _ids = 0;

  late final repositories = <String, Repository>{
    'spends': db.spends, 'fixed_spends': db.fixedSpends, 'savings': db.savings, 'wallets': db.wallets, //
    'transfers': db.transfers, 'borrowing': db.borrowing, 'given_money': db.givenMoney, 'budget': db.budget,
    'monthly_bills': db.monthlyBills, 'monthly_savings': db.monthlySavings, 'monthly_transfers': db.monthlyTransfers,
    'monthly_emis': db.monthlyEmis, 'initialized_months': db.initializedMonths,
  };

  Json records() => {
        for (final e in repositories.entries) e.key: {for (final r in e.value.all()) '${r['id']}': clean(r)}
      };

  Json numbers() => {
        'trash': [for (final t in db.trash.all()) '${(t['payload'] as Map)['id']}']..sort(),
        'last_account': fin.lastAccount,
        'cash_account': fin.cashAccount() != null,
        'destinations': fin.transferDestinations()..sort(),
        'active_month': fin.activeMonth(),
        'total': fin.totalBalance(),
        'limits': fin.categoryLimits(),
        'paid_off': [for (final l in fin.loans().where(FinanceController.loanPaidOff)) '${l['id']}']..sort(),
        'owed': {for (final g in fin.given()) '${g['id']}': FinanceController.outstanding(g)},
        'months': {
          for (final m in months)
            m: clean({
              'overview': fin.overview(m),
              'plan': fin.plan(m),
              'progress': fin.monthProgress(m),
              'days': fin.dayTotals(m),
              'given': [for (final g in fin.given(month: m)) '${g['id']}']..sort(),
              'costs': {for (final b in fin.bills()) '${b['id']}': FinanceController.billCost(b, m)},
            })
        },
      };

  Future<dynamic> run(String op, List a) async => switch (op) {
        'raw' => repositories[a[0]]!.save(Json.from(a[1] as Map)).then((_) => null),
        'save_wallet' => fin.saveWallet(a[0], a[1], original: a[2], kind: a[3]),
        'delete_wallet' => fin.deleteWallet(a[0]),
        'add_spend' => fin.addSpend(a[0], a[1], a[2], a[3], category: a[4]),
        'add_extra' => fin.addExtra(a[0], a[1], a[2], day: a[3]),
        'update_spend' => fin.updateSpend(a[0], a[1], a[2], a[3], a[4]),
        'delete_spend' => fin.deleteSpend(a[0]),
        'set_budget' => fin.setBudget(salary: a[0], salaryDate: a[1]),
        'set_category_limits' => fin.setCategoryLimits({for (final e in (a[0] as Map).entries) '${e.key}': e.value}),
        'set_budget_alerts' => fin.setBudgetAlerts(a[0]),
        'ensure_month' => fin.ensureMonth(a[0]),
        'save_bill' =>
          fin.saveBill(a[0], a[1], a[2], a[3], tenure: a[4], cycle: a[5], lastPaid: a[6], id: a[7]),
        'set_bill_status' => fin.setBillStatus(a[0], a[1], a[2]),
        'delete_bill' => fin.deleteBill(a[0]),
        'save_saving' => fin.saveSaving(a[0], a[1], a[2], a[3], status: a[4], id: a[5]),
        'set_saving_status' => fin.setSavingStatus(a[0], a[1], a[2]),
        'delete_saving' => fin.deleteSaving(a[0]),
        'add_transfer' =>
          fin.addTransfer(a[0], a[1], a[2], a[3], note: a[4], status: a[5]).then((problem) => problem == null),
        'set_transfer_status' => fin.setTransferStatus(a[0], a[1], a[2]),
        'delete_transfer' => fin.deleteTransfer(a[0]),
        'save_loan' => fin.saveLoan(a[0], a[1], a[2], a[3], a[4], id: a[5]),
        'set_emi_status' => fin.setEmiStatus(a[0], a[1], a[2]),
        'delete_loan' => fin.deleteLoan(a[0]),
        'save_given' => fin.saveGiven(a[0], a[1], a[2], a[3], a[4], a[5], status: a[6], id: a[7]),
        'set_given_status' => fin.setGivenStatus(a[0], a[1], a[2]),
        'delete_given' => fin.deleteGiven(a[0]),
        _ => throw StateError('unknown step $op'),
      };
}

void main() {
  for (final seed in [1, 2, 3, 4]) {
    test('the same operations leave the same records as on the desktop, seed $seed', () async {
      final process = await Process.run(python, ['test/finance_desktop.py', '$seed', '500'],
          stdoutEncoding: utf8, stderrEncoding: utf8, environment: {'PYTHONUTF8': '1'});
      final output = '${process.stdout}', start = output.indexOf('@@');
      if (start < 0) fail('The desktop code failed:\n$output\n${process.stderr}');
      final desktop = jsonDecode(output.substring(start + 2)) as Json;

      final phone = Replay(await signedInPhone());
      void check(Json state, String after) {
        expect(difference(phone.records(), state.remove('records'), exact: true), null, reason: after);
        expect(difference(phone.numbers(), state, exact: false), null, reason: after);
      }

      var events = 0;
      for (final (i, step) in (desktop['steps'] as List).indexed) {
        final op = step['op'] as String, args = step['args'] as List, after = 'after step $i, $op $args';
        phone.events.clear();
        final result = await phone.run(op, args);
        final expected = op == 'add_transfer' ? (step['result'] as List).first : step['result'];
        // the desktop's save_* methods return what they changed, not the whole record
        if (expected is Map) {
          for (final key in expected.keys) {
            expect(difference(clean((result as Map)[key]), expected[key], exact: true), null, reason: '$after: $key');
          }
        } else {
          expect(result, expected, reason: after);
        }
        expect(difference(clean(phone.events), step['events'], exact: false), null, reason: after);
        expect(difference({for (final w in phone.fin.wallets()) w['id']: w['balance']}, step['balances'], exact: true),
            null,
            reason: after);
        if (step['state'] != null) check(step['state'] as Json, after);
        events += phone.events.length;
      }
      check(desktop['final'] as Json, 'at the end');
      expect(events, greaterThan(0));
    }, skip: hasDesktop ? false : 'needs the desktop software', timeout: const Timeout(Duration(minutes: 3)));
  }

  group('on the phone only:', () {
    late AppDatabase db;
    late FinanceController fin;
    setUp(() async {
      db = await signedInPhone();
      fin = FinanceController(db, clock: () => DateTime(2026, 12, 16));
      await fin.saveWallet('SBI', 10000);
    });

    test('undoing a deleted expense debits the account again', () async {
      final spend = (await fin.addSpend('2026-12-10', 'Lunch', 300, 'SBI', category: 'Food'))!;
      await fin.deleteSpend(spend['id']);
      expect(fin.balanceOf('SBI'), 10000);
      await fin.addSpend('2026-12-11', 'Tea', 20, 'SBI'); // something else in between stays counted
      expect(await fin.undoDeleteSpend(spend['id']), true);
      expect(fin.balanceOf('SBI'), 9680);
      expect(db.trash.all(), isEmpty);
      expect(await fin.undoDeleteSpend(spend['id']), false, reason: 'only once');
      expect(fin.balanceOf('SBI'), 9680);
    });

    test('undoing a deleted extra leaves the account alone', () async {
      final spend = (await fin.addExtra('Toy', 300, 'SBI'))!;
      await fin.deleteSpend(spend['id']);
      await fin.undoDeleteSpend(spend['id']);
      expect(fin.balanceOf('SBI'), 10000);
      expect(fin.spends(), hasLength(1));
    });

    test('a double tap counts once', () async {
      final bill = await fin.saveBill(december, 'Rent', 4000, 'SBI');
      await Future.wait([for (var i = 0; i < 3; i++) fin.setBillStatus(bill['id'], december, paid)]);
      expect(fin.balanceOf('SBI'), 6000);
      expect(fin.spends(), hasLength(1));
    });

    test('changes from another device are kept', () async {
      await db.wallets.save({...db.wallets.get('SBI')!, 'balance': 500.0, 'colour': 'green'});
      await fin.addSpend('2026-12-10', 'Lunch', 100, 'SBI');
      expect(db.wallets.get('SBI'), containsPair('balance', 400.0));
      expect(db.wallets.get('SBI'), containsPair('colour', 'green'));
    });

    test('knows which bill an expense belongs to', () async {
      final bill = await fin.saveBill(december, 'Rent', 4000, 'SBI');
      await fin.setBillStatus(bill['id'], december, paid);
      final payment = fin.paymentOf('${fin.spends().single['id']}')!;
      expect((payment.name, payment.month, payment.isBill), ('Rent', december, true));
      expect(fin.paymentOf('other'), null);
    });

    test('loan progress counts from the first payment', () async {
      final loan = (await fin.saveLoan('Bike', 30000, 10, 3000, 'SBI'))!;
      expect(fin.loanProgress(loan), null);
      await fin.setEmiStatus(loan['id'], december, paid);
      await fin.setEmiStatus(loan['id'], '2027-01', paid);
      expect(fin.loanProgress(db.borrowing.get(loan['id'])!), closeTo(.2, 1e-9));
    });

    test('an expense can move to another day', () async {
      final spend = (await fin.addSpend('2026-12-10', 'Lunch', 300, 'SBI'))!;
      await fin.updateSpend(spend['id'], 'Lunch', 300, 'SBI', 'General', day: '2026-11-30');
      expect(fin.spends(month: december), isEmpty);
      expect(fin.balanceOf('SBI'), 9700);
    });
  });
}
