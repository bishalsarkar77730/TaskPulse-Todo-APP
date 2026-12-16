import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/natural_dates.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

Json _result(ParsedEntry p) => {
  'text': p.text,
  'date': p.date,
  'time': p.time,
  'repeat': p.repeat,
  'has_date': p.hasDate,
  'has_time': p.time != null,
};

List<List<String?>> _cases() {
  const tasks = [
    'Call mom',
    'Pay rent',
    'Read 3 books',
    'Weekly sync',
    'Monthly report',
    'Morning run',
    'May I help',
    'Buy sun cream',
    'Call Sat about it',
    'Café für Zoë',
    'दवा लेना',
    'Sömon',
    'Meet @ office',
    '',
    'Dinner at 5 people',
    'Fix mon-key',
    'Room 12/4b',
    'Read chapter 3.5',
    'March band',
    'Lunch with Sam,',
    'Give 5% discount',
    'Émon',
  ];
  const dates = [
    'today',
    'tomorrow',
    'tomorow',
    'tmrw',
    'TMR',
    'tonight',
    'day after tomorrow',
    'the day after tmrw',
    'friday',
    'next friday',
    'this wed',
    'on mon',
    'by Sunday',
    'coming tue',
    'sat',
    'next wednesday',
    'in 3 days',
    'in two weeks',
    'in a month',
    'in 2 years',
    'in 14 months',
    '25 dec',
    'on 25th of December',
    'Dec. 25',
    'dec 25th, 2027',
    '3 jan',
    '29 feb',
    '30 feb',
    '31/02',
    '25/12',
    '5/1/27',
    '1/13',
    '2027-04-15',
    '2027-02-30',
    'next week',
    'next month',
    'next year',
    'this weekend',
    'next weekend',
    'on the 1st',
    'the 31st',
    'due 1 june',
    'starting 14 sept 2028',
    'for friday',
    '2/3/4',
    'in an hour',
    '1 may 12:30',
    'the 2nd',
  ];
  const times = [
    '6pm',
    'at 6:30 pm',
    '6.30pm',
    '09:15',
    'at 18:00',
    'at 9',
    'at 3',
    '@ 5pm',
    '@7',
    'noon',
    'at midnight',
    '12am',
    '12 p.m.',
    'in the evening',
    'this morning',
    'morning',
    'evening',
    'at 7 in the evening',
    'at 3 in the morning',
    "at 7 o'clock",
    'around 8',
    'by 10',
    'from 25',
    'at 5 times',
    '7:45 hrs',
    'at 10:75',
    'night',
    'at 0',
    '13pm',
  ];
  const repeats = [
    'every day',
    'daily',
    'everyday',
    'every 3 days',
    'every other day',
    'weekly',
    'every week',
    'every monday',
    'every mon wed fri',
    'every mon, thu & sat',
    'each tuesday and thursday',
    'weekdays',
    'every week day',
    'on weekends',
    'every weekend',
    'every 2 weeks',
    'every two weeks on mon/thu',
    'biweekly',
    'fortnightly on fri',
    'every other friday',
    'every month',
    'monthly on the 15th',
    'every month on 1st',
    'every 2 months on the last day',
    'the 20th of every month',
    'every 31st',
    'last day of every month',
    'on the last day of the month',
    'every 3 months',
    'every year',
    'yearly on 25 dec',
    'every jan 3',
    'every 29 feb',
    'annually',
    'every morning',
    'each night',
    'every 0 days',
    'every 5 years',
  ];
  const ends = [
    'until 31 mar',
    'till next friday',
    'for 10 times',
    '6 times',
    'ending on 1/2/2028',
    'through 30 feb',
    'for 0 times',
  ];
  const todays = ['2026-12-16', '2027-01-31', '2028-02-29', '2026-03-29', '2026-11-30'];

  final texts = <String>[
    for (final t in [...tasks, ...dates, ...times, ...repeats, ...ends]) ...[
      t,
      'Call mom $t',
      '$t Call mom',
      t.toUpperCase(),
    ],
    '"Monday meeting notes"',
    '“Gym every day”',
    '  ',
    'a  b   tomorrow  c',
    'Wake every day at 6:00 starting tomorrow',
    'Lunch with Sam at noon tomorrow, bring notes',
    'Monthly report monthly on the 15th',
    'Weekly sync weekly',
    'Gym every monday until friday',
    'Wait until 31 mar',
    'Pay on the 31st',
    'x tomorrow y friday z 6pm 7pm',
    '-- tomorrow --',
    'Trip: tomorrow; pack',
    'emoji 🎂 party friday 6pm',
    'Line one\ntomorrow 5pm',
    'tomorrow, and every friday',
    'Show tonight, sleep today',
    'Show today, sleep tonight',
  ];
  final random = Random(5);
  T pick<T>(List<T> list) => list[random.nextInt(list.length)];
  for (var i = 0; i < 4000; i++) {
    final parts = [
      pick(tasks),
      if (random.nextDouble() < .7) pick(dates),
      if (random.nextDouble() < .6) pick(times),
      if (random.nextDouble() < .6) pick(repeats),
      if (random.nextDouble() < .3) pick(ends),
    ];
    if (random.nextBool()) parts.shuffle(random);
    texts.add(parts.join(pick([' ', ' ', ' ', ', ', '  '])));
  }
  return [
    for (final t in texts) [t, pick(todays), random.nextBool() ? null : pick(todays)],
  ];
}

