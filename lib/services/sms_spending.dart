import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controllers/account_digits.dart';
import '../controllers/finance.dart';
import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import 'bank_sms.dart';

const readSmsKey = 'sms_read';
const handledSmsKey = 'sms_handled';
const smsWindow = Duration(days: 30);
const _keepHandled = Duration(days: 45);

abstract interface class SmsPlatform {
  bool get available;
  Future<bool> allowed();
  Future<bool> ask();
  Future<List<Json>> read(int since);
}

class PhoneSms implements SmsPlatform {
  static const _channel = MethodChannel('taskpulse/sms');

  @override
  bool get available => defaultTargetPlatform == TargetPlatform.android;

  Future<Object?> _call(String method, [Object? argument]) async {
    if (!available) return null;
    try {
      return await _channel.invokeMethod<Object?>(method, argument);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Sms: $method ${e.code}');
      return null;
    }
  }

  @override
  Future<bool> allowed() async => await _call('allowed') == true;
  @override
  Future<bool> ask() async => await _call('ask') == true;
  @override
  Future<List<Json>> read(int since) async => [
    for (final m in await _call('read', {'since': since}) as List? ?? const []) Json.from(m as Map),
  ];
}

const _merchantCategories = {
  'Food': [
    'swiggy',
    'zomato',
    'eatsure',
    'dominos',
    'domino',
    'pizza',
    'mcdonald',
    'kfc',
    'burger',
    'starbucks',
    'cafe',
    'restaurant',
    'chaayos',
    'haldiram',
  ],
  'Groceries': [
    'bigbasket',
    'blinkit',
    'zepto',
    'grofers',
    'dmart',
    'jiomart',
    'instamart',
    'reliance fresh',
    'more retail',
    'spencer',
    'grocery',
    'kirana',
    'milkbasket',
    'country delight',
  ],
  'Shopping': ['amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa', 'tatacliq', 'croma', 'decathlon', 'ikea'],
  'Travel': [
    'uber',
    'ola',
    'rapido',
    'irctc',
    'makemytrip',
    'goibibo',
    'redbus',
    'indigo',
    'air india',
    'vistara',
    'akasa',
    'cleartrip',
    'ixigo',
    'metro',
    'fastag',
    'petrol',
    'fuel',
    'indian oil',
    'hpcl',
    'bpcl',
  ],
  'Health': ['apollo', 'pharmeasy', '1mg', 'netmeds', 'medplus', 'pharmacy', 'hospital', 'clinic', 'practo', 'diagnostic'],
  'Entertainment': ['bookmyshow', 'pvr', 'inox', 'cinepolis', 'steam', 'playstation', 'district'],
  'Subscriptions': [
    'netflix',
    'spotify',
    'hotstar',
    'jiocinema',
    'prime video',
    'youtube',
    'google play',
    'apple',
    'sonyliv',
    'zee5',
    'audible',
  ],
  'Education': ['udemy', 'coursera', 'byju', 'unacademy', 'school', 'college', 'university'],
};

String guessCategory(FinanceController fin, String? merchant) {
  final name = merchant?.trim().toLowerCase() ?? '';
  if (name.isEmpty) return 'General';
  final past = fin.spends().where((s) {
    final where = '${s['where'] ?? ''}'.trim().toLowerCase();
    return where.isNotEmpty && (where == name || where.contains(name) || name.contains(where) && where.length >= 3);
  }).toList()..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
  for (final spend in past) {
    final category = '${spend['category'] ?? ''}';
    if (everydayCategories.contains(category)) return category;
  }
  for (final MapEntry(key: category, value: words) in _merchantCategories.entries) {
    if (words.any((w) => RegExp('\\b${RegExp.escape(w)}').hasMatch(name))) return category;
  }
  return 'General';
}

class SmsSpending extends ChangeNotifier {
  SmsSpending(this.db, {SmsPlatform? platform, DateTime Function()? clock})
    : _platform = platform ?? PhoneSms(),
      _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final SmsPlatform _platform;
  final DateTime Function() _clock;

  bool get available => _platform.available;
  bool get on => db.setting(readSmsKey) == true;
  bool _allowed = false;
  bool get allowed => _allowed;
  List<SmsDebit> _found = const [];
  bool _disposed = false;
  AppLifecycleListener? _lifecycle;
  Future<void>? _reading;

  List<SmsDebit> get debits {
    final done = _handled;
    return [
      for (final d in _found)
        if (!done.containsKey(d.id)) d,
    ];
  }

  Map<String, int> get _handled => {
    for (final e in (db.setting(handledSmsKey) as Map? ?? const {}).entries) '${e.key}': toDouble(e.value).toInt(),
  };

  Future<void> start() async {
    if (!available) return;
    _lifecycle = AppLifecycleListener(onResume: refresh);
    await refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() => _reading ??= _read().whenComplete(() => _reading = null);

  Future<void> _read() async {
    if (!available || !on) {
      _found = const [];
      return _notify();
    }
    _allowed = await _platform.allowed();
    if (_disposed) return;
    if (!_allowed) {
      _found = const [];
      return _notify();
    }
    final since = _clock().subtract(smsWindow).millisecondsSinceEpoch;
    final messages = await _platform.read(since);
    if (_disposed) return;
    _found = [
      for (final m in messages)
        ?parseBankSms(
          '${m['id']}',
          '${m['body'] ?? ''}',
          sender: m['address'] as String?,
          at: DateTime.fromMillisecondsSinceEpoch(toDouble(m['date']).toInt()),
        ),
    ]..sort((a, b) => b.date.compareTo(a.date));
    _notify();
  }

  Future<bool> turnOn() async {
    if (!available) return false;
    _allowed = await _platform.allowed() || await _platform.ask();
    if (_disposed) return false;
    if (!_allowed) {
      _notify();
      return false;
    }
    await db.setSetting(readSmsKey, true);
    await refresh();
    return true;
  }

  Future<void> turnOff() async {
    _found = const [];
    await db.setSetting(readSmsKey, false);
    _notify();
  }

  Future<void> handled(String id) async {
    final now = _clock().millisecondsSinceEpoch, oldest = now - _keepHandled.inMilliseconds;
    final kept = {
      for (final e in _handled.entries)
        if (e.value >= oldest) e.key: e.value,
      id: now,
    };
    final saved = db.setSetting(handledSmsKey, kept);
    _notify();
    await saved;
  }

  Json draftFor(FinanceController fin, SmsDebit debit) {
    return {
      'amount': debit.amount,
      'where': debit.merchant ?? '',
      'date': dateKey(debit.date),
      'source': accountFor(fin, debit) ?? '',
      'category': guessCategory(fin, debit.merchant),
    };
  }

  String? accountFor(FinanceController fin, SmsDebit debit) =>
      accountForDigits(AccountDigits(db).all, debit.digits, fin.walletNames());

  bool maybeAdded(FinanceController fin, SmsDebit debit) {
    final day = dateKey(debit.date);
    return fin.spends(month: monthKey(debit.date)).any((s) => s['date'] == day && toDouble(s['amount']) == debit.amount);
  }
}
