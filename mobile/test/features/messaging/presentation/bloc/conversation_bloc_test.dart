import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/message.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/features/messaging/domain/repositories/base_message_repository.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/conversation_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/conversation_event.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/conversation_state.dart';

import '../../../../helpers/wait_for.dart';

class _MockMessageRepository extends Mock implements BaseMessageRepository {}

/// WC-281: a send that fails (web sends at once and keeps no queue) hands
/// the typed text back so the screen can keep it.
void main() {
  late _MockMessageRepository repository;
  late ConversationBloc bloc;
  late List<ConversationState> states;

  const send = SendMessageRequested(
    contextType: 'crop',
    contextId: 'crop-1',
    senderId: 'buyer-1',
    recipientId: 'farmer-1',
    body: 'Is it still available?',
  );

  Message message(String id) => Message()
    ..messageId = id
    ..conversationId = 'crop:crop-1:buyer-1:farmer-1'
    ..contextType = 'crop'
    ..contextId = 'crop-1'
    ..senderId = 'buyer-1'
    ..recipientId = 'farmer-1'
    ..body = id
    ..createdAt = DateTime.utc(2026, 12, 20, 10)
    ..version = 1;

  void sendAnswers(Future<Message> Function() answer) {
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
    ).thenAnswer((_) => answer());
  }

  setUp(() {
    repository = _MockMessageRepository();
    when(() => repository.watchChanges())
        .thenAnswer((_) => const Stream<void>.empty());
    when(() => repository.loadThread(any())).thenAnswer((_) async => []);
    when(() => repository.markConversationRead(any())).thenAnswer((_) async {});
    bloc = ConversationBloc(repository: repository);
    states = [];
    bloc.stream.listen(states.add);
  });

  tearDown(() => bloc.close());

  test('a send without network keeps the typed text in the error', () async {
    sendAnswers(() async => throw const NetworkException());
    bloc.add(const LoadThread('crop:crop-1:buyer-1:farmer-1'));
    await waitForStates(states, 2);

    bloc.add(send);
    await waitForStates(states, 3);

    final error = states.last as ConversationError;
    expect(error.unsentBody, 'Is it still available?');
    expect(error.code, AppErrorCode.network);
  });

  test('the same text failing twice hands it back both times', () async {
    sendAnswers(() async => throw const NetworkException());
    bloc.add(const LoadThread('crop:crop-1:buyer-1:farmer-1'));
    await waitForStates(states, 2);

    bloc.add(send);
    await waitForStates(states, 3);
    bloc.add(send);
    await waitForStates(states, 4);

    final errors = states.whereType<ConversationError>().toList();
    expect(errors, hasLength(2));
    expect(errors.map((e) => e.unsentBody), everyElement(send.body));
    expect(errors.map((e) => e.code), everyElement(AppErrorCode.network));
  });

  test('a refused send keeps the typed text too', () async {
    sendAnswers(
      () async => throw const SyncRejectedException(
        'MESSAGE_RATE_LIMITED: daily limit',
      ),
    );
    bloc.add(const LoadThread('crop:crop-1:buyer-1:farmer-1'));
    await waitForStates(states, 2);

    bloc.add(send);
    await waitForStates(states, 3);

    expect((states.last as ConversationError).unsentBody, send.body);
  });

  test('a sent message reloads the thread', () async {
    sendAnswers(() async => message('m-1'));
    bloc.add(const LoadThread('crop:crop-1:buyer-1:farmer-1'));
    await waitForStates(states, 2);
    when(() => repository.loadThread(any()))
        .thenAnswer((_) async => [message('m-1')]);

    bloc.add(send);
    await waitForStates(states, 3);

    final loaded = states.last as ConversationLoaded;
    expect(loaded.messages.single.messageId, 'm-1');
  });

  test('a failed load carries no unsent text', () async {
    when(() => repository.loadThread(any()))
        .thenAnswer((_) async => throw const NetworkException());

    bloc.add(const LoadThread('crop:crop-1:buyer-1:farmer-1'));
    await waitForStates(states, 2);

    expect((states.last as ConversationError).unsentBody, isNull);
  });
}
