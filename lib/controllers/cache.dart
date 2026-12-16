import '../core/format.dart';
import '../models/database.dart';

final _caches = Expando<_Cache>();

class _Cache {
  _Cache(AppDatabase db) {
    db.addListener(_values.clear);
  }

  final _values = <Object, Object?>{};
  Object? _stamp;

  T get<T>(Object stamp, Object key, T Function() make) {
    if (stamp != _stamp) {
      _values.clear();
      _stamp = stamp;
    }
    if (!_values.containsKey(key)) _values[key] = make();
    return _values[key] as T;
  }
}

extension CachedDatabase on AppDatabase {
  T cached<T>(Object key, T Function() make) => (_caches[this] ??= _Cache(this)).get((userId, today()), key, make);
}
