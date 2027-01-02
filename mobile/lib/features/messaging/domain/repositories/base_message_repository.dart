import 'package:wereda_connect/core/models/message.dart';

/// A conversation as shown in the inbox: the latest message, the counterpart
/// and the unread count. No phone number: ESC-48 moved Call/Copy to the order,
/// only while its contact is open.
class ConversationSummary {
  final String conversationId;
  final String contextType;
  final String contextId;

  /// The other participant (never the current user).
  final String counterpartId;
  final String? counterpartName;

  /// Preview + timing of the most recent message in the conversation.
  final String lastMessageBody;
  final DateTime lastMessageAt;
  final bool lastMessageFromMe;

  /// Messages the current user has not yet read (0 when caught up).
  final int unreadCount;

  const ConversationSummary({
    required this.conversationId,
    required this.contextType,
    required this.contextId,
    required this.counterpartId,
    required this.counterpartName,
    required this.lastMessageBody,
    required this.lastMessageAt,
    required this.lastMessageFromMe,
    required this.unreadCount,
  });
}

/// Abstract base for message repositories.
///
/// Extracted so both mobile (Isar + sync queue + local pull) and web
/// (HTTP-only) implementations share the same BLoC interface. Messages are
/// create-only and immutable; a conversation is a client-side grouping.
abstract class BaseMessageRepository {
  /// The deterministic conversation id for a context and a pair of users.
  /// Direction-independent: the two ids are sorted so both participants derive
  /// the same key. MUST match the server's formula in ProcessMessageAsync.
  static String conversationIdFor({
    required String contextType,
    required String contextId,
    required String userA,
    required String userB,
  }) {
    final ids = [userA, userB]..sort();
    return '$contextType:$contextId:${ids[0]}:${ids[1]}';
  }

  /// WC-281: how far every pull reaches back behind its cursor. A message's
  /// `createdAt` is the sender's compose time, so one written before the
  /// newest message held here can reach the server after it (a reply sent
  /// offline, a sender's clock that runs behind). The rows fetched twice are
  /// dropped by id.
  static const Duration pullOverlap = Duration(minutes: 15);

  /// WC-281: the reach of the wide pull, for a message that waited longer in
  /// its sender's queue. Run on the first pull of a session and then every
  /// [deepPullEvery], to keep the 60 s poll small.
  static const Duration deepPullOverlap = Duration(days: 7);
  static const Duration deepPullEvery = Duration(minutes: 15);

  /// WC-281: the time the pull cursor is measured from: the newest message
  /// another user sent to [currentUserId] that is not dated after [now].
  /// The user's own messages do not count (a message just sent here is
  /// newer than a reply still on its way), and neither does a message dated
  /// in the future (one such message would hide every later one).
  static DateTime? newestInboundAt(
    Iterable<Message> messages,
    String currentUserId,
    DateTime now,
  ) {
    DateTime? newest;
    for (final m in messages) {
      if (m.recipientId != currentUserId) continue;
      if (m.createdAt.isAfter(now)) continue;
      if (newest == null || m.createdAt.isAfter(newest)) newest = m.createdAt;
    }
    return newest;
  }

  /// WC-281: the `since` of a pull: [newestInbound] less the overlap. The
  /// server's contract is unchanged: it returns `createdAt > since`.
  ///
  /// With no usable inbound message the answer depends on [hasMessages]:
  /// an empty store asks with an empty `since` (no lower bound, the first
  /// load). A store that holds only the user's own messages, or inbound
  /// ones dated in the future, would download the whole history on every
  /// poll that way (the server reads every page), so only the wide pull
  /// asks for everything and the others ask from [now] less the overlap.
  static String pullSince(
    DateTime? newestInbound, {
    required bool deep,
    required bool hasMessages,
    required DateTime now,
  }) {
    if (newestInbound == null) {
      if (deep || !hasMessages) return '';
      return now.toUtc().subtract(pullOverlap).toIso8601String();
    }
    return newestInbound
        .toUtc()
        .subtract(deep ? deepPullOverlap : pullOverlap)
        .toIso8601String();
  }

  /// Whether the next pull is a wide one: none ran yet for this user, or
  /// the last ran [deepPullEvery] ago (or the clock moved back).
  static bool isDeepPullDue(DateTime? lastDeepPullAt, DateTime now) =>
      lastDeepPullAt == null ||
      now.difference(lastDeepPullAt).abs() >= deepPullEvery;

  /// Send a message. Writes locally first (offline-first) then enqueues a
  /// `message` sync op. Names are stored locally for display but NOT sent:
  /// the server denormalizes them authoritatively. No phone number is stored
  /// (ESC-48).
  Future<Message> sendMessage({
    required String contextType,
    required String contextId,
    required String senderId,
    required String recipientId,
    required String body,
    String? senderName,
    String? recipientName,
  });

  /// All messages in a conversation, oldest first (best-effort; may be empty
  /// offline on web).
  Future<List<Message>> loadThread(String conversationId);

  /// The current user's conversations, most-recent first (best-effort).
  Future<List<ConversationSummary>> loadConversations(String currentUserId);

  /// Total unread messages across all conversations (0 when caught up).
  Future<int> totalUnread(String currentUserId);

  /// Mark a conversation read up to now. Idempotent: implementations skip the
  /// write (and any change event) when the marker already covers the newest
  /// message — the thread bloc calls this on every refresh AND refreshes on
  /// every change event, so a repeated write would loop forever.
  Future<void> markConversationRead(String conversationId);

  /// Pull messages addressed to / from the current user from the server into
  /// the local store (Isar on mobile, the session cache on web). Returns the
  /// number of new messages stored (0 when offline — never throws).
  Future<int> pullMessages(String currentUserId);

  /// Fires whenever the local message store changes (native only; an empty
  /// stream on web). BLoCs listen to this to refresh reactively.
  Stream<void> watchChanges();

  /// Emits each batch of messages addressed to the current user that a pull
  /// newly discovered — i.e. "a message just arrived". The very first
  /// hydration of an empty store is NOT emitted (bootstrapping a device must
  /// not replay the whole history as notifications).
  Stream<List<Message>> watchInbound();
}
