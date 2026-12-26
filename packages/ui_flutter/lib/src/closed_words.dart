/// What a person is told when a view has ended or was refused.
library;

import 'package:ui_wire/ui_wire.dart';

typedef ClosedWords = ({String title, String text});

/// The words for [view], which is detached. The refusals a person can act on
/// are said in words; any other keeps the run's own text.
ClosedWords closedWords(WireView view) {
  final refusal = view.refusal;
  final reason = refusal == null ? view.detachReason : refusal['reason'];
  return switch (reason) {
    'pairing' when refusal != null => (
      title: 'Not paired',
      text: 'The pairing code is not accepted. It may be mistyped, used or too old: ask for a new one.',
    ),
    'token' when refusal != null && view.askedToPair => (
      title: 'Not paired',
      text: 'This run takes no pairing codes. Type a token instead.',
    ),
    'token' when refusal != null && view.paired => (
      title: 'Not paired',
      text: 'The run does not know this device (any more). Pair again with a new code.',
    ),
    'expired' => (
      title: 'Credential expired',
      text: 'This device has to pair again, with a new code.',
    ),
    'revoked' => (
      title: 'Credential revoked',
      text: 'The run no longer accepts this device. To come back, pair again with a new code.',
    ),
    _ when refusal != null => (
      title: 'Refused: $reason',
      text: [
        if (refusal['text'] != null) '${refusal['text']}',
        if (refusal['versions'] != null)
          'The run speaks: ${(refusal['versions'] as List).join(', ')}',
      ].join('\n'),
    ),
    _ => (title: 'Closed', text: 'The run closed this view.'),
  };
}
