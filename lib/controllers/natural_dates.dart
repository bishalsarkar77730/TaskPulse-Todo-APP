/// Typed task entry: pulls a date, a time and a repeat rule out of what the
/// user wrote ("Call mom tomorrow 6pm") and keeps the rest as the task text.
/// A port of the desktop's taskpulse/models/nlp_dates.py, pattern for pattern;
/// change both together.
library;

import 'dart:math';

import '../core/format.dart';
import '../models/merge.dart' show Json;

class ParsedEntry {
  const ParsedEntry(this.text, this.date, {this.time, this.repeat, this.hasDate = false});

  final String text;

  /// `yyyy-MM-dd`. For a repeating task, its first occurrence.
  final String date;

  /// `HH:mm`
  final String? time;

  /// The rule as tasks store it, see [repeatRule].
  final Json? repeat;

  /// Whether the text named a date, or its repeat rule moved the first one.
  final bool hasDate;
}

// ── vocabulary ─────────────────────────────────────────────────────────────

const _weekdays = {
  'monday': 0, 'mon': 0, 'tuesday': 1, 'tues': 1, 'tue': 1, 'wednesday': 2, 'weds': 2, 'wed': 2, //
  'thursday': 3, 'thurs': 3, 'thur': 3, 'thu': 3, 'friday': 4, 'fri': 4, 'saturday': 5, 'sat': 5, //
  'sunday': 6, 'sun': 6,
};
const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
const _numberWords = {
  'a': 1, 'an': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, //
  'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12, 'other': 2,
};
const _partsOfDay = {'morning': 9, 'afternoon': 14, 'evening': 18, 'tonight': 20, 'night': 21};

// Abbreviations safe on their own ("mon", "sat", "sun" need "on"/"next"/"this").
const _wdStandalone =
    r'(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|tues|tue|weds|wed|thurs|thur|thu|fri)';
const _wdAny = '(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|'
    'tues|weds|thurs|thur|mon|tue|wed|thu|fri|sat|sun)';
const _wdList = '$_wdAny\\b(?:\\s*(?:,|/|&|\\band\\b)?\\s*$_wdAny\\b)*';
const _mon = r'(?:january|february|march|april|may|june|july|august|september|october|november|december|'
    r'jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec)\b\.?';
const _day = r'(?:3[01]|[12]\d|0?[1-9])(?:st|nd|rd|th)?\b';
const _ordinal = r'(?:3[01]|[12]\d|0?[1-9])(?:st|nd|rd|th)\b';
const _num = r'(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)';
const _notTime = r"(?!\s*(?:am|pm|a\.m|p\.m|:\d|\.\d|h\b|hrs?\b|o'?clock))";
const _year = r'(?:,?\s+\d{4}\b)?';

/// Words dropped from either end of the leftover text.
const _filler = {
  'on', 'at', 'by', 'due', 'from', 'starting', 'until', 'till', 'in', 'for', //
  'the', 'and', 'every', 'each', '@', '-', ',', '·', '',
};

/// Python's `\b` and `\w` know every alphabet; Dart's only know English.
RegExp _re(String pattern) => RegExp(
    pattern
        .replaceAll(r'\b', r'(?:(?<=[\p{L}\p{N}_])(?![\p{L}\p{N}_])|(?<![\p{L}\p{N}_])(?=[\p{L}\p{N}_]))')
        .replaceAll(r'\w', r'[\p{L}\p{N}_]'),
    caseSensitive: false,
    unicode: true);

// ── small helpers ──────────────────────────────────────────────────────────

int _weekday(DateTime d) => d.weekday - 1;

/// Absurdly long numbers are capped, so they can't break date arithmetic.
int _int(String digits) => min(int.tryParse(digits) ?? 100000, 100000);
int _number(String word) => _numberWords[word.toLowerCase()] ?? _int(word);
final _digits = RegExp(r'\d+');
List<int> _ints(String text) => [for (final m in _digits.allMatches(text)) _int(m[0]!)];
List<String> _words(String s) => s.trim().split(RegExp(r'\s+'));

