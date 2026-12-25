import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/core/sync/delivery_photo_rules.dart';
import 'package:wereda_connect/core/sync/handoff_check_in_rules.dart';
import 'package:wereda_connect/core/sync/location_ping_rules.dart';

/// WC-281: the queued entity types only the full app has. A Lite build
/// installs over the full app (same application id) and inherits its sync
/// queue; the Lite server answers these with `DELIVERY_NOT_AVAILABLE` or has
/// no route for them, so a Lite build never sends them: they are removed at
/// start ([SyncQueue.dropOperationsOfTypes]). The user cannot act on them
/// in Lite, so they are not counted as failed either.
const Set<String> liteUnsupportedEntityTypes = {
  'delivery',
  deliveryPhotoEntityType,
  handoffCheckInEntityType,
  locationPingEntityType,
  paymentIntentEntityType,
  'payment',
  'escrow',
};
