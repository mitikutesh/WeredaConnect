import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_check_in.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart'
    if (dart.library.html) 'package:wereda_connect/core/sync/sync_executor_web.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';

/// FUP-285, FUP-411: how a screen that shows one order follows the phone's
/// sync while a check-in made there waits for the server's copy, and reads
/// that copy. Shared by the order detail and the delivery detail's
/// check-ins, so a change reaches both. The order is loaded through the
/// [OrderBloc] above the State.
mixin OrderSyncFollow<T extends StatefulWidget> on State<T> {
  /// The phone's sync results. Null where there is no sync executor (web).
  StreamSubscription<SyncBatchResult>? _syncResults;

  /// A read of the server's copy runs; a second one is not sent.
  bool _serverReadRunning = false;

  /// The order this screen shows.
  String get followedOrderId;

  /// The copy on screen; null before the first load.
  Order? get shownOrder;

  /// [readOrderFromServer] asks for the server's copy (an unsent change of
  /// the order may still hold the request back, [onServerReadHeldBack]).
  @protected
  void onServerReadSent() {}

  /// [readOrderFromServer] was held back by an unsent change of the order.
  @protected
  void onServerReadHeldBack() {}

  /// Starts following the phone's sync results. Call from `initState`.
  void followSyncResults() {
    try {
      _syncResults =
          context.read<SyncExecutor>().onSyncResult.listen(_onSyncResult);
    } on Object {
      // No sync executor here (web, tests): nothing is queued to follow.
    }
  }

  @override
  void dispose() {
    _syncResults?.cancel();
    super.dispose();
  }

  /// FUP-285: a sync ran while a check-in made on this phone waits for the
  /// server's copy. The queue sends it after a short wait, and a refusal
  /// rejects it, so the order is read again: a sent one says so, a refused
  /// one (too far, too early) gives the button back at once instead of
  /// keeping a stale mark, and after a sync that sent something the
  /// server's copy, with its receipt time, is read too.
  void _onSyncResult(SyncBatchResult result) {
    final order = shownOrder;
    if (!mounted || order == null) return;
    // WC-281: a Lite request follows every sync that sent or settled
    // something, whatever it was. A refused create removed the request
    // ([onFollowedOrderGone]); a refused change put it back; an accept that
    // uploaded opens the numbers, which only the server's copy carries.
    if (Environment.lite) {
      if (result.total > 0) {
        _followLiteSync(readServer: result.succeeded > 0).ignore();
      }
      return;
    }
    if (!hasCheckInAwaitingServer(order)) return;
    final bloc = context.read<OrderBloc>();
    if (bloc.isClosed) return;
    bloc.add(LoadOrderById(orderId: followedOrderId, quiet: true));
    if (result.succeeded > 0) readOrderFromServer().ignore();
  }

  /// The followed order is no longer on the phone: the server refused its
  /// create and the queue removed it. The screen leaves.
  @protected
  void onFollowedOrderGone() {}

  Future<void> _followLiteSync({required bool readServer}) async {
    final bloc = context.read<OrderBloc>();
    final Order? stored;
    try {
      stored = await bloc.repository.getOrderById(followedOrderId);
    } on Object {
      // The read failed: what is on screen stays.
      return;
    }
    if (!mounted || bloc.isClosed) return;
    if (stored == null) {
      onFollowedOrderGone();
      return;
    }
    bloc.add(LoadOrderById(orderId: followedOrderId, quiet: true));
    if (readServer) await readOrderFromServer();
  }

  /// ESC-23: reads this order from the server into the phone
  /// (`GET /orders/{id}`), then shows the stored row. Mobile only: web has
  /// no [MarketplaceSync] and its order load is that request already. Best
  /// effort and silent: offline, a server error, a 404 or a 403 leave the
  /// order on the phone and on screen as they were. The pull itself sends
  /// nothing while a change of this order waits to upload, and never moves
  /// the phone to an older version.
  ///
  /// Returns whether a server read was possible here (false on web).
  Future<bool> readOrderFromServer() async {
    final MarketplaceSync? sync;
    try {
      sync = context.read<MarketplaceSync?>();
    } on Object {
      return false;
    }
    if (sync == null) return false;
    if (_serverReadRunning) return true;
    _serverReadRunning = true;
    onServerReadSent();
    final bloc = context.read<OrderBloc>();
    try {
      final server = await sync.pullOrder(followedOrderId);
      if (server == null) {
        onServerReadHeldBack();
      } else if (mounted && !bloc.isClosed) {
        bloc.add(LoadOrderById(orderId: followedOrderId, quiet: true));
      }
    } on Object {
      // Offline, or the server refused the read: the phone's copy stays.
    } finally {
      _serverReadRunning = false;
    }
    return true;
  }
}