final _anyWeekday = _re(_wdAny);
List<int> _weekdayList(String text) =>
    {for (final m in _anyWeekday.allMatches(text)) _weekdays[m[0]!.toLowerCase()]!}.toList()..sort();

int _month(String word) => _months.indexOf(word.toLowerCase().substring(0, 3)) + 1;

DateTime? _date(int year, int month, int day) {
  if (year < 1 || year > 9999) return null;
  final d = DateTime(year, month, day);
  return d.year == year && d.month == month && d.day == day ? d : null;
}

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// [start] moved by [months], clamping the day to the month's end.
DateTime addMonths(DateTime start, int months) {
  final first = DateTime(start.year, start.month + months);
  return DateTime(first.year, first.month, min(start.day, daysInMonth(first.year, first.month)));
}

/// A day and month without a year means the next time it comes round.
DateTime? _upcoming(int month, int day, DateTime today, int? year) {
  if (year != null) return _date(year, month, day);
  final d = _date(today.year, month, day);
  if (d == null) {
    // 29 Feb in an ordinary year: the next leap year
    for (var y = today.year + 1; y < today.year + 9; y++) {
      if (_date(y, month, day) case final leap?) return leap;
    }
    return null;
  }
  return d.isBefore(today) ? _date(today.year + 1, month, day) ?? _date(today.year + 4, month, day) : d;
}

DateTime _nextWeekday(DateTime today, int weekday, {required bool strictlyAfter}) {
  final ahead = (weekday - _weekday(today)) % 7;
  return addDays(today, ahead == 0 && strictlyAfter ? 7 : ahead);
}

/// First date on or after [base] whose day is [monthDay] (clamped) or the last.
DateTime _monthDayOnOrAfter(DateTime base, Object monthDay) {
  for (var i = 0; i < 3; i++) {
    final last = daysInMonth(base.year, base.month + i);
    final d = DateTime(base.year, base.month + i, monthDay is int ? min(monthDay, last) : last);
    if (!d.isBefore(base)) return d;
  }
  return base;
}

// ── date phrases ───────────────────────────────────────────────────────────

typedef _DateReader = DateTime? Function(String phrase, DateTime today);

final _dayMonth = _re('\\s*($_day)\\s*(?:of\\s+)?($_mon)(?:,?\\s+(\\d{4}))?');
final _monthDay = _re('\\s*($_mon)\\s+($_day)(?:,?\\s+(\\d{4}))?');
final _inN = _re('in\\s+($_num|an?)\\s+(day|week|month|year)');

DateTime? _readNumeric(String s, DateTime today) {
  final parts = _ints(s);
  if (parts[1] < 1 || parts[1] > 12) return null;
  final year = parts.length < 3 ? null : (parts[2] < 100 ? parts[2] + 2000 : parts[2]);
  return _upcoming(parts[1], parts[0], today, year);
}

DateTime? _readNamed(Match m, int day, int month, DateTime today) =>
    _upcoming(_month(m[month]!), _ints(m[day]!).first, today, m[3] == null ? null : int.parse(m[3]!));

DateTime? _readIn(String s, DateTime today) {
  final m = _inN.firstMatch(s)!;
  final n = _number(m[1]!);
  final date = switch (m[2]!.toLowerCase()) {
    'day' => addDays(today, n),
    'week' => addDays(today, 7 * n),
    'month' => addMonths(today, n),
    _ => addMonths(today, 12 * n),
  };
  return date.year <= 9999 ? date : null;
}

