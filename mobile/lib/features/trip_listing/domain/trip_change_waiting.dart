/// FUP-541: what of a trucker's own trip still waits in this phone's sync
/// queue (pending, on its way, or failed and to be sent again). My Trips and
/// the trip detail mark each differently. FUP-693: or that its create was
/// refused for good, so nothing waits any more ([refused]).
enum TripChangeWaiting {
  /// The trip's create: the server does not hold the trip yet, so buyers do
  /// not see it until it is sent. Wins over a change queued on top of it.
  create,

  /// A cancel, start or delivery (an `update`) of a trip the server holds:
  /// buyers see the trip as the server has it until the change goes out, so
  /// the trip keeps its status and only says the change is not sent yet.
  statusChange,

  /// FUP-693: the trip's create was refused for good by a code that says
  /// nothing the server holds (`TRIP_VALIDATION`, sync-protocol.md 1.82.0),
  /// and the phone kept the trip. The server never held it and buyers never
  /// saw it: it says "Not accepted" in place of Open, and its cancel only
  /// takes it off the phone. Wins over anything queued on top of it, which
  /// can never land.
  refused;

  /// The change of a trip whose waiting operations have these [actions];
  /// null when none waits.
  static TripChangeWaiting? of(Set<String>? actions) {
    if (actions == null || actions.isEmpty) return null;
    return actions.contains('create') ? create : statusChange;
  }
}
