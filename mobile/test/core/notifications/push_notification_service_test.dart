import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/notifications/push_notification_service.dart';
import 'package:wereda_connect/features/messaging/domain/notified_conversation.dart';

/// A chat push as MessageStreamFunction sends it: `buyer-1` wrote to
/// `farmer-1` on order `ord-7f3a`.
const _chatPush = <String, dynamic>{
  'type': 'message',
  'conversationId': 'order:ord-7f3a:buyer-1:farmer-1',
  'messageId': 'm-1',
  'senderId': 'buyer-1',
  'contextType': 'order',
  'contextId': 'ord-7f3a',
};

const _orderPush = <String, dynamic>{
  'type': 'order',
  'event': 'transport_request',
  'orderId': 'ord-7f3a',
};

/// A reputation push as OrderNotifyStreamFunction sends it
/// (notifications-api.md 1.5.0): no `orderId`, `entity: reputation`.
const _penaltyPush = <String, dynamic>{
  'type': 'order',
  'event': 'penalty_recorded',
  'entityId': 'CANCEL#ord-7f3a',
  'entity': 'reputation',
  'notificationId': '2026-11-07T08:15:02Z#penalty_recorded#CANCEL#ord-7f3a',
};

const _tierPush = <String, dynamic>{
  'type': 'order',
  'event': 'tier_changed',
  'entityId': 'TIER#2026-11-07T08:15:02Z',
  'entity': 'reputation',
  'notificationId': '2026-11-07T08:15:02Z#tier_changed#TIER',
};

