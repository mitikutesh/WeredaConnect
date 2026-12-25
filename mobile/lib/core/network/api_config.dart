/// API configuration for WeredaConnect backend.
///
/// This centralizes all API-related configuration:
/// - Base URL (environment-specific)
/// - Timeout settings (optimized for Ethiopian 3G)
/// - Endpoint paths
///
/// Ethiopian context:
/// - 30s timeouts account for slow rural connectivity
/// - Base URL must be provided via --dart-define (no hardcoded default)
class ApiConfig {
  /// API Gateway base URL.
  ///
  /// Can be overridden at build time:
  /// ```bash
  /// flutter run --dart-define=API_BASE_URL=https://dev.weredaconnect.et
  /// ```
  ///
  /// SECURITY: No default value — must be provided via --dart-define to prevent
  /// hardcoded URLs from leaking into source control.
  static const String baseUrl = String.fromEnvironment('API_BASE_URL');

  /// Connection timeout for initial TCP connection.
  ///
  /// 30s is reasonable for 3G networks in rural Ethiopia.
  static const Duration connectionTimeout = Duration(seconds: 30);

  /// Receive timeout for response data.
  ///
  /// 30s allows for slow data transfer on 3G.
  static const Duration receiveTimeout = Duration(seconds: 30);

  /// This build's number: the `+N` of `version:` in pubspec.yaml. Bump both
  /// together (a test compares them). 3 is the first build that knows the
  /// `awaiting_transport` status and the farmer and trucker commands
  /// (ESC-15), and the server's minimum for order operations on `/sync`
  /// (`MIN_ORDER_APP_BUILD`, ESC-25): below it every order operation is
  /// refused with `APP_UPDATE_REQUIRED` (sync-protocol.md 1.41.0).
  static const int appBuild = 3;

  /// Sent with [appBuild] on every request. The server answers builds before
  /// 2, which send nothing, with the escrow statuses they parse
  /// (escrow-protocol.md 1.31.0, FUP-61).
  static const String appBuildHeader = 'X-App-Build';

  // ============================================================================
  // Authentication endpoints
  // ============================================================================

  /// POST /auth/register - Register new user
  static const String registerEndpoint = '/auth/register';

  /// POST /auth/verify-otp - Confirm the SMS OTP sent after registration
  static const String verifyOtpEndpoint = '/auth/verify-otp';

  /// POST /auth/resend-otp - Send a fresh registration OTP
  static const String resendOtpEndpoint = '/auth/resend-otp';

  /// POST /auth/fayda-start - Server builds the Fayda authorize URL + state
  /// (pre-registration, public)
  static const String faydaStartEndpoint = '/auth/fayda-start';

  /// POST /auth/fayda-verify - Exchange Fayda auth code for verification token
  static const String faydaVerifyEndpoint = '/auth/fayda-verify';

  /// POST /user/fayda-start - Server builds the Fayda authorize URL + state
  /// for an existing (authenticated) user linking Fayda later
  static const String userFaydaStartEndpoint = '/user/fayda-start';

  /// POST /user/fayda-link - Link a verified Fayda identity to the caller
  static const String userFaydaLinkEndpoint = '/user/fayda-link';

  /// POST / DELETE /device-tokens - Register / unregister the FCM push token
  static const String deviceTokensEndpoint = '/device-tokens';

  /// DELETE /user/account - Delete the caller's account (online only,
  /// specs/contracts/account-deletion.md)
  static const String userAccountEndpoint = '/user/account';

  /// GET /user/profile - The caller's own `user` object (SIM-56,
  /// specs/contracts/user-entity.md 2.2.0). Edits go through /sync.
  static const String userProfileEndpoint = '/user/profile';

  /// POST /auth/login - Login with phone/password
  static const String loginEndpoint = '/auth/login';

  /// POST /auth/refresh - Refresh access token
  static const String refreshEndpoint = '/auth/refresh';

  /// POST /auth/logout - Logout and invalidate tokens
  static const String logoutEndpoint = '/auth/logout';

  /// POST /auth/forgot-password — send verification code for password reset
  static const String forgotPasswordEndpoint = '/auth/forgot-password';

  /// POST /auth/reset-password — reset password with verification code
  static const String resetPasswordEndpoint = '/auth/reset-password';

  // ============================================================================
  // Future endpoints (to be added in later sprints)
  // ============================================================================

  // Crop listings
  // static const String listCropsEndpoint = '/crops';
  // static const String createCropEndpoint = '/crops';

  // Transport requests
  // static const String listTransportsEndpoint = '/transports';
  // static const String createTransportEndpoint = '/transports';

  // ============================================================================
  // Escrow payment endpoints (F-13)
  // ============================================================================

  /// POST /escrow/initiate - Buyer initiates escrow payment
  static const String escrowInitiate = '/escrow/initiate';

  /// WC-281 (lite-mode.md section 3): a Lite buyer reveals the phone number
  /// behind a crop listing or a trip. POST `{listingType, listingId}`.
  static const String contactRevealEndpoint = '/contact/reveal';

  /// POST /escrow/dispute - Raise dispute on escrowed payment
  static const String escrowDispute = '/escrow/dispute';

  /// GET /escrow/{id} - Get escrow status (append /{id})
  static const String escrowStatus = '/escrow';

  /// GET /escrow/by-delivery/{deliveryId} - Get the escrow for a delivery (append /{deliveryId})
  static const String escrowByDelivery = '/escrow/by-delivery';

  /// GET /escrow/history - Get payment history
  static const String escrowHistory = '/escrow/history';

  /// POST /escrow/order-checkout - Buyer opens (or gets back) the live
  /// Telebirr checkout of a payment_submitted order (ESC-01, ESC-44)
  static const String escrowOrderCheckout = '/escrow/order-checkout';
}
