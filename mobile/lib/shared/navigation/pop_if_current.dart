import 'package:flutter/widgets.dart';

/// FUP-624: closes the route of [context] with [result], and never another.
///
/// For a screen or dialog that closes itself after an `await`, or from a
/// bloc listener on an answer (FUP-687). A role change of the session
/// (FUP-608) closes every screen and dialog of the old role (the phone
/// shell's `popUntil(isFirst)`, the web's `closeOverPages`). One closed that
/// way while it waited is still mounted for its closing animation, so a
/// plain `Navigator.pop` would close the route under it: the phone's shell
/// (a blank app) or the web's last page (a go_router assert). Such a route
/// is left alone. A route still open under another one pushed meanwhile
/// (the message banner's thread, a tapped push's order) is removed in
/// place, so it does not stay open behind it, and the one over it stays. A
/// page of the web's router under another route is left to its router:
/// removed in place, it comes back on the router's next build.
///
/// Returns whether it closed the route (popped or removed in place); false
/// when it was closed already or is a router page left open.
bool popIfCurrent<T extends Object?>(BuildContext context, [T? result]) {
  final route = _openRoute(context);
  if (route == null) return false;
  final navigator = Navigator.of(context);
  if (route.isCurrent) {
    navigator.pop<T>(result);
    return true;
  }
  if (route.settings is Page) return false;
  navigator.removeRoute(route, result);
  return true;
}

/// FUP-624: puts [newRoute] in the place of the route of [context], as
/// [popIfCurrent] closes it: with the push animation while it is current,
/// in place while another route is over it (not a page of the web's
/// router), and not at all once it was closed (a `pushReplacement` then
/// would replace the route under it: the phone's shell with a screen of the
/// old role).
void pushReplacementIfCurrent<T extends Object?>(
  BuildContext context,
  Route<T> newRoute,
) {
  final route = _openRoute(context);
  if (route == null) return;
  final navigator = Navigator.of(context);
  if (route.isCurrent) {
    navigator.pushReplacement<T, Object?>(newRoute);
  } else if (route.settings is! Page) {
    navigator.replace<T>(oldRoute: route, newRoute: newRoute);
  }
}

/// FUP-687: whether the route of [context] is still open in its navigator,
/// current or under another. False once something else closed it (a role
/// change), for a screen that leaves by its own way (the web's router).
bool routeIsOpen(BuildContext context) => _openRoute(context) != null;

/// The route of [context] while it is still open in its navigator (current
/// or under another), else null (closed, or no route).
ModalRoute<Object?>? _openRoute(BuildContext context) {
  if (!context.mounted) return null;
  final route = ModalRoute.of(context);
  return route != null && route.isActive ? route : null;
}
