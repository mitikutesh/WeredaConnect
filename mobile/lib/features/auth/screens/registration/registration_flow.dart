import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:wereda_connect/core/auth/fayda_callback_links.dart';
import 'package:wereda_connect/core/auth/fayda_oidc_service.dart';
import 'package:wereda_connect/core/auth/models/auth_error.dart';
import 'package:wereda_connect/core/auth/presentation/auth_error_l10n.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/utils/contact_in_text.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/fayda/screens/fayda_verification_screen.dart'
    show FaydaUrlLauncher;
import 'package:wereda_connect/features/auth/screens/otp_verification_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/fayida_id_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/personal_info_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/role_details_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/role_selection_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/providers/settings_provider.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/join_chrome.dart';
import 'package:wereda_connect/shared/widgets/language_selection_dialog.dart';

/// Multi-step registration flow (the Register boards in
/// specs/design-canvas/android: RegisterRole, RegisterFayda,
/// RegisterRoleDetails, RegisterPersonal).
///
/// Every step shares the boards' header: the square back button, "Step n of
/// m", the progress bars and, once Fayda has verified the person, the
/// Identity Verified pill. The step's own title sits under it. The dark
/// Continue button (Register on the last step) is pinned at the foot, except
/// where the board puts the step's own action there instead: Verify with
/// Fayda until Fayda answers, Scan License until the trucker has a photo.
///
/// Steps:
/// 1. Role selection
/// 2. Fayda eKYC verification (OIDC browser flow). Required: there is no
///    Continue on this step until Fayda has verified the user.
/// 3. Role-specific details (trucker/buyer only, farmer skips)
/// 4. Personal info (phone, name, woreda, password)
/// → Dispatches AuthRegisterRequested with Fayda verification token
/// → When Fayda's phone differs from the entered one the server asks for an SMS OTP
///   (AuthOtpVerificationRequired) and the OTP screen is pushed on top.
///
/// Lite (WC-281, `specs/contracts/lite-mode.md` section 1) has no Fayda step
/// and no driving licence scan: role, the buyer's details (a company buyer
/// still names the company), then personal info. The phone is always proven
/// by the SMS code, so the OTP screen always follows.
class RegistrationFlow extends StatefulWidget {
  const RegistrationFlow({
    super.key,
    this.faydaService,
    this.faydaLinks,
    this.launcher,
    this.imagePicker,
    this.lite,
  });

  /// Whether this is the Lite build. Null (the app) reads
  /// [Environment.lite]; tests set it.
  final bool? lite;

  /// Test seams: the Fayda client, the callback stream, the URL launcher
  /// and the trucker's license camera.
  final FaydaOidcService? faydaService;
  final Stream<Uri>? faydaLinks;
  final FaydaUrlLauncher? launcher;
  final ImagePicker? imagePicker;

  @override
  State<RegistrationFlow> createState() => _RegistrationFlowState();
}

