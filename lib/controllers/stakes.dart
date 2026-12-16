class Stakes {
  const Stakes(this.before, this.after, this.whole, this.text);
  final int before, after, whole;
  final String text;
}

bool justNow(Object? moment, {DateTime? now}) {
  final at = DateTime.tryParse('$moment');
  if (at == null) return false;
  final age = (now ?? DateTime.now()).difference(at);
  return !age.isNegative && age < const Duration(minutes: 1);
}