final List<(String, _DateReader)> _datePatterns = [
  (
    r'\b\d{4}-\d{1,2}-\d{1,2}\b',
    (s, _) {
      final [y, m, d] = _ints(s);
      return _date(y, m, d);
    }
  ),
  (r'\b\d{1,2}/\d{1,2}(?:/(?:\d{4}|\d{2}))?\b(?!/)', _readNumeric),
  (
    '\\b$_day$_notTime\\s*(?:of\\s+)?$_mon$_year',
    (s, today) => _readNamed(_dayMonth.matchAsPrefix(s)!, 1, 2, today)
  ),
  ('\\b$_mon\\s+$_day$_notTime$_year', (s, today) => _readNamed(_monthDay.matchAsPrefix(s)!, 2, 1, today)),
  (r'\b(?:the\s+)?day\s+after\s+(?:tomorrow|tmrw?)\b', (_, today) => addDays(today, 2)),
  (
    r'\b(?:today|tonight|tomorrow|tomorow|tmrw|tmr)\b',
    (s, today) => addDays(today, RegExp('^(?:tom|tmr)', caseSensitive: false).hasMatch(s) ? 1 : 0)
  ),
  ('\\bin\\s+(?:$_num|an?)\\s+(?:days?|weeks?|months?|years?)\\b', _readIn),
  (
    r'\bnext\s+(?:week|month|year)\b',
    (s, today) => switch (_words(s).last.toLowerCase()) {
          'week' => _nextWeekday(today, 0, strictlyAfter: true),
          'month' => DateTime(today.year, today.month + 1),
          _ => DateTime(today.year + 1),
        }
  ),
  (
    r'\b(?:this|the|next)\s+weekend\b',
    (s, today) => _nextWeekday(today, 5, strictlyAfter: s.toLowerCase().startsWith('next'))
  ),
  (
    '\\b(?:(?:next|this|coming|on|by)\\s+$_wdAny\\b|$_wdStandalone\\b)',
    (s, today) {
      final words = _words(s.toLowerCase());
      return _nextWeekday(today, _weekdays[words.last]!, strictlyAfter: words.first == 'next');
    }
  ),
  ('\\b(?:on\\s+)?the\\s+$_ordinal', (s, today) => _monthDayOnOrAfter(today, _ints(s).first)),
];
final _dateAny = '(?:${_datePatterns.map((p) => p.$1).join('|')})';

final List<(RegExp, _DateReader)> _wholeDates = [
  for (final (pattern, read) in _datePatterns) (_re('^(?:$pattern)\$'), read)
];

/// The date a whole phrase like "25 dec" or "next friday" names, or null.
DateTime? parseDatePhrase(String text, DateTime today) {
  text = text.trim();
  for (final (pattern, read) in _wholeDates) {
    if (pattern.hasMatch(text)) return read(text, today);
  }
  return null;
}

// ── times ──────────────────────────────────────────────────────────────────

enum _Precision { exact, bare, part }

typedef _Time = (int hour, int minute, _Precision precision);

const _at = r'(?:(?:\b(?:at|by|around|from)\s+)|(?:(?<!\w)@\s*))';
final _clock12 = RegExp(r'(\d{1,2})(?:[:.](\d{2}))?\s*([ap])', caseSensitive: false);
final _clock24 = RegExp(r'(\d{1,2}):(\d{2})');

_Time _readAmPm(String s) {
  final m = _clock12.firstMatch(s)!;
  final pm = m[3]!.toLowerCase() == 'p';
  return (int.parse(m[1]!) % 12 + (pm ? 12 : 0), int.parse(m[2] ?? '0'), _Precision.exact);
}

_Time _readBare(String s) {
  final hour = _ints(s).first;
  // "at 3" is far more likely 3 pm than 3 am
  return (hour >= 1 && hour <= 6 ? hour + 12 : hour, 0, _Precision.bare);
}

final List<(RegExp, _Time Function(String))> _timePatterns = [
  (
    _re('$_at?\\b(?:noon|midday|midnight)\\b'),
    (s) => (s.toLowerCase().contains('midnight') ? 0 : 12, 0, _Precision.exact)
  ),
  (_re('$_at?\\b(?:1[0-2]|0?[1-9])(?:[:.][0-5]\\d)?\\s*(?:am|pm|a\\.m\\.?|p\\.m\\.?)(?!\\w)'), _readAmPm),
  (
    _re('$_at?\\b(?:[01]?\\d|2[0-3]):[0-5]\\d\\b(?:\\s*(?:hrs?|h)\\b)?'),
    (s) {
      final m = _clock24.firstMatch(s)!;
      return (int.parse(m[1]!), int.parse(m[2]!), _Precision.exact);
    }
  ),
  (
    _re("$_at(?:[01]?\\d|2[0-3])\\b(?:\\s*o'?clock\\b)?"
        r'(?!\s*(?:[:/.\-]\d|%|st\b|nd\b|rd\b|th\b|days?\b|weeks?\b|months?\b|years?\b|'
        r'times?\b|hours?\b|mins?\b|minutes?\b|people\b|of\b))'),
    _readBare
  ),
];

