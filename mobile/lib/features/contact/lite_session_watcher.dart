import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';

/// WC-281: what a Lite build does when the signed-in user changes.
///
/// - A user signs in (or the app starts signed in): the numbers another
///   user revealed on this device are dropped, and the user's block list is
///   read from the server once. The screens then read the device's copy.
/// - The session ends, however it does (sign-out, a lapsed or refused
///   session, another account's session): the numbers that user revealed
///   are dropped.
///
/// Does nothing in the full app. Returns the subscription; the app keeps it
/// for its lifetime.
StreamSubscription<AuthState>? watchLiteSession(
  Stream<AuthState> states, {
  required BaseUserBlockRepository blocks,
  RevealedContactStore? contacts,
  AuthState? initial,
}) {
  if (!Environment.lite) return null;
  final store = contacts ?? RevealedContactStore();
  String? signedIn;

  Future<void> onState(AuthState state) async {
    try {
      if (state is AuthAuthenticated) {
        if (state.userId == signedIn) return;
        signedIn = state.userId;
        await store.forgetOthers(state.userId);
        await blocks.refresh(state.userId);
        return;
      }
      // Loading and error states between two signed-in states are not the
      // end of a session.
      final ended =
          state is AuthUnauthenticated || state is AuthSuspendedSignedOut;
      final leaving = signedIn;
      if (!ended || leaving == null) return;
      signedIn = null;
      await store.forgetUser(leaving);
    } on Object catch (e) {
      debugPrint('[LiteSession] ${e.runtimeType}');
    }
  }

  if (initial != null) unawaited(onState(initial));
  return states.listen(onState);
}
