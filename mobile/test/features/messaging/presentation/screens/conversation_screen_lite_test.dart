import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/message.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/sync/listing_report_rules.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/listing_report/domain/base_listing_report_repository.dart';
import 'package:wereda_connect/features/messaging/domain/conversation_context_resolver.dart';
import 'package:wereda_connect/features/messaging/domain/repositories/base_message_repository.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_event.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_state.dart';
import 'package:wereda_connect/features/messaging/presentation/screens/conversation_screen.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockInboxBloc extends Mock implements InboxBloc {}

class _MockMessageRepository extends Mock implements BaseMessageRepository {}

class _MockBlocks extends Mock implements BaseUserBlockRepository {}

class _MockReports extends Mock implements BaseListingReportRepository {}

class _FakeResolver extends ConversationContextResolver {
  Order? order;

  @override
  Future<ConversationContextInfo?> lookup(
    String contextType,
    String contextId,
  ) async =>
      null;

  @override
  Future<Order?> lookupContactOrder(
    String contextType,
    String contextId,
  ) async =>
      order;
}

Order _request(OrderStatus status) => Order()
  ..orderId = 'order-1'
  ..listingId = 'crop-1'
  ..buyerId = 'buyer-1'
  ..farmerId = 'farmer-1'
  ..buyerName = 'Buyer'
  ..farmerName = 'Farmer'
  ..cropType = 'teff'
  ..quantity = 100
  ..pricePerUnit = 50
  ..totalPrice = 5000
  ..status = status
  ..createdAt = DateTime.utc(2026, 12)
  ..version = 1
  ..farmerPhone = '+251911000002';