const _script = '''
import json, sys
from datetime import date
sys.path.insert(0, "../soft")
from taskpulse.models.nlp_dates import parse
day = lambda s: date.fromisoformat(s) if s else None
cases = json.load(open(sys.argv[1], encoding="utf-8"))
json.dump([parse(t, today=day(a), default_date=day(b)) for t, a, b in cases], open(sys.argv[2], "w", encoding="utf-8"))
''';

void main() {
  ParsedEntry parse(String text) => parseEntry(text, today: DateTime(2026, 12, 16));

  test('understands everyday phrases', () {
    final call = parse('Call mom tomorrow 6pm');
    expect((call.text, call.date, call.time, call.repeat), ('Call mom', '2026-12-17', '18:00', null));
    final rent = parse('Pay rent every month on 1st');
    expect((rent.text, rent.date), ('Pay rent', '2027-01-01'));
    expect(rent.repeat, repeatRule('monthly', monthDay: 1));
    expect(parse('"Monday meeting"').text, 'Monday meeting');
    expect(parse('Buy milk').hasDate, isFalse);
  });

  test('absurd numbers are harmless', () {
    expect(parse('Thing in 99999999999999999999 years').hasDate, isFalse);
    expect(parse('Thing every 99999999999999999999 days').text, 'Thing');
  });

  test('reads thousands of phrases exactly like the desktop', () async {
    final cases = _cases();
    final folder = Directory.systemTemp.createTempSync('taskpulse-phrases-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final input = File('${folder.path}/in.json')..writeAsStringSync(jsonEncode(cases));
    final output = File('${folder.path}/out.json');
    final run = await Process.run(python, ['-c', _script, input.path, output.path], environment: {'PYTHONUTF8': '1'});
    expect(run.exitCode, 0, reason: '${run.stderr}');
    final expected = jsonDecode(output.readAsStringSync()) as List;
    final wrong = <String>[];
    for (final (i, c) in cases.indexed) {
      final ours = _result(
        parseEntry(c[0]!, today: parseDate(c[1]!), defaultDate: c[2] == null ? null : parseDate(c[2]!)),
      );
      if (!sameJson(ours, expected[i])) wrong.add('$c\n  here    $ours\n  desktop ${expected[i]}');
    }
    expect(wrong, isEmpty, reason: '${wrong.length} of ${cases.length} differ:\n${wrong.take(8).join('\n')}');
  }, skip: hasDesktop ? false : 'needs the desktop code');
}
