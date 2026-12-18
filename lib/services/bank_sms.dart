class SmsDebit {
  const SmsDebit({
    required this.id,
    required this.amount,
    required this.date,
    this.merchant,
    this.digits,
    this.card = false,
  });

  final String id;
  final double amount;
  final DateTime date;
  final String? merchant, digits;
  final bool card;
}

RegExp _rule(String pattern) => RegExp(pattern, caseSensitive: false);

const _number = r'(\d[\d,]*(?:\.\d{1,2})?)';
const _currency = r'(?:₹|\brs\.?|\binr\b\.?|\brupees\b)';

final _amount = _rule('$_currency\\s*:?\\s*$_number');
final _bareAmount = _rule('\\bdebited\\s+(?:by|for|with)\\s+$_number(?![\\d,]*\\s*[-/])');
final _notTheAmount = _rule(
  r'(?:bal(?:ance)?|limit|lmt|due|avl|available|cashback|reward)\b[^\d\n]{0,12}$',
);

final _debit = _rule(
  r'\b(?:debited|debit(?!\s+card)|spent|sent|paid|deducted|purchase|txn\s+of|transaction\s+of)\b|\busing\s+your\b[^.\n]*\bcard\b',
);
final _credit = _rule(r'\b(?:credited|received|deposited)\b');

final _never = [
  _rule(r'\botp\b|one[\s-]time\s+pass|verification\s+code|\bcvv\b|\bpin\s+(?:is|for)\b'),
  _rule(
    r'\b(?:declined|decline|failed|failure|unsuccessful|rejected|revers(?:ed|al)|refund(?:ed)?|cancell?ed|pending|processing|insufficient|on\s+hold)\b',
  ),
  _rule(r'\b(?:will|shall|would|to|may|can)\s+be\s+(?:\w+\s+)?(?:debited|deducted|charged|paid|sent)\b'),
  _rule(r'\b(?:not)\s+(?:been\s+)?(?:debited|deducted|processed|completed|successful)\b'),
  _rule(
    r'\b(?:statement|total\s+(?:amt\s+|amount\s+)?due|min(?:imum)?\.?\s+(?:amt\s+|amount\s+)?due|is\s+due|due\s+(?:on|by|date)|payment\s+due|upcoming|scheduled|reminder)\b',
  ),
  _rule(r'\brequest(?:ed|s|ing)?\b|\bcollect\s+request'),
  _rule(
    r'\b(?:cashback|offers?|pre-?approved|apply\s+now|t\s*&\s*c|vouchers?|coupons?|congratulations|eligible|win|won|upto|discount|limited\s+period|hurry|exclusive)\b',
  ),
  _rule(r'\b(?:atm|cash\s+withdrawal|withdrawn)\b'),
];

final _phone = RegExp(r'^\+?[\d\s()-]{8,}$');

final _digits = _rule(
  r'\b(?:account|acct|a/?c|ac|card)\b\.?\s*(?:no\.?|number|num|ending(?:\s+(?:with|in))?)?\s*:?\s*(?:[x*•#]+\s*)?(\d{3,4})(?!\d)',
);
final _endingDigits = _rule(r'\bending\s+(?:with\s+|in\s+)?(?:[x*•#]+\s*)?(\d{4})(?!\d)');
final _isCard = _rule(r'\bcard\b');
final _isUpi = _rule(r'\bupi\b|\bvpa\b|@[a-z]');

