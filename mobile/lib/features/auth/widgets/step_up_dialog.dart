import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/auth/models/auth_error.dart';
import 'package:wereda_connect/core/auth/models/auth_result.dart';
import 'package:wereda_connect/core/auth/presentation/auth_error_l10n.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/fayda/screens/fayda_verification_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// Re-authenticates the signed-in user with their password.
typedef StepUpAuthenticator = Future<AuthResult> Function(
  String phoneNumber,
  String password,
);

/// "Confirm it's you" (AUTH_040 step-up).
///
/// Asks for the password (phone prefilled from the session), calls
/// POST /auth/login again and stores the new tokens exactly like a normal
/// login without clearing any local data. Resolves to true once the fresh
/// tokens are active, so the caller can retry its request. Also raises
/// [SecurityEvents.stepUpCompleted] so queued money ops retry.
///
/// [authenticate] defaults to the AuthBloc's AuthService (tests inject one).
/// [message] replaces the explanation, which names a payment, for an action
/// that is not one: a dispute, or the neutral `stepUpOtherMessage` for a
/// drop-out or deleting the account (FUP-167).
Future<bool> showStepUpDialog(
  BuildContext context, {
  StepUpAuthenticator? authenticate,
  SecurityEvents? securityEvents,
  String? message,
}) async {
  final bloc = context.read<AuthBloc>();
  final authState = bloc.state;
  if (authState is! AuthAuthenticated) return false;
  final phone = authState.phoneNumber ?? '';
  if (phone.isEmpty) return false;

  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => BlocProvider<AuthBloc>.value(
      value: bloc,
      child: _StepUpDialog(
        phoneNumber: phone,
        message: message,
        authenticate: authenticate ??
            (p, pw) =>
                bloc.authService.loginOnline(phoneNumber: p, password: pw),
      ),
    ),
  );
  if (ok == true) {
    (securityEvents ?? SecurityEvents.instance)
        .stepUpCompleted(method: StepUpMethod.password);
    return true;
  }
  return false;
}

/// How a step-up prompt ended (password or Fayda).
enum StepUpOutcome {
  /// Logged in with Fayda as the account owner: send the payment again.
  verified,

  /// Cancelled at the explanation: the user chose not to confirm now.
  declined,

  /// Opened Fayda but did not finish (failed, refused identity, backed out).
  /// Not a "no": background prompts must not go quiet because of it.
  notVerified,
}

/// "Confirm it's you with Fayda" (AUTH_041 step-up).
///
/// A payment above 10,000 ETB needs a fresh Fayda login rather than the
/// password. Explains that, then opens the Fayda screen in payment mode: a
/// successful /user/fayda-link (only this account's own identity passes) is
/// the proof the server checks. On [StepUpOutcome.verified] the caller
/// retries, and [SecurityEvents.stepUpCompleted] fires so queued money ops
/// retry too.
///
/// [verificationScreen] replaces the Fayda screen (tests). [message]
/// replaces the explanation, which names a payment, for an action that is
/// not one (a dispute).
Future<StepUpOutcome> showFaydaStepUpDialog(
  BuildContext context, {
  SecurityEvents? securityEvents,
  WidgetBuilder? verificationScreen,
  String? message,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final wantsVerify = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.verified_user_outlined),
      title: Text(l10n.stepUpTitle),
      content: Text(message ?? l10n.faydaStepUpMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton.icon(
          // Beside Cancel, not stacked under it: the theme's button is
          // full width.
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          key: const Key('fayda_step_up_verify_button'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          icon: const Icon(Icons.fingerprint),
          label: Text(l10n.verifyWithFayda),
        ),
      ],
    ),
  );
  if (wantsVerify != true) return StepUpOutcome.declined;
  if (!context.mounted) return StepUpOutcome.notVerified;
  final verified = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: verificationScreen ??
          (_) => const FaydaVerificationScreen(forPayment: true),
    ),
  );
  if (verified != true) return StepUpOutcome.notVerified;
  (securityEvents ?? SecurityEvents.instance)
      .stepUpCompleted(method: StepUpMethod.fayda);
  return StepUpOutcome.verified;
}

class _StepUpDialog extends StatefulWidget {
  final String phoneNumber;
  final StepUpAuthenticator authenticate;

  /// Replaces the explanation that names a payment.
  final String? message;

  const _StepUpDialog({
    required this.phoneNumber,
    required this.authenticate,
    this.message,
  });

  @override
  State<_StepUpDialog> createState() => _StepUpDialogState();
}

class _StepUpDialogState extends State<_StepUpDialog> {
  final _passwordController = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final password = _passwordController.text;
    if (password.isEmpty || _busy) return;
    final l10n = AppLocalizations.of(context)!;
    final bloc = context.read<AuthBloc>();
    setState(() {
      _busy = true;
      _error = null;
    });

    AuthResult result;
    try {
      result = await widget.authenticate(widget.phoneNumber, password);
    } on Object {
      result = AuthResult.failure(
        AuthErrorCode.internalServerError,
        'Step-up failed',
      );
    }
    if (!mounted) return;

    final tokens = result.tokens;
    if (!result.isSuccess || tokens == null) {
      setState(() {
        _busy = false;
        _error = result.errorCode == AuthErrorCode.networkError
            ? l10n.stepUpOfflineError
            : localizeAuthError(
                l10n,
                result.errorCode ?? AuthErrorCode.internalServerError,
                retryAfterSeconds: result.retryAfterSeconds,
              );
      });
      return;
    }

    // Wait until the bloc has written the new tokens to the slots the
    // AuthInterceptor reads, so the caller's retry uses them.
    final applied = bloc.stream
        .firstWhere((s) => s is AuthAuthenticated && s.tokens == tokens)
        .timeout(const Duration(seconds: 3), onTimeout: () => bloc.state);
    bloc.add(AuthStepUpSucceeded(tokens: tokens));
    await applied;
    // FUP-608: a token of another role (an admin role change) makes the
    // shell close every dialog, this one included, while it waited. It is
    // still mounted for its closing animation, and a pop now would close the
    // route under it (the shell itself). Closed that way, the caller gets
    // false: its screen belongs to the old role and has closed too.
    if (mounted && (ModalRoute.isCurrentOf(context) ?? false)) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.stepUpTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message ?? l10n.stepUpRequiredMessage),
          const SizedBox(height: 12),
          Text(
            l10n.stepUpPhoneLabel(widget.phoneNumber),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('step_up_password_field'),
            controller: _passwordController,
            obscureText: _obscure,
            autofocus: true,
            enabled: !_busy,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _confirm(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l10n.password,
              errorText: _error,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _obscure ? l10n.showPassword : l10n.hidePassword,
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          // Beside Cancel, not stacked under it: the theme's button is
          // full width.
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          key: const Key('step_up_confirm_button'),
          onPressed:
              (_busy || _passwordController.text.isEmpty) ? null : _confirm,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.stepUpConfirm),
        ),
      ],
    );
  }
}