// ── scanner ────────────────────────────────────────────────────────────────

/// Matches patterns against the original text, marking used characters so
/// later passes skip them and the leftovers become the task text.
class _Scanner {
  _Scanner(this.text) : used = List.filled(text.length, false);

  final String text;
  final List<bool> used;

  /// Uses up the best match of [pattern] that [read] accepts: the longest, or
  /// on a tie the later one ("Weekly sync weekly": the first word is a name).
  T? take<T extends Object>(RegExp pattern, T? Function(RegExpMatch) read) {
    (int, int, T)? best;
    for (final m in pattern.allMatches(text)) {
      if (m.start == m.end || used.getRange(m.start, m.end).contains(true)) continue;
      final result = read(m);
      if (result != null && (best == null || m.end - m.start >= best.$2 - best.$1)) {
        best = (m.start, m.end, result);
      }
    }
    if (best == null) return null;
    used.fillRange(best.$1, best.$2, true);
    return best.$3;
  }

  /// Is the nearest non-space character before [index] already used?
  bool usedBefore(int index) {
    final before = text.substring(0, index).trimRight().length;
    return before > 0 && used[before - 1];
  }

  static final _edges = RegExp(r'^[,.;:]+|[,.;:]+$');

  String leftover() {
    final chars = [for (var i = 0; i < text.length; i++) used[i] ? ' ' : text[i]];
    bool isFiller(String word) => _filler.contains(word.toLowerCase().replaceAll(_edges, ''));
    final words = _words(chars.join());
    while (words.isNotEmpty && isFiller(words.first)) {
      words.removeAt(0);
    }
    while (words.isNotEmpty && isFiller(words.last)) {
      words.removeLast();
    }
    return words
        .join(' ')
        .replaceAllMapped(RegExp(r'\s+([,.;:!?])'), (m) => m[1]!)
        .replaceAll(RegExp(r'^[ ,;:-]+|[ ,;:-]+$'), '');
  }
}

// ── recurrence ─────────────────────────────────────────────────────────────

/// A repeat rule in the form tasks store it. [freq] is `daily`, `weekly`,
/// `monthly` or `yearly`; weekdays count from Monday = 0; [monthDay] is 1-31
/// or `'last'`; [until] is the last allowed day, `yyyy-MM-dd`; [count] includes
/// the first one.
Json repeatRule(String freq,
        {int interval = 1, List<int> weekdays = const [], Object? monthDay, String? until, int? count}) =>
    {
      'freq': freq,
      'interval': max(1, interval),
      'weekdays': [...weekdays],
      'month_day': monthDay,
      'until': until,
      'count': count,
    };

typedef _Repeat = ({Json rule, String? partOfDay, String? anchor});
_Repeat _repeat(Json rule, {String? partOfDay, String? anchor}) => (rule: rule, partOfDay: partOfDay, anchor: anchor);

int _interval(String? word) => word == null ? 1 : _number(word);
Object? _monthDayValue(String? text) =>
    text == null ? null : (text.toLowerCase().contains('last') ? 'last' : _ints(text).first);

const _everyNum = '(?:every|each)\\s+(?:($_num|other)\\s+)?';
const _dateOfYear = '(?:$_day$_notTime\\s*(?:of\\s+)?$_mon)|(?:$_mon\\s+$_day)';

