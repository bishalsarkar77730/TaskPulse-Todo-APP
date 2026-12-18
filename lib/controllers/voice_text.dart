final _spaces = RegExp(r'\s+');
final _meridiem = RegExp(r'\b([ap])\.?\s?m\b\.?', caseSensitive: false);
final _asks = RegExp(
  r'^(?:(?:ok(?:ay)?|hey|please)[\s,]+)*(?:remind me to|add (?:a )?task(?: to)?|new task|i need to|i have to)\s+',
  caseSensitive: false,
);
final _ending = RegExp(r'[\s.!?,]+$');

String spokenTask(String heard) {
  var text = heard.replaceAll(_spaces, ' ').trim();
  text = text.replaceAllMapped(_meridiem, (m) => '${m[1]!.toLowerCase()}m');
  text = text.replaceFirst(_asks, '').replaceFirst(_ending, '').trim();
  if (text.isEmpty) return '';
  return text[0].toUpperCase() + text.substring(1);
}