/// WC-281 (`specs/contracts/lite-mode.md` sections 4 and 5): Lite threads
/// take messages on listings and on requests from the start, and the menu
/// blocks, unblocks and reports the other person.
void main() {
  late _MockAuthBloc authBloc;
  late _MockInboxBloc inboxBloc;
  late _MockMessageRepository repository;
  late _FakeResolver resolver;
  late _MockBlocks blocks;
  late _MockReports reports;
  late bool blocked;
  final en = lookupAppLocalizations(const Locale('en'));

  setUpAll(() {
    registerFallbackValue(ReportedListingType.user);
    registerFallbackValue(ListingReportReason.scam);
    registerFallbackValue(const InboxPollRequested());
  });

  setUp(() {
    Environment.debugLiteOverride = true;
    authBloc = _MockAuthBloc();
    when(() => authBloc.state).thenReturn(
      const AuthAuthenticated(
        userId: 'buyer-1',
        tokens: AuthTokens(accessToken: 'a', refreshToken: 'r', idToken: 'i'),
        role: UserRole.buyer,
        userName: 'Buyer',
      ),
    );
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());

    repository = _MockMessageRepository();
    when(() => repository.watchChanges())
        .thenAnswer((_) => const Stream.empty());
    when(() => repository.loadThread(any())).thenAnswer((_) async => []);
    when(() => repository.markConversationRead(any())).thenAnswer((_) async {});

    resolver = _FakeResolver();
    inboxBloc = _MockInboxBloc();
    when(() => inboxBloc.repository).thenReturn(repository);
    when(() => inboxBloc.contextResolver).thenReturn(resolver);
    when(() => inboxBloc.state).thenReturn(const InboxInitial());
    when(() => inboxBloc.stream).thenAnswer((_) => const Stream.empty());

    blocked = false;
    blocks = _MockBlocks();
    when(
      () => blocks.isBlocked(
        userId: any(named: 'userId'),
        otherUserId: any(named: 'otherUserId'),
      ),
    ).thenAnswer((_) async => blocked);
    when(() => blocks.refresh(any())).thenAnswer((_) async {});
    when(
      () => blocks.setBlocked(
        userId: any(named: 'userId'),
        otherUserId: any(named: 'otherUserId'),
        blocked: any(named: 'blocked'),
      ),
    ).thenAnswer((inv) async {
      blocked = inv.namedArguments[#blocked] as bool;
    });
    reports = _MockReports();
    when(
      () => reports.report(
        reporterId: any(named: 'reporterId'),
        listingType: any(named: 'listingType'),
        listingId: any(named: 'listingId'),
        reason: any(named: 'reason'),
      ),
    ).thenAnswer((_) async => ListingReportOutcome.accepted);
  });

  tearDown(() => Environment.debugLiteOverride = null);

  Future<void> show(
    WidgetTester tester,
    String contextType,
    String contextId, {
    bool withRepositories = true,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<InboxBloc>.value(value: inboxBloc),
          if (withRepositories) ...[
            Provider<BaseUserBlockRepository>.value(value: blocks),
            Provider<BaseListingReportRepository>.value(value: reports),
          ],
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: ConversationScreen(
            contextType: contextType,
            contextId: contextId,
            counterpartId: 'farmer-1',
            counterpartName: 'Farmer',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('conversation_menu')));
    await tester.pumpAndSettle();
  }

  group('a refused message (web sends at once)', () {
    Message message(String id, String body) => Message()
      ..messageId = id
      ..conversationId = 'c-1'
      ..contextType = 'crop'
      ..contextId = 'crop-1'
      ..senderId = 'farmer-1'
      ..recipientId = 'buyer-1'
      ..body = body
      ..createdAt = DateTime.utc(2026, 12, 20, 10)
      ..version = 1;

    void refuseWith(String refusal) {
      when(() => repository.loadThread(any())).thenAnswer(
        (_) async => [message('m-1', 'Still available')],
      );
      when(
        () => repository.sendMessage(
          contextType: any(named: 'contextType'),
          contextId: any(named: 'contextId'),
          senderId: any(named: 'senderId'),
          senderName: any(named: 'senderName'),
          recipientId: any(named: 'recipientId'),
          recipientName: any(named: 'recipientName'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => throw SyncRejectedException(refusal));
    }

    Future<void> send(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
    }

    // Every refusal the Lite server can answer a message with, and one the
    // app does not know: the app's own words, never an exception's text,
    // and the loaded thread stays.
    for (final refusal in [
      'MESSAGE_CONTACT_LOCKED: This request is closed.',
      'MESSAGE_BLOCKED: The recipient is not accepting messages.',
      'MESSAGE_RATE_LIMITED: daily limit',
      'MESSAGE_FORBIDDEN: the owner replies only',
      'MESSAGE_VALIDATION: This listing is no longer available.',
      'SOMETHING_NEW: a refusal this build has never heard of',
    ]) {
      final code = refusal.split(':').first;
      testWidgets('Lite, $code: a localized snackbar, the thread stays',
          (tester) async {
        refuseWith(refusal);
        await show(tester, 'crop', 'crop-1');
        expect(find.text('Still available'), findsOneWidget);

        await send(tester);

        final expected = localizeErrorCode(
          mapErrorToCode(SyncRejectedException(refusal)),
          en,
        );
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(expected),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Exception'), findsNothing);
        expect(find.textContaining(code), findsNothing);
        expect(find.text('Still available'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
      });
    }

    // WC-281: web sends at once and keeps no queue. Without network the
    // send fails, and what was typed must not be lost.
    testWidgets('Lite: a send without network keeps the typed text',
        (tester) async {
      refuseWith('unused');
      when(
        () => repository.sendMessage(
          contextType: any(named: 'contextType'),
          contextId: any(named: 'contextId'),
          senderId: any(named: 'senderId'),
          senderName: any(named: 'senderName'),
          recipientId: any(named: 'recipientId'),
          recipientName: any(named: 'recipientName'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => throw const NetworkException());
      await show(tester, 'crop', 'crop-1');

      await send(tester);

      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(en.noInternetConnection),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hello',
      );
      // The caret sits after the restored text, ready to go on typing.
      expect(
        tester
            .widget<TextField>(find.byType(TextField))
            .controller!
            .selection
            .baseOffset,
        'Hello'.length,
      );
      expect(find.text('Still available'), findsOneWidget);
    });

    testWidgets('a refused message keeps the typed text as well',
        (tester) async {
      refuseWith('MESSAGE_RATE_LIMITED: daily limit');
      await show(tester, 'crop', 'crop-1');

      await send(tester);

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hello',
      );
    });

    testWidgets('a sent message clears the input', (tester) async {
      refuseWith('unused');
      when(
        () => repository.sendMessage(
          contextType: any(named: 'contextType'),
          contextId: any(named: 'contextId'),
          senderId: any(named: 'senderId'),
          senderName: any(named: 'senderName'),
          recipientId: any(named: 'recipientId'),
          recipientName: any(named: 'recipientName'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => message('m-2', 'Hello'));
      await show(tester, 'crop', 'crop-1');

      await send(tester);

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets(
        'Lite: a thread opened without network loads at the next refresh',
        (tester) async {
      when(() => repository.loadThread(any())).thenAnswer(
        (_) async => throw const NetworkException(),
      );
      await show(tester, 'crop', 'crop-1');
      expect(find.text(en.noInternetConnection), findsOneWidget);

      // The network is back. No new message arrives, so the inbox poll
      // alone would never reload this thread.
      when(() => repository.loadThread(any())).thenAnswer(
        (_) async => [message('m-1', 'Still available')],
      );
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();

      expect(find.text('Still available'), findsOneWidget);
      expect(find.text(en.noInternetConnection), findsNothing);
    });

    testWidgets('Lite: each known refusal has its own text', (tester) async {
      String text(String refusal) => localizeErrorCode(
            mapErrorToCode(SyncRejectedException(refusal)),
            en,
          );

      expect(text('MESSAGE_CONTACT_LOCKED: x'), en.contactClosedNote);
      expect(text('MESSAGE_BLOCKED: x'), en.liteMessageBlocked);
      expect(text('MESSAGE_RATE_LIMITED: x'), en.liteMessageRateLimited);
      expect(text('MESSAGE_FORBIDDEN: x'), en.liteChatOwnerRepliesOnly);
      expect(
        text('MESSAGE_VALIDATION: Listing not found.'),
        en.liteMessageListingGone,
      );
    });

    testWidgets('Lite: a thread that never loaded shows no raw error',
        (tester) async {
      when(() => repository.loadThread(any())).thenAnswer(
        (_) async => throw const NetworkException('SocketException: boom'),
      );

      await show(tester, 'crop', 'crop-1');

      expect(find.text(en.noInternetConnection), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
    });

    testWidgets('the full app keeps its error page', (tester) async {
      Environment.debugLiteOverride = false;
      refuseWith('MESSAGE_CONTACT_LOCKED: closed');
      // Only an accepted order's thread takes messages in the full app.
      resolver.order = _request(OrderStatus.accepted)..contactOpen = true;
      await show(tester, 'order', 'order-1');

      await send(tester);

      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Still available'), findsNothing);
    });
  });

  // Chat is the product in Lite: no waiting for the app's one-minute poll.
  group('refreshing an open thread', () {
    int polls() => verify(
          () => inboxBloc.add(any(that: isA<InboxPollRequested>())),
        ).callCount;

    setUp(() {
      when(
        () => repository.sendMessage(
          contextType: any(named: 'contextType'),
          contextId: any(named: 'contextId'),
          senderId: any(named: 'senderId'),
          senderName: any(named: 'senderName'),
          recipientId: any(named: 'recipientId'),
          recipientName: any(named: 'recipientName'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => Message());
    });

    testWidgets('asks the server right after a message is sent',
        (tester) async {
      await show(tester, 'crop', 'crop-1');
      verifyNever(() => inboxBloc.add(any()));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(polls(), 1);
    });

    testWidgets('asks every 20 seconds while open, and stops when closed',
        (tester) async {
      await show(tester, 'crop', 'crop-1');

      await tester.pump(const Duration(seconds: 19));
      verifyNever(() => inboxBloc.add(any()));
      await tester.pump(const Duration(seconds: 1));
      expect(polls(), 1);
      await tester.pump(const Duration(seconds: 20));
      expect(polls(), 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 2));
      verifyNever(() => inboxBloc.add(any()));
    });

    testWidgets('stops in the background and catches up on return',
        (tester) async {
      await show(tester, 'crop', 'crop-1');

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(minutes: 2));
      verifyNever(() => inboxBloc.add(any()));

      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(polls(), 1);
      await tester.pump(const Duration(seconds: 20));
      expect(polls(), 1);
    });

    testWidgets('the full app leaves it to the inbox poll', (tester) async {
      Environment.debugLiteOverride = false;
      resolver.order = _request(OrderStatus.accepted)..contactOpen = true;
      await show(tester, 'order', 'order-1');

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();

      verifyNever(() => inboxBloc.add(any()));
    });
  });

  group('threads', () {
    for (final type in ['crop', 'trip']) {
      testWidgets('a $type thread takes messages, with no escrow note',
          (tester) async {
        await show(tester, type, '$type-1');

        expect(find.byType(TextField), findsOneWidget);
        expect(find.text(en.contactAfterEscrowNote), findsNothing);
        expect(find.text(en.contactAfterAcceptNote), findsNothing);
      });
    }

    for (final status in [
      OrderStatus.created,
      OrderStatus.accepted,
      OrderStatus.settled,
    ]) {
      // lite-mode.md 1.1.0: the numbers come once the farmer accepted.
      final call = status == OrderStatus.created ? 'without Call' : 'with Call';
      testWidgets('a ${status.name} request thread is open, $call',
          (tester) async {
        resolver.order = _request(status);

        await show(tester, 'order', 'order-1');

        expect(find.byType(TextField), findsOneWidget);
        expect(
          find.byIcon(Icons.call_outlined),
          status == OrderStatus.created ? findsNothing : findsOneWidget,
        );
      });
    }

    for (final status in [OrderStatus.rejected, OrderStatus.cancelled]) {
      testWidgets('a ${status.name} request thread is closed', (tester) async {
        resolver.order = _request(status);

        await show(tester, 'order', 'order-1');

        expect(find.byType(TextField), findsNothing);
        expect(find.text(en.contactClosedNote), findsOneWidget);
        expect(find.text(en.contactAfterEscrowNote), findsNothing);
        expect(find.byIcon(Icons.call_outlined), findsNothing);
      });
    }

    testWidgets('a delivery thread is closed', (tester) async {
      resolver.order = _request(OrderStatus.accepted);

      await show(tester, 'delivery', 'delivery-1');

      expect(find.byType(TextField), findsNothing);
      expect(find.text(en.contactClosedNote), findsOneWidget);
    });
  });

  group('menu', () {
    testWidgets('blocks after a confirm, then offers Unblock', (tester) async {
      await show(tester, 'crop', 'crop-1');

      await openMenu(tester);
      expect(find.text(en.liteBlockUser), findsOneWidget);
      expect(find.text(en.liteReportUser), findsOneWidget);
      await tester.tap(find.byKey(const Key('conversation_menu_block')));
      await tester.pumpAndSettle();
      expect(find.text(en.liteBlockUserConfirmBody), findsOneWidget);
      await tester.tap(find.byKey(const Key('conversation_block_confirm')));
      await tester.pumpAndSettle();

      verify(
        () => blocks.setBlocked(
          userId: 'buyer-1',
          otherUserId: 'farmer-1',
          blocked: true,
        ),
      ).called(1);
      expect(find.text(en.liteUserBlocked), findsOneWidget);

      await openMenu(tester);
      expect(find.text(en.liteUnblockUser), findsOneWidget);
      await tester.tap(find.byKey(const Key('conversation_menu_block')));
      await tester.pumpAndSettle();

      // No confirm for an unblock.
      verify(
        () => blocks.setBlocked(
          userId: 'buyer-1',
          otherUserId: 'farmer-1',
          blocked: false,
        ),
      ).called(1);
    });

    testWidgets('cancelling the confirm blocks nobody', (tester) async {
      await show(tester, 'crop', 'crop-1');

      await openMenu(tester);
      await tester.tap(find.byKey(const Key('conversation_menu_block')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.cancel));
      await tester.pumpAndSettle();

      verifyNever(
        () => blocks.setBlocked(
          userId: any(named: 'userId'),
          otherUserId: any(named: 'otherUserId'),
          blocked: any(named: 'blocked'),
        ),
      );
    });

    testWidgets('a block that cannot be saved says so', (tester) async {
      when(
        () => blocks.setBlocked(
          userId: any(named: 'userId'),
          otherUserId: any(named: 'otherUserId'),
          blocked: any(named: 'blocked'),
        ),
      ).thenAnswer((_) async => throw const NetworkException());
      await show(tester, 'crop', 'crop-1');

      await openMenu(tester);
      await tester.tap(find.byKey(const Key('conversation_menu_block')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('conversation_block_confirm')));
      await tester.pumpAndSettle();

      expect(find.text(en.liteUserBlocked), findsNothing);
      await openMenu(tester);
      expect(find.text(en.liteBlockUser), findsOneWidget);
    });

    testWidgets(
        'a user the device knows as blocked reads Unblock, with no '
        'profile call', (tester) async {
      blocked = true;
      await show(tester, 'crop', 'crop-1');

      // The list is read from the server once per session, not here.
      verifyNever(() => blocks.refresh(any()));
      await openMenu(tester);
      expect(find.text(en.liteUnblockUser), findsOneWidget);
    });

    testWidgets('reports the user as a listing_report of type user',
        (tester) async {
      await show(tester, 'crop', 'crop-1');

      await openMenu(tester);
      await tester.tap(find.byKey(const Key('conversation_menu_report')));
      await tester.pumpAndSettle();
      expect(find.text(en.liteReportUser), findsOneWidget);
      await tester.tap(find.text(en.reportReasonScam));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();

      verify(
        () => reports.report(
          reporterId: 'buyer-1',
          listingType: ReportedListingType.user,
          listingId: 'farmer-1',
          reason: ListingReportReason.scam,
        ),
      ).called(1);
      expect(find.text(en.liteReportUserSent), findsOneWidget);
    });

    testWidgets('no menu without the repositories', (tester) async {
      await show(tester, 'crop', 'crop-1', withRepositories: false);

      expect(find.byKey(const Key('conversation_menu')), findsNothing);
    });

    testWidgets('the full app has no menu', (tester) async {
      Environment.debugLiteOverride = null;
      await show(tester, 'crop', 'crop-1');

      expect(find.byKey(const Key('conversation_menu')), findsNothing);
      expect(find.text(en.contactAfterEscrowNote), findsOneWidget);
    });
  });
}