final List<(RegExp, _Repeat Function(RegExpMatch))> _repeatPatterns = [
  // last day of every month / of every 2 months
  (
    _re('\\b(?:on\\s+)?(?:the\\s+)?last\\s+day\\s+of\\s+(?:every|each)\\s+(?:($_num|other)\\s+)?months?\\b'
        '|\\b(?:on\\s+)?(?:the\\s+)?last\\s+day\\s+of\\s+the\\s+month\\b'),
    (m) => _repeat(repeatRule('monthly', interval: _interval(m[1]), monthDay: 'last'))
  ),
  // 15th of every month
  (
    _re('\\b(?:on\\s+)?(?:the\\s+)?($_ordinal)\\s+of\\s+(?:every|each)\\s+(?:($_num|other)\\s+)?months?\\b'),
    (m) => _repeat(repeatRule('monthly', interval: _interval(m[2]), monthDay: _ints(m[1]!).first))
  ),
  // every month on the 1st / monthly on the last day
  (
    _re('\\b(?:${_everyNum}months?|monthly)'
        '(?:\\s+on(?:\\s+the)?\\s+($_day|last\\s+day)(?:\\s+of\\s+the\\s+month)?)?'),
    (m) => _repeat(repeatRule('monthly', interval: _interval(m[1]), monthDay: _monthDayValue(m[2])))
  ),
  // every 15th
  (
    _re('\\bevery\\s+($_ordinal)(?:\\s+of\\s+the\\s+month)?'),
    (m) => _repeat(repeatRule('monthly', monthDay: _ints(m[1]!).first))
  ),
  (
    _re(r'\b(?:(?:on|every|each)\s+)?weekdays\b|\b(?:every|each)\s+(?:week\s*day|weekday)\b'),
    (_) => _repeat(repeatRule('weekly', weekdays: [0, 1, 2, 3, 4]))
  ),
  (
    _re(r'\b(?:(?:on|every|each)\s+)?weekends\b|\b(?:every|each)\s+weekend\b'),
    (_) => _repeat(repeatRule('weekly', weekdays: [5, 6]))
  ),
  // every 2 weeks on mon, thu / weekly / fortnightly
  (
    _re('\\b(?:${_everyNum}weeks?|weekly|(biweekly|fortnightly))(?:\\s+on\\s+($_wdList))?'),
    (m) => _repeat(
        repeatRule('weekly', interval: m[2] != null ? 2 : _interval(m[1]), weekdays: _weekdayList(m[3] ?? '')))
  ),
  (
    _re('\\b(?:every|each)\\s+other\\s+($_wdList)'),
    (m) => _repeat(repeatRule('weekly', interval: 2, weekdays: _weekdayList(m[1]!)))
  ),
  (_re('\\b(?:every|each)\\s+($_wdList)'), (m) => _repeat(repeatRule('weekly', weekdays: _weekdayList(m[1]!)))),
  (
    _re(r'\b(?:every|each)\s+(morning|afternoon|evening|night)\b'),
    (m) => _repeat(repeatRule('daily'), partOfDay: m[1]!.toLowerCase())
  ),
  // every day / every 3 days
  (
    _re('\\b(?:${_everyNum}days?|daily|everyday)\\b'),
    (m) => _repeat(repeatRule('daily', interval: _interval(m[1])))
  ),
  // every 25 dec
  (_re('\\b(?:every|each)\\s+($_dateOfYear)'), (m) => _repeat(repeatRule('yearly'), anchor: m[1])),
  // every year / yearly on 25 dec
  (
    _re('\\b(?:${_everyNum}years?|yearly|annually)(?:\\s+on\\s+($_dateOfYear))?'),
    (m) => _repeat(repeatRule('yearly', interval: _interval(m[1])), anchor: m[2])
  ),
];

final _until = _re('\\b(?:until|till|til|through|thru|ending(?:\\s+on)?|ends?(?:\\s+on)?)\\s+($_dateAny)');
final _count = _re('\\b(?:for\\s+)?($_num)\\s+(?:times|occurrences|occurences)\\b');

/// The first date on or after [base] that matches [rule].
DateTime firstOccurrence(Json rule, DateTime base) {
  final weekdays = rule['weekdays'] as List? ?? const [];
  if (rule['freq'] == 'weekly' && weekdays.isNotEmpty) {
    for (var i = 0; i < 7; i++) {
      final d = addDays(base, i);
      if (weekdays.contains(_weekday(d))) return d;
    }
  }
  if (rule['freq'] == 'monthly' && rule['month_day'] != null) {
    return _monthDayOnOrAfter(base, rule['month_day'] as Object);
  }
  return base;
}

