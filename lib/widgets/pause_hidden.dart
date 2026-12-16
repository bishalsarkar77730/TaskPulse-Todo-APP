import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/database.dart';

class PauseHidden extends StatefulWidget {
  const PauseHidden({super.key, required this.child});
  final Widget child;

  @override
  State<PauseHidden> createState() => _PauseHiddenState();
}

class _PauseHiddenState extends State<PauseHidden> {
  var _visible = true, _missed = false, _catchUp = false;

  @override
  Widget build(BuildContext context) {
    _visible = TickerMode.valuesOf(context).enabled;
    _catchUp = _visible && _missed;
    if (_visible) _missed = false;
    return InheritedProvider<AppDatabase>.value(
      value: context.read<AppDatabase>(),
      updateShouldNotify: (_, _) => _catchUp,
      startListening: (element, db) {
        void changed() => _visible ? element.markNeedsNotifyDependents() : _missed = true;
        db.addListener(changed);
        return () => db.removeListener(changed);
      },
      child: widget.child,
    );
  }
}
