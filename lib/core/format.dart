/// Dates and money as the user sees them, and the keys records use.
library;

import 'package:intl/intl.dart';

/// Currency code -> (symbol, name). The same list as the desktop software.
const currencies = {
  'INR': ('₹', 'Indian rupee'),
  'USD': (r'$', 'US dollar'),
  'EUR': ('€', 'Euro'),
  'GBP': ('£', 'British pound'),
  'AED': ('AED ', 'UAE dirham'),
  'AUD': (r'A$', 'Australian dollar'),
  'CAD': (r'C$', 'Canadian dollar'),
  'SGD': (r'S$', 'Singapore dollar'),
  'JPY': ('¥', 'Japanese yen'),
  'BDT': ('৳', 'Bangladeshi taka'),
  'NPR': ('Rs ', 'Nepalese rupee'),
  'PKR': ('Rs ', 'Pakistani rupee'),
  'LKR': ('Rs ', 'Sri Lankan rupee'),
};
const defaultCurrency = 'INR';

String _symbol = currencies[defaultCurrency]!.$1;
String get currencySymbol => _symbol;
void setCurrency(Object? code) => _symbol = (currencies[code] ?? currencies[defaultCurrency]!).$1;

/// Reads numbers however they were stored: as numbers or text.
double toDouble(Object? value) => value is num ? value.toDouble() : double.tryParse('${value ?? ''}') ?? 0;

/// `₹12,400` or `-₹350.50`: no decimals for whole amounts.
String money(Object? value) {
  final amount = toDouble(value), whole = amount == amount.roundToDouble();
  final text = NumberFormat(whole ? '#,##0' : '#,##0.00', 'en_US').format(amount.abs());
  return '${amount < 0 ? '-' : ''}$_symbol$text';
}

/// `2026-12-16`, how records store dates.
String dateKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
String monthKey(DateTime date) => DateFormat('yyyy-MM').format(date);
DateTime parseDate(String key) => DateTime.parse(key);
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);
String today() => dateKey(DateTime.now());

/// [days] later, by the calendar (safe across daylight saving changes).
DateTime addDays(DateTime date, int days) => DateTime(date.year, date.month, date.day + days);

/// "Today", "Tomorrow", "Fri 19 Dec" or "19 Dec 2027".
String friendlyDate(DateTime date, {DateTime? now}) {
  final reference = dateOnly(now ?? DateTime.now());
  final days = (dateOnly(date).difference(reference).inHours / 24).round();
  return switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => DateFormat(date.year == reference.year ? 'EEE d MMM' : 'd MMM yyyy').format(date),
  };
}
