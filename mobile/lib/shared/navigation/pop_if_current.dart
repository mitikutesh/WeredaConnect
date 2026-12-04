import 'package:flutter/widgets.dart';

/// FUP-624: closes the route of [context] with [result], only while that
/// route is the current one.
///
/// For a screen or dialog that closes itself after an `await`. A role change
/// of the session (FUP-608) closes every screen and dialog of the old role
/// (the phone shell's `popUntil(isFirst)`, the web's `closeOverPages`). One
/// closed that way during its await is still mounted for its closing
/// animation, so a plain `Navigator.pop` would close the route under it: the
/// phone's shell (a blank app) or the web's last page (a go_router assert).
void popIfCurrent<T extends Object?>(BuildContext context, [T? result]) {
  if (context.mounted && (ModalRoute.isCurrentOf(context) ?? false)) {
    Navigator.of(context).pop<T>(result);
  }
}
