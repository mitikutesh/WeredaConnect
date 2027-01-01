import 'package:equatable/equatable.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/message.dart';

/// Base class for conversation (thread) states.
abstract class ConversationState extends Equatable {
  const ConversationState();

  @override
  List<Object?> get props => [];
}

class ConversationInitial extends ConversationState {
  const ConversationInitial();
}

class ConversationLoading extends ConversationState {
  const ConversationLoading();
}

class ConversationLoaded extends ConversationState {
  final List<Message> messages;

  const ConversationLoaded({required this.messages});

  @override
  List<Object?> get props => [messages.map((m) => m.messageId).toList()];
}

class ConversationError extends ConversationState {
  final String message;
  final AppErrorCode code;

  /// WC-281: the text of the message that could not be sent, when this
  /// error is a failed send (web sends at once and keeps no queue, so
  /// without network the send fails here). The screen puts it back in the
  /// input so nothing typed is lost. Null for a failed load.
  final String? unsentBody;

  /// Counts the failed sends of this thread, so a second failure of the
  /// same text is a new state: Bloc drops an emit equal to the current
  /// state, and the screen would then never put the text back.
  final int sendAttempt;

  const ConversationError({
    required this.message,
    this.code = AppErrorCode.unknown,
    this.unsentBody,
    this.sendAttempt = 0,
  });

  @override
  List<Object?> get props => [message, code, unsentBody, sendAttempt];
}