// ── parsing ────────────────────────────────────────────────────────────────

final _quoted = RegExp('^\\s*["“”](.*)["“”]\\s*\$');
final _datePrefix = _re(r'^\s*(?:on|at|by|due|from|starting|for)\s+');
final _fillDates = [
  for (final (pattern, _) in _datePatterns) _re('(?:\\b(?:on|at|by|due|from|starting|for)\\s+)?$pattern')
];
final _partOfDay = _re(r'\b(in\s+the\s+|this\s+)?(morning|afternoon|evening|night)\b');

/// Splits [text] into task text, date, time and repeat rule. [today] anchors
/// words like "tomorrow"; [defaultDate] is used when no date is named. Text in
/// quotes is taken literally.
ParsedEntry parseEntry(String text, {DateTime? today, DateTime? defaultDate}) {
  final now = dateOnly(today ?? DateTime.now());
  final fallback = dateOnly(defaultDate ?? now);
  if (_quoted.firstMatch(text) case final literal?) return ParsedEntry(literal[1]!.trim(), dateKey(fallback));
  final scan = _Scanner(text);

  // 1. repeat rule, then when it ends
  _Repeat? repeat;
  for (final (pattern, read) in _repeatPatterns) {
    if ((repeat = scan.take(pattern, read)) != null) break;
  }
  final rule = repeat?.rule;
  if (rule != null) {
    if (scan.take(_until, (m) => parseDatePhrase(m[1]!, now)) case final until?) rule['until'] = dateKey(until);
    rule['count'] = scan.take(_count, (m) => _number(m[1]!) > 0 ? _number(m[1]!) : null);
  }

  // 2. one date
  (DateTime, String)? readDate(RegExpMatch m) {
    final phrase = m[0]!.trim(), body = phrase.replaceFirst(_datePrefix, '').trim();
    for (final (whole, read) in _wholeDates) {
      if (!whole.hasMatch(body) && !whole.hasMatch(phrase)) continue;
      final date = read(body, now);
      return date == null ? null : (date, phrase.toLowerCase());
    }
    return null;
  }

  (DateTime, String)? named;
  for (final pattern in _fillDates) {
    if ((named = scan.take(pattern, readDate)) != null) break;
  }
  final tonight = named?.$2.contains('tonight') ?? false;
  var when = named?.$1;
  if (repeat?.anchor case final anchor? when when == null) when = parseDatePhrase(anchor, now);

  // 3. one time
  _Time? time;
  for (final (pattern, read) in _timePatterns) {
    if ((time = scan.take(pattern, (m) => read(m[0]!))) != null) break;
  }

  // 4. part of day ("tomorrow evening", "in the morning")
  final part = scan.take(_partOfDay, (m) => m[1] != null || scan.usedBefore(m.start) ? m[2]!.toLowerCase() : null);
  if (time == null) {
    final name = part ?? repeat?.partOfDay ?? (tonight ? 'tonight' : null);
    if (name != null) time = (_partsOfDay[name]!, 0, _Precision.part);
  } else if (part != null && part != 'morning' && time.$1 < 12 && time.$3 != _Precision.exact) {
    time = (time.$1 + 12, time.$2, time.$3);
  } else if (part == 'morning' && time.$3 == _Precision.bare && time.$1 > 12) {
    time = (time.$1 - 12, time.$2, time.$3);
  }

  // 5. the date, moved to the rule's first occurrence
  var date = when ?? fallback;
  if (rule != null) {
    if (rule['freq'] == 'weekly' && (rule['weekdays'] as List).isEmpty) rule['weekdays'] = [_weekday(date)];
    if (rule['freq'] == 'monthly') rule['month_day'] ??= date.day;
    final first = firstOccurrence(rule, date);
    if (first != date) when = date = first;
  }
  String two(int n) => '$n'.padLeft(2, '0');
  return ParsedEntry(
    scan.leftover(),
    dateKey(date),
    time: time == null ? null : '${two(time.$1)}:${two(time.$2)}',
    repeat: rule,
    hasDate: when != null,
  );
}
