/// Admission: what the view end does with an inbound message of a type in a
/// state. The table is data, read from `protocol.json` (ui-wire 1.0,
/// "Admission").
library;

import 'admission.g.dart';

/// What to do with a message.
enum Admission {
  /// Take it.
  handle,

  /// Answer `error` with the reason and go on.
  notice,

  /// Do nothing.
  drop,
}

/// A row's verdict: the action, and the reason of a notice.
typedef Verdict = ({Admission action, String? reason});

/// The rows the default table is made of: `[state, what, action, reason]`.
List<List<String?>> get viewAdmissionTable => viewAdmissionRows;

/// The verdict for [what] (a message type, `unknown` or `malformed`) in
/// [state] (`connecting`, `connected`, `away`, `detached`), by [rows].
/// A pair the table lacks is dropped.
Verdict viewVerdict(String state, String what, {List<List<String?>>? rows}) {
  for (final r in rows ?? viewAdmissionRows) {
    if (r[0] == state && r[1] == what) {
      return (
        action: switch (r[2]) {
          'handle' => Admission.handle,
          'notice' => Admission.notice,
          _ => Admission.drop,
        },
        reason: r[3],
      );
    }
  }
  return (action: Admission.drop, reason: null);
}