class _RegistrationFlowState extends State<RegistrationFlow>
    with WidgetsBindingObserver {
  final _pageController = PageController();
  final _personalInfoFormKey = GlobalKey<FormState>();
  late final _faydaService = widget.faydaService ?? FaydaOidcService();
  late final bool _lite = widget.lite ?? Environment.lite;
  int _currentStep = 0;

  // Collected data across steps
  UserRole? _selectedRole;

  /// The theme of the picked role's colours; the brand's black before.
  ThemeData _roleTheme = AppTheme.light();
  String? _drivingLicensePath;
  String _buyerType = 'private';
  String _companyName = '';
  String _phone = '';
  String _name = '';

  /// WC-281: the server refused the registration for its display name
  /// (`AUTH_007` naming `displayName`). Shown on the name field.
  String? _nameError;
  String _woreda = '';
  String _password = '';
  String _confirmPassword = '';
  // Fayda OIDC state
  String? _faydaVerificationToken;
  String? _faydaVerifiedName;
  bool _faydaVerified = false;
  bool _faydaVerifying = false;
  String? _faydaState;
  String? _faydaError;
  // Text under the spinner while an automatic retry runs; null otherwise.
  String? _faydaProgressMessage;
  // Bumped by every new Fayda attempt and by Cancel: a result that arrives for
  // an older number belongs to an abandoned attempt and is dropped.
  int _faydaAttempt = 0;
  CancelToken? _faydaCancel;
  StreamSubscription<Uri>? _deepLinkSub;

  // Whether the browser was launched and we're waiting for a callback
  bool _awaitingBrowserReturn = false;
  Timer? _browserReturnTimer;

  // Whether the OTP screen is currently pushed on top of this flow.
  bool _otpScreenOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Lite has no Fayda step, so nothing listens for its callback.
    if (!_lite) _listenForDeepLinks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _browserReturnTimer?.cancel();
    _faydaCancel?.cancel();
    _pageController.dispose();
    _deepLinkSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // When app resumes from browser and we're awaiting a Fayda callback,
    // give a short grace period for the deep link to arrive, then reset.
    if (state == AppLifecycleState.resumed &&
        _faydaVerifying &&
        _awaitingBrowserReturn) {
      _browserReturnTimer?.cancel();
      _browserReturnTimer = Timer(const Duration(seconds: 2), () {
        // If still verifying after 2s, the callback didn't come — reset.
        if (mounted && _faydaVerifying) {
          setState(() {
            _faydaVerifying = false;
            _awaitingBrowserReturn = false;
            _faydaError = AppLocalizations.of(context)!.faydaVerificationFailed;
          });
        }
      });
    }
  }

  void _listenForDeepLinks() {
    _deepLinkSub = (widget.faydaLinks ?? faydaCallbackLinks())
        .listen(_handleFaydaCallback);
  }

  /// Whether the picked role has a details step. Farmers never do; in Lite
  /// truckers do not either (the step was only the licence scan). Before a
  /// role is picked the header counts it in, as it always has.
  bool get _hasDetailsStep =>
      _selectedRole != UserRole.farmer &&
      !(_lite && _selectedRole == UserRole.trucker);

  /// The steps this registration walks through, in order.
  List<_RegistrationStep> get _steps => [
        _RegistrationStep.role,
        if (!_lite) _RegistrationStep.fayda,
        if (_hasDetailsStep) _RegistrationStep.details,
        _RegistrationStep.personal,
      ];

  int get _totalSteps => _steps.length;

  _RegistrationStep get _step => _steps[_currentStep];

  /// The PageView holds one page per [_RegistrationStep], in enum order; a
  /// step the flow skips keeps its (empty) page and is jumped over.
  int _adjustedPageIndex(int step) => _steps[step].index;

  bool get _canContinue {
    switch (_step) {
      case _RegistrationStep.role:
        return _selectedRole != null;
      case _RegistrationStep.fayda:
        return _faydaVerified; // Registration goes through Fayda only
      case _RegistrationStep.details:
        if (_selectedRole == UserRole.trucker) {
          // Truckers must scan their driving license to register.
          return _drivingLicensePath != null;
        }
        // Company buyers must name their company (server rejects blank or a
        // phone number in it, FUP-52; Lite allows the number).
        return _buyerType != 'company' ||
            (_companyName.trim().isNotEmpty &&
                !refusesContactInText(_companyName, lite: _lite));
      case _RegistrationStep.personal:
        return true;
    }
  }

  /// Whether the current step puts its own action at the foot of the screen
  /// (the board's Verify with Fayda, Scan License) in place of Continue.
  bool get _stepOwnsAction {
    if (_step == _RegistrationStep.fayda) return !_faydaVerified;
    if (_step == _RegistrationStep.details &&
        _selectedRole == UserRole.trucker) {
      return _drivingLicensePath == null;
    }
    return false;
  }

  void _nextStep() {
    // Dismiss keyboard to prevent scroll jumps from viewport resizing
    FocusScope.of(context).unfocus();

    if (_currentStep < _totalSteps - 1) {
      setState(() => _currentStep++);
      _pageController.animateToPage(
        _adjustedPageIndex(_currentStep),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else {
      _handleRegister();
    }
  }

  void _cancelIfLoading() {
    if (context.read<AuthBloc>().state is AuthLoading) {
      context.read<AuthBloc>().add(const AuthCancelRequested());
    }
  }

  void _previousStep() {
    _cancelIfLoading();
    if (_currentStep > 0) {
      setState(() => _currentStep--);
      _pageController.animateToPage(
        _adjustedPageIndex(_currentStep),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  /// Back on the first step leaves the flow.
  void _back() {
    if (_currentStep > 0) {
      _previousStep();
      return;
    }
    _cancelIfLoading();
    Navigator.of(context).pop();
  }

  String _localizeAuthError(String errorCode, {int? retryAfterSeconds}) {
    final l10n = AppLocalizations.of(context)!;
    // FAYDA_003 here means the automatic retries were used up as well.
    if (errorCode == AuthErrorCode.faydaServiceUnavailable) {
      return l10n.faydaRegistrationUnavailable;
    }
    return localizeAuthError(
      l10n,
      errorCode,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  /// Shows "still trying (n/total)" under the spinner during a retry of the
  /// current attempt [owner].
  FaydaRetryCallback _showFaydaRetry(int owner) => (attempt, total) {
        if (!mounted || owner != _faydaAttempt) return;
        setState(() {
          _faydaProgressMessage =
              AppLocalizations.of(context)!.faydaRetrying(attempt, total);
        });
      };

  /// Starts a new Fayda attempt, abandoning any one still running.
  (int, CancelToken) _beginFaydaAttempt() {
    _faydaCancel?.cancel();
    final cancel = _faydaCancel = CancelToken();
    return (++_faydaAttempt, cancel);
  }

  /// Cancel: abandon the running attempt so its retries stop and its result,
  /// if one still arrives, is ignored.
  void _cancelFaydaVerification() {
    _browserReturnTimer?.cancel();
    _faydaCancel?.cancel();
    _faydaAttempt++;
    setState(() {
      _faydaVerifying = false;
      _awaitingBrowserReturn = false;
      _faydaError = null;
      _faydaProgressMessage = null;
    });
  }

  /// A register refusal that means the Fayda proof is gone (missing, reused
  /// or expired): drop it and send the user back to the Fayda step.
  void _returnToFaydaStep(String message) {
    _faydaVerificationToken = null;
    _faydaVerifiedName = null;
    _faydaVerified = false;
    _faydaError = message;
    _currentStep = _steps.indexOf(_RegistrationStep.fayda);
    _pageController.jumpToPage(_RegistrationStep.fayda.index);
  }

  Future<void> _handleFaydaVerify() async {
    final (attempt, cancel) = _beginFaydaAttempt();
    setState(() {
      _faydaVerifying = true;
      _faydaError = null;
      _faydaProgressMessage = null;
    });

    // The server builds the authorize URL (client id, nonce, PKCE) and hands
    // back the state we must see again on the callback. Transient failures
    // are retried inside the service before an error reaches the user.
    final start = await _faydaService.startRegistration(
      phoneNumber: _phone.isEmpty ? null : _phone,
      onRetry: _showFaydaRetry(attempt),
      cancelToken: cancel,
    );
    if (!mounted || attempt != _faydaAttempt) return;
    setState(() => _faydaProgressMessage = null);
    if (!start.isSuccess) {
      setState(() {
        _faydaVerifying = false;
        _faydaError = _localizeAuthError(
          start.errorCode ?? AuthErrorCode.faydaServiceUnavailable,
          retryAfterSeconds: start.retryAfterSeconds,
        );
      });
      return;
    }

    _faydaState = start.state;
    final url = start.authorizeUrl!;

    try {
      final launched = await (widget.launcher ??
          (u) => launchUrl(u, mode: LaunchMode.externalApplication))(url);

      if (!mounted || attempt != _faydaAttempt) return;
      if (launched) {
        _awaitingBrowserReturn = true;
      } else {
        setState(() {
          _faydaVerifying = false;
          _faydaError = AppLocalizations.of(context)!.faydaCouldNotOpen;
        });
      }
    } on Exception catch (e) {
      debugPrint('[Fayda] Launch error: $e');
      if (!mounted) return;
      setState(() {
        _faydaVerifying = false;
        _faydaError = AppLocalizations.of(context)!.faydaCouldNotOpen;
      });
    }
  }

  Future<void> _handleFaydaCallback(Uri uri) async {
    // Only handle our callback scheme
    // Only a callback that answers an attempt (it carries a state); a
    // stateless one (the web callback tab reloaded) must not end the wait.
    if (!FaydaOidcService.isCallbackResponse(uri)) return;

    // Callback arrived — cancel the browser-return timer
    _browserReturnTimer?.cancel();
    _awaitingBrowserReturn = false;

    final callback = _faydaService.parseCallback(uri);

    // Validate state to prevent CSRF: it must match what fayda-start issued.
    if (_faydaState == null || callback.state != _faydaState) {
      setState(() {
        _faydaVerifying = false;
        _faydaError = AppLocalizations.of(context)!.faydaStateMismatch;
      });
      return;
    }

    if (!callback.isSuccess) {
      setState(() {
        _faydaVerifying = false;
        _faydaError = AppLocalizations.of(context)!.faydaVerificationFailed;
      });
      return;
    }

    // Exchange code for verification token via our server
    final (attempt, cancel) = _beginFaydaAttempt();
    final result = await _faydaService.exchangeCode(
      authCode: callback.code!,
      state: _faydaState!,
      onRetry: _showFaydaRetry(attempt),
      cancelToken: cancel,
    );

    if (!mounted || attempt != _faydaAttempt) return;
    setState(() => _faydaProgressMessage = null);

    if (result.isSuccess) {
      setState(() {
        _faydaVerificationToken = result.verificationToken;
        _faydaVerifiedName = result.verifiedName;
        _faydaVerified = true;
        _faydaVerifying = false;
        _faydaError = null;
        // Verified name is shown in a read-only card on the personal info screen
      });
    } else {
      setState(() {
        _faydaVerifying = false;
        // Not _localizeAuthError: a FAYDA_003 here was not retried (the code
        // is single use), so the "after several tries" wording does not fit.
        _faydaError = localizeAuthError(
          AppLocalizations.of(context)!,
          result.errorCode ?? AuthErrorCode.faydaVerificationFailed,
        );
      });
    }
  }

  Future<void> _openOtpScreen(AuthOtpVerificationRequired state) async {
    if (_otpScreenOpen) return;
    _otpScreenOpen = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OtpVerificationScreen(
          phoneNumber: state.phoneNumber,
          expiresAt: state.expiresAt,
          lite: _lite,
        ),
      ),
    );
    _otpScreenOpen = false;
  }

  void _handleRegister() {
    if (!_personalInfoFormKey.currentState!.validate()) return;

    // Clear any previous error snackbar
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    final languageCode = Localizations.localeOf(context).languageCode;

    context.read<AuthBloc>().add(
          AuthRegisterRequested(
            phoneNumber: _phone,
            password: _password,
            name: _name,
            role: _selectedRole!,
            woreda: _woreda,
            faydaVerificationToken: _faydaVerificationToken,
            preferredLanguage: languageCode,
            // F-32: role-specific fields, previously collected but dropped.
            // Trucker driving-license is local-only (kept on device, not sent);
            // buyer type/company name are persisted server-side.
            drivingLicensePath:
                _selectedRole == UserRole.trucker ? _drivingLicensePath : null,
            buyerType: _selectedRole == UserRole.buyer ? _buyerType : null,
            companyName:
                _selectedRole == UserRole.buyer && _buyerType == 'company'
                    ? _companyName
                    : null,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return BlocListener<AuthBloc, AuthState>(
      listener: (context, state) {
        if (state is AuthOtpVerificationRequired) {
          _openOtpScreen(state);
          return;
        }
        // The OTP screen shows its own errors while it is on top.
        if (state is AuthError && !_otpScreenOpen) {
          final msg = _localizeAuthError(
            state.errorCode,
            retryAfterSeconds: state.retryAfterSeconds,
          );
          // Lite has no Fayda step to go back to: a Fayda code there is
          // shown like any other error.
          if (!_lite &&
              (state.errorCode == AuthErrorCode.invalidFaydaToken ||
                  state.errorCode == AuthErrorCode.faydaVerificationFailed ||
                  state.errorCode == AuthErrorCode.faydaTokenExpired)) {
            final message =
                AppLocalizations.of(context)!.faydaRequiredToRegister;
            setState(() => _returnToFaydaStep(message));
            return;
          }
          // The Fayda ID belongs to a live account: the token is useless, so
          // the user goes back to the Fayda step with that explanation.
          if (!_lite && state.errorCode == AuthErrorCode.faydaAlreadyLinked) {
            setState(() => _returnToFaydaStep(msg));
            return;
          }
          // WC-281: a Lite server requires the display name and names the
          // field in its message ("displayName is required."). The name
          // field says so, not a general "server error".
          if (_lite &&
              state.errorCode == AuthErrorCode.internalServerError &&
              state.errorMessage.toLowerCase().startsWith('displayname')) {
            setState(
              () => _nameError = AppLocalizations.of(context)!.fieldRequired,
            );
            return;
          }
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(msg),
                backgroundColor: AppTheme.statusError,
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 5),
              ),
            );
        }
        if (state is AuthAuthenticated) {
          // The login screen opens in this role's colours next time.
          unawaited(
            Provider.of<SettingsProvider?>(context, listen: false)
                ?.rememberSignInRole(state.role),
          );
          // Registration succeeded, pop back to AuthGate
          while (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        }
      },
      // Once a role is picked the steps wear its colours (the Identity
      // Verified and From Fayda pills, the focused field); black before.
      child: Theme(
        data: _roleTheme,
        child: Scaffold(
          backgroundColor: AppTheme.ground,
          body: SafeArea(
            child: FwContentWidth(
              maxWidth: 480,
              child: Column(
                children: [
                  _StepHeader(
                    current: _currentStep,
                    total: _totalSteps,
                    verified: !_lite && _faydaVerified && _currentStep >= 2,
                    onBack: _back,
                  ),

                  // Step content
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        // Step 0: Role selection
                        RoleSelectionScreen(
                          lite: _lite,
                          selectedRole: _selectedRole,
                          onRoleSelected: (role) {
                            setState(() {
                              _selectedRole = role;
                              _roleTheme = AppTheme.light(role: role);
                            });
                          },
                        ),
                        // Step 1: Fayda OIDC verification (no page in Lite)
                        if (_lite)
                          const SizedBox.shrink()
                        else
                          FayidaIdScreen(
                            onFaydaVerifyRequested: _handleFaydaVerify,
                            onCancelVerification: _faydaVerifying
                                ? _cancelFaydaVerification
                                : null,
                            isVerifying: _faydaVerifying,
                            verifyingMessage: _faydaProgressMessage,
                            isVerified: _faydaVerified,
                            verifiedName: _faydaVerifiedName,
                            errorMessage: _faydaError,
                          ),
                        // Step 2: Role-specific details
                        if (_selectedRole != null && _hasDetailsStep)
                          RoleDetailsScreen(
                            role: _selectedRole!,
                            drivingLicensePath: _drivingLicensePath,
                            buyerType: _buyerType,
                            companyName: _companyName,
                            onDrivingLicenseChanged: (v) =>
                                setState(() => _drivingLicensePath = v),
                            onBuyerTypeChanged: (v) =>
                                setState(() => _buyerType = v),
                            onCompanyNameChanged: (v) =>
                                setState(() => _companyName = v),
                            imagePicker: widget.imagePicker,
                          )
                        else
                          const SizedBox.shrink(),
                        // Step 3: Personal info
                        PersonalInfoScreen(
                          phone: _phone,
                          name: _name,
                          woreda: _woreda,
                          password: _password,
                          confirmPassword: _confirmPassword,
                          formKey: _personalInfoFormKey,
                          faydaVerified: !_lite && _faydaVerified,
                          faydaVerifiedName: _faydaVerifiedName,
                          nameError: _nameError,
                          onPhoneChanged: (v) => _phone = v,
                          onNameChanged: (v) {
                            _name = v;
                            if (_nameError != null) {
                              setState(() => _nameError = null);
                            }
                          },
                          onWeredaChanged: (v) => _woreda = v,
                          onPasswordChanged: (v) => _password = v,
                          onConfirmPasswordChanged: (v) => _confirmPassword = v,
                        ),
                      ],
                    ),
                  ),

                  // The board's dark button at the foot. Hidden while the step
                  // shows its own action there (Verify with Fayda until Fayda
                  // has verified the user, Scan License until the trucker has
                  // a photo).
                  if (!_stepOwnsAction)
                    Container(
                      // The last step's form is long: its Register button is
                      // pinned on a hairline, as on the RegisterPersonalM
                      // board.
                      padding: _currentStep == _totalSteps - 1
                          ? const EdgeInsets.fromLTRB(20, 12, 20, 16)
                          : const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      decoration: _currentStep == _totalSteps - 1
                          ? const BoxDecoration(
                              border: Border(
                                top: BorderSide(color: AppTheme.line),
                              ),
                            )
                          : null,
                      child: Builder(
                        builder: (context) {
                          final isLoading =
                              context.watch<AuthBloc>().state is AuthLoading;
                          final isLastStep = _currentStep == _totalSteps - 1;

                          return SizedBox(
                            width: double.infinity,
                            // The orange pill, 54 tall (the theme's button).
                            child: FilledButton(
                              onPressed: (_canContinue && !isLoading)
                                  ? _nextStep
                                  : null,
                              child: isLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppTheme.ink,
                                      ),
                                    )
                                  : Text(
                                      isLastStep
                                          ? l10n.register
                                          : l10n.continueButton,
                                    ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The steps of the flow, in the order of their pages in the PageView.
enum _RegistrationStep { role, fayda, details, personal }

/// The boards' step header: back, "Step n of m", the language switch (and
/// the Identity Verified pill once Fayda has answered), then the bars.
class _StepHeader extends StatelessWidget {
  final int current;
  final int total;
  final bool verified;
  final VoidCallback onBack;

  const _StepHeader({
    required this.current,
    required this.total,
    required this.verified,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              JoinBackButton(onTap: onBack),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.registrationStepOf(current + 1, total),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.slate,
                  ),
                ),
              ),
              if (verified) ...[
                JoinStatusPill(label: l10n.faydaVerifiedSuccess),
                const SizedBox(width: 8),
              ],
              // The language switch stays reachable on every step.
              FwSquareButton(
                semanticLabel: l10n.language,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const LanguageSelectionDialog(),
                ),
                child: const Icon(
                  Icons.language,
                  size: 20,
                  color: AppTheme.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Steps done and the current one black, the rest on the track.
          Row(
            children: List.generate(total, (index) {
              final isActive = index <= current;
              return Expanded(
                child: Container(
                  key: ValueKey('join_step_bar_$index'),
                  height: 4,
                  margin: EdgeInsets.only(right: index < total - 1 ? 6 : 0),
                  decoration: BoxDecoration(
                    color: isActive ? AppTheme.ink : AppTheme.track,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