void main() {
  group('PushNotificationService.isMessagePush', () {
    test('accepts a chat-message payload (MessageStreamFunction contract)', () {
      expect(
        PushNotificationService.isMessagePush({
          'type': 'message',
          'conversationId': 'crop:c1:a:b',
          'messageId': 'm1',
          'senderId': 'a',
          'contextType': 'crop',
          'contextId': 'c1',
        }),
        isTrue,
      );
    });

    test('rejects a buyer-match payload (shares the same FCM pipe)', () {
      expect(
        PushNotificationService.isMessagePush({
          'intentId': 'i1',
          'cropId': 'c1',
        }),
        isFalse,
      );
    });

    test('rejects missing or non-string type values', () {
      expect(PushNotificationService.isMessagePush({}), isFalse);
      expect(PushNotificationService.isMessagePush({'type': 42}), isFalse);
      expect(
        PushNotificationService.isMessagePush({'type': 'crop_match'}),
        isFalse,
      );
    });
  });

  // ACC-03: the deletion wipe calls this whether or not push is set up.
  test('deleteToken completes quietly when Firebase is not set up', () async {
    TestWidgetsFlutterBinding.ensureInitialized();

    await expectLater(PushNotificationService.deleteToken(), completes);
  });

  group('ESC-21 order pushes', () {
    const orderPush = {
      'type': 'order',
      'event': 'transport_request',
      'orderId': 'ord-7f3a',
      'entityId': 'ord-7f3a',
      'entity': 'order',
      'notificationId': '2026-10-26T08:15:02Z#transport_request#ord-7f3a',
    };

    test('an order event is an order push, not a chat push', () {
      expect(PushNotificationService.isOrderPush(orderPush), isTrue);
      expect(PushNotificationService.isMessagePush(orderPush), isFalse);
      expect(
        PushNotificationService.isOrderPush({'type': 'message'}),
        isFalse,
      );
    });

    test('a tap opens the order it names', () {
      expect(PushNotificationService.orderIdToOpen(orderPush), 'ord-7f3a');
    });

    test('nothing to open without an order, or for a chat push', () {
      expect(
        PushNotificationService.orderIdToOpen(
          {...orderPush}..remove('orderId'),
        ),
        isNull,
      );
      expect(
        PushNotificationService.orderIdToOpen({...orderPush, 'orderId': ''}),
        isNull,
      );
      expect(
        PushNotificationService.orderIdToOpen(
          {'type': 'message', 'orderId': 'ord-1'},
        ),
        isNull,
      );
      // Not a plain id: never placed in a path.
      for (final id in ['../escrow/history', 'a/b', 'ord 1', 'x' * 65]) {
        expect(
          PushNotificationService.orderIdToOpen({...orderPush, 'orderId': id}),
          isNull,
          reason: id,
        );
      }
    });
  });

  group('FUP-90 chat push payload', () {
    test('a chat push names the conversation to open', () {
      final conversation = PushNotificationService.conversationToOpen(
        _chatPush,
      );

      expect(conversation, isNotNull);
      expect(conversation!.conversationId, 'order:ord-7f3a:buyer-1:farmer-1');
      expect(conversation.contextType, 'order');
      expect(conversation.contextId, 'ord-7f3a');
      expect(conversation.senderId, 'buyer-1');
    });

    test('nothing to open without the thread ids', () {
      for (final key in [
        'conversationId',
        'contextType',
        'contextId',
        'senderId',
      ]) {
        expect(
          PushNotificationService.conversationToOpen(
            {..._chatPush}..remove(key),
          ),
          isNull,
          reason: key,
        );
      }
      expect(
        PushNotificationService.conversationToOpen(
          {..._chatPush, 'conversationId': ''},
        ),
        isNull,
      );
    });

    test('an order push or a match push opens no conversation', () {
      expect(PushNotificationService.conversationToOpen(_orderPush), isNull);
      expect(
        PushNotificationService.conversationToOpen(
          {'intentId': 'i1', 'cropId': 'c1'},
        ),
        isNull,
      );
      // The thread ids on a payload that is not a chat push.
      expect(
        PushNotificationService.conversationToOpen(
          {..._chatPush, 'type': 'order'},
        ),
        isNull,
      );
    });

    test('junk opens nothing', () {
      expect(PushNotificationService.conversationToOpen({}), isNull);
      expect(
        PushNotificationService.conversationToOpen(
          {..._chatPush, 'contextType': 'listing'},
        ),
        isNull,
      );
      expect(
        PushNotificationService.conversationToOpen(
          {..._chatPush, 'conversationId': 42},
        ),
        isNull,
      );
      for (final id in ['../users/me', 'a/b', 'buyer 1', 'x' * 65]) {
        expect(
          PushNotificationService.conversationToOpen(
            {..._chatPush, 'contextId': id},
          ),
          isNull,
          reason: 'contextId $id',
        );
        expect(
          PushNotificationService.conversationToOpen(
            {..._chatPush, 'senderId': id},
          ),
          isNull,
          reason: 'senderId $id',
        );
      }
    });

    test('only the recipient may open it', () {
      final conversation =
          PushNotificationService.conversationToOpen(_chatPush)!;

      expect(conversation.isFor('farmer-1'), isTrue);
      // The sender, another account on a shared phone (FUP-121), nobody.
      expect(conversation.isFor('buyer-1'), isFalse);
      expect(conversation.isFor('trucker-1'), isFalse);
      expect(conversation.isFor(''), isFalse);
    });

    test('a thread id that does not match its context opens for nobody', () {
      final forged = PushNotificationService.conversationToOpen({
        ..._chatPush,
        'conversationId': 'order:ord-other:buyer-1:farmer-1',
      })!;
      final otherPair = PushNotificationService.conversationToOpen({
        ..._chatPush,
        'conversationId': 'order:ord-7f3a:buyer-1:trucker-1',
      })!;

      expect(forged.isFor('farmer-1'), isFalse);
      expect(otherPair.isFor('farmer-1'), isFalse);
      expect(otherPair.isFor('trucker-1'), isTrue);
    });
  });

  group('FUP-90 taps', () {
    // FirebaseMessaging.onMessageOpenedApp is a broadcast stream.
    late StreamController<RemoteMessage> taps;

    setUp(() async {
      await PushNotificationService.resetTapsForTest();
      taps = StreamController<RemoteMessage>.broadcast();
    });

    tearDown(() async {
      await PushNotificationService.resetTapsForTest();
      await taps.close();
    });

    test('a tap from the background opens its conversation once', () async {
      final conversations = <NotifiedConversation>[];
      final orders = <String>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => null,
        onOpenOrder: orders.add,
        onOpenConversation: conversations.add,
      );

      taps.add(const RemoteMessage(data: _chatPush));
      await pumpEventQueue();

      expect(conversations, hasLength(1));
      expect(
        conversations.single.conversationId,
        'order:ord-7f3a:buyer-1:farmer-1',
      );
      expect(orders, isEmpty);
    });

    test('the tap that cold-started the app opens its conversation once',
        () async {
      var reads = 0;
      Future<RemoteMessage?> initialMessage() async {
        reads++;
        return const RemoteMessage(data: _chatPush);
      }

      final conversations = <NotifiedConversation>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: initialMessage,
        onOpenConversation: conversations.add,
      );
      expect(conversations, hasLength(1));
      expect(conversations.single.senderId, 'buyer-1');

      // A later sign-in in the same launch does not open it again.
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: initialMessage,
        onOpenConversation: conversations.add,
      );
      expect(conversations, hasLength(1));
      expect(reads, 1);
    });

    test('a later sign-in replaces the listener: one open per tap', () async {
      final first = <NotifiedConversation>[];
      final second = <NotifiedConversation>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => null,
        onOpenConversation: first.add,
      );
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => null,
        onOpenConversation: second.add,
      );

      taps.add(const RemoteMessage(data: _chatPush));
      await pumpEventQueue();

      expect(first, isEmpty);
      expect(second, hasLength(1));
    });

    test('an order tap still opens its order, a match tap opens nothing',
        () async {
      final conversations = <NotifiedConversation>[];
      final orders = <String>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => const RemoteMessage(data: _orderPush),
        onOpenOrder: orders.add,
        onOpenConversation: conversations.add,
      );
      expect(orders, ['ord-7f3a']);

      taps
        ..add(const RemoteMessage(data: {'intentId': 'i1', 'cropId': 'c1'}))
        ..add(const RemoteMessage(data: _orderPush));
      await pumpEventQueue();

      expect(orders, ['ord-7f3a', 'ord-7f3a']);
      expect(conversations, isEmpty);
    });
  });

  group('FUP-205 reputation pushes', () {
    late StreamController<RemoteMessage> taps;

    setUp(() async {
      await PushNotificationService.resetTapsForTest();
      taps = StreamController<RemoteMessage>.broadcast();
    });

    tearDown(() async {
      await PushNotificationService.resetTapsForTest();
      await taps.close();
    });

    test('penalty_recorded and tier_changed are reputation pushes', () {
      expect(PushNotificationService.isReputationPush(_penaltyPush), isTrue);
      expect(PushNotificationService.isReputationPush(_tierPush), isTrue);
      expect(PushNotificationService.orderIdToOpen(_penaltyPush), isNull);
      // An order event, a chat push, a match push.
      expect(PushNotificationService.isReputationPush(_orderPush), isFalse);
      expect(PushNotificationService.isReputationPush(_chatPush), isFalse);
      expect(
        PushNotificationService.isReputationPush(
          {..._chatPush, 'entity': 'reputation'},
        ),
        isFalse,
      );
      expect(
        PushNotificationService.isReputationPush({'intentId': 'i1'}),
        isFalse,
      );
    });

    test('a tap from the background opens My reputation once', () async {
      var reputations = 0;
      final orders = <String>[];
      final conversations = <NotifiedConversation>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => null,
        onOpenOrder: orders.add,
        onOpenReputation: () => reputations++,
        onOpenConversation: conversations.add,
      );

      taps.add(const RemoteMessage(data: _penaltyPush));
      await pumpEventQueue();
      expect(reputations, 1);

      taps.add(const RemoteMessage(data: _tierPush));
      await pumpEventQueue();
      expect(reputations, 2);
      expect(orders, isEmpty);
      expect(conversations, isEmpty);
    });

    test('the tap that cold-started the app opens My reputation once',
        () async {
      var reads = 0;
      Future<RemoteMessage?> initialMessage() async {
        reads++;
        return const RemoteMessage(data: _tierPush);
      }

      var reputations = 0;
      final orders = <String>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: initialMessage,
        onOpenOrder: orders.add,
        onOpenReputation: () => reputations++,
      );
      expect(reputations, 1);

      // A later sign-in in the same launch does not open it again.
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: initialMessage,
        onOpenOrder: orders.add,
        onOpenReputation: () => reputations++,
      );
      expect(reputations, 1);
      expect(reads, 1);
      expect(orders, isEmpty);
    });

    test('an order tap still opens its order, not My reputation', () async {
      var reputations = 0;
      final orders = <String>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => null,
        onOpenOrder: orders.add,
        onOpenReputation: () => reputations++,
      );

      taps.add(const RemoteMessage(data: _orderPush));
      await pumpEventQueue();

      expect(orders, ['ord-7f3a']);
      expect(reputations, 0);
    });

    test('in the foreground it pulls the inbox, with no order', () {
      final pulls = <String?>[];
      var chats = 0;
      for (final data in [_penaltyPush, _tierPush, _orderPush]) {
        PushNotificationService.handleForeground(
          RemoteMessage(data: data),
          onMessagePush: () => chats++,
          onOrderPush: pulls.add,
        );
      }

      expect(pulls, [null, null, 'ord-7f3a']);
      expect(chats, 0);
    });
  });

  // FUP-609: an order push names its recipient (notifications-api.md
  // 1.11.0). On a shared phone one for the account signed in before neither
  // pulls nor opens the order under the account signed in now. Order pushes
  // go to buyers, farmers and truckers; reputation pushes to farmers and
  // truckers.
  group('FUP-609 the recipient of an order push', () {
    const parties = ['buyer-1', 'farmer-1', 'trucker-1'];
    late StreamController<RemoteMessage> taps;

    Map<String, dynamic> orderFor(String recipient) =>
        {..._orderPush, 'recipientId': recipient};
    Map<String, dynamic> penaltyFor(String recipient) =>
        {..._penaltyPush, 'recipientId': recipient};

    setUp(() async {
      await PushNotificationService.resetTapsForTest();
      taps = StreamController<RemoteMessage>.broadcast();
    });

    tearDown(() async {
      await PushNotificationService.resetTapsForTest();
      await taps.close();
    });

    test('a push is for the account it names', () {
      for (final party in parties) {
        expect(
          PushNotificationService.isOrderPushFor(orderFor(party), party),
          isTrue,
        );
        for (final other in parties.where((p) => p != party)) {
          expect(
            PushNotificationService.isOrderPushFor(orderFor(party), other),
            isFalse,
            reason: '$party push, $other signed in',
          );
        }
        expect(
          PushNotificationService.isOrderPushFor(orderFor(party), null),
          isFalse,
          reason: 'nobody signed in',
        );
      }
    });

    test('a push from a server before 1.11.0 names nobody: as before', () {
      expect(PushNotificationService.isOrderPushFor(_orderPush, 'u-2'), isTrue);
      expect(
        PushNotificationService.isOrderPushFor(_penaltyPush, null),
        isTrue,
      );
    });

    test('an empty or malformed recipient is nobody', () {
      for (final recipient in <Object?>['', null, 42]) {
        expect(
          PushNotificationService.isOrderPushFor(
            {..._orderPush, 'recipientId': recipient},
            'buyer-1',
          ),
          isFalse,
          reason: '$recipient',
        );
      }
    });

    test('in the foreground only a push for the signed-in account pulls', () {
      for (final party in parties) {
        for (final signedIn in parties) {
          final pulls = <String?>[];
          for (final data in [orderFor(party), penaltyFor(party)]) {
            PushNotificationService.handleForeground(
              RemoteMessage(data: data),
              signedInUserId: () => signedIn,
              onOrderPush: pulls.add,
            );
          }
          expect(
            pulls,
            party == signedIn ? ['ord-7f3a', null] : isEmpty,
            reason: '$party push, $signedIn signed in',
          );
        }
      }
    });

    test('in the foreground a push from an older server still pulls', () {
      final pulls = <String?>[];
      PushNotificationService.handleForeground(
        const RemoteMessage(data: _orderPush),
        signedInUserId: () => 'farmer-1',
        onOrderPush: pulls.add,
      );

      expect(pulls, ['ord-7f3a']);
    });

    test('a tap from the background opens only the signed-in account\'s',
        () async {
      var signedIn = 'buyer-1';
      final orders = <String>[];
      var reputations = 0;
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => null,
        signedInUserId: () => signedIn,
        onOpenOrder: orders.add,
        onOpenReputation: () => reputations++,
      );

      taps
        ..add(RemoteMessage(data: orderFor('farmer-1')))
        ..add(RemoteMessage(data: orderFor('trucker-1')))
        ..add(RemoteMessage(data: penaltyFor('farmer-1')));
      await pumpEventQueue();
      expect(orders, isEmpty);
      expect(reputations, 0);

      taps.add(RemoteMessage(data: orderFor('buyer-1')));
      await pumpEventQueue();
      expect(orders, ['ord-7f3a']);

      // The farmer signs in on the same phone: their own push opens.
      signedIn = 'farmer-1';
      taps
        ..add(RemoteMessage(data: orderFor('buyer-1')))
        ..add(RemoteMessage(data: penaltyFor('farmer-1')));
      await pumpEventQueue();
      expect(orders, ['ord-7f3a']);
      expect(reputations, 1);

      // An older server's push names nobody: it opens as before.
      taps.add(const RemoteMessage(data: _orderPush));
      await pumpEventQueue();
      expect(orders, ['ord-7f3a', 'ord-7f3a']);
    });

    test(
        'the tap that cold-started the app opens nothing for another '
        'account', () async {
      final orders = <String>[];
      await PushNotificationService.listenForTaps(
        opened: taps.stream,
        initialMessage: () async => RemoteMessage(data: orderFor('buyer-1')),
        signedInUserId: () => 'trucker-1',
        onOpenOrder: orders.add,
      );

      expect(orders, isEmpty);
    });
  });
}
