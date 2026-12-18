import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/natural_dates.dart';
import 'package:taskpulse/controllers/voice_text.dart';

void main() {
  final today = DateTime(2026, 12, 18);
  ({String text, String date, String? time}) heard(String words) {
    final entry = parseEntry(spokenTask(words), today: today);
    return (text: entry.text, date: entry.date, time: entry.time);
  }

  test('spoken words are tidied like typed text', () {
    expect(spokenTask('  pay electricity bill tomorrow at 6 p.m. '), 'Pay electricity bill tomorrow at 6 pm');
    expect(spokenTask('Remind me to call mom at 7 A.M.'), 'Call mom at 7 am');
    expect(spokenTask('okay add a task to buy milk.'), 'Buy milk');
    expect(spokenTask('I am at a meeting'), 'I am at a meeting');
    expect(spokenTask('send the group map'), 'Send the group map');
    expect(spokenTask('   '), '');
    expect(spokenTask('remind me to'), 'Remind me to');
  });

  test('what is heard goes through the quick add parser', () {
    expect(heard('pay electricity bill tomorrow at 6 pm'), (
      text: 'Pay electricity bill',
      date: '2026-12-19',
      time: '18:00',
    ));
    expect(heard('pay electricity bill tomorrow at 6 p.m.'), (
      text: 'Pay electricity bill',
      date: '2026-12-19',
      time: '18:00',
    ));
    expect(heard('remind me to call mom on Monday at 7:30 PM'), (text: 'Call mom', date: '2026-12-21', time: '19:30'));
    expect(heard('buy groceries'), (text: 'Buy groceries', date: '2026-12-18', time: null));
  });
}