final _help = _rule(r'\b(?:not\s+(?:you|u|done)|if\s+not|call|dial|report|to\s+block)\b|\bsms\s+block');
final _payees = [
  _rule(r'\bupi/p2[am]/\d+/([^/\n]{2,60})'),
  _rule(r';\s*([^;.\n]{2,60}?)\s+credited\b'),
  _rule(
    r'\b(?:at|to|towards|info:?)\s+(?:vpa\s+)?([^\n;,(]{2,60}?)(?=\s+(?:on|via|from|using|thru|through|ref|refno|rrn|upi|is|was|has|for|with|by|dated|avl|txn|and)\b|\.(?:\s|$)|\s*[\n;,(]|\s*$)',
  ),
  _rule(r'\bon\s+([a-z][^\n.;,]{1,59}?)(?=\.(?:\s|$)|\s*[\n;,]|\s*$)'),
];
final _noName = _rule(
  r'^(?:a/?c|acct?|account|your?|ur|bank|the|upi|vpa|card|mobile|\d|x+\d|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b)|\b(?:bank\s+card|credit\s+card|debit\s+card)\b',
);
final _lineSkip = _rule(
  r'\b(?:bank|card|a/?c|acct|avl|limit|bal|balance|not\s+you|sms|call|ref|ist|upi|spent|debited|debit|sent|inr|rs)\b|\d{2}',
);

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};
final _isoDate = RegExp(r'\b(20\d{2})-(\d{1,2})-(\d{1,2})');
final _numberDate = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?!\d)');
final _wordDate = _rule(
  r'\b(\d{1,2})[-\s]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[-\s,]*(\d{4}|\d{2})?(?!\d)',
);

SmsDebit? parseBankSms(String id, String body, {String? sender, required DateTime at}) {
  if (sender != null && _phone.hasMatch(sender.trim())) return null;
  final text = body.replaceAll(RegExp(r'[^\S\n]+'), ' ').trim();
  if (text.isEmpty || text.length > 1000) return null;
  final debit = _debit.firstMatch(text);
  if (debit == null) return null;
  final credit = _credit.firstMatch(text);
  if (credit != null && credit.start < debit.start) return null;
  if (_never.any((rule) => rule.hasMatch(text))) return null;
  final amount = _amountIn(text);
  if (amount == null || amount <= 0) return null;
  final digits = (_digits.firstMatch(text) ?? _endingDigits.firstMatch(text))?.group(1);
  return SmsDebit(
    id: id,
    amount: amount,
    date: _dateIn(text, at),
    merchant: _merchantIn(text),
    digits: digits,
    card: _isCard.hasMatch(text) && !_isUpi.hasMatch(text),
  );
}

double? _amountIn(String text) {
  for (final match in _amount.allMatches(text)) {
    final before = text.substring(match.start < 24 ? 0 : match.start - 24, match.start);
    if (_notTheAmount.hasMatch(before)) continue;
    return double.tryParse(match.group(1)!.replaceAll(',', ''));
  }
  final bare = _bareAmount.firstMatch(text);
  return bare == null ? null : double.tryParse(bare.group(1)!.replaceAll(',', ''));
}

String? _merchantIn(String text) {
  final help = _help.firstMatch(text);
  final head = help == null ? text : text.substring(0, help.start);
  for (final rule in _payees) {
    for (final match in rule.allMatches(head)) {
      final name = _clean(match.group(1)!);
      if (name != null) return name;
    }
  }
  final lines = head.split('\n');
  if (lines.length < 3) return null;
  for (final line in lines.skip(1)) {
    final name = line.trim();
    if (name.replaceAll(RegExp(r'[^A-Za-z]'), '').length < 2 || _lineSkip.hasMatch(name)) continue;
    return _clean(name);
  }
  return null;
}

String? _clean(String raw) {
  var name = raw.trim().replaceAll(RegExp(r'^[\s.:\-!]+|[\s.:\-!]+$'), '');
  if (name.contains('@')) name = name.split('@').first;
  name = name.trim();
  if (name.replaceAll(RegExp(r'[^A-Za-z]'), '').length < 2 || _noName.hasMatch(name)) return null;
  return name;
}

DateTime _dateIn(String text, DateTime at) {
  DateTime? found;
  if (_isoDate.firstMatch(text) case final m?) {
    found = _make(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  } else if (_wordDate.firstMatch(text) case final m?) {
    final year = m.group(3);
    found = _make(
      year == null ? at.year : _year(year),
      _months[m.group(2)!.toLowerCase()]!,
      int.parse(m.group(1)!),
    );
  } else if (_numberDate.firstMatch(text) case final m?) {
    found = _make(_year(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
  }
  final day = DateTime(at.year, at.month, at.day);
  if (found == null || found.isAfter(day.add(const Duration(days: 1))) || day.difference(found).inDays > 60) {
    return day;
  }
  return found;
}

int _year(String text) => text.length == 2 ? 2000 + int.parse(text) : int.parse(text);

DateTime? _make(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  return date.month == month ? date : null;
}
