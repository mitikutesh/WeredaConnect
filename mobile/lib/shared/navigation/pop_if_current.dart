import 'package:flutter/widgets.dart';

/// FUP-624: closes the route of [context] with [result], and never another.
///
/// For a screen or dialog that closes itself after an `await`. A role change
/// of the session (FUP-608) closes every screen and dialog of the old role
/// (the phone shell's `popUntil(isFirst)`, the web's `closeOverPages`). One
/// closed that way during its await is still mounted for its closing
/// animation, so a plain `Navigator.pop` would close the route under it: the
/// phone's shell (a blank app) or the web's last page (a go_router assert).
/// Such a route is left alone. A route still open under another one pushed
/// meanwhile (the message banner's thread, a tapped push's order) is removed
/// in place, so it does not stay open behind it, and the one over it stays.
void popIfCurrent<T extends Object?>(BuildContext context, [T? result]) {
  final route = _openRoute(context);
  if (route == null) return;
  final navigator = Navigator.of(context);
  if (route.isCurrent) {
    navigator.pop<T>(result);
  } else {
    navigator.removeRoute(route, result);
  }
}

/// FUP-624: puts [newRoute] in the place of the route of [context], as
/// [popIfCurrent] closes it: with the push animation while it is current,
/// in place while another route is over it, and not at all once it was
/// closed (a `pushReplacement` then would replace the route under it: the
/// phone's shell with a screen of the old role).
void pushReplacementIfCurrent<T extends Object?>(
  BuildContext context,
  Route<T> newRoute,
) {
  final route = _openRoute(context);
  if (route == null) return;
  final navigator = Navigator.of(context);
  if (route.isCurrent) {
    navigator.pushReplacement<T, Object?>(newRoute);
  } else {
    navigator.replace<T>(oldRoute: route, newRoute: newRoute);
  }
}

/// The route of [context] while it is still open in its navigator (current
/// or under another), else null (closed, or no route).
ModalRoute<Object?>? _openRoute(BuildContext context) {
  if (!context.mounted) return null;
  final route = ModalRoute.of(context);
  return route != null && route.isActive ? route : null;
}
