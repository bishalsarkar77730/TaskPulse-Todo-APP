import 'vault.dart';

enum PasswordFlag {
  reused('Reused'),
  weak('Weak'),
  old('Old');

  const PasswordFlag(this.label);
  final String label;
}

const passwordOldAfter = Duration(days: 365);
const passwordMinLength = 10;

typedef PasswordFacts = ({String id, String password, String service, String username, String url, String changedAt});

final commonPasswords =
    '123456 123456789 12345678 12345 1234567 1234567890 123123 111111 000000 1234 password password1 '
            'password12 password123 password1234 passw0rd p@ssw0rd p@ssword qwerty qwerty123 qwerty1 qwertyuiop '
            'qwerty12345 qwe123 qweqwe asdfgh asdfghjkl asdf1234 zxcvbnm zxcvbn 1q2w3e4r 1q2w3e4r5t 1q2w3e '
            '1qaz2wsx qazwsx zaq12wsx abc123 abcd1234 abcdef abcdefg abc12345 a1b2c3 a1b2c3d4 aa123456 aaaaaa '
            'abcabc iloveyou iloveu loveyou lovely love123 princess sunshine superman batman starwars pokemon '
            'naruto dragon monkey master shadow football baseball soccer hockey cricket michael jennifer jordan '
            'jessica charlie daniel thomas robert andrew hunter ranger buster tigger ginger pepper cookie cheese '
            'chicken banana welcome welcome1 welcome123 hello hello123 hellohello letmein letmein1 trustno1 '
            'admin admin123 admin1234 administrator root toor user guest test test123 secret secret123 login '
            'access default changeme temp123 pass pass123 pass1234 whatever freedom flower summer winter spring '
            'autumn computer internet samsung google apple android iphone facebook instagram whatsapp youtube '
            'microsoft windows mustang ferrari porsche harley yamaha killer matrix ninja zxcvbnm123 q1w2e3r4 '
            '654321 666666 777777 888888 999999 121212 112233 123321 159753 987654321 11111111 00000000 88888888 '
            '12341234 147258369 123qwe 123abc qwerty1234 asd123 india123 india@123 bharat krishna ganesh shiva '
            'sairam omsairam jaishriram chennai mumbai kolkata delhi bangalore hyderabad pakistan ilovemymom '
            'mother family friends myspace blink182 liverpool chelsea arsenal barcelona realmadrid manchester '
            'qwerty@123 admin@123 pass@123 test@123 abc@123 welcome@123 password@123 monkey123 dragon123 '
            'sunshine1 princess1 football1 baseball1 superman1 iloveyou1 master123 shadow123 michael1 jordan23 '
            'charlie1 696969 computer1 starwars1 zaq1zaq1'
        .split(' ')
        .toSet();

const _genericLabels = {
  'www',
  'com',
  'org',
  'net',
  'gov',
  'edu',
  'app',
  'web',
  'api',
  'login',
  'accounts',
  'account',
  'my',
  'mail',
  'secure',
};

final _lower = RegExp(r'\p{Ll}', unicode: true);
final _upper = RegExp(r'\p{Lu}', unicode: true);
final _digit = RegExp(r'\p{Nd}', unicode: true);
final _symbol = RegExp(r'[^\p{L}\p{Nd}]', unicode: true);

int passwordKinds(String password) => [_lower, _upper, _digit, _symbol].where((r) => r.hasMatch(password)).length;

Set<String> _namesIn({String service = '', String username = '', String url = ''}) {
  final user = username.trim().toLowerCase(), site = service.trim().toLowerCase();
  final address = url.trim().toLowerCase();
  final host = address.isEmpty ? '' : Uri.tryParse(address.contains('://') ? address : 'https://$address')?.host ?? '';
  final labels = host.split('.');
  return {
    user,
    user.split('@').first,
    site,
    site.replaceAll(RegExp(r'\s+'), ''),
    for (final label in labels.take(labels.length - 1))
      if (!_genericLabels.contains(label)) label,
  }..removeWhere((name) => name.runes.length < 3);
}

bool isWeakPassword(String password, {String service = '', String username = '', String url = ''}) {
  if (password.runes.length < passwordMinLength || passwordKinds(password) < 3) return true;
  final lower = password.toLowerCase();
  if (commonPasswords.contains(lower)) return true;
  return _namesIn(service: service, username: username, url: url).any(lower.contains);
}

bool isOldPassword(String changedAt, DateTime now) {
  final changed = DateTime.tryParse(changedAt.trim());
  return changed != null && !now.difference(changed).isNegative && now.difference(changed) >= passwordOldAfter;
}

String passwordChangedAt(Map<String, dynamic> entry) {
  final stamped = '${entry['password_changed_at'] ?? ''}'.trim();
  if (DateTime.tryParse(stamped) != null) return stamped;
  DateTime? latest;
  var text = '';
  for (final key in const ['updated_at', 'created_at']) {
    final value = '${entry[key] ?? ''}'.trim();
    final at = DateTime.tryParse(value);
    if (at != null && (latest == null || at.isAfter(latest))) {
      latest = at;
      text = value;
    }
  }
  return text;
}

Map<String, Set<PasswordFlag>> passwordHealth(Iterable<PasswordFacts> entries, DateTime now) {
  final list = entries.toList(), uses = <String, int>{};
  for (final e in list) {
    if (e.password.isNotEmpty) uses[e.password] = (uses[e.password] ?? 0) + 1;
  }
  return {
    for (final e in list)
      e.id: {
        if (e.password.isNotEmpty && uses[e.password]! > 1) PasswordFlag.reused,
        if (isWeakPassword(e.password, service: e.service, username: e.username, url: e.url)) PasswordFlag.weak,
        if (isOldPassword(e.changedAt, now)) PasswordFlag.old,
      },
  };
}

Map<PasswordFlag, int> healthCounts(Map<String, Set<PasswordFlag>> health) => {
  for (final flag in PasswordFlag.values) flag: health.values.where((flags) => flags.contains(flag)).length,
};

String healthSummary(Map<PasswordFlag, int> counts) =>
    [for (final flag in PasswordFlag.values) '${counts[flag] ?? 0} ${flag.label.toLowerCase()}'].join(' · ');

extension VaultHealth on VaultController {
  Map<String, Set<PasswordFlag>> health({DateTime? now}) {
    if (!isUnlocked) return const {};
    final facts = <PasswordFacts>[];
    for (final e in entries()) {
      final String password;
      try {
        password = reveal('${e['id']}');
      } on VaultException {
        continue;
      }
      facts.add((
        id: '${e['id']}',
        password: password,
        service: '${e['service']}',
        username: '${e['username']}',
        url: '${e['url']}',
        changedAt: passwordChangedAt(e),
      ));
    }
    return passwordHealth(facts, now ?? DateTime.now());
  }
}
