import '../habits.dart' show countDays;
import 'story.dart' show withArticle;

enum VoiceState { seed, thriving, okay, thirsty, wilting, rotting, recovering, comeback, stageUp, evening, completed }

const voiceLabels = {
  VoiceState.seed: 'Just planted',
  VoiceState.thriving: 'Thriving',
  VoiceState.okay: 'Doing fine',
  VoiceState.thirsty: 'Thirsty',
  VoiceState.wilting: 'Wilting',
  VoiceState.rotting: 'Rotting',
  VoiceState.recovering: 'Recovering',
  VoiceState.comeback: 'Came back',
  VoiceState.stageUp: 'Grew today',
  VoiceState.evening: 'Waiting tonight',
  VoiceState.completed: 'Harvested',
};

class Voice {
  const Voice(this.state, this.line);

  final VoiceState state;
  final String line;

  String get label => voiceLabels[state]!;

  @override
  String toString() => '$label: $line';
}

class _Say {
  const _Say(this.name, this.days, this.species, this.stage);

  final String name, species, stage;
  final int days;

  String get comma => name.isEmpty ? '' : ', $name';
  String get daysText => countDays(days);
  String get aStage => withArticle(stage);
  String get aStageTitle => aStage.isEmpty ? aStage : aStage[0].toUpperCase() + aStage.substring(1);
}

typedef _Line = String Function(_Say s);

final Map<VoiceState, List<_Line>> _lines = {
  VoiceState.seed: [
    (s) => 'Just planted${s.comma}. It\'s waiting for its first drink.',
    (s) => 'Every tree you\'ve ever seen started exactly like this.',
    (s) => 'A seed and a promise. Today is a good day to begin.',
  ],
  VoiceState.thriving: [
    (s) => s.days > 1
        ? 'Look at it${s.comma}. That\'s ${s.daysText} of you showing up.'
        : 'Look at it${s.comma}. It\'s growing because you showed up.',
    (s) => 'It\'s growing because you keep coming back.',
    (s) => 'Strong roots${s.comma}. You did that, one day at a time.',
    (s) => 'Green and steady. This is what showing up looks like.',
  ],
  VoiceState.okay: [
    (s) => 'Doing fine. A check-in soon will keep it that way.',
    (s) => 'Still green${s.comma}. It would love a little attention today.',
    (s) => 'Holding steady. One small step keeps the leaves up.',
  ],
  VoiceState.thirsty: [
    (s) => 'It\'s been ${s.daysText}. It\'s still here, a little thirsty.',
    (s) => 'The soil is getting dry${s.comma}. A small check-in is all it needs.',
    (s) => 'A little thirsty, nothing more. It\'s easy to turn around today.',
  ],
  VoiceState.wilting: [
    (s) => 'It misses you${s.comma}. One small check-in is enough to turn this around.',
    (s) => 'The leaves are drooping, but the roots are still alive.',
    (s) => s.days > 1
        ? '${s.daysText[0].toUpperCase()}${s.daysText.substring(1)} is a while. It isn\'t too late, it never is.'
        : 'It isn\'t too late. It never is.',
  ],
  VoiceState.rotting: [
    (s) => 'This happens to everyone. Start again today, roots remember.',
    (s) => 'It looks rough${s.comma}, but nothing you built is gone. One check-in starts the recovery.',
    (s) => 'Even old trees come back after a hard winter. Today can be day one.',
  ],
  VoiceState.recovering: [
    (s) => 'It\'s coming back. Keep going${s.comma}.',
    (s) => 'Fresh green at the tips. It noticed you\'re back.',
    (s) => 'Recovery is quiet work, and you\'re doing it.',
  ],
  VoiceState.comeback: [
    (s) => 'You came back${s.comma}. That\'s the part that counts.',
    (s) => s.days > 1
        ? 'After ${s.daysText} away, you came back. It remembered you.'
        : 'You came back, and it remembered you.',
    (s) => 'Fully green again, because you returned.',
  ],
  VoiceState.stageUp: [
    (s) => 'It just became ${s.aStage}.',
    (s) => '${s.aStageTitle} now${s.comma}. You grew this.',
    (s) => 'Something changed today: it\'s ${s.aStage} now.',
  ],
  VoiceState.evening: [
    (s) => 'Still time today. Your ${s.species} has waited ${s.daysText} for this.',
    (s) => 'The evening is still yours${s.comma}. ${s.days} in a row, keep the thread going.',
    (s) => 'Before the day ends, one check-in keeps ${s.daysText} alive.',
  ],
  VoiceState.completed: [
    (s) => 'You did it${s.comma}. Every fruit here is a day you chose this.',
    (s) => 'Harvest time. You grew this, day after day.',
    (s) => 'From a seed to this. Remember how it felt to begin.',
  ],
};

int dayOfYear(DateTime day) => DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(day.year)).inDays + 1;

int voiceVariants(VoiceState state) => _lines[state]!.length;

Voice voiceLine(
  VoiceState state,
  DateTime day, {
  String name = '',
  int days = 0,
  String species = 'plant',
  String stage = 'sprout',
  int seed = 0,
}) {
  final lines = _lines[state]!;
  final pick = (dayOfYear(day) + seed) % lines.length;
  return Voice(state, lines[pick](_Say(name.trim(), days, species, stage)));
}

String firstName(String? fullName) {
  final word = (fullName ?? '').trim().split(RegExp(r'\s+')).first;
  if (word.isEmpty || word.contains('@') || !RegExp(r'\p{L}', unicode: true).hasMatch(word)) return '';
  return word[0].toUpperCase() + word.substring(1);
}

VoiceState voiceStateFor({
  required int health,
  bool started = true,
  bool completed = false,
  bool comebackToday = false,
  bool stageUpToday = false,
  bool eveningStreak = false,
  bool recovering = false,
}) {
  if (completed) return VoiceState.completed;
  if (comebackToday) return VoiceState.comeback;
  if (stageUpToday) return VoiceState.stageUp;
  if (eveningStreak) return VoiceState.evening;
  if (!started && health >= 3) return VoiceState.seed;
  if (recovering && health < 4) return VoiceState.recovering;
  return switch (health) {
    >= 4 => VoiceState.thriving,
    3 => VoiceState.okay,
    2 => VoiceState.thirsty,
    1 => VoiceState.wilting,
    _ => VoiceState.rotting,
  };
}
