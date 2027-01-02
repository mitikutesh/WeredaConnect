import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_am.dart';
import 'app_localizations_en.dart';
import 'app_localizations_om.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('am'),
    Locale('om')
  ];

  /// The application name
  ///
  /// In en, this message translates to:
  /// **'WeredaConnect'**
  String get appName;

  /// The application name in a Lite build (no Fayda, no escrow). Lite is part of the brand name
  ///
  /// In en, this message translates to:
  /// **'WeredaConnect Lite'**
  String get appNameLite;

  /// The application title shown in app bar
  ///
  /// In en, this message translates to:
  /// **'WeredaConnect'**
  String get appTitle;

  /// Welcome message shown on first launch
  ///
  /// In en, this message translates to:
  /// **'Welcome to WeredaConnect'**
  String get welcomeMessage;

  /// Main title on welcome screen
  ///
  /// In en, this message translates to:
  /// **'Welcome to WeredaConnect'**
  String get welcomeTitle;

  /// Greeting on home screen desktop
  ///
  /// In en, this message translates to:
  /// **'Welcome back, {userName}'**
  String welcomeBackUser(String userName);

  /// Feature description for offline capability
  ///
  /// In en, this message translates to:
  /// **'Works Offline'**
  String get worksOffline;

  /// Indicator that the app is currently offline
  ///
  /// In en, this message translates to:
  /// **'Offline Mode'**
  String get offlineMode;

  /// Indicator that there are pending sync operations
  ///
  /// In en, this message translates to:
  /// **'Waiting to be sent'**
  String get syncPending;

  /// Short tagline for welcome screen
  ///
  /// In en, this message translates to:
  /// **'Connecting Farmers, Truckers & Buyers'**
  String get taglineShort;

  /// Feature description for Telebirr payment
  ///
  /// In en, this message translates to:
  /// **'Telebirr Payment'**
  String get telebirrPayment;

  /// Indicator that sync is currently in progress
  ///
  /// In en, this message translates to:
  /// **'Sending...'**
  String get syncInProgress;

  /// Indicator that sync has completed successfully
  ///
  /// In en, this message translates to:
  /// **'Everything is sent'**
  String get syncComplete;

  /// Indicator that sync has failed
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get syncFailed;

  /// Button to retry a failed operation
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// Button to trigger an immediate sync
  ///
  /// In en, this message translates to:
  /// **'Send now'**
  String get syncNow;

  /// Language selection prompt on welcome screen
  ///
  /// In en, this message translates to:
  /// **'Select Your Language'**
  String get selectLanguagePrompt;

  /// Button to cancel an operation
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// Button to save data
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// Button to delete data
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// Button to edit data
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// Edit profile button/menu item
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get editProfile;

  /// Settings menu item
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// Skip button
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skip;

  /// Language selection setting
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// Data usage statistics
  ///
  /// In en, this message translates to:
  /// **'Data Usage'**
  String get dataUsage;

  /// Toggle for data saver mode
  ///
  /// In en, this message translates to:
  /// **'Data Saver Mode'**
  String get dataSaverMode;

  /// Local administrative unit (neighborhood)
  ///
  /// In en, this message translates to:
  /// **'Kebele'**
  String get kebele;

  /// District administrative unit
  ///
  /// In en, this message translates to:
  /// **'Wereda'**
  String get wereda;

  /// Generic error message
  ///
  /// In en, this message translates to:
  /// **'An error occurred'**
  String get errorOccurred;

  /// Shown when the server refuses a read with 403 for the signed-in role
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view this.'**
  String get errorNoPermission;

  /// Shown when the TLS handshake or certificate pin check fails while the device is online
  ///
  /// In en, this message translates to:
  /// **'Could not make a secure connection to the server. Update the app or try another network.'**
  String get errorSecureConnectionFailed;

  /// Error message when offline
  ///
  /// In en, this message translates to:
  /// **'No internet connection'**
  String get noInternetConnection;

  /// Shown when an authentication/session error occurs
  ///
  /// In en, this message translates to:
  /// **'Your session expired. Please sign in again.'**
  String get errorSessionExpired;

  /// Shown on a sync/version conflict (HTTP 409)
  ///
  /// In en, this message translates to:
  /// **'This was updated elsewhere. Refresh and try again.'**
  String get errorConflict;

  /// The server refused an order change for good (ORDER_* sync error) or the app refused it locally; on mobile the change was undone
  ///
  /// In en, this message translates to:
  /// **'This order action isn\'t allowed now, so nothing was changed.'**
  String get errorOrderRefused;

  /// The server refused an order placed offline; the app removed the local order
  ///
  /// In en, this message translates to:
  /// **'This order could not be placed, so it was removed. Please order again.'**
  String get errorOrderNotPlaced;

  /// The server refused a queued change for good (listing, trip, delivery, rating, message); it stays on this phone but was never saved
  ///
  /// In en, this message translates to:
  /// **'This change was not accepted.'**
  String get errorChangeNotSaved;

  /// BUG-L9: a queued crop listing change was refused for its contents (CROP_VALIDATION); says what to do, never the word server
  ///
  /// In en, this message translates to:
  /// **'Your crop listing details were not accepted. Check them and try again.'**
  String get errorListingDetailsNotAccepted;

  /// BUG-L9: a queued trip change was refused for its contents (TRIP_VALIDATION); says what to do, never the word server
  ///
  /// In en, this message translates to:
  /// **'Your trip details were not accepted. Check them and try again.'**
  String get errorTripDetailsNotAccepted;

  /// Banner when a marketplace refresh failed and cached data is shown
  ///
  /// In en, this message translates to:
  /// **'Showing saved results — couldn\'t refresh.'**
  String get showingCachedResults;

  /// Reassurance message for offline operations
  ///
  /// In en, this message translates to:
  /// **'Your data will sync when you\'re back online'**
  String get dataWillSyncWhenOnline;

  /// Indicator that the app is ready to work offline
  ///
  /// In en, this message translates to:
  /// **'Works without network'**
  String get offlineReady;

  /// Home navigation tab
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// How it works section title
  ///
  /// In en, this message translates to:
  /// **'How it works'**
  String get howItWorks;

  /// Listings navigation tab
  ///
  /// In en, this message translates to:
  /// **'Listings'**
  String get listings;

  /// Profile navigation tab
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// About menu item
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// Logout menu item
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logout;

  /// Crop listings screen title
  ///
  /// In en, this message translates to:
  /// **'Crop Listings'**
  String get cropListings;

  /// Empty state message for crop listings
  ///
  /// In en, this message translates to:
  /// **'No crop listings yet'**
  String get noCropListings;

  /// Button to create a new crop listing
  ///
  /// In en, this message translates to:
  /// **'Create Listing'**
  String get createListing;

  /// Profile screen title
  ///
  /// In en, this message translates to:
  /// **'My Profile'**
  String get myProfile;

  /// Next button
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// Message when user is not logged in
  ///
  /// In en, this message translates to:
  /// **'Not logged in'**
  String get notLoggedIn;

  /// Notifications menu item
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// Login button
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get login;

  /// Feature coming soon message
  ///
  /// In en, this message translates to:
  /// **'Coming Soon'**
  String get comingSoon;

  /// Feature description for market connection
  ///
  /// In en, this message translates to:
  /// **'Connect with Local Markets'**
  String get connectWithMarkets;

  /// Create account button
  ///
  /// In en, this message translates to:
  /// **'Create Account'**
  String get createAccount;

  /// Current language display name
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get currentLanguage;

  /// Description for data saver mode
  ///
  /// In en, this message translates to:
  /// **'Reduce data usage'**
  String get dataSaverDescription;

  /// About dialog description
  ///
  /// In en, this message translates to:
  /// **'Offline-first agritech logistics platform'**
  String get aboutDescription;

  /// About dialog tagline
  ///
  /// In en, this message translates to:
  /// **'Connecting Ethiopian farmers, truckers, and buyers'**
  String get aboutTagline;

  /// About dialog: the attribution the GeoNames licence (CC BY 4.0) requires for the place names and positions the live trip map draws. {credit} is the fixed credit line, never translated. Amharic and Afaan Oromo need a native speaker review.
  ///
  /// In en, this message translates to:
  /// **'Map data: {credit}'**
  String aboutMapDataCredit(String credit);

  /// Active listings count label
  ///
  /// In en, this message translates to:
  /// **'active listings'**
  String get activeListings;

  /// Register button
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// Phone number input label
  ///
  /// In en, this message translates to:
  /// **'Phone Number'**
  String get phoneNumber;

  /// Password input label
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// BUG-L16: tooltip and screen reader label of the eye button on a hidden password field
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// BUG-L16: tooltip and screen reader label of the eye button on a shown password field
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// Confirm password input label
  ///
  /// In en, this message translates to:
  /// **'Confirm Password'**
  String get confirmPassword;

  /// Full name input label
  ///
  /// In en, this message translates to:
  /// **'Full Name'**
  String get fullName;

  /// Label for user-chosen marketplace nickname
  ///
  /// In en, this message translates to:
  /// **'Display Name'**
  String get displayName;

  /// Helper text for display name field
  ///
  /// In en, this message translates to:
  /// **'Your marketplace nickname (visible to others)'**
  String get displayNameHelper;

  /// Label for Fayda-verified legal name card
  ///
  /// In en, this message translates to:
  /// **'Verified Legal Name'**
  String get verifiedLegalName;

  /// Role selection label
  ///
  /// In en, this message translates to:
  /// **'Select Role'**
  String get selectRole;

  /// Label for farmer name in order card
  ///
  /// In en, this message translates to:
  /// **'Farmer'**
  String get farmer;

  /// Trucker/transport provider role
  ///
  /// In en, this message translates to:
  /// **'Trucker'**
  String get trucker;

  /// Description for edit profile menu item
  ///
  /// In en, this message translates to:
  /// **'Update your name and details'**
  String get updateDetails;

  /// Label for buyer name in order card
  ///
  /// In en, this message translates to:
  /// **'Buyer'**
  String get buyer;

  /// OTP input label
  ///
  /// In en, this message translates to:
  /// **'Enter Verification Code'**
  String get enterOtp;

  /// OTP sent confirmation message
  ///
  /// In en, this message translates to:
  /// **'Verification code sent to your phone'**
  String get otpSent;

  /// Verify OTP button
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get verifyOtp;

  /// Description for my orders menu item
  ///
  /// In en, this message translates to:
  /// **'View your order history'**
  String get viewOrderHistory;

  /// Feature description for voice support
  ///
  /// In en, this message translates to:
  /// **'Voice Support in Your Language'**
  String get voiceSupport;

  /// Resend OTP button
  ///
  /// In en, this message translates to:
  /// **'Resend Code'**
  String get resendOtp;

  /// Sign up button
  ///
  /// In en, this message translates to:
  /// **'Sign Up'**
  String get signUp;

  /// Login prompt on register screen
  ///
  /// In en, this message translates to:
  /// **'Already have an account?'**
  String get alreadyHaveAccount;

  /// Register prompt on login screen
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account?'**
  String get dontHaveAccount;

  /// Forgot password link
  ///
  /// In en, this message translates to:
  /// **'Forgot Password?'**
  String get forgotPassword;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Screen reader name of the Farmer, Trucker, Buyer switch; the switch only dresses the screen
  ///
  /// In en, this message translates to:
  /// **'Your role'**
  String get loginYourRole;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Login button while the Farmer look is picked
  ///
  /// In en, this message translates to:
  /// **'Login as Farmer'**
  String get loginAsFarmer;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Login button while the Trucker look is picked
  ///
  /// In en, this message translates to:
  /// **'Login as Trucker'**
  String get loginAsTrucker;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Login button while the Buyer look is picked
  ///
  /// In en, this message translates to:
  /// **'Login as Buyer'**
  String get loginAsBuyer;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Line above the welcome title while the Farmer look is picked
  ///
  /// In en, this message translates to:
  /// **'Sell your harvest and follow every order'**
  String get loginTaglineFarmer;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Line above the welcome title while the Trucker look is picked
  ///
  /// In en, this message translates to:
  /// **'Fill your truck and get paid on delivery'**
  String get loginTaglineTrucker;

  /// Design canvas page M, login screen. am and om machine drafted, native review owed. Line above the welcome title while the Buyer look is picked
  ///
  /// In en, this message translates to:
  /// **'Find crops and transport in one place'**
  String get loginTaglineBuyer;

  /// Design canvas page M, Telebirr payment. am and om machine drafted, native review owed. Status card while the app waits for the buyer to approve in Telebirr
  ///
  /// In en, this message translates to:
  /// **'You need to approve the payment in Telebirr. Then the money is held in escrow until you confirm delivery.'**
  String get orderCheckoutApproveNote;

  /// Design canvas page M, payment failed state. am and om machine drafted, native review owed. Pill above the title
  ///
  /// In en, this message translates to:
  /// **'Not paid'**
  String get paymentNotPaidPill;

  /// Design canvas page M, payment failed state. am and om machine drafted, native review owed. Title
  ///
  /// In en, this message translates to:
  /// **'Payment did not go through'**
  String get paymentFailedTitle;

  /// Design canvas page M, payment failed state. am and om machine drafted, native review owed. Explanation under the title
  ///
  /// In en, this message translates to:
  /// **'No money was taken from your Telebirr account, and your order is still saved.'**
  String get paymentFailedBody;

  /// Design canvas page M, payment failed state. am and om machine drafted, native review owed. Main button: start the payment again
  ///
  /// In en, this message translates to:
  /// **'Try payment again'**
  String get paymentTryAgain;

  /// Design canvas page M, payment offline state. am and om machine drafted, native review owed. Explanation under the title No internet connection
  ///
  /// In en, this message translates to:
  /// **'Payment needs a connection. Your order is saved on this phone.'**
  String get paymentOfflineBody;

  /// Design canvas page M, payment offline state. am and om machine drafted, native review owed. Second button: leave the payment and show the order
  ///
  /// In en, this message translates to:
  /// **'Back to order'**
  String get paymentBackToOrder;

  /// Get started button
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get getStarted;

  /// Online login button
  ///
  /// In en, this message translates to:
  /// **'Login Online'**
  String get loginOnline;

  /// Offline login button
  ///
  /// In en, this message translates to:
  /// **'Login Offline'**
  String get loginOffline;

  /// Offline mode indicator message
  ///
  /// In en, this message translates to:
  /// **'No network. Your work is saved on your phone.'**
  String get offlineModeIndicator;

  /// Password requirements message
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 8 characters with a lowercase letter and a number'**
  String get passwordRequirements;

  /// Error message when the phone number field is left empty
  ///
  /// In en, this message translates to:
  /// **'Phone number is required'**
  String get phoneNumberRequired;

  /// Error message for invalid phone format
  ///
  /// In en, this message translates to:
  /// **'Invalid phone number. Use +251XXXXXXXXX, 00251XXXXXXXXX, or 0XXXXXXXXX'**
  String get invalidPhoneFormat;

  /// Error message for invalid credentials
  ///
  /// In en, this message translates to:
  /// **'Invalid phone number or password'**
  String get invalidCredentials;

  /// Password reset: verification code mismatch (AUTH_022)
  ///
  /// In en, this message translates to:
  /// **'The verification code is incorrect. Please check it and try again.'**
  String get resetCodeInvalid;

  /// Password reset: verification code expired (AUTH_023)
  ///
  /// In en, this message translates to:
  /// **'The verification code has expired. Please request a new one.'**
  String get resetCodeExpired;

  /// Error message for duplicate phone number
  ///
  /// In en, this message translates to:
  /// **'This phone number is already registered'**
  String get phoneAlreadyRegistered;

  /// Error message for invalid OTP
  ///
  /// In en, this message translates to:
  /// **'Invalid verification code'**
  String get invalidOtp;

  /// Error message for expired OTP
  ///
  /// In en, this message translates to:
  /// **'Verification code expired. Request a new one'**
  String get otpExpired;

  /// Error message when rate limit exceeded during auth
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please try again later.'**
  String get authRateLimitExceeded;

  /// Error message for generic server error during auth
  ///
  /// In en, this message translates to:
  /// **'Server error. Please try again later.'**
  String get authServerError;

  /// Error message when auth service is unavailable
  ///
  /// In en, this message translates to:
  /// **'Authentication service temporarily unavailable. Please try again later.'**
  String get authServiceUnavailable;

  /// Error message when network is unavailable during auth
  ///
  /// In en, this message translates to:
  /// **'No internet connection. Please check your connection.'**
  String get authNetworkError;

  /// Error message when account is locked due to too many failed login attempts
  ///
  /// In en, this message translates to:
  /// **'Account locked due to too many failed attempts. Try again in {duration}.'**
  String authAccountLocked(String duration);

  /// Duration in seconds
  ///
  /// In en, this message translates to:
  /// **'{count} seconds'**
  String durationSeconds(int count);

  /// Duration in minutes
  ///
  /// In en, this message translates to:
  /// **'{count} minutes'**
  String durationMinutes(int count);

  /// Duration in hours
  ///
  /// In en, this message translates to:
  /// **'{count} hours'**
  String durationHours(int count);

  /// Error message when user tries to login but phone is not verified
  ///
  /// In en, this message translates to:
  /// **'Phone number not verified. Please complete OTP verification.'**
  String get phoneNotVerified;

  /// Error message when API credentials are not configured at build time
  ///
  /// In en, this message translates to:
  /// **'App setup incomplete. Please contact support.'**
  String get authApiNotConfigured;

  /// Error message when user tries offline login without prior online login
  ///
  /// In en, this message translates to:
  /// **'Please log in online first to enable offline mode.'**
  String get authOfflineNotAvailable;

  /// Error message when user account is disabled
  ///
  /// In en, this message translates to:
  /// **'Your account has been disabled. Contact support.'**
  String get authAccountDisabled;

  /// Error message when password reset is required before login
  ///
  /// In en, this message translates to:
  /// **'Password reset required. Please reset your password.'**
  String get authPasswordResetRequired;

  /// Error message when OTP verification attempts are exhausted
  ///
  /// In en, this message translates to:
  /// **'Too many failed attempts. Request a new code.'**
  String get authOtpAttemptsExceeded;

  /// Success message after registration
  ///
  /// In en, this message translates to:
  /// **'Registration successful! Please verify your phone'**
  String get registrationSuccess;

  /// Success message after login
  ///
  /// In en, this message translates to:
  /// **'Login successful!'**
  String get loginSuccess;

  /// Logout confirmation dialog message
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to logout?'**
  String get logoutConfirmation;

  /// Description for notifications menu item
  ///
  /// In en, this message translates to:
  /// **'Manage your alerts'**
  String get manageAlerts;

  /// My listings menu item
  ///
  /// In en, this message translates to:
  /// **'My Listings'**
  String get myListings;

  /// Browse listings tab label for non-farmer roles
  ///
  /// In en, this message translates to:
  /// **'Browse Listings'**
  String get browseListings;

  /// Market bottom nav tab label
  ///
  /// In en, this message translates to:
  /// **'Market'**
  String get market;

  /// Market hub segment showing all crop listings
  ///
  /// In en, this message translates to:
  /// **'Crops'**
  String get marketCrops;

  /// Market hub segment showing all trips
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get marketTransport;

  /// Orders bottom nav tab label
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get orders;

  /// My orders menu item
  ///
  /// In en, this message translates to:
  /// **'My Orders'**
  String get myOrders;

  /// Option to clear cached data on logout
  ///
  /// In en, this message translates to:
  /// **'Clear offline data?'**
  String get clearOfflineData;

  /// Description for clear offline data option
  ///
  /// In en, this message translates to:
  /// **'You can still access your account offline if you don\'t clear this data'**
  String get clearOfflineDataDescription;

  /// Example Ethiopian phone number
  ///
  /// In en, this message translates to:
  /// **'Example: 0911234567 or +251911234567'**
  String get ethiopianPhoneExample;

  /// Characters (for password requirements)
  ///
  /// In en, this message translates to:
  /// **'characters'**
  String get characters;

  /// Teff crop type
  ///
  /// In en, this message translates to:
  /// **'Teff'**
  String get cropTypeTeff;

  /// Wheat crop type
  ///
  /// In en, this message translates to:
  /// **'Wheat'**
  String get cropTypeWheat;

  /// Barley crop type
  ///
  /// In en, this message translates to:
  /// **'Barley'**
  String get cropTypeBarley;

  /// Maize/corn crop type
  ///
  /// In en, this message translates to:
  /// **'Maize'**
  String get cropTypeMaize;

  /// Chickpea crop type
  ///
  /// In en, this message translates to:
  /// **'Chickpea'**
  String get cropTypeChickpea;

  /// Lentils crop type
  ///
  /// In en, this message translates to:
  /// **'Lentils'**
  String get cropTypeLentils;

  /// Sorghum crop type
  ///
  /// In en, this message translates to:
  /// **'Sorghum'**
  String get cropTypeSorghum;

  /// Coffee crop type
  ///
  /// In en, this message translates to:
  /// **'Coffee'**
  String get cropTypeCoffee;

  /// Sesame crop type
  ///
  /// In en, this message translates to:
  /// **'Sesame'**
  String get cropTypeSesame;

  /// Crop type selection label
  ///
  /// In en, this message translates to:
  /// **'Select Crop Type'**
  String get selectCropType;

  /// Price input label in Ethiopian Birr per kg
  ///
  /// In en, this message translates to:
  /// **'Price (ETB/kg)'**
  String get priceInBirr;

  /// Location input label
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get location;

  /// Description input label
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get description;

  /// Audio note label
  ///
  /// In en, this message translates to:
  /// **'Audio Note'**
  String get audioNote;

  /// Button to record voice description
  ///
  /// In en, this message translates to:
  /// **'Record Audio Note'**
  String get recordAudioNote;

  /// Shown when saving a crop listing with no GPS fix and no place picked from the location list
  ///
  /// In en, this message translates to:
  /// **'GPS is unavailable. Pick your location from the list or turn on GPS.'**
  String get cropLocationCoordinatesRequired;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Create listing, under the location and as the snackbar on Save without a position: no GPS fix because location is switched off on the phone
  ///
  /// In en, this message translates to:
  /// **'Location is off. Turn it on and try again, or pick your wereda from the list.'**
  String get cropLocationOff;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Create listing, under the location and as the snackbar on Save without a position: the location permission was refused this time (on web also a dismissed prompt); the retry asks again
  ///
  /// In en, this message translates to:
  /// **'Location was not allowed. Try again and allow it, or pick your wereda from the list.'**
  String get cropLocationNotAllowed;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Create listing on the phone, under the location (with Open settings) and as the snackbar on Save without a position: the location permission was denied for good
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this app. Allow it in the app settings, or pick your wereda from the list.'**
  String get cropLocationBlocked;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Create listing on web, under the location and as the snackbar on Save without a position: the browser blocks location for the site (no settings button on web)
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this site. Allow it in the browser\'s site settings, or pick your wereda from the list.'**
  String get cropLocationBlockedWeb;

  /// Validation error for missing crop type
  ///
  /// In en, this message translates to:
  /// **'Please select a crop type'**
  String get cropTypeRequired;

  /// Validation error for missing quantity
  ///
  /// In en, this message translates to:
  /// **'Please enter the quantity'**
  String get quantityRequired;

  /// Validation error when price is not entered
  ///
  /// In en, this message translates to:
  /// **'Price is required'**
  String get priceRequired;

  /// Validation error for missing location
  ///
  /// In en, this message translates to:
  /// **'Please enter the location'**
  String get locationRequired;

  /// Success message after saving listing
  ///
  /// In en, this message translates to:
  /// **'Listing saved successfully'**
  String get listingSaved;

  /// Message after deleting listing
  ///
  /// In en, this message translates to:
  /// **'Listing deleted'**
  String get listingDeleted;

  /// SIM-56: title of the screen where a farmer edits their own crop listing
  ///
  /// In en, this message translates to:
  /// **'Edit listing'**
  String get editListing;

  /// SIM-56: note at the top of the edit listing screen: what can change, and what needs a new listing
  ///
  /// In en, this message translates to:
  /// **'Change how much is left, the price or the description. To change the crop, the photos or the place, delete this listing and list it again.'**
  String get editListingNote;

  /// SIM-56: title of the dialog that confirms deleting the farmer's own crop listing
  ///
  /// In en, this message translates to:
  /// **'Delete this listing?'**
  String get deleteListingTitle;

  /// SIM-56: body of the dialog that confirms deleting the farmer's own crop listing
  ///
  /// In en, this message translates to:
  /// **'Buyers will no longer see it. This cannot be undone.'**
  String get deleteListingBody;

  /// SIM-56: snackbar on the listing detail when the farmer's edit was not saved because the listing changed since the edit form opened (version conflict); the detail now shows the listing as it is
  ///
  /// In en, this message translates to:
  /// **'This listing changed since you opened it, maybe an order took some. Check it and edit again.'**
  String get editListingChanged;

  /// SIM-56: snackbar when the farmer tries to edit a listing while an earlier change of it is still waiting in the phone's sync queue (a second edit on top could undo stock an order took)
  ///
  /// In en, this message translates to:
  /// **'Your last change to this listing has not been sent yet. Edit it again once you are online and it has gone out.'**
  String get editListingWaiting;

  /// SIM-56: snackbar when the farmer's delete is stopped because the listing's orders could not be read to check none is in progress
  ///
  /// In en, this message translates to:
  /// **'Could not check this listing\'s orders. Try again when you are online.'**
  String get deleteListingOrdersUnreadable;

  /// Filter label for all crop types
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get allCrops;

  /// Unit of measurement (100kg)
  ///
  /// In en, this message translates to:
  /// **'quintals'**
  String get quintals;

  /// Ethiopian Birr per kilogram
  ///
  /// In en, this message translates to:
  /// **'ETB/kg'**
  String get etbPerKg;

  /// Button to explore app without login
  ///
  /// In en, this message translates to:
  /// **'Explore as Guest'**
  String get exploreAsGuest;

  /// Error message when user is not authenticated
  ///
  /// In en, this message translates to:
  /// **'You must be logged in to perform this action'**
  String get notAuthenticated;

  /// Error message when password and confirm password don't match
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get passwordsDoNotMatch;

  /// Hint text for OTP input field
  ///
  /// In en, this message translates to:
  /// **'Please enter 6-digit code'**
  String get enterSixDigitCode;

  /// Countdown message before resend OTP button is enabled
  ///
  /// In en, this message translates to:
  /// **'Resend code in {seconds} seconds'**
  String resendCodeCountdown(int seconds);

  /// Status label for active crop listing
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get listingStatusActive;

  /// Status label for draft crop listing
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get listingStatusDraft;

  /// Status label for sold crop listing
  ///
  /// In en, this message translates to:
  /// **'Sold'**
  String get listingStatusSold;

  /// Status label for reserved crop listing (matched with trip, pending pickup)
  ///
  /// In en, this message translates to:
  /// **'Reserved'**
  String get listingStatusReserved;

  /// Status label for expired crop listing
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get listingStatusExpired;

  /// Filter label to show all listing statuses
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get listingFilterAll;

  /// Debug button text to create test crop listings
  ///
  /// In en, this message translates to:
  /// **'Seed Test Listings'**
  String get listingSeedTestButton;

  /// Button to navigate back to welcome/landing screen
  ///
  /// In en, this message translates to:
  /// **'Back to Home'**
  String get backToHome;

  /// Title for trip listings screen
  ///
  /// In en, this message translates to:
  /// **'Trip Listings'**
  String get tripListings;

  /// Button to create a new trip
  ///
  /// In en, this message translates to:
  /// **'Create Trip'**
  String get createTrip;

  /// Button to browse available trips
  ///
  /// In en, this message translates to:
  /// **'Browse Trips'**
  String get browseTrips;

  /// Navigation item for user's own trips
  ///
  /// In en, this message translates to:
  /// **'My Trips'**
  String get myTrips;

  /// Short hint of the origin field in the trips route filter
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get listsRouteFrom;

  /// Short hint of the destination field in the trips route filter
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get listsRouteTo;

  /// Note under the trucker's own trips (sibling of the My Crops board note)
  ///
  /// In en, this message translates to:
  /// **'Only you see your trips here. Buyers find them in the Market.'**
  String get listsMyTripsPrivacyNote;

  /// Footer under the buyer's trip list
  ///
  /// In en, this message translates to:
  /// **'Every open trip from every trucker.'**
  String get listsAllTripsNote;

  /// Dismiss button of the cancel-trip confirmation in the trips list
  ///
  /// In en, this message translates to:
  /// **'Keep trip'**
  String get listsKeepTrip;

  /// Title for trip details screen
  ///
  /// In en, this message translates to:
  /// **'Trip Details'**
  String get tripDetails;

  /// Label for origin woreda selection
  ///
  /// In en, this message translates to:
  /// **'From (Origin)'**
  String get fromWoreda;

  /// Label for destination woreda selection
  ///
  /// In en, this message translates to:
  /// **'To (Destination)'**
  String get toWoreda;

  /// Label for departure date picker
  ///
  /// In en, this message translates to:
  /// **'Departure Date'**
  String get departureDate;

  /// Trip status label when trip is open for booking
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get tripStatusOpen;

  /// Trip status label when trip is matched with a farmer
  ///
  /// In en, this message translates to:
  /// **'Matched'**
  String get tripStatusMatched;

  /// Trip status label when shipment is in transit
  ///
  /// In en, this message translates to:
  /// **'In Transit'**
  String get tripStatusInTransit;

  /// Trip status label when shipment has been delivered
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get tripStatusDelivered;

  /// Trip status label when trip has been cancelled
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get tripStatusCancelled;

  /// Empty state message when no trips match the filter
  ///
  /// In en, this message translates to:
  /// **'No trips found'**
  String get noTripsFound;

  /// Success message after creating a trip
  ///
  /// In en, this message translates to:
  /// **'Trip created successfully!'**
  String get tripCreatedSuccess;

  /// Success message after cancelling a trip
  ///
  /// In en, this message translates to:
  /// **'Trip cancelled'**
  String get tripCancelledSuccess;

  /// Label for route filter control
  ///
  /// In en, this message translates to:
  /// **'Filter by route'**
  String get filterByRoute;

  /// Label showing remaining truck capacity
  ///
  /// In en, this message translates to:
  /// **'Available capacity'**
  String get availableCapacity;

  /// Placeholder text for departure date picker
  ///
  /// In en, this message translates to:
  /// **'Select departure date'**
  String get selectDepartureDate;

  /// Label for trucker contact information
  ///
  /// In en, this message translates to:
  /// **'Trucker Contact'**
  String get truckerContact;

  /// Validation error when origin woreda is not selected
  ///
  /// In en, this message translates to:
  /// **'Origin woreda is required'**
  String get fromWoredaRequired;

  /// Validation error when destination woreda is not selected
  ///
  /// In en, this message translates to:
  /// **'Destination woreda is required'**
  String get toWoredaRequired;

  /// Validation error when departure date is not selected
  ///
  /// In en, this message translates to:
  /// **'Departure date is required'**
  String get departureDateRequired;

  /// Validation error when capacity is not entered
  ///
  /// In en, this message translates to:
  /// **'Capacity is required'**
  String get capacityRequired;

  /// Validation error for out-of-range price value
  ///
  /// In en, this message translates to:
  /// **'Price must be between 0.01 and 10000 ETB'**
  String get invalidPrice;

  /// Validation error when origin and destination woredas are identical
  ///
  /// In en, this message translates to:
  /// **'Origin and destination cannot be the same'**
  String get sameOriginDestination;

  /// Quick action card title for finding transport/trucking services
  ///
  /// In en, this message translates to:
  /// **'Find Transport'**
  String get findTransport;

  /// Description for my listings menu item on profile screen
  ///
  /// In en, this message translates to:
  /// **'View your crop listings'**
  String get viewCropListings;

  /// Button label to cancel a trip
  ///
  /// In en, this message translates to:
  /// **'Cancel Trip'**
  String get cancelTrip;

  /// Confirmation dialog message for cancelling a trip
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel this trip? This action cannot be undone.'**
  String get cancelTripConfirmation;

  /// Label for trucker name field
  ///
  /// In en, this message translates to:
  /// **'Trucker Name'**
  String get truckerName;

  /// Label for trucker phone number field
  ///
  /// In en, this message translates to:
  /// **'Trucker Phone'**
  String get truckerPhone;

  /// Label for trip route display
  ///
  /// In en, this message translates to:
  /// **'Route'**
  String get route;

  /// Description for my trips menu item on profile screen
  ///
  /// In en, this message translates to:
  /// **'View your trip listings'**
  String get viewTripListings;

  /// Trips navigation tab label
  ///
  /// In en, this message translates to:
  /// **'Trips'**
  String get trips;

  /// Validation error when trucker name is not entered
  ///
  /// In en, this message translates to:
  /// **'Trucker name is required'**
  String get truckerNameRequired;

  /// Label for vehicle license plate number field
  ///
  /// In en, this message translates to:
  /// **'Vehicle Plate'**
  String get vehiclePlate;

  /// Label for vehicle description field
  ///
  /// In en, this message translates to:
  /// **'Vehicle Description'**
  String get vehicleDescription;

  /// Deliveries navigation tab label
  ///
  /// In en, this message translates to:
  /// **'Deliveries'**
  String get deliveries;

  /// Title for the delivery list screen
  ///
  /// In en, this message translates to:
  /// **'My Deliveries'**
  String get deliveryMyDeliveries;

  /// Title for the delivery detail screen
  ///
  /// In en, this message translates to:
  /// **'Delivery Details'**
  String get deliveryDetails;

  /// Fieldway design alignment (specs/design-canvas). Delivery detail: title of the card with the delivery's four steps as bars
  ///
  /// In en, this message translates to:
  /// **'Delivery Timeline'**
  String get restDeliveryTimeline;

  /// Title for the QR scan screen
  ///
  /// In en, this message translates to:
  /// **'Scan QR Code'**
  String get deliveryScanQrCode;

  /// Title for the QR code display screen
  ///
  /// In en, this message translates to:
  /// **'QR Code'**
  String get deliveryShowQrCode;

  /// Title for the dispute screen
  ///
  /// In en, this message translates to:
  /// **'Raise Dispute'**
  String get deliveryRaiseDispute;

  /// Delivery status label for pending state
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get deliveryStatusPending;

  /// Delivery status label for picked up state
  ///
  /// In en, this message translates to:
  /// **'Picked Up'**
  String get deliveryStatusPickedUp;

  /// Delivery status label for in transit state
  ///
  /// In en, this message translates to:
  /// **'In Transit'**
  String get deliveryStatusInTransit;

  /// Delivery status label for delivered state
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get deliveryStatusDelivered;

  /// Delivery status label for disputed state
  ///
  /// In en, this message translates to:
  /// **'Disputed'**
  String get deliveryStatusDisputed;

  /// Delivery status label for cancelled state
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get deliveryStatusCancelled;

  /// Button to confirm delivery pickup
  ///
  /// In en, this message translates to:
  /// **'Confirm Pickup'**
  String get deliveryConfirmPickup;

  /// Button to confirm delivery completion
  ///
  /// In en, this message translates to:
  /// **'Confirm Delivery'**
  String get deliveryConfirmDelivery;

  /// Buyer button to scan the farmer's QR at the farm to confirm a self-pickup collection
  ///
  /// In en, this message translates to:
  /// **'Scan farmer\'s QR to collect'**
  String get deliverySelfPickupConfirm;

  /// Hint shown when the self-pickup scan is disabled because escrow is not yet funded
  ///
  /// In en, this message translates to:
  /// **'Pay into escrow first, then scan at the farm to collect.'**
  String get deliverySelfPickupPayFirst;

  /// Order detail button that opens the delivery already created for this order
  ///
  /// In en, this message translates to:
  /// **'Open delivery'**
  String get orderOpenDelivery;

  /// Buyer button to arrange self-pickup (no trucker) for an order
  ///
  /// In en, this message translates to:
  /// **'Collect it myself'**
  String get orderCollectMyself;

  /// Button to scan QR code
  ///
  /// In en, this message translates to:
  /// **'Scan QR'**
  String get deliveryScanQr;

  /// Button to display QR code
  ///
  /// In en, this message translates to:
  /// **'Show QR Code'**
  String get deliveryShowQr;

  /// Button to submit a dispute
  ///
  /// In en, this message translates to:
  /// **'Submit Dispute'**
  String get deliveryRaiseDisputeAction;

  /// Button to cancel a delivery
  ///
  /// In en, this message translates to:
  /// **'Cancel Delivery'**
  String get deliveryCancel;

  /// Button to capture photo evidence
  ///
  /// In en, this message translates to:
  /// **'Take Photo'**
  String get deliveryTakePhoto;

  /// Label for time data row in pickup/delivery sections
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get deliveryTimeLabel;

  /// Button to regenerate QR code
  ///
  /// In en, this message translates to:
  /// **'Regenerate QR'**
  String get deliveryRegenerateQr;

  /// Participant label for farmer in delivery
  ///
  /// In en, this message translates to:
  /// **'Farmer'**
  String get deliveryFarmer;

  /// Participant label for trucker in delivery
  ///
  /// In en, this message translates to:
  /// **'Trucker'**
  String get deliveryTrucker;

  /// Participant label for buyer in delivery
  ///
  /// In en, this message translates to:
  /// **'Buyer'**
  String get deliveryBuyer;

  /// GPS accuracy display with distance in meters
  ///
  /// In en, this message translates to:
  /// **'Accuracy: {meters}m'**
  String deliveryGpsAccuracy(String meters);

  /// GPS location successfully captured
  ///
  /// In en, this message translates to:
  /// **'GPS Captured'**
  String get deliveryGpsCaptured;

  /// GPS location not available
  ///
  /// In en, this message translates to:
  /// **'GPS unavailable'**
  String get deliveryGpsUnavailable;

  /// GPS location is within expected range
  ///
  /// In en, this message translates to:
  /// **'Within range'**
  String get deliveryGpsWithinRange;

  /// GPS location is outside expected range
  ///
  /// In en, this message translates to:
  /// **'Out of range'**
  String get deliveryGpsOutOfRange;

  /// GPS capture in progress
  ///
  /// In en, this message translates to:
  /// **'Capturing GPS...'**
  String get deliveryGpsCapturing;

  /// Label for GPS location data row
  ///
  /// In en, this message translates to:
  /// **'GPS'**
  String get deliveryGpsLabel;

  /// Placeholder when GPS location was not captured
  ///
  /// In en, this message translates to:
  /// **'Not captured'**
  String get deliveryGpsNotCaptured;

  /// FUP-138. am and om machine drafted, native review owed. QR scan, self-pickup: the location permission was refused this time; Try location again asks again. FUP-447: also on the QR scan of every other leg
  ///
  /// In en, this message translates to:
  /// **'Location was not allowed. Tap Try location again and allow it.'**
  String get deliveryGpsPermissionDenied;

  /// Instruction on the farmer's QR screen for a self-pickup delivery (the buyer scans it)
  ///
  /// In en, this message translates to:
  /// **'Show this QR code to the buyer when they collect'**
  String get deliveryQrShowInstructionBuyer;

  /// Instruction to show QR code to trucker
  ///
  /// In en, this message translates to:
  /// **'Show this QR code to the trucker'**
  String get deliveryQrShowInstruction;

  /// Note that QR code works without internet
  ///
  /// In en, this message translates to:
  /// **'This QR code works offline. No internet needed.'**
  String get deliveryQrOfflineNote;

  /// QR verification succeeded
  ///
  /// In en, this message translates to:
  /// **'Verification Passed'**
  String get deliveryQrVerified;

  /// QR verification failed
  ///
  /// In en, this message translates to:
  /// **'Verification Failed'**
  String get deliveryQrFailed;

  /// Instruction to point camera at QR code
  ///
  /// In en, this message translates to:
  /// **'Point camera at the QR code'**
  String get deliveryQrPointCamera;

  /// Label for dispute reason input
  ///
  /// In en, this message translates to:
  /// **'Reason for Dispute'**
  String get deliveryDisputeReason;

  /// Label for remaining dispute time
  ///
  /// In en, this message translates to:
  /// **'Time remaining'**
  String get deliveryDisputeTimeRemaining;

  /// Message when dispute window has passed
  ///
  /// In en, this message translates to:
  /// **'Dispute window expired'**
  String get deliveryDisputeExpired;

  /// Warning about dispute review process
  ///
  /// In en, this message translates to:
  /// **'Disputes are reviewed by WeredaConnect. Provide clear details.'**
  String get deliveryDisputeWarning;

  /// Button to submit dispute
  ///
  /// In en, this message translates to:
  /// **'Submit Dispute'**
  String get deliveryDisputeSubmit;

  /// Filter label to show all deliveries
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get deliveryFilterAll;

  /// Filter label for pending deliveries
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get deliveryFilterPending;

  /// Filter label for picked up deliveries
  ///
  /// In en, this message translates to:
  /// **'Picked Up'**
  String get deliveryFilterPickedUp;

  /// Filter label for in transit deliveries
  ///
  /// In en, this message translates to:
  /// **'In Transit'**
  String get deliveryFilterInTransit;

  /// Filter label for delivered deliveries
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get deliveryFilterDelivered;

  /// Label for role-based delivery filter
  ///
  /// In en, this message translates to:
  /// **'Filter by Role'**
  String get deliveryFilterRole;

  /// Empty state message when no deliveries exist
  ///
  /// In en, this message translates to:
  /// **'No deliveries yet'**
  String get deliveryNoDeliveries;

  /// Hint text for empty delivery list
  ///
  /// In en, this message translates to:
  /// **'Your deliveries will appear here'**
  String get deliveryNoDeliveriesHint;

  /// Note that feature works without internet
  ///
  /// In en, this message translates to:
  /// **'Works offline'**
  String get deliveryOfflineNote;

  /// Label for delivery creation date
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get deliveryCreatedAt;

  /// Title for cancel delivery confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Cancel Delivery?'**
  String get deliveryCancelConfirmTitle;

  /// Message for cancel delivery confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel this delivery?'**
  String get deliveryCancelConfirmMessage;

  /// Title for submit dispute confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Submit Dispute?'**
  String get deliveryDisputeConfirmTitle;

  /// Message for submit dispute confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to raise a dispute?'**
  String get deliveryDisputeConfirmMessage;

  /// Label for pickup photo evidence
  ///
  /// In en, this message translates to:
  /// **'Pickup Photo'**
  String get deliveryPhotoPickup;

  /// Label for delivery photo evidence
  ///
  /// In en, this message translates to:
  /// **'Delivery Photo'**
  String get deliveryPhotoDropoff;

  /// Button to add photo evidence
  ///
  /// In en, this message translates to:
  /// **'Add Photo'**
  String get deliveryAddPhoto;

  /// Fieldway design alignment (specs/design-canvas). Delivery detail: the read-only photo tile of a leg that has no photo
  ///
  /// In en, this message translates to:
  /// **'No photo'**
  String get restNoPhoto;

  /// FRD-12. Delivery detail: the photo tile of a handoff photo held on the server while the phone is offline or the photo could not be loaded (short, fits a 120 px tile)
  ///
  /// In en, this message translates to:
  /// **'Shows when online'**
  String get deliveryPhotoOnlineOnly;

  /// FRD-12. Handoff scan screen: snackbar when the photo could not be taken, compressed under 200 KB or (web) uploaded; the handoff itself can still be confirmed
  ///
  /// In en, this message translates to:
  /// **'The photo could not be saved. Try again.'**
  String get deliveryPhotoFailed;

  /// Button to mark delivery as in transit
  ///
  /// In en, this message translates to:
  /// **'Mark In Transit'**
  String get deliveryMarkInTransit;

  /// Confirmation message for marking delivery in transit
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to mark this delivery as in transit?'**
  String get deliveryInTransitConfirmMessage;

  /// Validation message for empty dispute reason
  ///
  /// In en, this message translates to:
  /// **'Please enter a reason'**
  String get deliveryReasonRequired;

  /// Validation message for too long dispute reason
  ///
  /// In en, this message translates to:
  /// **'Reason must be 500 characters or less'**
  String get deliveryReasonTooLong;

  /// Button to retry after failure
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get deliveryTryAgain;

  /// Delivery identifier with short ID prefix
  ///
  /// In en, this message translates to:
  /// **'Delivery #{id}'**
  String deliveryIdLabel(String id);

  /// Section header for pickup details
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get deliveryPickupSection;

  /// Section header for delivery details
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get deliveryDeliverySection;

  /// Placeholder when delivery has not been picked up yet
  ///
  /// In en, this message translates to:
  /// **'Not yet picked up'**
  String get deliveryNotYetPickedUp;

  /// Placeholder when delivery has not been delivered yet
  ///
  /// In en, this message translates to:
  /// **'Not yet delivered'**
  String get deliveryNotYetDelivered;

  /// Tooltip for camera flash toggle button
  ///
  /// In en, this message translates to:
  /// **'Toggle flash'**
  String get deliveryToggleFlash;

  /// Label showing delivery confirmation date
  ///
  /// In en, this message translates to:
  /// **'Confirmed: {date}'**
  String deliveryConfirmedAtLabel(String date);

  /// Debug button text to create a test delivery
  ///
  /// In en, this message translates to:
  /// **'Seed Test Delivery'**
  String get deliverySeedTestButton;

  /// Navigation label for escrow payments section
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get escrowPayments;

  /// Screen title for initiating escrow payment
  ///
  /// In en, this message translates to:
  /// **'Pay for Delivery'**
  String get escrowPayForDelivery;

  /// Screen title for viewing single escrow status
  ///
  /// In en, this message translates to:
  /// **'Payment Status'**
  String get escrowPaymentStatus;

  /// Screen title for payment history list
  ///
  /// In en, this message translates to:
  /// **'My Payments'**
  String get escrowPaymentHistory;

  /// Screen title for raising an escrow dispute
  ///
  /// In en, this message translates to:
  /// **'Raise Dispute'**
  String get escrowRaiseDispute;

  /// Status label when escrow payment is initiated but not yet held
  ///
  /// In en, this message translates to:
  /// **'Payment Pending'**
  String get escrowStatusInitiated;

  /// Status label when funds are held in escrow
  ///
  /// In en, this message translates to:
  /// **'Funds Held Safely'**
  String get escrowStatusEscrowed;

  /// Status label when funds have been released to farmer
  ///
  /// In en, this message translates to:
  /// **'Funds Released'**
  String get escrowStatusReleased;

  /// Status label when escrow transaction is fully settled
  ///
  /// In en, this message translates to:
  /// **'Payment Complete'**
  String get escrowStatusCompleted;

  /// Status label when escrow payment was cancelled
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get escrowStatusCancelled;

  /// Status label when escrow payment is under dispute
  ///
  /// In en, this message translates to:
  /// **'Under Dispute'**
  String get escrowStatusDisputed;

  /// Status label when escrow payment has been refunded
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get escrowStatusRefunded;

  /// Status label when the platform froze the payment for a review (escrow status held); shown to the buyer, farmer and trucker on payment and order screens. Neutral wording: never mention fraud
  ///
  /// In en, this message translates to:
  /// **'Under Review'**
  String get escrowStatusHeld;

  /// Status label for a payment status this app version does not know yet
  ///
  /// In en, this message translates to:
  /// **'Status Unknown'**
  String get escrowStatusUnknown;

  /// Trust-building message explaining escrow protection
  ///
  /// In en, this message translates to:
  /// **'Your payment is held safely until delivery is confirmed.'**
  String get escrowProtectionInfo;

  /// Label for total payment amount
  ///
  /// In en, this message translates to:
  /// **'Total Amount'**
  String get escrowTotalAmount;

  /// Label for platform commission with percentage rate
  ///
  /// In en, this message translates to:
  /// **'Commission ({rate}%)'**
  String escrowCommission(String rate);

  /// Label for the platform commission on an escrow, without a rate (SIM-30: the rate applies to the crop cost, not the amount)
  ///
  /// In en, this message translates to:
  /// **'Platform Commission'**
  String get escrowPlatformCommission;

  /// Label for net amount farmer will receive after commission
  ///
  /// In en, this message translates to:
  /// **'Farmer Receives'**
  String get escrowFarmerReceives;

  /// Label for the transport leg the trucker receives from the escrow
  ///
  /// In en, this message translates to:
  /// **'Trucker Receives'**
  String get escrowTruckerReceives;

  /// Button label to confirm and initiate escrow payment
  ///
  /// In en, this message translates to:
  /// **'Confirm Payment'**
  String get escrowConfirmPayment;

  /// Confirmation dialog message before payment
  ///
  /// In en, this message translates to:
  /// **'Pay ETB {amount} to {farmerName}?'**
  String escrowConfirmPaymentDialog(String amount, String farmerName);

  /// Warning shown when payment amount exceeds Fayda ID threshold
  ///
  /// In en, this message translates to:
  /// **'Fayda ID verification required for amounts above ETB 10,000.'**
  String get escrowFaydaWarning;

  /// Info text explaining escrow fund holding period
  ///
  /// In en, this message translates to:
  /// **'Funds held for 7 days maximum. Refunded if not delivered.'**
  String get escrowFundsHeldInfo;

  /// Message shown when payment intent is queued offline
  ///
  /// In en, this message translates to:
  /// **'Payment queued. Will process when you have internet.'**
  String get escrowPaymentQueued;

  /// Success message after payment is initiated
  ///
  /// In en, this message translates to:
  /// **'Payment initiated successfully.'**
  String get escrowPaymentSuccess;

  /// Shown when the Telebirr payment page is being opened
  ///
  /// In en, this message translates to:
  /// **'Opening Telebirr…'**
  String get escrowPaymentOpening;

  /// Shown when the Telebirr H5 checkout URL could not be launched
  ///
  /// In en, this message translates to:
  /// **'Could not open the payment page. Make sure Telebirr or a browser is installed.'**
  String get escrowPaymentOpenFailed;

  /// Shown when an awaited Telebirr payment is confirmed (escrowed)
  ///
  /// In en, this message translates to:
  /// **'Payment confirmed. Funds are held safely.'**
  String get escrowPaymentConfirmed;

  /// Banner shown while polling for async Telebirr payment confirmation
  ///
  /// In en, this message translates to:
  /// **'Waiting for your Telebirr payment to be confirmed…'**
  String get escrowAwaitingPayment;

  /// Button to re-open the Telebirr checkout while awaiting payment
  ///
  /// In en, this message translates to:
  /// **'Open Telebirr payment'**
  String get escrowOpenPaymentAgain;

  /// Label for delivery reference on escrow status screen
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get escrowDeliveryLabel;

  /// Label for farmer name on escrow status screen
  ///
  /// In en, this message translates to:
  /// **'Farmer'**
  String get escrowFarmerLabel;

  /// Label for buyer name on escrow status screen
  ///
  /// In en, this message translates to:
  /// **'Buyer'**
  String get escrowBuyerLabel;

  /// Label for escrow creation date
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get escrowCreatedLabel;

  /// Label for escrow expiration date
  ///
  /// In en, this message translates to:
  /// **'Expires'**
  String get escrowExpiresLabel;

  /// Label for Telebirr transaction reference number
  ///
  /// In en, this message translates to:
  /// **'Telebirr Ref'**
  String get escrowTelebirrRefLabel;

  /// Warning shown when cached escrow data may be stale
  ///
  /// In en, this message translates to:
  /// **'Status may be outdated. Pull to refresh.'**
  String get escrowMayBeOutdated;

  /// Label showing when escrow data was last refreshed
  ///
  /// In en, this message translates to:
  /// **'Last updated {time}'**
  String escrowLastUpdated(String time);

  /// Filter chip label to show all escrow payments
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get escrowFilterAll;

  /// Filter chip to show payments where user is buyer
  ///
  /// In en, this message translates to:
  /// **'As Buyer'**
  String get escrowFilterBuyer;

  /// Filter chip to show payments where user is farmer
  ///
  /// In en, this message translates to:
  /// **'As Farmer'**
  String get escrowFilterFarmer;

  /// Section header for pending payment intents with count
  ///
  /// In en, this message translates to:
  /// **'Pending ({count})'**
  String escrowPendingSection(int count);

  /// Section header for the buyer's queued payments that failed, listed for 24 hours (FUP-182), with count
  ///
  /// In en, this message translates to:
  /// **'Failed ({count})'**
  String escrowFailedSection(int count);

  /// Section header for confirmed payment history
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get escrowHistorySection;

  /// Empty state message when user has no payment history
  ///
  /// In en, this message translates to:
  /// **'No payments yet.'**
  String get escrowNoPayments;

  /// Empty state when no payments match the active filter
  ///
  /// In en, this message translates to:
  /// **'No matching payments.'**
  String get escrowNoMatchingPayments;

  /// Button to cancel a queued payment intent
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get escrowCancelIntent;

  /// Confirmation dialog for cancelling a queued payment intent
  ///
  /// In en, this message translates to:
  /// **'Cancel this queued payment?'**
  String get escrowCancelIntentDialog;

  /// Success message after cancelling a queued payment intent
  ///
  /// In en, this message translates to:
  /// **'Queued payment cancelled.'**
  String get escrowIntentCancelled;

  /// Countdown showing remaining time to raise a dispute
  ///
  /// In en, this message translates to:
  /// **'Time remaining: {hours}h {minutes}m'**
  String escrowDisputeTimeRemaining(int hours, int minutes);

  /// Message when the 48-hour dispute window has passed
  ///
  /// In en, this message translates to:
  /// **'Dispute window expired.'**
  String get escrowDisputeWindowExpired;

  /// Label for dispute reason selection
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get escrowDisputeReasonLabel;

  /// Label for optional dispute description text field
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get escrowDisputeDescriptionLabel;

  /// Hint text for dispute description input field
  ///
  /// In en, this message translates to:
  /// **'Describe the issue...'**
  String get escrowDisputeDescriptionHint;

  /// Button to submit a dispute on an escrow payment
  ///
  /// In en, this message translates to:
  /// **'Submit Dispute'**
  String get escrowDisputeSubmit;

  /// Confirmation dialog before submitting a dispute
  ///
  /// In en, this message translates to:
  /// **'This will freeze funds pending review. Continue?'**
  String get escrowDisputeConfirmDialog;

  /// Success message after dispute is submitted
  ///
  /// In en, this message translates to:
  /// **'Dispute registered. Platform will review within 48 hours.'**
  String get escrowDisputeSuccess;

  /// Info text about dispute review process
  ///
  /// In en, this message translates to:
  /// **'Disputes are reviewed by the platform within 48 hours.'**
  String get escrowDisputeReviewInfo;

  /// Error message when user tries to raise dispute while offline
  ///
  /// In en, this message translates to:
  /// **'Internet connection required to raise disputes.'**
  String get escrowDisputeRequiresInternet;

  /// Dispute reason: goods were damaged
  ///
  /// In en, this message translates to:
  /// **'Damaged goods'**
  String get escrowReasonDamagedGoods;

  /// Dispute reason: received wrong quantity
  ///
  /// In en, this message translates to:
  /// **'Wrong quantity'**
  String get escrowReasonWrongQuantity;

  /// Dispute reason: received wrong crop type
  ///
  /// In en, this message translates to:
  /// **'Wrong crop type'**
  String get escrowReasonWrongCrop;

  /// Dispute reason: goods were not delivered
  ///
  /// In en, this message translates to:
  /// **'Not delivered'**
  String get escrowReasonNotDelivered;

  /// Dispute reason: quality does not match listing
  ///
  /// In en, this message translates to:
  /// **'Quality mismatch'**
  String get escrowReasonQualityMismatch;

  /// Dispute reason: other reason not listed
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get escrowReasonOther;

  /// Error when payment amount is outside allowed range
  ///
  /// In en, this message translates to:
  /// **'Amount must be between ETB 100 and ETB 500,000.'**
  String get escrowErrorInvalidAmount;

  /// Error when Fayda ID is required but not verified
  ///
  /// In en, this message translates to:
  /// **'Fayda ID verification required for amounts above ETB 10,000.'**
  String get escrowErrorFaydaRequired;

  /// Error when escrow payment already exists for delivery
  ///
  /// In en, this message translates to:
  /// **'Payment already exists for this delivery.'**
  String get escrowErrorAlreadyExists;

  /// Error when the buyer tries to pay again for an order whose money is already held in escrow (ESCROW_024)
  ///
  /// In en, this message translates to:
  /// **'Payment for this order is already held in escrow.'**
  String get escrowErrorOrderAlreadyFunded;

  /// Error when Telebirr gateway returns an error
  ///
  /// In en, this message translates to:
  /// **'Telebirr service error. Please try again.'**
  String get escrowErrorGateway;

  /// Error when Telebirr service is down
  ///
  /// In en, this message translates to:
  /// **'Telebirr is currently unavailable. Please try later.'**
  String get escrowErrorServiceUnavailable;

  /// Generic fallback error message for escrow operations
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get escrowErrorGeneric;

  /// Error when authentication is required for escrow operation
  ///
  /// In en, this message translates to:
  /// **'Please log in to continue.'**
  String get escrowErrorAuthRequired;

  /// Error when a duplicate/conflicting escrow request is detected
  ///
  /// In en, this message translates to:
  /// **'This request is already being processed.'**
  String get escrowErrorConflict;

  /// Error when escrow rate limit is exceeded
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Please wait and try again.'**
  String get escrowErrorRateLimit;

  /// Error when escrow action requires internet but device is offline
  ///
  /// In en, this message translates to:
  /// **'Internet connection required for this action.'**
  String get escrowErrorOffline;

  /// Error when delivery ID is missing or invalid for escrow
  ///
  /// In en, this message translates to:
  /// **'Invalid delivery reference.'**
  String get escrowErrorInvalidDelivery;

  /// Error when user is not authorized for escrow action
  ///
  /// In en, this message translates to:
  /// **'You are not authorized for this action.'**
  String get escrowErrorUnauthorized;

  /// Error when the referenced delivery does not exist
  ///
  /// In en, this message translates to:
  /// **'Delivery not found.'**
  String get escrowErrorDeliveryNotFound;

  /// Error when delivery status does not allow escrow initiation
  ///
  /// In en, this message translates to:
  /// **'Delivery is not in a valid state for payment.'**
  String get escrowErrorInvalidDeliveryState;

  /// Error when dispute reason is invalid
  ///
  /// In en, this message translates to:
  /// **'Please select a valid dispute reason.'**
  String get escrowErrorInvalidDisputeReason;

  /// Error when dispute is raised after 48-hour window
  ///
  /// In en, this message translates to:
  /// **'The dispute window has expired (48 hours after delivery).'**
  String get escrowErrorDisputeWindowExpired;

  /// Error when a duplicate dispute is attempted
  ///
  /// In en, this message translates to:
  /// **'A dispute has already been raised for this payment.'**
  String get escrowErrorDisputeAlreadyExists;

  /// Error when a dispute is raised on a payment an admin is already paying out by hand (ESCROW_038)
  ///
  /// In en, this message translates to:
  /// **'This payment is already being paid out by an admin, so it can no longer be disputed. Contact support.'**
  String get escrowErrorPayoutInProgress;

  /// Error when the legacy delivery escrow payment is refused on live Telebirr; the order is paid through its checkout (ESCROW_039)
  ///
  /// In en, this message translates to:
  /// **'Online payment for a delivery is not available here. Pay this order from its order page instead.'**
  String get escrowErrorDeliveryPaymentUnavailable;

  /// Error when a dispute is raised before the goods are picked up (ESCROW_041)
  ///
  /// In en, this message translates to:
  /// **'A dispute can be opened only after the goods are picked up. Before pickup, cancel the order instead, or contact support.'**
  String get escrowErrorDisputeBeforePickup;

  /// A dispute was refused because the refund to the buyer is already scheduled for this payment (409 ESCROW_INVALID_TRANSITION with that reason, FUP-77)
  ///
  /// In en, this message translates to:
  /// **'A refund to the buyer is already scheduled for this payment, so it can no longer be disputed. Contact support if you disagree.'**
  String get escrowErrorDisputeRefundScheduled;

  /// A buyer's dispute with the reason not delivered was refused because the goods are picked up and still on the road and the delivery deadline has not passed (422 ESCROW_INVALID_TRANSITION with that reason, persona simulation BUG-8)
  ///
  /// In en, this message translates to:
  /// **'The goods are still on the way. You can report them as not delivered once the delivery deadline has passed. For another problem, choose another reason.'**
  String get escrowErrorDisputeGoodsOnTheWay;

  /// The same refusal as escrowErrorDisputeGoodsOnTheWay, with the time (Ethiopia time) from which the buyer can report the goods as not delivered
  ///
  /// In en, this message translates to:
  /// **'The goods are still on the way. You can report them as not delivered after {time}. For another problem, choose another reason.'**
  String escrowErrorDisputeGoodsOnTheWayAfter(String time);

  /// Error when escrow state transition is invalid
  ///
  /// In en, this message translates to:
  /// **'This action is not allowed in the current payment state.'**
  String get escrowErrorInvalidTransition;

  /// Formatted ETB currency amount
  ///
  /// In en, this message translates to:
  /// **'ETB {amount}'**
  String escrowEtbAmount(String amount);

  /// Fieldway design alignment (specs/design-canvas). Profile: section label over Fayda, app lock and documents, shown in capitals
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get profileSectionAccount;

  /// Fieldway design alignment (specs/design-canvas). Profile: section label over the wallet and escrow history rows, shown in capitals
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get profileSectionMoney;

  /// Fieldway design alignment (specs/design-canvas). Profile: section label over settings and help, shown in capitals
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get profileSectionApp;

  /// Fieldway design alignment (specs/design-canvas). Settings: section label over the language and clock rows, shown in capitals
  ///
  /// In en, this message translates to:
  /// **'Language and time'**
  String get profileSettingsLanguageTime;

  /// Fieldway design alignment (specs/design-canvas). Settings: section label over location sharing, data usage and data saver, shown in capitals
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get profileSettingsData;

  /// Message shown when user is not authenticated — prompt to restart
  ///
  /// In en, this message translates to:
  /// **'Please restart the app'**
  String get profileRestartApp;

  /// Error message when profile data cannot be loaded from the database
  ///
  /// In en, this message translates to:
  /// **'Could not load user profile'**
  String get profileLoadError;

  /// Section heading for escrow event timeline on status screen
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get escrowTimeline;

  /// Section heading for dispute info card on escrow status screen
  ///
  /// In en, this message translates to:
  /// **'Dispute Details'**
  String get escrowDisputeDetailsTitle;

  /// Label shown while recording audio
  ///
  /// In en, this message translates to:
  /// **'Recording...'**
  String get recording;

  /// Button to stop audio recording
  ///
  /// In en, this message translates to:
  /// **'Stop Recording'**
  String get stopRecording;

  /// Button to play audio
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get playAudio;

  /// Button to pause audio playback
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pauseAudio;

  /// Button to delete a voice note recording
  ///
  /// In en, this message translates to:
  /// **'Delete Recording'**
  String get deleteRecording;

  /// Confirmation dialog for deleting a voice note
  ///
  /// In en, this message translates to:
  /// **'Delete this voice note?'**
  String get deleteRecordingConfirm;

  /// Error when microphone permission is denied
  ///
  /// In en, this message translates to:
  /// **'Microphone permission is required to record audio'**
  String get microphonePermissionRequired;

  /// Success message after recording completes
  ///
  /// In en, this message translates to:
  /// **'Voice note recorded'**
  String get audioRecorded;

  /// Warning when recording reaches max duration
  ///
  /// In en, this message translates to:
  /// **'Maximum recording length is 30 seconds'**
  String get audioTooLong;

  /// Hint text shown below the record button indicating the recording time limit
  ///
  /// In en, this message translates to:
  /// **'Maximum 30 seconds'**
  String get audioRecordingLimit;

  /// Button label to re-record a voice note
  ///
  /// In en, this message translates to:
  /// **'Re-record'**
  String get reRecord;

  /// Error message when recording fails
  ///
  /// In en, this message translates to:
  /// **'Recording failed. Please try again.'**
  String get audioRecordingFailed;

  /// Abbreviated seconds display for duration
  ///
  /// In en, this message translates to:
  /// **'{count}s'**
  String secondsAbbreviation(int count);

  /// Label for bytes downloaded counter
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get dataUsageDownloaded;

  /// Label for bytes uploaded counter
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get dataUsageUploaded;

  /// Label for combined total bytes
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get dataUsageTotal;

  /// Button to reset data usage statistics
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get dataUsageReset;

  /// Confirmation dialog message before resetting stats
  ///
  /// In en, this message translates to:
  /// **'Clear all data usage statistics?'**
  String get dataUsageResetConfirm;

  /// Label prefix shown before the tracking start date
  ///
  /// In en, this message translates to:
  /// **'Tracking since'**
  String get dataUsageTrackingSince;

  /// Explains that data usage counts only this account's API traffic on this device
  ///
  /// In en, this message translates to:
  /// **'Counts this account\'s requests to WeredaConnect servers from this device. Your phone\'s total data use (app updates, images, other apps) may be higher. Sign-in traffic is not included.'**
  String get dataUsageScopeNote;

  /// Title shown on conflict resolution modal when server overwrites local data
  ///
  /// In en, this message translates to:
  /// **'Data Updated'**
  String get conflictTitle;

  /// Explanation of what happened during a sync conflict
  ///
  /// In en, this message translates to:
  /// **'Another device or the server updated this record. Your local copy has been updated to match.'**
  String get conflictExplanation;

  /// Primary button to acknowledge the conflict resolution
  ///
  /// In en, this message translates to:
  /// **'OK, Got It'**
  String get conflictAccept;

  /// Secondary button to dismiss the conflict notification
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get conflictDismiss;

  /// Entity type label for crop listing in conflict dialog
  ///
  /// In en, this message translates to:
  /// **'Crop Listing'**
  String get conflictEntityCropListing;

  /// Entity type label for delivery in conflict dialog
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get conflictEntityDelivery;

  /// Entity type label for trip in conflict dialog
  ///
  /// In en, this message translates to:
  /// **'Trip'**
  String get conflictEntityTrip;

  /// Entity type label for order in conflict dialog
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get conflictEntityOrder;

  /// Entity type label for rating in conflict dialog
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get conflictEntityRating;

  /// Entity type label for payment/escrow in conflict dialog
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get conflictEntityPayment;

  /// Section header showing server-side field values
  ///
  /// In en, this message translates to:
  /// **'Updated values from server:'**
  String get conflictServerValues;

  /// Shown when conflict event has no displayable field changes
  ///
  /// In en, this message translates to:
  /// **'No details available.'**
  String get conflictNoDetails;

  /// Banner text for single conflict notification
  ///
  /// In en, this message translates to:
  /// **'Your {entityType} was updated on another device'**
  String conflictBannerSingle(String entityType);

  /// Banner text for multiple conflict notifications
  ///
  /// In en, this message translates to:
  /// **'{count} items were updated on another device'**
  String conflictBannerMultiple(int count);

  /// Action button text on conflict notification banner
  ///
  /// In en, this message translates to:
  /// **'View Changes'**
  String get conflictBannerAction;

  /// App bar title for conflict resolution screen
  ///
  /// In en, this message translates to:
  /// **'Updates from Sync'**
  String get conflictScreenTitle;

  /// Label for user's local version in conflict diff
  ///
  /// In en, this message translates to:
  /// **'Your version'**
  String get conflictYourVersion;

  /// Label for server's current version in conflict diff
  ///
  /// In en, this message translates to:
  /// **'Current version'**
  String get conflictCurrentVersion;

  /// Badge text confirming server version was applied
  ///
  /// In en, this message translates to:
  /// **'Server version applied'**
  String get conflictServerApplied;

  /// Primary button to acknowledge and dismiss all conflicts
  ///
  /// In en, this message translates to:
  /// **'Got It'**
  String get conflictGotIt;

  /// Empty state title when no conflicts exist
  ///
  /// In en, this message translates to:
  /// **'Everything is up to date'**
  String get conflictEmptyTitle;

  /// Empty state subtitle when no conflicts exist
  ///
  /// In en, this message translates to:
  /// **'No changes from other devices.'**
  String get conflictEmptySubtitle;

  /// Message when a conflicting entity was deleted on server
  ///
  /// In en, this message translates to:
  /// **'This {entityType} was removed on another device'**
  String conflictEntityDeleted(String entityType);

  /// Expandable button to show all field changes when more than 4 fields changed
  ///
  /// In en, this message translates to:
  /// **'Show all changes'**
  String get conflictShowAllChanges;

  /// Error when duplicate crop listing detected by server fraud check
  ///
  /// In en, this message translates to:
  /// **'A similar listing already exists. Please update your existing listing instead.'**
  String get fraudDuplicateListing;

  /// Error when the hourly listing limit is exceeded; minutes = time until the limit resets at the next UTC hour
  ///
  /// In en, this message translates to:
  /// **'Too many listings created. You can try again in {minutes, plural, =1{1 minute} other{{minutes} minutes}}.'**
  String fraudVelocityExceeded(int minutes);

  /// The server refused a new listing, trip, order or a payment because the account is under review (FRAUD_ACCOUNT_HELD); nothing was saved and trying again gives the same answer. Neutral wording: never mention fraud or blame
  ///
  /// In en, this message translates to:
  /// **'Your account is under review, so this action is paused. Contact support.'**
  String get fraudAccountHeld;

  /// Snackbar message after profile is saved successfully
  ///
  /// In en, this message translates to:
  /// **'Profile updated'**
  String get profileSaved;

  /// Empty state title on notifications screen
  ///
  /// In en, this message translates to:
  /// **'No notifications yet'**
  String get noNotificationsYet;

  /// Empty state subtitle on notifications screen
  ///
  /// In en, this message translates to:
  /// **'You\'ll see your alerts here'**
  String get noNotificationsDescription;

  /// Button label and screen title for creating a new delivery
  ///
  /// In en, this message translates to:
  /// **'Create Delivery'**
  String get createDelivery;

  /// Heading above the payment method options on the order payment screen
  ///
  /// In en, this message translates to:
  /// **'Select payment method'**
  String get selectPaymentMethod;

  /// CBE payment method option label
  ///
  /// In en, this message translates to:
  /// **'Commercial Bank of Ethiopia (CBE)'**
  String get paymentMethodCbe;

  /// Telebirr payment method option label
  ///
  /// In en, this message translates to:
  /// **'Telebirr'**
  String get paymentMethodTelebirr;

  /// Notice explaining that payment is mocked/simulated
  ///
  /// In en, this message translates to:
  /// **'Demo mode: payments are simulated. No real transfer is made.'**
  String get mockPaymentNotice;

  /// Instructions shown when Telebirr is the selected (mocked) payment method
  ///
  /// In en, this message translates to:
  /// **'Tap Submit Payment to simulate a Telebirr payment for this order.'**
  String get telebirrPayInstructions;

  /// Label for the optional CBE transaction id field in demo mode
  ///
  /// In en, this message translates to:
  /// **'CBE Transaction ID (optional)'**
  String get transactionIdOptional;

  /// Copy action tooltip
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// Call action button label
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get call;

  /// Close action button label
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// Label for the farmer's phone number
  ///
  /// In en, this message translates to:
  /// **'Farmer Phone'**
  String get farmerPhone;

  /// Shown when a farmer's phone number is not available
  ///
  /// In en, this message translates to:
  /// **'Phone number not available'**
  String get phoneNotAvailable;

  /// Button to rate the farmer after a delivery
  ///
  /// In en, this message translates to:
  /// **'Rate Farmer'**
  String get rateFarmer;

  /// Button to rate the trucker after a delivery
  ///
  /// In en, this message translates to:
  /// **'Rate Trucker'**
  String get rateTrucker;

  /// Submit button in the rating dialog
  ///
  /// In en, this message translates to:
  /// **'Submit Rating'**
  String get submitRating;

  /// Hint for the optional rating comment field
  ///
  /// In en, this message translates to:
  /// **'Add a comment (optional)'**
  String get ratingCommentHint;

  /// Snackbar shown after submitting a rating
  ///
  /// In en, this message translates to:
  /// **'Thank you for your rating!'**
  String get ratingThankYou;

  /// Label shown when a counterparty has already been rated
  ///
  /// In en, this message translates to:
  /// **'Rated'**
  String get alreadyRated;

  /// Shown when a user has no ratings yet
  ///
  /// In en, this message translates to:
  /// **'No ratings yet'**
  String get noRatingsYet;

  /// Label for the farmer's aggregate rating
  ///
  /// In en, this message translates to:
  /// **'Farmer Rating'**
  String get farmerRating;

  /// Number of ratings a user has received
  ///
  /// In en, this message translates to:
  /// **'{count} ratings'**
  String ratingsCount(int count);

  /// Button to contact the farmer about a listing
  ///
  /// In en, this message translates to:
  /// **'Contact Farmer'**
  String get contactFarmer;

  /// Label for quantity row in listing detail view
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get detailQuantity;

  /// Label for price row in listing detail view
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get detailPrice;

  /// Label for creation date row in detail view
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get detailCreated;

  /// Hint text for minimum price filter input
  ///
  /// In en, this message translates to:
  /// **'Min'**
  String get filterMin;

  /// Hint text for maximum price filter input
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get filterMax;

  /// Dropdown hint for trip selection
  ///
  /// In en, this message translates to:
  /// **'Choose a trip'**
  String get chooseTripHint;

  /// Warning when trucker has no open trips for delivery creation
  ///
  /// In en, this message translates to:
  /// **'No open trips available. Create a trip first.'**
  String get noOpenTrips;

  /// Success message after creating a delivery
  ///
  /// In en, this message translates to:
  /// **'Delivery created successfully'**
  String get deliveryCreatedSuccess;

  /// Title for farmer contact info bottom sheet
  ///
  /// In en, this message translates to:
  /// **'Farmer Contact'**
  String get farmerContactInfo;

  /// Snackbar message after copying text to clipboard
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copiedToClipboard;

  /// BUG-L16: tooltip and screen reader label of one star of the rating picker
  ///
  /// In en, this message translates to:
  /// **'{count} of {max} stars'**
  String ratingStarsOf(int count, int max);

  /// Message shown in forgot password dialog with support contact info
  ///
  /// In en, this message translates to:
  /// **'Please contact support at +251-111-234567 to reset your password.'**
  String get forgotPasswordContactSupport;

  /// Countdown text for OTP resend button
  ///
  /// In en, this message translates to:
  /// **'Resend in {seconds}s'**
  String resendOtpIn(int seconds);

  /// Snackbar message after OTP is resent
  ///
  /// In en, this message translates to:
  /// **'OTP resent successfully'**
  String get otpResent;

  /// Generic OK button label
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// Snackbar message shown when user taps How it works chip on welcome screen
  ///
  /// In en, this message translates to:
  /// **'Tutorial carousel coming soon. You can explore the app by creating an account!'**
  String get tutorialComingSoon;

  /// Status description for initiated escrow payment
  ///
  /// In en, this message translates to:
  /// **'Waiting for Telebirr confirmation'**
  String get escrowDescInitiated;

  /// Status description for escrowed payment
  ///
  /// In en, this message translates to:
  /// **'Funds held safely until delivery'**
  String get escrowDescEscrowed;

  /// Status description for released payment
  ///
  /// In en, this message translates to:
  /// **'Funds sent to farmer'**
  String get escrowDescReleased;

  /// Status description for completed escrow
  ///
  /// In en, this message translates to:
  /// **'Transaction settled'**
  String get escrowDescCompleted;

  /// Status description for cancelled escrow
  ///
  /// In en, this message translates to:
  /// **'Payment was cancelled'**
  String get escrowDescCancelled;

  /// Status description for disputed escrow
  ///
  /// In en, this message translates to:
  /// **'Under review by platform'**
  String get escrowDescDisputed;

  /// Status description for refunded escrow
  ///
  /// In en, this message translates to:
  /// **'Funds returned to buyer'**
  String get escrowDescRefunded;

  /// Status description for a payment the platform froze for a review (escrow status held); only an admin can release or refund it
  ///
  /// In en, this message translates to:
  /// **'Payment paused while the platform reviews it. The money stays safe.'**
  String get escrowDescHeld;

  /// Status description for a payment status this app version does not know yet
  ///
  /// In en, this message translates to:
  /// **'Update the app to see the latest status of this payment.'**
  String get escrowDescUnknown;

  /// Escrow detail and payment list, farmer and trucker only: the earliest day the payout is sent (FRD-13). Never says why the day is later than usual
  ///
  /// In en, this message translates to:
  /// **'Payout expected on {date}'**
  String escrowPayoutExpectedOn(String date);

  /// Status label for an escrowed hold whose refund is on its way (order cancelled or hold expired)
  ///
  /// In en, this message translates to:
  /// **'Refund Pending'**
  String get escrowStatusRefundPending;

  /// Status description for an escrowed hold whose refund is on its way
  ///
  /// In en, this message translates to:
  /// **'Order cancelled. Funds are being returned to the buyer'**
  String get escrowDescRefundPending;

  /// Short order reference with ID, shown when an escrow has no delivery yet
  ///
  /// In en, this message translates to:
  /// **'Order #{id}'**
  String escrowOrderShort(String id);

  /// Field label for crop type in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Crop Type'**
  String get conflictFieldCropType;

  /// Field label for quantity in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get conflictFieldQuantity;

  /// Field label for price per kg in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Price/kg'**
  String get conflictFieldPricePerKg;

  /// Field label for status in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get conflictFieldStatus;

  /// Field label for route in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Route'**
  String get conflictFieldRoute;

  /// Field label for capacity in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Capacity'**
  String get conflictFieldCapacity;

  /// Field label for trip in conflict resolution
  ///
  /// In en, this message translates to:
  /// **'Trip'**
  String get conflictFieldTrip;

  /// Button label for payment confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Pay'**
  String get escrowPayButton;

  /// Prefix label for dispute reason display
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String escrowDisputeReasonPrefix(String reason);

  /// Delivery reference with ID
  ///
  /// In en, this message translates to:
  /// **'Delivery #{id}'**
  String escrowDeliveryNumber(String id);

  /// Payment recipient label
  ///
  /// In en, this message translates to:
  /// **'To: {name}'**
  String escrowPaymentTo(String name);

  /// Payment amount display
  ///
  /// In en, this message translates to:
  /// **'Payment: ETB {amount}'**
  String escrowPaymentAmount(String amount);

  /// Short delivery reference with ID
  ///
  /// In en, this message translates to:
  /// **'Del. #{id}'**
  String escrowDeliveryShort(String id);

  /// Status label for queued payment intent
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get escrowQueuedStatus;

  /// Status label for a queued payment intent that failed and will not be sent again (FUP-182)
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get escrowIntentFailedStatus;

  /// Generic error message shown when an unexpected error occurs
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get genericError;

  /// Fallback error for failed registration
  ///
  /// In en, this message translates to:
  /// **'Registration failed. Please try again.'**
  String get authErrorRegistrationFailed;

  /// Fallback error for failed OTP verification
  ///
  /// In en, this message translates to:
  /// **'OTP verification failed. Please try again.'**
  String get authErrorOtpFailed;

  /// Fallback error for failed OTP resend
  ///
  /// In en, this message translates to:
  /// **'Failed to resend OTP. Please try again.'**
  String get authErrorResendOtpFailed;

  /// Fallback error for failed login
  ///
  /// In en, this message translates to:
  /// **'Login failed. Please try again.'**
  String get authErrorLoginFailed;

  /// Fallback error for failed offline login
  ///
  /// In en, this message translates to:
  /// **'Offline login failed. Please log in online first.'**
  String get authErrorOfflineLoginFailed;

  /// Error accessing secure storage
  ///
  /// In en, this message translates to:
  /// **'Error accessing secure storage. Please restart the app.'**
  String get authErrorSecureStorage;

  /// Error accessing database
  ///
  /// In en, this message translates to:
  /// **'Database error. Please restart the app.'**
  String get authErrorDatabase;

  /// Error when user has not confirmed phone number
  ///
  /// In en, this message translates to:
  /// **'Please verify your phone number first.'**
  String get authErrorUserNotConfirmed;

  /// Error when authentication token has expired
  ///
  /// In en, this message translates to:
  /// **'Session expired. Please log in again.'**
  String get authErrorTokenExpired;

  /// Error when delivery ID format is invalid
  ///
  /// In en, this message translates to:
  /// **'Invalid delivery ID'**
  String get deliveryErrorInvalidId;

  /// Error when delivery status does not allow the requested action
  ///
  /// In en, this message translates to:
  /// **'Invalid delivery status for this action'**
  String get deliveryErrorStatusInvalid;

  /// Error when user is not authorized for a delivery action
  ///
  /// In en, this message translates to:
  /// **'You are not authorized for this action'**
  String get deliveryErrorUnauthorized;

  /// Error when dispute window (48 hours) has passed
  ///
  /// In en, this message translates to:
  /// **'Dispute window has expired'**
  String get deliveryErrorDisputeExpired;

  /// Error when dispute reason is missing or invalid
  ///
  /// In en, this message translates to:
  /// **'Please provide a reason'**
  String get deliveryErrorDisputeReasonRequired;

  /// Error when GPS coordinates are invalid
  ///
  /// In en, this message translates to:
  /// **'Invalid GPS coordinates'**
  String get deliveryErrorGpsInvalid;

  /// Generic delivery error message
  ///
  /// In en, this message translates to:
  /// **'Delivery operation failed'**
  String get deliveryErrorGeneric;

  /// Error when delivery cannot be found
  ///
  /// In en, this message translates to:
  /// **'Delivery not found'**
  String get deliveryErrorNotFound;

  /// Pickup/delivery confirmation postponed because the farmer's QR nonce has not synced
  ///
  /// In en, this message translates to:
  /// **'The farmer\'s QR code has not reached the server yet. Ask the farmer to open the QR code while online, then try again.'**
  String get deliveryErrorQrPending;

  /// A delivery cancel refused because the crops were already picked up (only a delivery that is not picked up yet can be cancelled)
  ///
  /// In en, this message translates to:
  /// **'This delivery was already picked up, so it can no longer be cancelled. Contact support if there is a problem.'**
  String get deliveryErrorCancelNotAllowed;

  /// A delivery dispute the server refused (the payment could not be frozen: an admin is paying it out, it is being settled, it is no longer held or it is not on record); nothing was changed. Neutral on purpose: the same text covers every reason
  ///
  /// In en, this message translates to:
  /// **'This dispute can\'t be opened right now. Contact support.'**
  String get deliveryErrorDisputeRefused;

  /// Error when scanned QR code exceeds size limit
  ///
  /// In en, this message translates to:
  /// **'QR code too large'**
  String get deliveryQrTooLarge;

  /// Error when QR code has missing fields
  ///
  /// In en, this message translates to:
  /// **'Incomplete QR data'**
  String get deliveryQrIncomplete;

  /// Error when QR code fields exceed length limits
  ///
  /// In en, this message translates to:
  /// **'Invalid QR data'**
  String get deliveryQrInvalidData;

  /// Error when QR code deliveryId does not match expected delivery
  ///
  /// In en, this message translates to:
  /// **'QR code does not match this delivery'**
  String get deliveryQrWrongDelivery;

  /// Error when QR code cannot be decoded
  ///
  /// In en, this message translates to:
  /// **'Invalid QR code format'**
  String get deliveryQrInvalidFormat;

  /// Error when QR code processing fails unexpectedly
  ///
  /// In en, this message translates to:
  /// **'Could not process QR code'**
  String get deliveryQrProcessFailed;

  /// Error when escrow payment cannot be found
  ///
  /// In en, this message translates to:
  /// **'Payment not found'**
  String get escrowPaymentNotFound;

  /// Error when escrow payment for a specific delivery cannot be found
  ///
  /// In en, this message translates to:
  /// **'Payment not found for this delivery'**
  String get escrowPaymentNotFoundForDelivery;

  /// Loading indicator text shown during auth operations on slow networks
  ///
  /// In en, this message translates to:
  /// **'Please wait...'**
  String get pleaseWait;

  /// Greeting word used in home header
  ///
  /// In en, this message translates to:
  /// **'Selam'**
  String get greeting;

  /// Subtitle under greeting on home screen
  ///
  /// In en, this message translates to:
  /// **'What would you like to do today?'**
  String get homeSubtitle;

  /// Main headline on home banner card
  ///
  /// In en, this message translates to:
  /// **'NO MORE DALLALA'**
  String get bannerHeadline;

  /// Subtitle on home banner card
  ///
  /// In en, this message translates to:
  /// **'Fair prices directly to farmers'**
  String get bannerSubtitle;

  /// Section header for quick action grid
  ///
  /// In en, this message translates to:
  /// **'Quick Actions'**
  String get quickActions;

  /// Section header for overview stats
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// Home dashboard section with the role's counts and shortcuts; every tile opens its screen
  ///
  /// In en, this message translates to:
  /// **'At a Glance'**
  String get atAGlance;

  /// Section header for activity feed
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get recentActivity;

  /// Empty state for activity feed
  ///
  /// In en, this message translates to:
  /// **'No recent activity'**
  String get noRecentActivity;

  /// Quick action label for selling
  ///
  /// In en, this message translates to:
  /// **'Sell'**
  String get sell;

  /// Quick action label for buying
  ///
  /// In en, this message translates to:
  /// **'Buy'**
  String get buy;

  /// Quick action label for truckers
  ///
  /// In en, this message translates to:
  /// **'Truckers'**
  String get truckers;

  /// Quick action label for escrow
  ///
  /// In en, this message translates to:
  /// **'Escrow'**
  String get escrow;

  /// Quick action label for available loads
  ///
  /// In en, this message translates to:
  /// **'Loads'**
  String get availableLoads;

  /// Stat label for active farmers count
  ///
  /// In en, this message translates to:
  /// **'Active Farmers'**
  String get activeFarmers;

  /// Stat label for items in transit
  ///
  /// In en, this message translates to:
  /// **'In Transit'**
  String get inTransit;

  /// Stat label for matched loads
  ///
  /// In en, this message translates to:
  /// **'Matched'**
  String get matchedLoads;

  /// Stat label for available crop listings count (buyer dashboard)
  ///
  /// In en, this message translates to:
  /// **'Available Crops'**
  String get farmersBrowsed;

  /// Title for marketplace/browse screen
  ///
  /// In en, this message translates to:
  /// **'Marketplace'**
  String get marketplace;

  /// Subtitle for marketplace screen
  ///
  /// In en, this message translates to:
  /// **'Browse verified farmers'**
  String get browseVerifiedFarmers;

  /// Subtitle for farmer's listing screen
  ///
  /// In en, this message translates to:
  /// **'Manage your listings'**
  String get manageYourListings;

  /// Placeholder text for marketplace search bar
  ///
  /// In en, this message translates to:
  /// **'Search crops, farmers...'**
  String get searchListings;

  /// Crop browse empty state when a search or filter returns no listings (SIM-51)
  ///
  /// In en, this message translates to:
  /// **'No listings match your search'**
  String get noListingsMatchFilters;

  /// Hint under noListingsMatchFilters
  ///
  /// In en, this message translates to:
  /// **'Try another crop, farmer or place, or clear the filters'**
  String get noListingsMatchFiltersHint;

  /// Button that clears the crop browse search, crop chip and price filters
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get clearFilters;

  /// Subtitle for orders screen header
  ///
  /// In en, this message translates to:
  /// **'Track trades & escrow'**
  String get trackTradesEscrow;

  /// Tab label for active orders
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get active;

  /// Tab label for completed orders
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// Tab label for all orders
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// Empty state title for orders
  ///
  /// In en, this message translates to:
  /// **'No orders yet'**
  String get noOrders;

  /// Empty state description for orders
  ///
  /// In en, this message translates to:
  /// **'Your trades will appear here'**
  String get ordersWillAppear;

  /// Stat label for trade count
  ///
  /// In en, this message translates to:
  /// **'Trades'**
  String get trades;

  /// Stat label for user rating
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get rating;

  /// Stat label for the total ETB currently held in escrow on the user's active orders
  ///
  /// In en, this message translates to:
  /// **'In Escrow (ETB)'**
  String get inEscrowEtb;

  /// Profile menu item for wallet
  ///
  /// In en, this message translates to:
  /// **'Wallet'**
  String get wallet;

  /// Profile menu item for escrow history
  ///
  /// In en, this message translates to:
  /// **'Escrow History'**
  String get escrowHistory;

  /// Profile menu item for ratings
  ///
  /// In en, this message translates to:
  /// **'Ratings'**
  String get ratings;

  /// Profile menu item for documents
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get documents;

  /// Subtitle for documents menu item
  ///
  /// In en, this message translates to:
  /// **'ID, Certificates'**
  String get idAndCerts;

  /// Subtitle for settings menu item
  ///
  /// In en, this message translates to:
  /// **'Language, Alerts'**
  String get languageAndAlerts;

  /// Profile menu item for help
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get help;

  /// Subtitle for help menu item
  ///
  /// In en, this message translates to:
  /// **'FAQ, Support'**
  String get faqAndSupport;

  /// Continue button label in registration flow
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueButton;

  /// Subtitle for role selection step
  ///
  /// In en, this message translates to:
  /// **'Choose how you\'ll use WeredaConnect'**
  String get selectRoleDescription;

  /// Description for farmer role card
  ///
  /// In en, this message translates to:
  /// **'List crops for sale and find truckers'**
  String get farmerDescription;

  /// Description for trucker role card
  ///
  /// In en, this message translates to:
  /// **'Offer transport and deliver goods'**
  String get truckerDescription;

  /// Description for buyer role card
  ///
  /// In en, this message translates to:
  /// **'Browse and purchase crops from farmers'**
  String get buyerDescription;

  /// Title for Fayida ID step
  ///
  /// In en, this message translates to:
  /// **'Fayida ID Verification'**
  String get faydaIdVerification;

  /// Instructions for Fayida ID step
  ///
  /// In en, this message translates to:
  /// **'Scan your Fayida ID card or enter the number manually'**
  String get faydaIdInstructions;

  /// Label for scan front button
  ///
  /// In en, this message translates to:
  /// **'Scan Front'**
  String get scanFront;

  /// Label for scan back button
  ///
  /// In en, this message translates to:
  /// **'Scan Back'**
  String get scanBack;

  /// Toggle for manual ID entry
  ///
  /// In en, this message translates to:
  /// **'Enter ID manually'**
  String get enterManually;

  /// Label for Fayida ID text field
  ///
  /// In en, this message translates to:
  /// **'Fayida ID Number'**
  String get faydaIdNumber;

  /// Title for driving license step
  ///
  /// In en, this message translates to:
  /// **'Driving License'**
  String get drivingLicense;

  /// Instructions for driving license step
  ///
  /// In en, this message translates to:
  /// **'Scan your driving license to verify your identity'**
  String get drivingLicenseInstructions;

  /// Hint on the trucker driving license step; Continue stays disabled until a photo is taken
  ///
  /// In en, this message translates to:
  /// **'A driving license photo is required to register as a trucker.'**
  String get drivingLicenseRequired;

  /// Title for buyer type selection
  ///
  /// In en, this message translates to:
  /// **'Buyer Type'**
  String get buyerType;

  /// Subtitle for buyer type step
  ///
  /// In en, this message translates to:
  /// **'Are you buying as an individual or company?'**
  String get buyerTypeDescription;

  /// Option for individual buyer
  ///
  /// In en, this message translates to:
  /// **'Private Buyer'**
  String get privateBuyer;

  /// Option for company buyer
  ///
  /// In en, this message translates to:
  /// **'Company'**
  String get companyBuyer;

  /// Label for company name field
  ///
  /// In en, this message translates to:
  /// **'Company Name'**
  String get companyName;

  /// Helper under the company name field; Continue stays disabled until it is filled
  ///
  /// In en, this message translates to:
  /// **'Enter your company name to continue.'**
  String get companyNameRequired;

  /// Title for personal info step
  ///
  /// In en, this message translates to:
  /// **'Personal Info'**
  String get personalInfo;

  /// Subtitle for personal info step
  ///
  /// In en, this message translates to:
  /// **'Enter your details to create an account'**
  String get personalInfoDescription;

  /// Badge label for verified users
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get verified;

  /// Button label for scanning driving license
  ///
  /// In en, this message translates to:
  /// **'Scan License'**
  String get scanLicense;

  /// Order status label for funded orders
  ///
  /// In en, this message translates to:
  /// **'Funded'**
  String get statusFunded;

  /// Order step label for placed
  ///
  /// In en, this message translates to:
  /// **'Placed'**
  String get statusPlaced;

  /// Order step label for trucker assigned
  ///
  /// In en, this message translates to:
  /// **'Assigned'**
  String get statusAssigned;

  /// Order step label for in transit (short)
  ///
  /// In en, this message translates to:
  /// **'Transit'**
  String get statusTransit;

  /// Order status label for disputed orders
  ///
  /// In en, this message translates to:
  /// **'Disputed'**
  String get statusDisputed;

  /// Title for a delivery order card
  ///
  /// In en, this message translates to:
  /// **'Delivery #{id}'**
  String deliveryTitle(int id);

  /// Title for a payment order card
  ///
  /// In en, this message translates to:
  /// **'Payment #{id}'**
  String paymentTitle(int id);

  /// Activity feed description for a new listing
  ///
  /// In en, this message translates to:
  /// **'{cropType} listing created'**
  String listingCreatedActivity(String cropType);

  /// Activity feed description for delivery status. {status} is the localized delivery status label, not the enum name
  ///
  /// In en, this message translates to:
  /// **'Delivery {status}'**
  String deliveryStatusActivity(String status);

  /// Relative time label for minutes
  ///
  /// In en, this message translates to:
  /// **'{count}m ago'**
  String minutesAgo(int count);

  /// Relative time label for hours
  ///
  /// In en, this message translates to:
  /// **'{count}h ago'**
  String hoursAgo(int count);

  /// Relative time label for days
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String daysAgo(int count);

  /// Generic validation error for empty required fields
  ///
  /// In en, this message translates to:
  /// **'This field is required'**
  String get fieldRequired;

  /// Back navigation label
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// Button label to clear all notifications
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clearAll;

  /// Title for the deliveries tab screen
  ///
  /// In en, this message translates to:
  /// **'My Deliveries'**
  String get myDeliveries;

  /// Title for the payments tab screen
  ///
  /// In en, this message translates to:
  /// **'My Payments'**
  String get myPayments;

  /// Subtitle for the deliveries tab header
  ///
  /// In en, this message translates to:
  /// **'Track your crop pickups & deliveries'**
  String get trackDeliveries;

  /// Subtitle for the payments tab header (farmer/trucker)
  ///
  /// In en, this message translates to:
  /// **'Track your earnings & escrow'**
  String get trackPayments;

  /// Subtitle for the payments tab header (buyer)
  ///
  /// In en, this message translates to:
  /// **'Track your payments & escrow'**
  String get trackBuyerPayments;

  /// Footer under the payments list
  ///
  /// In en, this message translates to:
  /// **'Each row is one escrow. Tap it for the timeline.'**
  String get listsPaymentsNote;

  /// Empty state message when no deliveries exist
  ///
  /// In en, this message translates to:
  /// **'No deliveries yet'**
  String get noDeliveries;

  /// Empty state message when no payments exist
  ///
  /// In en, this message translates to:
  /// **'No payments yet'**
  String get noPayments;

  /// Quick action label for truckers to post a trip
  ///
  /// In en, this message translates to:
  /// **'Post Trip'**
  String get postTrip;

  /// Quick action label for buyers to browse the market
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get browseMarket;

  /// Subtitle for farmer's listings screen header
  ///
  /// In en, this message translates to:
  /// **'Your crop listings'**
  String get yourCropListings;

  /// Bottom navigation label for the payments tab
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get payments;

  /// Quick action label to track deliveries
  ///
  /// In en, this message translates to:
  /// **'Track Delivery'**
  String get trackDelivery;

  /// Quick action label to check payment balance
  ///
  /// In en, this message translates to:
  /// **'Check Balance'**
  String get checkBalance;

  /// Subtitle for orders tab header (farmer/trucker)
  ///
  /// In en, this message translates to:
  /// **'Manage incoming orders'**
  String get manageOrders;

  /// Subtitle for orders tab header (buyer)
  ///
  /// In en, this message translates to:
  /// **'Track your orders'**
  String get trackYourOrders;

  /// Order status label for pending orders
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get orderPending;

  /// Order status label for accepted orders
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get orderAccepted;

  /// Order status label for rejected orders
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get orderRejected;

  /// Button label to accept an order
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get acceptOrder;

  /// Button label to reject an order
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get rejectOrder;

  /// Main headline on splash/landing screen
  ///
  /// In en, this message translates to:
  /// **'Grow it. Move it.\nBuy it. Done.'**
  String get splashHeadline;

  /// Subtitle on splash/landing screen
  ///
  /// In en, this message translates to:
  /// **'One platform for farmers, truckers, and buyers, with secure escrow.'**
  String get splashSubtitle;

  /// Order status label for funded/paid orders
  ///
  /// In en, this message translates to:
  /// **'Funded'**
  String get orderFunded;

  /// Order status label for cancelled orders
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get orderCancelled;

  /// Order status label for completed orders
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get orderCompleted;

  /// Title for Fayda OIDC verification step
  ///
  /// In en, this message translates to:
  /// **'Fayda Identity Verification'**
  String get faydaVerifyTitle;

  /// Description for Fayda OIDC verification step
  ///
  /// In en, this message translates to:
  /// **'Verify your identity using your Fayda digital ID. You will be redirected to the Fayda portal.'**
  String get faydaVerifyDescription;

  /// Button label to start Fayda OIDC verification
  ///
  /// In en, this message translates to:
  /// **'Verify with Fayda'**
  String get verifyWithFayda;

  /// Loading text during Fayda verification
  ///
  /// In en, this message translates to:
  /// **'Verifying with Fayda...'**
  String get faydaVerifying;

  /// Success message after Fayda verification
  ///
  /// In en, this message translates to:
  /// **'Identity Verified'**
  String get faydaVerifiedSuccess;

  /// Error message when Fayda verification fails
  ///
  /// In en, this message translates to:
  /// **'Fayda verification failed. Please try again.'**
  String get faydaVerificationFailed;

  /// Registration Fayda step: explains that Fayda verification is required to create an account
  ///
  /// In en, this message translates to:
  /// **'A verified Fayda ID is required to create an account. It only takes a minute.'**
  String get faydaRequired;

  /// Error when Fayda service cannot be reached
  ///
  /// In en, this message translates to:
  /// **'Fayda service is currently unavailable. Please try again later.'**
  String get faydaUnavailable;

  /// Error when Fayda ID is already used by another user
  ///
  /// In en, this message translates to:
  /// **'This Fayda ID is already linked to another account.'**
  String get faydaAlreadyLinked;

  /// Button label to place a new order
  ///
  /// In en, this message translates to:
  /// **'Place Order'**
  String get placeOrder;

  /// Secondary button opening a listing/match detail screen
  ///
  /// In en, this message translates to:
  /// **'View Details'**
  String get viewDetails;

  /// Label for the crop cost line in price breakdown
  ///
  /// In en, this message translates to:
  /// **'Crop Cost'**
  String get cropCost;

  /// Label for transport cost in price breakdown
  ///
  /// In en, this message translates to:
  /// **'Transport Cost'**
  String get transportCost;

  /// Label for total order amount
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get orderTotal;

  /// Button label to pay for an order
  ///
  /// In en, this message translates to:
  /// **'Pay Now'**
  String get payNow;

  /// Button label to skip payment for now
  ///
  /// In en, this message translates to:
  /// **'Pay Later'**
  String get payLater;

  /// Instructions for CBE bank transfer payment
  ///
  /// In en, this message translates to:
  /// **'Transfer to the Commercial Bank of Ethiopia account below. Use the reference number so we can match your payment.'**
  String get cbePaymentInstructions;

  /// Hint for CBE transaction ID input field
  ///
  /// In en, this message translates to:
  /// **'Enter CBE Transaction ID'**
  String get enterTransactionId;

  /// Button label to submit payment proof
  ///
  /// In en, this message translates to:
  /// **'Submit Payment'**
  String get submitPayment;

  /// Order status label for newly created orders
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get statusCreated;

  /// Order status label for orders awaiting payment
  ///
  /// In en, this message translates to:
  /// **'Pending Payment'**
  String get statusPendingPayment;

  /// Order status label for orders with submitted payment
  ///
  /// In en, this message translates to:
  /// **'Payment Submitted'**
  String get statusPaymentSubmitted;

  /// Order status label for orders with confirmed pickup
  ///
  /// In en, this message translates to:
  /// **'Pickup Confirmed'**
  String get statusPickupConfirmed;

  /// Order status label for orders in transit
  ///
  /// In en, this message translates to:
  /// **'In Transit'**
  String get statusInTransit;

  /// Order status label for delivered orders
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get statusDelivered;

  /// Order status label for orders being disbursed
  ///
  /// In en, this message translates to:
  /// **'Disbursing'**
  String get statusDisbursing;

  /// Order status label for settled orders
  ///
  /// In en, this message translates to:
  /// **'Settled'**
  String get statusSettled;

  /// Order status label for failed payment orders
  ///
  /// In en, this message translates to:
  /// **'Payment Failed'**
  String get statusPaymentFailed;

  /// Order status label for resolved dispute orders
  ///
  /// In en, this message translates to:
  /// **'Dispute Resolved'**
  String get statusDisputeResolved;

  /// Timeline explanation for the created status
  ///
  /// In en, this message translates to:
  /// **'The buyer placed this order. No money has been paid yet.'**
  String get statusCreatedInfo;

  /// Timeline explanation for the pending payment status
  ///
  /// In en, this message translates to:
  /// **'Waiting for the buyer to start the payment. Orders left unpaid are cancelled automatically after 24 hours.'**
  String get statusPendingPaymentInfo;

  /// Timeline explanation for the payment submitted status
  ///
  /// In en, this message translates to:
  /// **'The buyer sent the payment and it is being verified. The money is not yet confirmed in escrow.'**
  String get statusPaymentSubmittedInfo;

  /// Timeline explanation for the funded status
  ///
  /// In en, this message translates to:
  /// **'The payment is confirmed and held safely in escrow. The ordered quantity is now reserved from the farmer\'s listing.'**
  String get statusFundedInfo;

  /// Timeline explanation for the accepted status
  ///
  /// In en, this message translates to:
  /// **'The farmer accepted the order and will prepare the crops for pickup.'**
  String get orderAcceptedInfo;

  /// Timeline explanation for the pickup confirmed status
  ///
  /// In en, this message translates to:
  /// **'Pickup from the farmer was confirmed with a QR code scan.'**
  String get statusPickupConfirmedInfo;

  /// Timeline explanation for the in transit status
  ///
  /// In en, this message translates to:
  /// **'The crops are on their way to the buyer.'**
  String get statusInTransitInfo;

  /// Timeline explanation for the delivered status
  ///
  /// In en, this message translates to:
  /// **'Delivery was confirmed by the buyer. Escrow will now release the payment to the farmer.'**
  String get statusDeliveredInfo;

  /// Timeline explanation for the disbursing status
  ///
  /// In en, this message translates to:
  /// **'The money is leaving escrow: the farmer, and the trucker if there is one, are being paid.'**
  String get statusDisbursingInfo;

  /// Timeline explanation for the settled status
  ///
  /// In en, this message translates to:
  /// **'Everyone has been paid: the farmer, and the trucker if there is one. The order is complete.'**
  String get statusSettledInfo;

  /// Timeline explanation for the cancelled status
  ///
  /// In en, this message translates to:
  /// **'The order was cancelled. Any money held in escrow is refunded to the buyer.'**
  String get orderCancelledInfo;

  /// Timeline explanation for the rejected status
  ///
  /// In en, this message translates to:
  /// **'The farmer declined this order. Money held in escrow is refunded to the buyer.'**
  String get orderRejectedInfo;

  /// Timeline explanation for the payment failed status
  ///
  /// In en, this message translates to:
  /// **'The payment could not be verified. The buyer can try paying again.'**
  String get statusPaymentFailedInfo;

  /// Timeline explanation for the disputed status
  ///
  /// In en, this message translates to:
  /// **'A dispute was raised. Escrow keeps holding the money until the dispute is resolved.'**
  String get statusDisputedInfo;

  /// Timeline explanation for the dispute resolved status
  ///
  /// In en, this message translates to:
  /// **'The dispute was resolved and the money went to the winning side.'**
  String get statusDisputeResolvedInfo;

  /// Button label to cancel an order
  ///
  /// In en, this message translates to:
  /// **'Cancel Order'**
  String get cancelOrder;

  /// Hint for cancellation reason input
  ///
  /// In en, this message translates to:
  /// **'Reason for cancellation'**
  String get cancelReason;

  /// Title for order detail screen
  ///
  /// In en, this message translates to:
  /// **'Order Details'**
  String get orderDetails;

  /// Section header for price breakdown
  ///
  /// In en, this message translates to:
  /// **'Price Breakdown'**
  String get priceBreakdown;

  /// Label for CBE account number field
  ///
  /// In en, this message translates to:
  /// **'CBE Account Number'**
  String get cbeAccountNumber;

  /// Masked CBE account number for payment transfer
  ///
  /// In en, this message translates to:
  /// **'1000XXXXXXXXXX'**
  String get cbeAccountValue;

  /// Label for transfer reference number
  ///
  /// In en, this message translates to:
  /// **'Reference'**
  String get transferReference;

  /// Label for payment amount
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get paymentAmount;

  /// Label for order quantity input
  ///
  /// In en, this message translates to:
  /// **'Quantity (kg)'**
  String get quantity;

  /// Section header for listing summary in order screen
  ///
  /// In en, this message translates to:
  /// **'Listing Summary'**
  String get listingSummary;

  /// Success message after placing an order
  ///
  /// In en, this message translates to:
  /// **'Order placed successfully!'**
  String get orderPlacedSuccess;

  /// Success message after submitting payment
  ///
  /// In en, this message translates to:
  /// **'Payment submitted successfully!'**
  String get paymentSubmittedSuccess;

  /// Success message after cancelling an order
  ///
  /// In en, this message translates to:
  /// **'Order cancelled.'**
  String get orderCancelledSuccess;

  /// Name of the bank for payments
  ///
  /// In en, this message translates to:
  /// **'Commercial Bank of Ethiopia'**
  String get bankName;

  /// Title for payment instructions screen
  ///
  /// In en, this message translates to:
  /// **'Payment Instructions'**
  String get paymentInstructions;

  /// Validation message for empty transaction ID
  ///
  /// In en, this message translates to:
  /// **'Transaction ID is required'**
  String get transactionIdRequired;

  /// Section header for order status timeline
  ///
  /// In en, this message translates to:
  /// **'Order Timeline'**
  String get orderTimeline;

  /// BUG-L5: screen reader state of an order timeline step that is finished (check icon)
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get orderTimelineStepDone;

  /// BUG-L5: screen reader state of the order timeline step the order is at (filled dot icon)
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get orderTimelineStepNow;

  /// BUG-L5: screen reader state of an order timeline step still ahead (empty circle icon)
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get orderTimelineStepLater;

  /// Ethiopian Birr currency format
  ///
  /// In en, this message translates to:
  /// **'{amount} ETB'**
  String etbCurrency(String amount);

  /// Quantity in kilograms format
  ///
  /// In en, this message translates to:
  /// **'{amount} kg'**
  String quantityKg(String amount);

  /// Label for pending orders count on home screen stats
  ///
  /// In en, this message translates to:
  /// **'Pending Orders'**
  String get pendingOrders;

  /// Label for active orders count on home screen stats
  ///
  /// In en, this message translates to:
  /// **'Active Orders'**
  String get activeOrders;

  /// Error message when a crop listing referenced by an order cannot be found locally
  ///
  /// In en, this message translates to:
  /// **'Listing not found'**
  String get listingNotFound;

  /// Message shown when a user tries to view an order they are not part of
  ///
  /// In en, this message translates to:
  /// **'You are not authorized to view this order.'**
  String get unauthorizedAccess;

  /// Title for buyer intent creation screen
  ///
  /// In en, this message translates to:
  /// **'What do you need?'**
  String get whatDoYouNeed;

  /// Subtitle for buyer intent creation screen
  ///
  /// In en, this message translates to:
  /// **'Tell us what you\'re looking for and we\'ll find matches'**
  String get whatDoYouNeedSubtitle;

  /// Button to search for matching crop listings
  ///
  /// In en, this message translates to:
  /// **'Find Matches'**
  String get findMatches;

  /// Label for quantity input on intent form
  ///
  /// In en, this message translates to:
  /// **'Quantity needed (quintals)'**
  String get quantityNeeded;

  /// Label for max price input on intent form
  ///
  /// In en, this message translates to:
  /// **'Maximum price (ETB/kg)'**
  String get maxPrice;

  /// Label for delivery destination on intent form
  ///
  /// In en, this message translates to:
  /// **'Deliver to'**
  String get deliverTo;

  /// Count of matching listings
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No matches found} =1{1 match found} other{{count} matches found}}'**
  String matchesFound(int count);

  /// Fieldway design alignment (specs/design-canvas). Match results page title; {crop} is the crop name of the buyer's request
  ///
  /// In en, this message translates to:
  /// **'Matches for {crop}'**
  String restMatchesFor(String crop);

  /// Empty state when no listings match the intent
  ///
  /// In en, this message translates to:
  /// **'No matches yet'**
  String get noMatchesYet;

  /// Badge showing how many new (not-yet-viewed) matches a buyer intent has
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new} other{{count} new}}'**
  String newMatchesCount(int count);

  /// Section title for transport suggestions
  ///
  /// In en, this message translates to:
  /// **'Suggested Transport'**
  String get suggestedTransport;

  /// Button to select a trip for transport
  ///
  /// In en, this message translates to:
  /// **'Select This Trip'**
  String get selectThisTrip;

  /// Label for total cost estimate
  ///
  /// In en, this message translates to:
  /// **'Estimated Total'**
  String get estimatedTotal;

  /// Count of available trips
  ///
  /// In en, this message translates to:
  /// **'{count} trips available'**
  String tripsAvailable(int count);

  /// Empty state when no trips match
  ///
  /// In en, this message translates to:
  /// **'No trips yet'**
  String get noTripsYet;

  /// Button to place order with selected transport
  ///
  /// In en, this message translates to:
  /// **'Place Order + Transport'**
  String get placeOrderWithTransport;

  /// Button to place order without transport
  ///
  /// In en, this message translates to:
  /// **'Place Order (no transport)'**
  String get placeOrderNoTransport;

  /// Section title for active buyer intents on home screen
  ///
  /// In en, this message translates to:
  /// **'Active Buying Intents'**
  String get activeBuyingIntents;

  /// Button to create a new buying intent
  ///
  /// In en, this message translates to:
  /// **'New Buying Intent'**
  String get newBuyingIntent;

  /// Label for crop cost in price breakdown
  ///
  /// In en, this message translates to:
  /// **'Crop Cost'**
  String get cropCostLabel;

  /// Label for transport cost in price breakdown
  ///
  /// In en, this message translates to:
  /// **'Transport Cost'**
  String get transportCostLabel;

  /// Stale data indicator
  ///
  /// In en, this message translates to:
  /// **'Updated {time} ago'**
  String syncedAgo(String time);

  /// Link to browse all crop listings
  ///
  /// In en, this message translates to:
  /// **'Browse All Listings'**
  String get browseAllListings;

  /// Link to browse all trips
  ///
  /// In en, this message translates to:
  /// **'Browse All Trips'**
  String get browseAllTrips;

  /// Confirmation after saving a buying intent
  ///
  /// In en, this message translates to:
  /// **'Saved! We\'ll notify you of new matches'**
  String get intentSaved;

  /// Caption under the Find Matches button before the intent is saved
  ///
  /// In en, this message translates to:
  /// **'Saving this request lets us alert you when new matches arrive'**
  String get intentSaveHint;

  /// Inline validation when no crop type is selected
  ///
  /// In en, this message translates to:
  /// **'Select a crop type'**
  String get selectCropTypeError;

  /// Inline validation for missing/invalid quantity
  ///
  /// In en, this message translates to:
  /// **'Enter the quantity you need'**
  String get enterQuantityError;

  /// Inline validation for an invalid max price
  ///
  /// In en, this message translates to:
  /// **'Enter a valid price or leave it empty'**
  String get enterValidPriceError;

  /// Inline validation for missing delivery woreda
  ///
  /// In en, this message translates to:
  /// **'Enter your delivery woreda'**
  String get enterDeliveryWoredaError;

  /// Helper under the max price field explaining it is optional
  ///
  /// In en, this message translates to:
  /// **'Price is optional. Leave it empty to see all prices.'**
  String get maxPriceOptionalHint;

  /// Shown instead of a max price when the request has no budget
  ///
  /// In en, this message translates to:
  /// **'Any price'**
  String get anyPrice;

  /// Chip on a match that was found via a substitute crop type
  ///
  /// In en, this message translates to:
  /// **'Similar crop'**
  String get similarCrop;

  /// Chip on a match priced within the buyer's budget
  ///
  /// In en, this message translates to:
  /// **'Within budget'**
  String get withinBudget;

  /// Chip on a match priced in the near-miss band over budget
  ///
  /// In en, this message translates to:
  /// **'Slightly over budget'**
  String get slightlyOverBudget;

  /// Chip on a match whose listing covers the full quantity needed
  ///
  /// In en, this message translates to:
  /// **'Covers full quantity'**
  String get coversFullQuantity;

  /// Chip on a match whose listing covers only part of the quantity needed
  ///
  /// In en, this message translates to:
  /// **'Partial quantity'**
  String get partialQuantity;

  /// Chip on a match close to the buyer's delivery destination
  ///
  /// In en, this message translates to:
  /// **'Near you'**
  String get nearYou;

  /// Menu action to delete a buying request
  ///
  /// In en, this message translates to:
  /// **'Delete Request'**
  String get deleteRequest;

  /// Confirmation dialog before deleting a buying request
  ///
  /// In en, this message translates to:
  /// **'Delete this buying request? You will stop receiving match alerts for it.'**
  String get deleteRequestConfirm;

  /// Snackbar after a buying request is deleted
  ///
  /// In en, this message translates to:
  /// **'Request deleted'**
  String get requestDeleted;

  /// Menu action to mark a buying request as fulfilled
  ///
  /// In en, this message translates to:
  /// **'Mark as Fulfilled'**
  String get markFulfilled;

  /// Snackbar after a buying request is marked fulfilled
  ///
  /// In en, this message translates to:
  /// **'Request marked as fulfilled'**
  String get requestFulfilled;

  /// Helper showing the quintal equivalent of a kg quantity
  ///
  /// In en, this message translates to:
  /// **'= {count} quintals'**
  String quintalEquivalent(String count);

  /// Design canvas page M (specs/design-canvas): kilograms lead everywhere and the quintals follow in parentheses, in smaller muted text ("2,800 kg left (28 quintals)"). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'({count} quintals)'**
  String quintalsInParens(String count);

  /// Exactly 100 kg: the singular of quintalsInParens. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'(1 quintal)'**
  String get oneQuintalInParens;

  /// Error under the order quantity field when the buyer asks for more kg than the listing has
  ///
  /// In en, this message translates to:
  /// **'Only {available} kg available. Enter a smaller quantity.'**
  String orderQuantityExceedsStock(String available);

  /// BUG-20. am and om machine drafted, native review owed. Place order: helper under the empty quantity field naming how many kg can be ordered (the listing's stock, or the chosen truck's room when smaller); a grouped number
  ///
  /// In en, this message translates to:
  /// **'{available} kg available'**
  String orderQuantityAvailable(String available);

  /// BUG-26. am and om machine drafted, native review owed. Create and edit crop listing: warning (it does not block Save) under the price when the price per kg is 500 ETB or more, which usually means the farmer typed a price per quintal (100 kg)
  ///
  /// In en, this message translates to:
  /// **'This price is for 1 kg and looks very high. If you typed the price of a quintal, divide it by 100.'**
  String get cropFormPriceHighWarning;

  /// BUG-39. am and om machine drafted, native review owed. My Crops: title of the empty state of a status tab (active, reserved, sold) that has no listing while other tabs have some; nobody searched
  ///
  /// In en, this message translates to:
  /// **'No listings here'**
  String get myCropsSegmentEmpty;

  /// BUG-39. am and om machine drafted, native review owed. My Crops: line under myCropsSegmentEmpty
  ///
  /// In en, this message translates to:
  /// **'Listings with this status show here.'**
  String get myCropsSegmentEmptyHint;

  /// Label for the optional delivery-deadline field on the create-intent screen
  ///
  /// In en, this message translates to:
  /// **'Needed by (optional)'**
  String get neededByDate;

  /// Helper under the needed-by-date field
  ///
  /// In en, this message translates to:
  /// **'We\'ll prefer transport that can deliver in time'**
  String get neededByDateHint;

  /// Placeholder for an unset date field
  ///
  /// In en, this message translates to:
  /// **'Select date'**
  String get selectDate;

  /// Button to clear the selected needed-by date
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearDate;

  /// Badge text for new matches
  ///
  /// In en, this message translates to:
  /// **'New matches available!'**
  String get newMatchesAvailable;

  /// Quick action label for buyer to find crops
  ///
  /// In en, this message translates to:
  /// **'Find Crops'**
  String get findCrops;

  /// Quick action label for buyers to find available trips
  ///
  /// In en, this message translates to:
  /// **'Find Trips'**
  String get findTrips;

  /// Total label in price breakdown
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get totalLabel;

  /// Button label to start a matched trip
  ///
  /// In en, this message translates to:
  /// **'Start Trip'**
  String get startTrip;

  /// Confirmation dialog text for starting a trip
  ///
  /// In en, this message translates to:
  /// **'Start this trip? You are confirming pickup.'**
  String get startTripConfirmation;

  /// Success message after starting a trip
  ///
  /// In en, this message translates to:
  /// **'Trip started! Drive safe.'**
  String get tripStartedSuccess;

  /// Button label to mark a trip as delivered
  ///
  /// In en, this message translates to:
  /// **'Mark Delivered'**
  String get markDelivered;

  /// Confirmation dialog text for marking delivery
  ///
  /// In en, this message translates to:
  /// **'Mark as delivered? Confirm drop-off.'**
  String get markDeliveredConfirmation;

  /// Success message after confirming delivery
  ///
  /// In en, this message translates to:
  /// **'Delivery confirmed!'**
  String get tripDeliveredSuccess;

  /// Hero card text when trip is posted but not matched
  ///
  /// In en, this message translates to:
  /// **'Waiting for match...'**
  String get waitingForMatch;

  /// Hero card text when trip is in transit
  ///
  /// In en, this message translates to:
  /// **'Heading to {destination}'**
  String headingTo(String destination);

  /// Button label to post another trip after delivery
  ///
  /// In en, this message translates to:
  /// **'Post Next Trip'**
  String get postNextTrip;

  /// Label for recent route chips section
  ///
  /// In en, this message translates to:
  /// **'Recent Routes'**
  String get recentRoutes;

  /// Hero card text when trucker has no trips
  ///
  /// In en, this message translates to:
  /// **'No active trip'**
  String get noActiveTrip;

  /// CTA button label for idle trucker
  ///
  /// In en, this message translates to:
  /// **'Post a Trip'**
  String get postATrip;

  /// Button label to repeat a previous trip
  ///
  /// In en, this message translates to:
  /// **'Repeat Last Trip'**
  String get repeatLastTrip;

  /// Label for quick-fill route chips on create trip screen
  ///
  /// In en, this message translates to:
  /// **'Quick Fill'**
  String get quickFill;

  /// Generic error title
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get somethingWentWrong;

  /// Error subtitle suggesting user retry
  ///
  /// In en, this message translates to:
  /// **'Please check your connection and try again.'**
  String get checkConnectionRetry;

  /// Quick action label for creating a new crop listing
  ///
  /// In en, this message translates to:
  /// **'Sell Crops'**
  String get sellCrops;

  /// Farmer-specific banner headline prompting crop listing
  ///
  /// In en, this message translates to:
  /// **'SELL YOUR HARVEST'**
  String get sellYourHarvest;

  /// Farmer-specific banner subtitle
  ///
  /// In en, this message translates to:
  /// **'List your crops and reach buyers directly'**
  String get tapToListCrops;

  /// Sync status badge when data is up to date
  ///
  /// In en, this message translates to:
  /// **'All sent'**
  String get synced;

  /// Sync status badge when device is offline
  ///
  /// In en, this message translates to:
  /// **'No network'**
  String get offline;

  /// Subtitle for failed sync notification
  ///
  /// In en, this message translates to:
  /// **'{count} could not be sent'**
  String syncFailureCount(int count);

  /// Subtitle for pending sync notification
  ///
  /// In en, this message translates to:
  /// **'{count} waiting to be sent'**
  String syncPendingCount(int count);

  /// Create crop listing (F-3): live line under the quantity (quintals) and price (ETB per kg): what the whole listing sells for, then the price per kg as a price per quintal (100 kg); both are grouped numbers
  ///
  /// In en, this message translates to:
  /// **'Total: {total} ETB ({perQuintal} ETB per quintal)'**
  String cropFormTotalLine(String total, String perQuintal);

  /// Logout dialog (E-1): changes made on this phone that are still in the sync queue; logging out deletes them (shared-device protection)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change on this phone is not sent yet. Logging out deletes it.} other{{count} changes on this phone are not sent yet. Logging out deletes them.}}'**
  String logoutUnsentChanges(int count);

  /// Logout dialog (E-1): buyer payments started offline that wait on this phone; logging out cancels them, no money has moved
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 payment waiting to be sent will be cancelled.} other{{count} payments waiting to be sent will be cancelled.}}'**
  String logoutUnpaidPayments(int count);

  /// Logout dialog (E-1), offline: logout clears the offline login, so signing in again needs a connection
  ///
  /// In en, this message translates to:
  /// **'You are offline. Logging in again will need internet.'**
  String get logoutOfflineNeedsInternet;

  /// Logout dialog (E-1): the button that logs out although changes are not sent yet
  ///
  /// In en, this message translates to:
  /// **'Log out anyway'**
  String get logoutAnyway;

  /// Snackbar (E-5) after an order, a crop listing or an answer to an order was saved while the phone had no network: it waits in the sync queue
  ///
  /// In en, this message translates to:
  /// **'Saved on your phone. It will be sent when you have network.'**
  String get savedOnPhoneWillSend;

  /// BUG-34 (persona sim 2026-11-19). Sync sheet, under the header, after a sync run that ended without an error but left changes in the queue (a listing whose photo upload failed): replaces 'Sync Complete'. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change is still waiting. It will be sent again by itself.} other{{count} changes are still waiting. They will be sent again by themselves.}}'**
  String syncStillWaiting(int count);

  /// BUG-36 (persona sim 2026-11-19). My Crops card status and crop detail pill, with an upload icon, for the farmer's own listing whose create or edit is still in this phone's sync queue: replaces 'Active'. Short. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Not sent yet'**
  String get listingNotSentYet;

  /// BUG-36 (persona sim 2026-11-19). Crop detail, farmer's own listing, under the 'Not sent yet' pill: the new listing or the edit is on the phone only. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone only. Buyers will see it once it is sent.'**
  String get listingNotSentYetNote;

  /// BUG-36 (persona sim 2026-11-19). My Crops, note under the list when a listing is marked 'Not sent yet' (the listingNotSentYet text, quoted). am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Listings marked \"Not sent yet\" are saved on this phone only. Buyers see them once they are sent.'**
  String get myCropsNotSentNote;

  /// FUP-541. My Trips, note under the list when one of the trucker's own trips is marked 'Not sent yet' (the listingNotSentYet text, quoted): its create or status change is still in this phone's queue. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Trips marked \"Not sent yet\" are saved on this phone only. Buyers see them once they are sent.'**
  String get myTripsNotSentNote;

  /// FUP-541. My Trips, note under the list when one of the trucker's own trips has a cancel (or another status change) still in this phone's queue: the trip keeps its status and shows a small 'Not sent yet' mark (the listingNotSentYet text, quoted). Neutral: the trip is on the server and buyers see it as before until the change goes out. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Changes marked \"Not sent yet\" are saved on this phone. They are sent when the phone has network.'**
  String get myTripsChangeNotSentNote;

  /// FUP-693. My Crops and My Trips card status, crop and trip detail pill, with an error icon, for the farmer's own listing or the trucker's own trip whose create was refused for good (a code such as CROP_VALIDATION or TRIP_VALIDATION) and is kept on the phone: replaces 'Active' or 'Open'. Buyers never saw it. Short. am and om machine drafted, native review owed (FUP-711)
  ///
  /// In en, this message translates to:
  /// **'Not accepted'**
  String get listingNotAccepted;

  /// FUP-693. Crop detail, farmer's own listing, under the 'Not accepted' pill: its create was refused for good, Delete only takes it off the phone. am and om machine drafted, native review owed (FUP-711)
  ///
  /// In en, this message translates to:
  /// **'This listing was not accepted, so buyers do not see it. Delete it and post it again.'**
  String get listingNotAcceptedNote;

  /// FUP-693. Trip detail, trucker's own trip, under the 'Not accepted' pill: its create was refused for good, Cancel only takes it off the phone. am and om machine drafted, native review owed (FUP-711)
  ///
  /// In en, this message translates to:
  /// **'This trip was not accepted, so buyers do not see it. Cancel it and post it again.'**
  String get tripNotAcceptedNote;

  /// FUP-693. My Crops, note under the list when a listing is marked 'Not accepted' (the listingNotAccepted text, quoted). am and om machine drafted, native review owed (FUP-711)
  ///
  /// In en, this message translates to:
  /// **'Buyers do not see listings marked \"Not accepted\". Delete such a listing and post it again.'**
  String get myCropsNotAcceptedNote;

  /// FUP-693. My Trips, note under the list when a trip is marked 'Not accepted' (the listingNotAccepted text, quoted). am and om machine drafted, native review owed (FUP-711)
  ///
  /// In en, this message translates to:
  /// **'Buyers do not see trips marked \"Not accepted\". Cancel such a trip and post it again.'**
  String get myTripsNotAcceptedNote;

  /// BUG-35 (persona sim 2026-11-19). Login error on a phone that is online but the server did not answer in time, and that has never logged in before (no offline login possible). Not the 'log in online first' text. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'The network is too slow right now. Move to a place with better signal and try again.'**
  String get authNetworkTooSlow;

  /// Snackbar (E-5) after the farmer accepted an order with a network
  ///
  /// In en, this message translates to:
  /// **'You accepted the order.'**
  String get orderAcceptedSent;

  /// Snackbar (E-5) after the farmer declined an order with a network; the buyer is refunded
  ///
  /// In en, this message translates to:
  /// **'You declined the order. The buyer gets the money back.'**
  String get orderRejectedSent;

  /// Home, At a glance (E-6): the tiles' counts and amounts failed to load; shown with Retry instead of zeros
  ///
  /// In en, this message translates to:
  /// **'These numbers could not be loaded.'**
  String get homeTilesLoadFailed;

  /// Home, Action needed (E-6): the orders waiting for the user failed to load; shown with Retry instead of no card
  ///
  /// In en, this message translates to:
  /// **'Could not check for orders that need you.'**
  String get homeActionNeededLoadFailed;

  /// Deliveries tab (E-6): the list failed to load; shown with Retry, unlike the empty state 'No deliveries yet'
  ///
  /// In en, this message translates to:
  /// **'Your deliveries could not be loaded.'**
  String get deliveriesLoadFailed;

  /// Payment notification title with status. {status} is the localized payment status label, not the enum name
  ///
  /// In en, this message translates to:
  /// **'{status} payment'**
  String paymentStatusTitle(String status);

  /// Navigation tab label for farmer's crop listings
  ///
  /// In en, this message translates to:
  /// **'My Crops'**
  String get myCrops;

  /// Tab label for browsing all crop listings
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get browseAll;

  /// Tab label for buyer's saved buying intents
  ///
  /// In en, this message translates to:
  /// **'My Requests'**
  String get myRequests;

  /// Instructions on forgot password screen
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number to receive a verification code'**
  String get enterPhoneForReset;

  /// Button to send password reset code
  ///
  /// In en, this message translates to:
  /// **'Send Reset Code'**
  String get sendResetCode;

  /// Message after reset code sent
  ///
  /// In en, this message translates to:
  /// **'Verification code sent to your phone'**
  String get resetCodeSent;

  /// Instructions on reset password screen
  ///
  /// In en, this message translates to:
  /// **'Enter the verification code sent to your phone'**
  String get enterResetCode;

  /// Label for verification code field
  ///
  /// In en, this message translates to:
  /// **'Verification Code'**
  String get verificationCode;

  /// Label for new password field
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get newPassword;

  /// Label for confirm new password field
  ///
  /// In en, this message translates to:
  /// **'Confirm New Password'**
  String get confirmNewPassword;

  /// Button to reset password
  ///
  /// In en, this message translates to:
  /// **'Reset Password'**
  String get resetPassword;

  /// Success message after password reset
  ///
  /// In en, this message translates to:
  /// **'Password reset successful! You can now log in.'**
  String get passwordResetSuccess;

  /// Validation error for empty code
  ///
  /// In en, this message translates to:
  /// **'Verification code is required'**
  String get codeRequired;

  /// Validation error for short password
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 8 characters'**
  String get passwordTooShort;

  /// Hint text shown in the place selector typeahead field
  ///
  /// In en, this message translates to:
  /// **'Search woreda or town'**
  String get placeSearchHint;

  /// Shown under the place selector when a query matches no place; the user may still submit the free text they typed
  ///
  /// In en, this message translates to:
  /// **'No match — you can use what you typed'**
  String get placeNoResults;

  /// Accessibility label for the place selector results list
  ///
  /// In en, this message translates to:
  /// **'Place results'**
  String get placeResultsLabel;

  /// Title of the messages inbox / conversations list
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get messages;

  /// Empty state title on the messages inbox
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noConversationsYet;

  /// Empty state hint on the messages inbox
  ///
  /// In en, this message translates to:
  /// **'Your conversations with farmers, truckers and buyers will appear here.'**
  String get noConversationsHint;

  /// Empty state inside a conversation thread
  ///
  /// In en, this message translates to:
  /// **'No messages yet. Start the conversation below.'**
  String get noMessagesInThread;

  /// Placeholder for the chat message input field
  ///
  /// In en, this message translates to:
  /// **'Type a message…'**
  String get typeAMessage;

  /// Send button label for the chat composer
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// Action that opens an in-app chat with a counterparty
  ///
  /// In en, this message translates to:
  /// **'Send a message'**
  String get sendMessage;

  /// Short button label to open a chat
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get messageContact;

  /// Action to chat with the farmer
  ///
  /// In en, this message translates to:
  /// **'Message Farmer'**
  String get messageFarmer;

  /// Action to chat with the trucker
  ///
  /// In en, this message translates to:
  /// **'Message Trucker'**
  String get messageTrucker;

  /// Action to chat with the buyer
  ///
  /// In en, this message translates to:
  /// **'Message Buyer'**
  String get messageBuyer;

  /// Generic contact button / sheet title
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get contact;

  /// ESC-48: shown where Call, Copy and Message are hidden because the order's payment is not yet held in escrow (crop and trip detail, closed chat threads, an order before payment)
  ///
  /// In en, this message translates to:
  /// **'Contact opens after payment is held in escrow.'**
  String get contactAfterEscrowNote;

  /// ESC-48: shown on a funded order before the farmer accepts it, where Call, Copy and Message are still hidden
  ///
  /// In en, this message translates to:
  /// **'Contact opens once the farmer accepts the order.'**
  String get contactAfterAcceptNote;

  /// ESC-48: order detail button that opens Call, Copy and Message for the order's buyer
  ///
  /// In en, this message translates to:
  /// **'Contact Buyer'**
  String get contactBuyer;

  /// ESC-48: order detail button that opens Call, Copy and Message for the order's trucker
  ///
  /// In en, this message translates to:
  /// **'Contact Trucker'**
  String get contactTrucker;

  /// ESC-48: shown in a chat thread whose order was cancelled, rejected or refunded, and when a message is refused because contact is not open
  ///
  /// In en, this message translates to:
  /// **'Contact is closed for this conversation.'**
  String get contactClosedNote;

  /// Title of the in-app banner shown when a chat message arrives
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get newMessage;

  /// Banner title when several chat messages arrive at once
  ///
  /// In en, this message translates to:
  /// **'{count} new messages'**
  String newMessagesCount(int count);

  /// Fallback label for a chat linked to a crop listing
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get messageContextCrop;

  /// Fallback label for a chat linked to a trip
  ///
  /// In en, this message translates to:
  /// **'Trip'**
  String get messageContextTrip;

  /// Fallback label for a chat linked to an order
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get messageContextOrder;

  /// Fallback label for a chat linked to a delivery
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get messageContextDelivery;

  /// Shown when tapping a chat's linked crop/trip that can't be loaded (offline / not synced / not visible)
  ///
  /// In en, this message translates to:
  /// **'Details aren\'t available right now'**
  String get contextUnavailable;

  /// Shown when the server needs a fresh password before a high-value money action (AUTH_040)
  ///
  /// In en, this message translates to:
  /// **'For your safety, confirm it\'s you before this payment.'**
  String get stepUpRequiredMessage;

  /// Explanation when a payment is blocked until the buyer verifies their Fayda ID (ORDER_KYC_REQUIRED)
  ///
  /// In en, this message translates to:
  /// **'Payments above 10,000 ETB need a verified Fayda ID. Verify with Fayda and your payment is sent right after.'**
  String get kycRequiredFaydaMessage;

  /// Explanation when a payment is blocked because the buyer's phone is not verified (ORDER_KYC_REQUIRED)
  ///
  /// In en, this message translates to:
  /// **'Your phone number is not verified yet, so this payment was not sent. Verify with Fayda and your payment is sent right after.'**
  String get kycRequiredPhoneMessage;

  /// Title of the dialog shown when a payment needs identity verification
  ///
  /// In en, this message translates to:
  /// **'Verification needed'**
  String get kycRequiredTitle;

  /// Rate limit message with a retry countdown
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Try again in {seconds} seconds.'**
  String authRateLimitRetryIn(int seconds);

  /// OTP verification error AUTH_012
  ///
  /// In en, this message translates to:
  /// **'That code is wrong or has expired. Check the SMS or request a new code.'**
  String get otpInvalidOrExpired;

  /// Title of the registration OTP screen
  ///
  /// In en, this message translates to:
  /// **'Confirm your phone'**
  String get otpVerificationTitle;

  /// OTP screen explanation with the destination phone number
  ///
  /// In en, this message translates to:
  /// **'We sent a 6-digit code by SMS to {phone}.'**
  String otpSentTo(String phone);

  /// Hint text inside the OTP input
  ///
  /// In en, this message translates to:
  /// **'6-digit code'**
  String get otpCodeHint;

  /// OTP expiry time notice
  ///
  /// In en, this message translates to:
  /// **'The code expires at {time}.'**
  String otpExpiresAt(String time);

  /// Password step-up dialog (AUTH_040) when the action is a dispute, not a payment (FUP-77)
  ///
  /// In en, this message translates to:
  /// **'For your safety, confirm it\'s you before this dispute is sent.'**
  String get stepUpDisputeMessage;

  /// Fayda step-up dialog (AUTH_041) when the action is a dispute, not a payment (FUP-77)
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you with Fayda to send this dispute. You may also be asked for your password.'**
  String get faydaStepUpDisputeMessage;

  /// Fayda step-up dialog (AUTH_041): this payment needs a fresh Fayda login instead of the password. No amount: the server asks for it above 10,000 ETB and may ask at any amount
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you with Fayda to continue with this payment. You may also be asked for your password.'**
  String get faydaStepUpMessage;

  /// Title of the step-up re-authentication dialog
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you'**
  String get stepUpTitle;

  /// Read-only phone shown in the step-up dialog
  ///
  /// In en, this message translates to:
  /// **'Phone: {phone}'**
  String stepUpPhoneLabel(String phone);

  /// Confirm button in the step-up dialog
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get stepUpConfirm;

  /// Step-up dialog error when offline
  ///
  /// In en, this message translates to:
  /// **'You need internet to confirm. Connect and try again.'**
  String get stepUpOfflineError;

  /// Snackbar after a successful step-up re-authentication
  ///
  /// In en, this message translates to:
  /// **'Confirmed. Retrying your payment.'**
  String get stepUpDone;

  /// Password step-up dialog (AUTH_040) when the action is neither a payment nor a dispute: a farmer or trucker dropping out of an accepted order, deleting the account, or several kinds waiting together (FUP-167, FUP-181). am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'For your safety, confirm it\'s you before you continue.'**
  String get stepUpOtherMessage;

  /// Fayda step-up dialog (AUTH_041) when the waiting action is not a payment or a dispute (FUP-181). am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you with Fayda to continue. You may also be asked for your password.'**
  String get faydaStepUpOtherMessage;

  /// Snackbar after a successful background step-up for an action that is not a payment (a dispute, a drop-out), FUP-181. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Confirmed. Trying again.'**
  String get stepUpDoneRetrying;

  /// Fayda callback state mismatch or FAYDA_002
  ///
  /// In en, this message translates to:
  /// **'The Fayda session expired. Please start verification again.'**
  String get faydaStateMismatch;

  /// Shown on the Fayda verification screen when the app came back from the browser but the Fayda result has not arrived yet
  ///
  /// In en, this message translates to:
  /// **'Still waiting for Fayda. Finish in the browser and you will be brought back here.'**
  String get faydaStillWaiting;

  /// Success message after linking Fayda from the profile
  ///
  /// In en, this message translates to:
  /// **'Your Fayda ID is now linked to your account.'**
  String get faydaLinkSuccess;

  /// Profile menu subtitle under Verify with Fayda
  ///
  /// In en, this message translates to:
  /// **'Needed for payments above 10,000 ETB'**
  String get faydaNotVerifiedSubtitle;

  /// Profile toggle title for the app lock setting
  ///
  /// In en, this message translates to:
  /// **'App lock'**
  String get appLockTitle;

  /// Profile toggle subtitle for the app lock setting
  ///
  /// In en, this message translates to:
  /// **'Ask for your fingerprint or phone PIN when opening the app'**
  String get appLockSubtitle;

  /// Title on the app lock screen
  ///
  /// In en, this message translates to:
  /// **'WeredaConnect is locked'**
  String get appLockLockedTitle;

  /// Unlock button on the app lock screen
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get appLockUnlock;

  /// System prompt reason when unlocking the app
  ///
  /// In en, this message translates to:
  /// **'Unlock WeredaConnect'**
  String get appLockReason;

  /// System prompt reason before confirming a delivery by QR
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you to accept this delivery'**
  String get qrConfirmAuthReason;

  /// Shown when device authentication fails before QR delivery confirm
  ///
  /// In en, this message translates to:
  /// **'Could not confirm it\'s you. The delivery was not confirmed.'**
  String get qrConfirmAuthFailed;

  /// Registration Fayda step: shown after the automatic retries to reach Fayda all failed (FAYDA_003 or no connection)
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t reach Fayda, even after several tries. Check your internet connection and try again in a few minutes.'**
  String get faydaRegistrationUnavailable;

  /// Shown on web when the live Fayda provider does not accept the web callback, so verification must happen in the mobile app
  ///
  /// In en, this message translates to:
  /// **'Fayda verification isn\'t available in the browser yet. Please use the WeredaConnect mobile app.'**
  String get faydaUnavailableOnWeb;

  /// Registration Fayda step: the Fayda login page could not be opened in the browser
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t open the Fayda page. Please try again.'**
  String get faydaCouldNotOpen;

  /// AUTH_021: registration was sent without a valid Fayda verification token; the user is sent back to the Fayda step
  ///
  /// In en, this message translates to:
  /// **'Your Fayda verification is missing or has expired. Please verify with Fayda again to finish creating your account.'**
  String get faydaRequiredToRegister;

  /// Registration Fayda step: shown under the spinner while an automatic retry runs
  ///
  /// In en, this message translates to:
  /// **'Still trying to reach Fayda ({attempt}/{total})...'**
  String faydaRetrying(int attempt, int total);

  /// KYC dialog when the farmer's phone is not verified (buyer cannot fix it)
  ///
  /// In en, this message translates to:
  /// **'The farmer\'s phone number is not verified yet, so this payment was not sent. You can pay once the farmer verifies it.'**
  String get kycFarmerPhoneMessage;

  /// KYC dialog when the farmer has no verified Fayda ID (buyer cannot fix it)
  ///
  /// In en, this message translates to:
  /// **'Payments above 10,000 ETB need the farmer to have a verified Fayda ID too, so this payment was not sent. You can pay once the farmer verifies.'**
  String get kycFarmerFaydaMessage;

  /// Error text when the KYC gate refused a payment because the farmer (not the buyer) must verify their phone or Fayda ID first (ORDER_KYC_REQUIRED farmer_phone or farmer_fayda); offers no Fayda action to the buyer
  ///
  /// In en, this message translates to:
  /// **'The farmer\'s identity is not verified yet, so this payment was not sent. You can pay once the farmer verifies.'**
  String get kycFarmerNotVerifiedMessage;

  /// KYC dialog and error text when the server names a verification reason this app version does not know. Explains only, no Fayda action (FUP-83)
  ///
  /// In en, this message translates to:
  /// **'This payment was not sent because an identity check is still missing. Update the app or contact support to see what is needed.'**
  String get kycUnknownReasonMessage;

  /// KYC dialog when the server could not run the identity check
  ///
  /// In en, this message translates to:
  /// **'We could not check identity verification right now, so this payment was not sent. Please try again later.'**
  String get kycUnavailableMessage;

  /// Snackbar after the Fayda check for a payment was cancelled or failed
  ///
  /// In en, this message translates to:
  /// **'Payment not sent. Your identity was not verified.'**
  String get kycPaymentNotSent;

  /// Snackbar after a KYC-rejected queued payment was sent again following Fayda verification
  ///
  /// In en, this message translates to:
  /// **'Identity verified. Your payment will be sent again.'**
  String get kycPaymentResubmitted;

  /// Snackbar after verification when the rejected payment could not be sent again automatically
  ///
  /// In en, this message translates to:
  /// **'Identity verified. Open the order and submit the payment again.'**
  String get kycVerifiedPayAgain;

  /// Fayda verification screen opened from a blocked payment
  ///
  /// In en, this message translates to:
  /// **'Confirm it\'s you with Fayda. Use the Fayda ID that belongs to this account, and your payment continues right after.'**
  String get faydaPaymentPrompt;

  /// Fayda verification screen opened from the profile (link an existing account)
  ///
  /// In en, this message translates to:
  /// **'Link your Fayda ID to this account. Use your own Fayda ID: it must match this account\'s phone number.'**
  String get faydaLinkPrompt;

  /// Snackbar when Fayda verification for a payment succeeded
  ///
  /// In en, this message translates to:
  /// **'Identity verified. Continuing your payment...'**
  String get faydaPaymentContinues;

  /// FAYDA_005: the account already holds a different Fayda ID
  ///
  /// In en, this message translates to:
  /// **'This Fayda ID does not match the one on your account. Verify with your own Fayda ID.'**
  String get faydaIdMismatch;

  /// FAYDA_006: the Fayda ID's phone number is not the account's phone
  ///
  /// In en, this message translates to:
  /// **'The phone number on this Fayda ID does not match your account. Verify with your own Fayda ID.'**
  String get faydaPhoneMismatch;

  /// FAYDA_007: nothing ties the Fayda ID to this account (no phone number released)
  ///
  /// In en, this message translates to:
  /// **'We could not confirm this Fayda ID belongs to your account. Verify with the Fayda ID registered to your phone number.'**
  String get faydaIdentityUnconfirmed;

  /// Fayda screen (payment blocked for an unverified phone): the Fayda ID matched but Fayda did not prove the account's phone
  ///
  /// In en, this message translates to:
  /// **'Your Fayda ID is confirmed, but Fayda does not list this account\'s phone number, so your phone is still not verified. The payment was not sent.'**
  String get kycPhoneNotProven;

  /// Live payment screen: the button that sends the payment and opens Telebirr (ESC-44)
  ///
  /// In en, this message translates to:
  /// **'Pay with Telebirr'**
  String get payWithTelebirr;

  /// Live payment screen: what happens when the buyer pays (ESC-44)
  ///
  /// In en, this message translates to:
  /// **'You will pay {amount} in Telebirr. When you finish, come back to this app. The payment is confirmed automatically.'**
  String telebirrLivePayInstructions(String amount);

  /// Title of the order's Telebirr checkout screen (ESC-44)
  ///
  /// In en, this message translates to:
  /// **'Telebirr payment'**
  String get orderCheckoutTitle;

  /// Checkout screen: the payment is still queued on the phone (offline, or waiting for a step-up)
  ///
  /// In en, this message translates to:
  /// **'Your payment is waiting to be sent. Telebirr opens once it reaches the server.'**
  String get orderCheckoutWaitingToSend;

  /// Checkout screen: until when the open Telebirr payment can be finished
  ///
  /// In en, this message translates to:
  /// **'You can finish this payment in Telebirr until {time}.'**
  String orderCheckoutOpenUntil(String time);

  /// Checkout screen: the Telebirr payment page expired unpaid
  ///
  /// In en, this message translates to:
  /// **'This Telebirr payment page has closed. Start a new one to pay.'**
  String get orderCheckoutWindowClosed;

  /// Checkout screen button: open a new Telebirr payment after the old page expired
  ///
  /// In en, this message translates to:
  /// **'Start a new Telebirr payment'**
  String get orderCheckoutStartNew;

  /// Checkout screen button: read the order's payment status again
  ///
  /// In en, this message translates to:
  /// **'Check payment status'**
  String get orderCheckoutCheckAgain;

  /// Checkout screen: automatic checks stopped and no payment arrived yet
  ///
  /// In en, this message translates to:
  /// **'We have not received the payment yet. If you paid, tap Check payment status.'**
  String get orderCheckoutStillWaiting;

  /// ESCROW_030: the payment time ran out (20 hours after the payment was submitted)
  ///
  /// In en, this message translates to:
  /// **'The time to pay for this order has run out. The order will be marked as failed, then you can pay again.'**
  String get orderCheckoutTimeRanOut;

  /// ESCROW_030: the order is no longer waiting for payment (cancelled or rejected)
  ///
  /// In en, this message translates to:
  /// **'This order is no longer waiting for payment.'**
  String get orderCheckoutNotWaiting;

  /// ESCROW_030 (422): the order cannot be paid online
  ///
  /// In en, this message translates to:
  /// **'This order can\'t be paid online. Contact support.'**
  String get orderCheckoutNotPayableOnline;

  /// ESCROW_031: no Telebirr page here (mock payments); the app waits for the automatic confirmation
  ///
  /// In en, this message translates to:
  /// **'Payments are confirmed automatically here. Checking your order...'**
  String get orderCheckoutConfirmedAutomatically;

  /// ESCROW_032: a Telebirr payment is being set up, or its answer was lost; blocked until the old page expires
  ///
  /// In en, this message translates to:
  /// **'A Telebirr payment for this order is being set up or was interrupted. If you already paid, it will be confirmed here. Otherwise try again later (it can take up to 2 hours).'**
  String get orderCheckoutAlreadyOpen;

  /// ESCROW_013: Telebirr refused or did not answer when opening the payment
  ///
  /// In en, this message translates to:
  /// **'Telebirr could not start the payment. If you already paid, it will be confirmed here. Otherwise try again.'**
  String get orderCheckoutGatewayProblem;

  /// ESCROW_033: the order is not on the server
  ///
  /// In en, this message translates to:
  /// **'This order is not on the server yet. Try again once it has synced.'**
  String get orderCheckoutOrderMissing;

  /// Checkout screen: the order moved to payment_failed
  ///
  /// In en, this message translates to:
  /// **'This payment could not be confirmed in time. You can pay again.'**
  String get orderCheckoutPaymentFailed;

  /// Checkout screen: the server refused the payment (or the KYC gate held it until the buyer verifies), so it was not sent
  ///
  /// In en, this message translates to:
  /// **'Your payment was not sent. If you were asked to verify your identity, it is sent again once you do; otherwise open the order to pay again.'**
  String get orderCheckoutNotSent;

  /// Shown when the buyer comes back from Telebirr and the app checks the payment
  ///
  /// In en, this message translates to:
  /// **'Checking your payment...'**
  String get orderCheckoutCheckingPayment;

  /// Live payments: the order total is outside what one Telebirr payment takes (ORDER_PAYMENT_TOTAL_OUT_OF_RANGE, or ORDER_VALIDATION from servers before FUP-22; ESCROW_001 from the checkout)
  ///
  /// In en, this message translates to:
  /// **'Telebirr takes 100 to 500,000 ETB in one payment. This order\'s total is outside that, so it can\'t be paid with Telebirr.'**
  String get paymentTotalOutOfRange;

  /// Live payments: the server refused the chosen payment method (ORDER_PAYMENT_METHOD_UNAVAILABLE, FUP-20; a bank transfer or any method other than Telebirr); only Telebirr can fund an order until CBE verification exists
  ///
  /// In en, this message translates to:
  /// **'This payment method isn\'t available yet. Pay with Telebirr.'**
  String get paymentMethodUnavailable;

  /// Order detail button (buyer, payment submitted): open the order's Telebirr checkout
  ///
  /// In en, this message translates to:
  /// **'Continue payment'**
  String get continuePayment;

  /// Order detail button (buyer, payment failed): pay the order again
  ///
  /// In en, this message translates to:
  /// **'Pay again'**
  String get payAgain;

  /// Order detail row (all roles, accepted order): the time by which the crops must be collected; after it the buyer may cancel (ESC-06)
  ///
  /// In en, this message translates to:
  /// **'Collect by'**
  String get orderPickupDeadline;

  /// Order detail notice to the buyer: the accepted order was not picked up by its deadline, so it may be cancelled for a full refund (ESC-06)
  ///
  /// In en, this message translates to:
  /// **'The crops were not collected in time. You can cancel this order and get all your money back.'**
  String get orderTransportFailedBuyerHint;

  /// Order detail notice to the farmer and the trucker: the accepted order was not picked up by its deadline, so the buyer may cancel it (ESC-06)
  ///
  /// In en, this message translates to:
  /// **'The crops were not collected in time. The buyer can now cancel this order.'**
  String get orderTransportFailedPartyHint;

  /// Cancel dialog body when the buyer cancels an accepted order after a transport failure (ESC-06)
  ///
  /// In en, this message translates to:
  /// **'You get back everything you paid, including transport and the platform commission.'**
  String get cancelOrderTransportFailedBody;

  /// The server refused to cancel an order (ORDER_CANCEL_NOT_ALLOWED) because a dispute froze or decided its payment, or it is being settled (FUP-77; reasons payment_disputed and payment_settling, FUP-180)
  ///
  /// In en, this message translates to:
  /// **'This order can\'t be cancelled now because its payment is under dispute or being settled. Wait for the outcome or contact support.'**
  String get errorOrderCancelPaymentBusy;

  /// The server refused to cancel an order (ORDER_CANCEL_NOT_ALLOWED, reason payment_held) because its payment is held for review by the platform team (FUP-180). Neutral wording: never mention fraud or blame
  ///
  /// In en, this message translates to:
  /// **'This order can\'t be cancelled now because our team is checking its payment. Wait until the check is done or contact support.'**
  String get errorOrderCancelPaymentHeld;

  /// The server (ORDER_CANCEL_NOT_ALLOWED) or the app refused to cancel an accepted order: its pickup deadline has not passed, or the crops were picked up (ESC-06)
  ///
  /// In en, this message translates to:
  /// **'This order can\'t be cancelled now. It can be cancelled only when the crops were not collected in time and nothing was picked up.'**
  String get errorOrderCancelNotAllowed;

  /// The server refused an order response because its deadline passed (ORDER_DEADLINE_PASSED); on mobile the local change was undone
  ///
  /// In en, this message translates to:
  /// **'Too late. The time for this step has passed.'**
  String get errorDeadlinePassed;

  /// The server refused an order because the trip it names can no longer take it (ORDER_TRIP_NOT_ELIGIBLE); the buyer chooses another truck
  ///
  /// In en, this message translates to:
  /// **'That truck is no longer available. Choose again.'**
  String get errorTripNotEligible;

  /// The server refused a replacement truck because no more may be tried for this order (ORDER_TRANSPORT_ATTEMPTS_EXCEEDED); the buyer collects or cancels
  ///
  /// In en, this message translates to:
  /// **'No more trucks can be tried for this order. Collect the crops yourself or cancel for a full refund.'**
  String get errorTransportAttemptsExceeded;

  /// The server refused an order because the trip it names is full (TRIP_CAPACITY_EXCEEDED); on mobile the local order was removed
  ///
  /// In en, this message translates to:
  /// **'This truck has no room left for this order. Choose another truck.'**
  String get errorTripCapacityExceeded;

  /// The server refused a new listing, trip or order accept because the account is restricted for a while (REPUTATION_RESTRICTED); neutral wording, no blame; on mobile the local change was undone
  ///
  /// In en, this message translates to:
  /// **'Your account can\'t do this for now, so this change was not saved. Your current orders continue.'**
  String get errorReputationRestricted;

  /// The server refused a buyer's order because the listing's farmer or the trip's trucker is restricted (REPUTATION_RESTRICTED on order create); on mobile the local order was removed
  ///
  /// In en, this message translates to:
  /// **'This farmer or trucker can\'t take new orders right now, so the order was not placed. Please choose another.'**
  String get errorCounterpartyRestricted;

  /// The server refused a trip change because orders are booked on it (TRIP_HAS_BOOKINGS); on mobile the local trip went back to the server's
  ///
  /// In en, this message translates to:
  /// **'This trip has booked orders, so this change can\'t be made.'**
  String get errorTripHasBookings;

  /// The server refused a trip create because the trucker already has an open trip on the same route, departure day and vehicle (FRAUD_DUPLICATE_LISTING on a trip); on mobile the local copy of the new trip was removed
  ///
  /// In en, this message translates to:
  /// **'You already have a trip on this route on that day, so this one was not posted. Edit that trip instead. If this is a second truck, add its plate number.'**
  String get errorDuplicateTrip;

  /// The server refused to remove or reduce a listing that has funded or accepted orders (CROP_HAS_ACTIVE_ORDERS); on mobile the local listing went back to the server's
  ///
  /// In en, this message translates to:
  /// **'This listing has open orders. Handle them first.'**
  String get errorCropHasActiveOrders;

  /// The server refused a change because this app version is below its minimum (APP_UPDATE_REQUIRED); on mobile the local change was undone
  ///
  /// In en, this message translates to:
  /// **'Please update the app to continue. This change was not saved.'**
  String get errorAppUpdateRequired;

  /// The server answered a queued change other than an order (listing, trip, delivery, rating, message, buyer request) with APP_UPDATE_REQUIRED; the app keeps it queued and sends it after the update
  ///
  /// In en, this message translates to:
  /// **'Please update the app. This change is kept on your phone and will be sent after the update.'**
  String get errorAppUpdateRequiredKept;

  /// FUP-75: the banner at the top of every main screen while the server refuses orders from this app build as too old (APP_UPDATE_REQUIRED). It stays until the app is updated
  ///
  /// In en, this message translates to:
  /// **'Please update the app to place or change orders. Everything else still works.'**
  String get appUpdateBannerMessage;

  /// FUP-75: the update banner's button on the phone; downloads the latest app from the WeredaConnect website (WC-280)
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get appUpdateBannerUpdate;

  /// FUP-75: the update banner's button on the web app; reloads the page with the latest version
  ///
  /// In en, this message translates to:
  /// **'Reload page'**
  String get appUpdateBannerReload;

  /// FUP-75, WC-280: second line of the update banner on the phone, under the message. The Update button opens the APK on the WeredaConnect website in the browser; the user then opens the downloaded file to install it
  ///
  /// In en, this message translates to:
  /// **'Update downloads the latest WeredaConnect from the WeredaConnect website. Open the downloaded file to install it.'**
  String get appUpdateBannerStoreHint;

  /// FUP-75: snackbar on the web app when Reload page could not fetch the newer app (offline, or it did not finish in time); the page was not reloaded
  ///
  /// In en, this message translates to:
  /// **'Could not get the latest version. Check your connection and try again.'**
  String get appUpdateReloadFailed;

  /// A crop or trip text field that buyers read holds a phone number. Shown under the field and when the server refuses the listing (CROP_CONTACT_IN_TEXT / TRIP_CONTACT_IN_TEXT, FUP-49). Also under the registration name, woreda and company name fields (FUP-52)
  ///
  /// In en, this message translates to:
  /// **'Phone numbers are not allowed here. Remove the number: contact opens after payment is held in escrow.'**
  String get errorContactInText;

  /// Registration refused because the display name, woreda or company name holds a phone number (AUTH_027, FUP-52). Shown as a snackbar on the registration screen
  ///
  /// In en, this message translates to:
  /// **'Remove the phone number from your name, woreda or company name. Contact opens after payment is held in escrow.'**
  String get authProfileContactInText;

  /// Profile menu entry and screen title: delete the signed-in account (all roles)
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get deleteAccount;

  /// Profile menu subtitle under Delete account
  ///
  /// In en, this message translates to:
  /// **'Remove your account and personal data'**
  String get deleteAccountSubtitle;

  /// Delete account screen: warning at the top
  ///
  /// In en, this message translates to:
  /// **'Deleting your account is permanent. It cannot be undone.'**
  String get deleteAccountWarning;

  /// Delete account screen: heading of the list of data that is deleted
  ///
  /// In en, this message translates to:
  /// **'What is deleted'**
  String get deleteAccountDeletedHeading;

  /// Delete account screen: deleted item (profile, name, phone)
  ///
  /// In en, this message translates to:
  /// **'Your profile, name and phone number'**
  String get deleteAccountDeletedProfile;

  /// Delete account screen: deleted item (Fayda link)
  ///
  /// In en, this message translates to:
  /// **'The link to your Fayda ID'**
  String get deleteAccountDeletedFayda;

  /// Delete account screen: deleted item (listings, trips, buying intents)
  ///
  /// In en, this message translates to:
  /// **'Your crop listings, trips and buying intents'**
  String get deleteAccountDeletedListings;

  /// Delete account screen: deleted item (chat messages)
  ///
  /// In en, this message translates to:
  /// **'Your messages'**
  String get deleteAccountDeletedMessages;

  /// Delete account screen: deleted item (push notification tokens)
  ///
  /// In en, this message translates to:
  /// **'Notifications to your phone'**
  String get deleteAccountDeletedNotifications;

  /// Delete account screen: heading of the records that are kept anonymized
  ///
  /// In en, this message translates to:
  /// **'What is kept, without your name'**
  String get deleteAccountKeptHeading;

  /// Delete account screen: kept item (orders, deliveries, escrow and audit records)
  ///
  /// In en, this message translates to:
  /// **'Orders, deliveries and payment records'**
  String get deleteAccountKeptRecords;

  /// Delete account screen: why records are kept and how the name is replaced (the same words as deletedUser)
  ///
  /// In en, this message translates to:
  /// **'Money records must be kept. Your name on them is replaced with Deleted user.'**
  String get deleteAccountKeptReason;

  /// Delete account screen: online only, and the password may be asked again (AUTH_040)
  ///
  /// In en, this message translates to:
  /// **'You need internet for this. You may be asked for your password.'**
  String get deleteAccountNeedsInternet;

  /// Delete account screen: the button that opens the confirm dialog
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get deleteAccountButton;

  /// Confirm dialog title before the account is deleted
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteAccountConfirmTitle;

  /// Confirm dialog body before the account is deleted
  ///
  /// In en, this message translates to:
  /// **'This cannot be undone. Your profile, listings and messages will be deleted.'**
  String get deleteAccountConfirmBody;

  /// Delete account screen: shown while the request runs
  ///
  /// In en, this message translates to:
  /// **'Deleting your account...'**
  String get deleteAccountDeleting;

  /// Delete account screen: the server started the deletion and the app sends it again (503 ACCOUNT_005)
  ///
  /// In en, this message translates to:
  /// **'Finishing the deletion...'**
  String get deleteAccountFinishing;

  /// Snackbar after the account was deleted, on the way to the login screen
  ///
  /// In en, this message translates to:
  /// **'Your account was deleted.'**
  String get deleteAccountDone;

  /// Delete account screen: no network, nothing was sent (never queued)
  ///
  /// In en, this message translates to:
  /// **'You are offline. Connect to the internet to delete your account.'**
  String get deleteAccountOffline;

  /// Delete account screen: the request got no answer; trying again is safe
  ///
  /// In en, this message translates to:
  /// **'We could not reach the server, so we cannot tell if your account was deleted. Check your connection and try again.'**
  String get deleteAccountNetworkError;

  /// Delete account screen: automatic retries of 503 ACCOUNT_005 ran out
  ///
  /// In en, this message translates to:
  /// **'The deletion started but is not finished yet. Try again in a moment.'**
  String get deleteAccountIncomplete;

  /// Delete account screen: ACCOUNT_003, a suspended account cannot delete itself
  ///
  /// In en, this message translates to:
  /// **'This account is suspended, so it cannot be deleted here. Contact support.'**
  String get deleteAccountSuspended;

  /// Delete account screen: any other error (ACCOUNT_001, AUTH_007, unknown)
  ///
  /// In en, this message translates to:
  /// **'Your account could not be deleted. Try again later.'**
  String get deleteAccountFailed;

  /// Delete account screen: the stored session is another account now (shared phone, or another tab on web), so nothing was sent
  ///
  /// In en, this message translates to:
  /// **'Another account is now signed in here, so nothing was deleted. Reload the page or reopen the app, then try again.'**
  String get deleteAccountOtherAccount;

  /// Delete account screen: ACCOUNT_002, active items block the deletion
  ///
  /// In en, this message translates to:
  /// **'You cannot delete your account yet'**
  String get deleteAccountBlockedTitle;

  /// Delete account screen: introduces the list of blocking items
  ///
  /// In en, this message translates to:
  /// **'Finish or cancel these first:'**
  String get deleteAccountBlockedIntro;

  /// Blocker line (type order): number of active orders
  ///
  /// In en, this message translates to:
  /// **'Active orders: {count}'**
  String deleteAccountBlockerOrder(int count);

  /// Blocker line (type escrow): number of payments still held
  ///
  /// In en, this message translates to:
  /// **'Payments held in escrow: {count}'**
  String deleteAccountBlockerEscrow(int count);

  /// Blocker line (type delivery): number of open deliveries
  ///
  /// In en, this message translates to:
  /// **'Open deliveries: {count}'**
  String deleteAccountBlockerDelivery(int count);

  /// Blocker line (type dispute): number of open disputes
  ///
  /// In en, this message translates to:
  /// **'Open disputes: {count}'**
  String deleteAccountBlockerDispute(int count);

  /// Blocker line (type payment_review): a captured payment awaits a manual refund that only support can record
  ///
  /// In en, this message translates to:
  /// **'Payments waiting for a refund: {count}. Contact support to finish the refund.'**
  String deleteAccountBlockerPaymentReview(int count);

  /// Blocker line for a blocker type this app version does not know
  ///
  /// In en, this message translates to:
  /// **'Other active items: {count}'**
  String deleteAccountBlockerOther(int count);

  /// Blocked list: the server listed fewer items than blockerCount
  ///
  /// In en, this message translates to:
  /// **'And {count} more.'**
  String deleteAccountBlockersMore(int count);

  /// FUP-104 prompt title: a request was refused with 410 ACCOUNT_004 while the account deletion is still in_progress
  ///
  /// In en, this message translates to:
  /// **'Finish deleting your account?'**
  String get finishDeletingTitle;

  /// FUP-104 prompt body: why the prompt shows and what happens until the deletion finishes
  ///
  /// In en, this message translates to:
  /// **'You started deleting this account, but the deletion is not finished. Until it is, the app cannot save your changes.'**
  String get finishDeletingBody;

  /// FUP-104 prompt: opens Delete account, which sends the deletion again so the server resumes it
  ///
  /// In en, this message translates to:
  /// **'Finish deleting'**
  String get finishDeletingButton;

  /// FUP-104 prompt: closes it; it does not ask again for 10 minutes
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get finishDeletingLater;

  /// Shown instead of the name of a party whose account was deleted (server sentinel 'Deleted user')
  ///
  /// In en, this message translates to:
  /// **'Deleted user'**
  String get deletedUser;

  /// A noun shown where a person's name belongs when the app has no name for them and cannot say their role (chat title, inbox row). Never a verb.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get unnamedUser;

  /// ESC-15 order status awaiting_transport: the trucker cannot carry a paid order and the buyer decides
  ///
  /// In en, this message translates to:
  /// **'Transport fell through'**
  String get statusAwaitingTransport;

  /// Timeline tooltip for the awaiting_transport status
  ///
  /// In en, this message translates to:
  /// **'The trucker can\'t carry this order. The money stays held safely. The buyer can cancel for a full refund; without a decision in time the order is cancelled and refunded.'**
  String get statusAwaitingTransportInfo;

  /// Label for an order status this app version does not know (a newer server)
  ///
  /// In en, this message translates to:
  /// **'Updating'**
  String get orderStatusUpdating;

  /// Timeline tooltip for an unknown order status
  ///
  /// In en, this message translates to:
  /// **'This order changed in a way this app version can\'t show yet. Please update the app.'**
  String get orderStatusUpdatingInfo;

  /// Order detail: heading of the section showing the farmer and trucker answers (ESC-15)
  ///
  /// In en, this message translates to:
  /// **'Who has agreed'**
  String get commitmentTitle;

  /// Commitment row: this party accepted
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get commitmentAccepted;

  /// Commitment row: this party has not answered yet; time is the deadline in Ethiopia time
  ///
  /// In en, this message translates to:
  /// **'Waiting, answer due {time}'**
  String commitmentWaitingUntil(String time);

  /// Commitment row: this party has not answered yet (no deadline known)
  ///
  /// In en, this message translates to:
  /// **'Waiting for an answer'**
  String get commitmentWaiting;

  /// Commitment row: this party declined
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get commitmentDeclined;

  /// Commitment row: this party let the request expire
  ///
  /// In en, this message translates to:
  /// **'Did not answer in time'**
  String get commitmentExpired;

  /// Commitment row for the trucker: not asked yet, the farmer answers first
  ///
  /// In en, this message translates to:
  /// **'Asked once the farmer accepts'**
  String get commitmentNotAskedYet;

  /// Commitment row for the trucker: the trip was cancelled
  ///
  /// In en, this message translates to:
  /// **'Trip cancelled'**
  String get commitmentTripCancelled;

  /// Commitment row for the trucker: the trip had no room left
  ///
  /// In en, this message translates to:
  /// **'Trip was full'**
  String get commitmentTripFull;

  /// Commitment row for the trucker: dropped out after accepting
  ///
  /// In en, this message translates to:
  /// **'Dropped out'**
  String get commitmentDroppedOut;

  /// Order detail: the deadline of the answer the viewer owes
  ///
  /// In en, this message translates to:
  /// **'Please answer by {time}.'**
  String commitmentAnswerBy(String time);

  /// Order detail, buyer, funded order: what happens while the farmer and the trucker decide
  ///
  /// In en, this message translates to:
  /// **'Your money is held safely. The farmer is asked first, then the trucker. A paid order can\'t be cancelled while they decide.'**
  String get commitmentBuyerWaitingNote;

  /// Order detail, trucker, funded order the farmer has not accepted yet
  ///
  /// In en, this message translates to:
  /// **'The farmer has not accepted yet. You will be asked once they do.'**
  String get commitmentTruckerNotAskedNote;

  /// Trucker button: accept the transport request
  ///
  /// In en, this message translates to:
  /// **'Accept transport'**
  String get truckerAcceptRequest;

  /// Trucker button: decline the transport request
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get truckerDeclineRequest;

  /// Title of the decline reason sheet
  ///
  /// In en, this message translates to:
  /// **'Why are you declining?'**
  String get declineReasonTitle;

  /// Decline reason code date
  ///
  /// In en, this message translates to:
  /// **'The date doesn\'t work'**
  String get declineReasonDate;

  /// Decline reason code capacity
  ///
  /// In en, this message translates to:
  /// **'Not enough room'**
  String get declineReasonCapacity;

  /// Decline reason code price
  ///
  /// In en, this message translates to:
  /// **'The price doesn\'t work'**
  String get declineReasonPrice;

  /// Decline reason code route
  ///
  /// In en, this message translates to:
  /// **'The route doesn\'t work'**
  String get declineReasonRoute;

  /// Decline reason code crop_not_ready
  ///
  /// In en, this message translates to:
  /// **'The crops are not ready'**
  String get declineReasonCropNotReady;

  /// Decline reason code other
  ///
  /// In en, this message translates to:
  /// **'Another reason'**
  String get declineReasonOther;

  /// Trucker button on an accepted order before pickup: drop out
  ///
  /// In en, this message translates to:
  /// **'I can\'t make this delivery'**
  String get truckerDropOut;

  /// Body of the trucker drop-out sheet
  ///
  /// In en, this message translates to:
  /// **'The buyer is told and may cancel for a full refund. Dropping out after you accepted counts against you. You will be asked to sign in again.'**
  String get truckerDropOutWarning;

  /// Farmer button on an order whose transport fell through
  ///
  /// In en, this message translates to:
  /// **'Cancel without penalty'**
  String get farmerCancelWithoutPenalty;

  /// Cancel dialog body: the farmer cancels an accepted order before pickup
  ///
  /// In en, this message translates to:
  /// **'Cancelling after you accepted counts against you, and the buyer gets a full refund. You will be asked to sign in again.'**
  String get farmerCancelCommittedWarning;

  /// Cancel dialog body: the farmer cancels an order whose transport fell through
  ///
  /// In en, this message translates to:
  /// **'The transport fell through, so cancelling does not count against you. The buyer gets a full refund.'**
  String get farmerCancelAwaitingTransportBody;

  /// Order detail, buyer, awaiting_transport with a deadline (Ethiopia time)
  ///
  /// In en, this message translates to:
  /// **'The trucker can\'t carry this order. Cancel for a full refund by {deadline}. If you don\'t decide by then, the order is cancelled and refunded for you.'**
  String transportFailedBuyerBody(String deadline);

  /// Order detail, buyer, awaiting_transport without a known deadline
  ///
  /// In en, this message translates to:
  /// **'The trucker can\'t carry this order. You can cancel it for a full refund.'**
  String get transportFailedBuyerBodyNoDeadline;

  /// Order detail, farmer who accepted, awaiting_transport
  ///
  /// In en, this message translates to:
  /// **'The transport for this order fell through. Please keep the crops until the buyer decides.'**
  String get transportFailedFarmerBody;

  /// Cancel dialog body: the buyer cancels an order whose transport fell through
  ///
  /// In en, this message translates to:
  /// **'The money held for this order comes back to you in full.'**
  String get cancelOrderAwaitingTransportBody;

  /// Error ORDER_RESPONSE_NOT_PENDING
  ///
  /// In en, this message translates to:
  /// **'This request is not open for you: the farmer has not accepted yet, or it was already answered.'**
  String get errorResponseNotPending;

  /// transportFailure trucker_declined
  ///
  /// In en, this message translates to:
  /// **'The trucker declined'**
  String get transportFailureTruckerDeclined;

  /// transportFailure trucker_expired
  ///
  /// In en, this message translates to:
  /// **'The trucker did not answer in time'**
  String get transportFailureTruckerExpired;

  /// transportFailure trucker_cancelled
  ///
  /// In en, this message translates to:
  /// **'The trucker dropped out'**
  String get transportFailureTruckerCancelled;

  /// transportFailure trip_cancelled
  ///
  /// In en, this message translates to:
  /// **'The trip was cancelled'**
  String get transportFailureTripCancelled;

  /// transportFailure trip_full
  ///
  /// In en, this message translates to:
  /// **'The trip was full'**
  String get transportFailureTripFull;

  /// Home: heading of the list of orders waiting for the user
  ///
  /// In en, this message translates to:
  /// **'Action needed'**
  String get actionNeededTitle;

  /// Action card, farmer: a paid order waits for an answer
  ///
  /// In en, this message translates to:
  /// **'Answer the new order'**
  String get actionAnswerOrder;

  /// Action card, trucker: a transport request waits for an answer
  ///
  /// In en, this message translates to:
  /// **'Answer the transport request'**
  String get actionAnswerTransport;

  /// Action card, farmer: transport fell through
  ///
  /// In en, this message translates to:
  /// **'Keep the crops: the buyer is deciding'**
  String get actionKeepCrops;

  /// Action card, trucker: an agreed order has no delivery yet
  ///
  /// In en, this message translates to:
  /// **'Set up the delivery'**
  String get actionSetUpDelivery;

  /// Action card, buyer: an order waits for payment
  ///
  /// In en, this message translates to:
  /// **'Pay for the order'**
  String get actionPay;

  /// Action card, buyer: the payment failed
  ///
  /// In en, this message translates to:
  /// **'Payment failed: pay again'**
  String get actionPayAgain;

  /// Action card, buyer: awaiting_transport
  ///
  /// In en, this message translates to:
  /// **'Transport fell through: decide'**
  String get actionDecideTransport;

  /// Action card, buyer: the order was delivered (48 hours to report a problem)
  ///
  /// In en, this message translates to:
  /// **'Check the delivery'**
  String get actionCheckDelivery;

  /// FUP-327 (ESC-34 arrival check-ins on Home). am and om machine drafted, native review owed. Action card, trucker (the buyer on a self-pickup order): the arrival check-in at the farm is open and not given yet; the order's button reads I have arrived; due at the pickup deadline
  ///
  /// In en, this message translates to:
  /// **'Check in when you reach the farm'**
  String get actionCheckInAtFarm;

  /// FUP-327 (ESC-34 arrival check-ins on Home). am and om machine drafted, native review owed. Action card, farmer: the Crops are ready check-in is open and not given yet; due at the pickup deadline
  ///
  /// In en, this message translates to:
  /// **'Check in when the crops are ready'**
  String get actionCropsReady;

  /// FUP-371 (ESC-36 drop-off check-in on Home). am and om machine drafted, native review owed. Action card, trucker: the drop-off check-in is open and not given yet; the order's button reads Arrived at drop-off; due at the delivery deadline
  ///
  /// In en, this message translates to:
  /// **'Check in when you reach the drop-off'**
  String get actionCheckInAtDropoff;

  /// FUP-371 (ESC-36 drop-off check-in on Home). am and om machine drafted, native review owed. Action card, buyer: the trucker checked in at the drop-off; the card's due time is when the delivery may be confirmed for the buyer if they say nothing (T9)
  ///
  /// In en, this message translates to:
  /// **'Confirm the delivery'**
  String get actionConfirmDelivery;

  /// Deadline of an action card or inbox entry (Ethiopia time)
  ///
  /// In en, this message translates to:
  /// **'Due {time}'**
  String actionDueBy(String time);

  /// Trip detail: heading of the orders booked on the trip
  ///
  /// In en, this message translates to:
  /// **'Booked orders'**
  String get tripBookings;

  /// Trip detail: no orders booked on the trip
  ///
  /// In en, this message translates to:
  /// **'No orders booked yet'**
  String get tripNoBookings;

  /// Match results: sheet title to pick one of several suggested trips
  ///
  /// In en, this message translates to:
  /// **'Choose a truck'**
  String get chooseTrip;

  /// Inbox entry of a type this app version does not know
  ///
  /// In en, this message translates to:
  /// **'Order update'**
  String get notifGenericTitle;

  /// Inbox entry of a type this app version does not know
  ///
  /// In en, this message translates to:
  /// **'Open the order to see what changed.'**
  String get notifGenericBody;

  /// Inbox entry title, notification type payment_confirmed
  ///
  /// In en, this message translates to:
  /// **'Payment received'**
  String get notifPaymentConfirmedTitle;

  /// Inbox entry body, notification type payment_confirmed; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your payment is held safely. We will tell you when the farmer answers.'**
  String get notifPaymentConfirmedBody;

  /// Inbox entry title, notification type order_request
  ///
  /// In en, this message translates to:
  /// **'New order'**
  String get notifOrderRequestTitle;

  /// Inbox entry body, notification type order_request; names are display names
  ///
  /// In en, this message translates to:
  /// **'{buyer} paid, and the money is held safely until delivery. Please accept or decline.'**
  String notifOrderRequestBody(String buyer);

  /// Inbox entry title, notification type farmer_accepted
  ///
  /// In en, this message translates to:
  /// **'Farmer accepted'**
  String get notifFarmerAcceptedTitle;

  /// Inbox entry body, notification type farmer_accepted; names are display names
  ///
  /// In en, this message translates to:
  /// **'{farmer} accepted your order. We are now asking the trucker.'**
  String notifFarmerAcceptedBody(String farmer);

  /// Inbox entry title, notification type transport_request
  ///
  /// In en, this message translates to:
  /// **'Transport request'**
  String get notifTransportRequestTitle;

  /// Inbox entry body, notification type transport_request; names are display names
  ///
  /// In en, this message translates to:
  /// **'{farmer} accepted an order on your trip. Please accept or decline the transport.'**
  String notifTransportRequestBody(String farmer);

  /// Inbox entry title, notification type order_confirmed
  ///
  /// In en, this message translates to:
  /// **'Order confirmed'**
  String get notifOrderConfirmedTitle;

  /// Inbox entry body, notification type order_confirmed; names are display names
  ///
  /// In en, this message translates to:
  /// **'Everyone has agreed to the order.'**
  String get notifOrderConfirmedBody;

  /// Inbox entry title, notification type order_rejected
  ///
  /// In en, this message translates to:
  /// **'Order declined'**
  String get notifOrderRejectedTitle;

  /// Inbox entry body, notification type order_rejected; names are display names
  ///
  /// In en, this message translates to:
  /// **'{farmer} declined your order. Your money will be returned to you.'**
  String notifOrderRejectedBody(String farmer);

  /// Inbox entry title, notification type transport_failed
  ///
  /// In en, this message translates to:
  /// **'Transport fell through'**
  String get notifTransportFailedTitle;

  /// Inbox entry body, notification type transport_failed; names are display names
  ///
  /// In en, this message translates to:
  /// **'The trucker can\'t carry your order. Please decide: you can cancel for a full refund.'**
  String get notifTransportFailedBody;

  /// Inbox entry title, notification type transport_failed_keep_crops
  ///
  /// In en, this message translates to:
  /// **'Transport fell through'**
  String get notifTransportFailedKeepCropsTitle;

  /// Inbox entry body, notification type transport_failed_keep_crops; names are display names
  ///
  /// In en, this message translates to:
  /// **'The trucker for this order dropped out. Please keep the crops until the buyer decides.'**
  String get notifTransportFailedKeepCropsBody;

  /// Inbox entry title, notification type request_expired
  ///
  /// In en, this message translates to:
  /// **'Request closed'**
  String get notifRequestExpiredTitle;

  /// Inbox entry body, notification type request_expired; names are display names
  ///
  /// In en, this message translates to:
  /// **'The request closed because it was not answered in time.'**
  String get notifRequestExpiredBody;

  /// Inbox entry title, notification type request_on_hold
  ///
  /// In en, this message translates to:
  /// **'Request on hold'**
  String get notifRequestOnHoldTitle;

  /// Inbox entry body, notification type request_on_hold; names are display names
  ///
  /// In en, this message translates to:
  /// **'Transport for this order is not available. The buyer is deciding, so you do not need to answer now.'**
  String get notifRequestOnHoldBody;

  /// Inbox entry title, notification type order_cancelled
  ///
  /// In en, this message translates to:
  /// **'Order cancelled'**
  String get notifOrderCancelledTitle;

  /// Inbox entry body, notification type order_cancelled; names are display names
  ///
  /// In en, this message translates to:
  /// **'The order was cancelled. Any money held goes back to the buyer.'**
  String get notifOrderCancelledBody;

  /// Inbox entry title, notification type order_expired_unpaid
  ///
  /// In en, this message translates to:
  /// **'Order closed'**
  String get notifOrderExpiredUnpaidTitle;

  /// Inbox entry body, notification type order_expired_unpaid; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your order was closed because it was not paid in time. You can place a new order.'**
  String get notifOrderExpiredUnpaidBody;

  /// Inbox: an admin agreed another platform commission for the buyer's unpaid order (notifications-api.md order_commission_changed)
  ///
  /// In en, this message translates to:
  /// **'Order total changed'**
  String get notifCommissionChangedTitle;

  /// Inbox: an admin agreed another platform commission for the buyer's unpaid order (notifications-api.md order_commission_changed)
  ///
  /// In en, this message translates to:
  /// **'The platform commission on this order is now {rate}. New total: {total}. Nothing has been paid yet.'**
  String notifCommissionChangedBody(String rate, String total);

  /// Inbox: an admin agreed another platform commission for the buyer's unpaid order (notifications-api.md order_commission_changed)
  ///
  /// In en, this message translates to:
  /// **'The platform commission on this order changed. Open the order to see the new total before you pay.'**
  String get notifCommissionChangedBodyNoTotal;

  /// Inbox entry title, notification type payment_failed
  ///
  /// In en, this message translates to:
  /// **'Payment failed'**
  String get notifPaymentFailedTitle;

  /// Inbox entry body, notification type payment_failed; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your payment did not go through. Please try again.'**
  String get notifPaymentFailedBody;

  /// Inbox entry title, notification type request_reminder
  ///
  /// In en, this message translates to:
  /// **'Your answer is needed'**
  String get notifRequestReminderTitle;

  /// Inbox entry body, notification type request_reminder; names are display names
  ///
  /// In en, this message translates to:
  /// **'This order is waiting for your answer.'**
  String get notifRequestReminderBody;

  /// Inbox entry title, notification type pickup_overdue
  ///
  /// In en, this message translates to:
  /// **'Pickup is late'**
  String get notifPickupOverdueTitle;

  /// Inbox entry body, notification type pickup_overdue; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your order was not picked up on time. Open it to see your options, including a full refund.'**
  String get notifPickupOverdueBody;

  /// Inbox entry title, notification type pickup_missed
  ///
  /// In en, this message translates to:
  /// **'Pickup missed'**
  String get notifPickupMissedTitle;

  /// Inbox entry body, notification type pickup_missed; names are display names
  ///
  /// In en, this message translates to:
  /// **'The order was not picked up on time. The buyer may now cancel it for a refund.'**
  String get notifPickupMissedBody;

  /// Inbox entry title, notification type delivery_scheduled
  ///
  /// In en, this message translates to:
  /// **'Transport arranged'**
  String get notifDeliveryScheduledTitle;

  /// Inbox entry body, notification type delivery_scheduled; names are display names
  ///
  /// In en, this message translates to:
  /// **'{trucker} will carry the order.'**
  String notifDeliveryScheduledBody(String trucker);

  /// Inbox entry title, notification type buyer_collecting
  ///
  /// In en, this message translates to:
  /// **'Buyer is coming'**
  String get notifBuyerCollectingTitle;

  /// Inbox entry body, notification type buyer_collecting; names are display names
  ///
  /// In en, this message translates to:
  /// **'{buyer} will collect the order from you. Please have the crops ready.'**
  String notifBuyerCollectingBody(String buyer);

  /// Inbox entry title, notification type picked_up
  ///
  /// In en, this message translates to:
  /// **'Crops picked up'**
  String get notifPickedUpTitle;

  /// Inbox entry body, notification type picked_up; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your order was picked up from the farmer.'**
  String get notifPickedUpBody;

  /// Inbox entry title, notification type handoff_recorded
  ///
  /// In en, this message translates to:
  /// **'Handoff recorded'**
  String get notifHandoffRecordedTitle;

  /// Inbox entry body, notification type handoff_recorded; names are display names
  ///
  /// In en, this message translates to:
  /// **'The handoff is recorded. You are paid after the buyer receives the crops.'**
  String get notifHandoffRecordedBody;

  /// Inbox entry title, notification type in_transit
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get notifInTransitTitle;

  /// Inbox entry body, notification type in_transit; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your order is on the way to you.'**
  String get notifInTransitBody;

  /// Inbox entry title, notification type truck_nearby (LT-07: a check-in put the truck within 5 km of the buyer's drop-off)
  ///
  /// In en, this message translates to:
  /// **'Truck nearby'**
  String get notifTruckNearbyTitle;

  /// Inbox entry body, notification type truck_nearby; names are display names. No minutes or clock time: the entry stays in the history
  ///
  /// In en, this message translates to:
  /// **'{trucker} is less than 5 km from you. Please be ready to receive the crops.'**
  String notifTruckNearbyBody(String trucker);

  /// Inbox entry title, notification type delivered
  ///
  /// In en, this message translates to:
  /// **'Order delivered'**
  String get notifDeliveredTitle;

  /// Inbox entry body, notification type delivered; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your order was delivered. If something is wrong, report it before the time is up. If not, the farmer is paid.'**
  String get notifDeliveredBody;

  /// Inbox entry title, notification type delivered_payout_pending
  ///
  /// In en, this message translates to:
  /// **'Delivered, payment coming'**
  String get notifDeliveredPayoutPendingTitle;

  /// Inbox entry body, notification type delivered_payout_pending; names are display names
  ///
  /// In en, this message translates to:
  /// **'The order was delivered. Your payment is sent after the buyer\'s 48 hour check.'**
  String get notifDeliveredPayoutPendingBody;

  /// Inbox entry title, notification type order_settled
  ///
  /// In en, this message translates to:
  /// **'Order complete'**
  String get notifOrderSettledTitle;

  /// Inbox entry body, notification type order_settled; names are display names
  ///
  /// In en, this message translates to:
  /// **'The order is complete and everyone is paid. Thank you.'**
  String get notifOrderSettledBody;

  /// Inbox entry title, notification type refund_sent
  ///
  /// In en, this message translates to:
  /// **'Refund sent'**
  String get notifRefundSentTitle;

  /// Inbox entry body, notification type refund_sent; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your refund has been sent to you.'**
  String get notifRefundSentBody;

  /// Inbox entry title, notification type payout_sent
  ///
  /// In en, this message translates to:
  /// **'Payment sent'**
  String get notifPayoutSentTitle;

  /// Inbox entry body, notification type payout_sent; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your payment has been sent to you. Thank you.'**
  String get notifPayoutSentBody;

  /// Inbox entry title, notification type payout_blocked
  ///
  /// In en, this message translates to:
  /// **'Payment on hold'**
  String get notifPayoutBlockedTitle;

  /// Inbox entry body, notification type payout_blocked; names are display names
  ///
  /// In en, this message translates to:
  /// **'Your payment is waiting. {hint}'**
  String notifPayoutBlockedBody(String hint);

  /// Inbox entry title, notification type payout_processing
  ///
  /// In en, this message translates to:
  /// **'Payment being processed'**
  String get notifPayoutProcessingTitle;

  /// Inbox entry body, notification type payout_processing; names are display names
  ///
  /// In en, this message translates to:
  /// **'Our team is sending your payment by hand. It can take a few days.'**
  String get notifPayoutProcessingBody;

  /// Inbox entry title, notification type dispute_opened
  ///
  /// In en, this message translates to:
  /// **'Problem reported'**
  String get notifDisputeOpenedTitle;

  /// Inbox entry body, notification type dispute_opened; names are display names
  ///
  /// In en, this message translates to:
  /// **'A problem was reported on your order. The money stays held until our team decides.'**
  String get notifDisputeOpenedBody;

  /// Inbox entry title, notification type dispute_received
  ///
  /// In en, this message translates to:
  /// **'Report received'**
  String get notifDisputeReceivedTitle;

  /// Inbox entry body, notification type dispute_received; names are display names
  ///
  /// In en, this message translates to:
  /// **'We received your report. The money stays held until our team decides.'**
  String get notifDisputeReceivedBody;

  /// Inbox entry title, notification type dispute_resolved
  ///
  /// In en, this message translates to:
  /// **'Decision made'**
  String get notifDisputeResolvedTitle;

  /// Inbox entry title, notification type under_review
  ///
  /// In en, this message translates to:
  /// **'Payment under review'**
  String get notifUnderReviewTitle;

  /// Inbox entry body, notification type under_review; names are display names
  ///
  /// In en, this message translates to:
  /// **'Our team is checking the payment for your order. We will tell you when it is done.'**
  String get notifUnderReviewBody;

  /// Inbox body, dispute_resolved, resolution farmer_wins
  ///
  /// In en, this message translates to:
  /// **'Our team has decided: the money goes to the farmer.'**
  String get notifDisputeResolvedFarmerWins;

  /// Inbox body, dispute_resolved, resolution buyer_wins
  ///
  /// In en, this message translates to:
  /// **'Our team has decided: the money goes back to the buyer.'**
  String get notifDisputeResolvedBuyerWins;

  /// Inbox body, dispute_resolved, no known resolution
  ///
  /// In en, this message translates to:
  /// **'Our team has decided on the reported problem. Open the order for the details.'**
  String get notifDisputeResolvedBody;

  /// payout_blocked hint: reason fayda_required
  ///
  /// In en, this message translates to:
  /// **'Please verify your Fayda ID in the app.'**
  String get notifPayoutHintFayda;

  /// payout_blocked hint: reason phone_unverified
  ///
  /// In en, this message translates to:
  /// **'Please verify your phone number in the app.'**
  String get notifPayoutHintPhone;

  /// payout_blocked hint: reason profile_missing
  ///
  /// In en, this message translates to:
  /// **'Please complete your profile in the app.'**
  String get notifPayoutHintProfile;

  /// payout_blocked hint: any other reason
  ///
  /// In en, this message translates to:
  /// **'Open the app to see what is needed.'**
  String get notifPayoutHintOther;

  /// Settings: row and dialog title for the clock that times are shown on (LT-03)
  ///
  /// In en, this message translates to:
  /// **'Clock'**
  String get clockSetting;

  /// Clock setting option: follow the app language (Ethiopian clock for Amharic and Afaan Oromo, 24-hour clock for English)
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get clockAuto;

  /// Clock setting: helper text under the Auto option
  ///
  /// In en, this message translates to:
  /// **'Follows the app language'**
  String get clockAutoHint;

  /// Clock setting option: the Ethiopian clock (the day starts at 6:00 in the morning)
  ///
  /// In en, this message translates to:
  /// **'Ethiopian'**
  String get clockEthiopian;

  /// Clock setting option: the 24-hour clock
  ///
  /// In en, this message translates to:
  /// **'International (24-hour)'**
  String get clockInternational;

  /// Ethiopian clock: a time from 00:00 to 05:59 with its part of the day. Amharic puts the part before {time}, Afaan Oromo after it. Never drop {time}.
  ///
  /// In en, this message translates to:
  /// **'{time} at night'**
  String clockNight(String time);

  /// Ethiopian clock: a time from 06:00 to 11:59 with its part of the day. Never drop {time}.
  ///
  /// In en, this message translates to:
  /// **'{time} in the morning'**
  String clockMorning(String time);

  /// Ethiopian clock: a time from 12:00 to 17:59 with its part of the day. Never drop {time}.
  ///
  /// In en, this message translates to:
  /// **'{time} in the afternoon'**
  String clockDay(String time);

  /// Ethiopian clock: a time from 18:00 to 23:59 with its part of the day. Never drop {time}.
  ///
  /// In en, this message translates to:
  /// **'{time} in the evening'**
  String clockEvening(String time);

  /// Android notification title while the trucker shares the trip's location (LT-08)
  ///
  /// In en, this message translates to:
  /// **'Sharing the truck\'s location'**
  String get liveTripNotificationTitle;

  /// Android notification text while the trucker shares the trip's location (LT-08)
  ///
  /// In en, this message translates to:
  /// **'Buyers and farmers on this trip see where the truck is. Sharing stops after the last delivery.'**
  String get liveTripNotificationText;

  /// Name of the Android notification channel for trip location sharing, shown in the phone's settings (LT-08)
  ///
  /// In en, this message translates to:
  /// **'Trip location'**
  String get liveTripNotificationChannel;

  /// Consent sheet title after a trip's first pickup scan (LT-09)
  ///
  /// In en, this message translates to:
  /// **'Share where the truck is?'**
  String get liveTripConsentTitle;

  /// Consent sheet: why sharing helps (LT-09)
  ///
  /// In en, this message translates to:
  /// **'Buyers and farmers who can see the truck worry less and call you less while you drive.'**
  String get liveTripConsentLede;

  /// Consent sheet row title: who sees the truck's location
  ///
  /// In en, this message translates to:
  /// **'Who sees it'**
  String get liveTripConsentWhoTitle;

  /// Consent sheet: who sees the location (the parties of each order only)
  ///
  /// In en, this message translates to:
  /// **'The buyer and farmer of each order on this trip, each only for their own order. Other truckers and buyers browsing trips never see it.'**
  String get liveTripConsentWhoText;

  /// Consent sheet row title: how often the phone checks in
  ///
  /// In en, this message translates to:
  /// **'How often'**
  String get liveTripConsentOftenTitle;

  /// Consent sheet: the check-in cadence (live-trip.md section 5.2)
  ///
  /// In en, this message translates to:
  /// **'About once an hour and at each QR scan. Every 15 minutes when you are near a drop-off.'**
  String get liveTripConsentOftenText;

  /// Consent sheet row title: when sharing stops
  ///
  /// In en, this message translates to:
  /// **'When it stops'**
  String get liveTripConsentStopsTitle;

  /// Consent sheet: sharing ends by itself at the last delivery
  ///
  /// In en, this message translates to:
  /// **'By itself when the last delivery on this trip is done. You can pause any time.'**
  String get liveTripConsentStopsText;

  /// Consent sheet row title: the mobile data it costs
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get liveTripConsentDataTitle;

  /// Consent sheet: the data cost on the wire per day (live-trip.md section 5.3) and offline behaviour
  ///
  /// In en, this message translates to:
  /// **'About 170 KB a day. With no network, check-ins wait on the phone and send later.'**
  String get liveTripConsentDataText;

  /// Consent sheet note on Android: the foreground service notification
  ///
  /// In en, this message translates to:
  /// **'Android shows a notification while sharing is on.'**
  String get liveTripConsentAndroidNote;

  /// Consent sheet note on web: no background check-ins
  ///
  /// In en, this message translates to:
  /// **'On the web, check-ins are sent only while this page is open.'**
  String get liveTripConsentWebNote;

  /// Button: share the truck's location for this trip
  ///
  /// In en, this message translates to:
  /// **'Share trip location'**
  String get liveTripConsentShare;

  /// Button: do not share; only QR scans record a place (sends declined)
  ///
  /// In en, this message translates to:
  /// **'Not now, scans only'**
  String get liveTripConsentDecline;

  /// Snackbar after the trucker started sharing
  ///
  /// In en, this message translates to:
  /// **'Sharing the truck\'s location for this trip.'**
  String get liveTripSharingStarted;

  /// Snackbar after Not now, scans only
  ///
  /// In en, this message translates to:
  /// **'Scans only for this trip. You can still share from trip mode.'**
  String get liveTripScansOnlyChosen;

  /// Title of the trucker's trip mode screen (LT-09)
  ///
  /// In en, this message translates to:
  /// **'Trip mode'**
  String get tripModeTitle;

  /// Snackbar action that opens trip mode
  ///
  /// In en, this message translates to:
  /// **'Open trip'**
  String get tripModeOpen;

  /// Trip mode header: how many orders the trip carries
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 order} other{{count} orders}}'**
  String tripModeOrders(int count);

  /// Trip mode: sharing is on
  ///
  /// In en, this message translates to:
  /// **'Sharing your location'**
  String get tripModeSharingLive;

  /// Trip mode: time of the last check-in (Ethiopian clock in am and om)
  ///
  /// In en, this message translates to:
  /// **'Last check-in {time}'**
  String tripModeLastCheckIn(String time);

  /// Trip mode: no check-in recorded yet
  ///
  /// In en, this message translates to:
  /// **'No check-in yet'**
  String get tripModeNoCheckInYet;

  /// Trip mode: when the next check-in is due, after the last check-in
  ///
  /// In en, this message translates to:
  /// **'next by {time}'**
  String tripModeNextBy(String time);

  /// Trip mode: privacy note under the sharing state
  ///
  /// In en, this message translates to:
  /// **'Each buyer and farmer sees only the part for their own order.'**
  String get tripModePrivacy;

  /// Trip mode button: pause sharing
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get tripModePause;

  /// Trip mode button: record a check-in now
  ///
  /// In en, this message translates to:
  /// **'Check in now'**
  String get tripModeCheckInNow;

  /// Trip mode: sharing is paused
  ///
  /// In en, this message translates to:
  /// **'Sharing paused'**
  String get tripModePausedTitle;

  /// Trip mode: when a pause ends (Ethiopian clock in am and om)
  ///
  /// In en, this message translates to:
  /// **'Comes back by itself at {time}'**
  String tripModePausedUntil(String time);

  /// Trip mode button: end the pause early
  ///
  /// In en, this message translates to:
  /// **'Resume now'**
  String get tripModeResume;

  /// Trip mode: the trucker chose not to share for this trip
  ///
  /// In en, this message translates to:
  /// **'Scans only'**
  String get tripModeScansOnlyTitle;

  /// Trip mode: explanation of scans only
  ///
  /// In en, this message translates to:
  /// **'Your location is not shared. QR scans still record pickup and delivery.'**
  String get tripModeScansOnlyText;

  /// Trip mode: sharing stopped for good
  ///
  /// In en, this message translates to:
  /// **'Sharing ended'**
  String get tripModeEndedTitle;

  /// Trip mode: why sharing ended
  ///
  /// In en, this message translates to:
  /// **'Every delivery on this trip is done, so sharing stopped.'**
  String get tripModeEndedText;

  /// Trip mode: no trip is active
  ///
  /// In en, this message translates to:
  /// **'No trip is on the road. Trip mode starts with your first pickup scan.'**
  String get tripModeNoTrip;

  /// Trip mode: label of the next stop card at a pickup
  ///
  /// In en, this message translates to:
  /// **'Next stop: pickup'**
  String get tripModeNextPickup;

  /// Trip mode: label of the next stop card at a drop-off
  ///
  /// In en, this message translates to:
  /// **'Next stop: drop-off'**
  String get tripModeNextDropoff;

  /// Trip mode button: record an arrived check-in at the next stop
  ///
  /// In en, this message translates to:
  /// **'I\'ve arrived'**
  String get tripModeArrived;

  /// Trip mode: title of the stop list
  ///
  /// In en, this message translates to:
  /// **'Stops'**
  String get tripModeStops;

  /// Trip mode stop row: a pickup at the farmer {name}
  ///
  /// In en, this message translates to:
  /// **'Pickup: {name}'**
  String tripModeStopPickup(String name);

  /// Trip mode stop row: a drop-off at the buyer {name} (and the place)
  ///
  /// In en, this message translates to:
  /// **'Drop-off: {name}'**
  String tripModeStopDropoff(String name);

  /// Trip mode stop row: when the pickup QR was scanned
  ///
  /// In en, this message translates to:
  /// **'scanned {time}'**
  String tripModeScannedAt(String time);

  /// Trip mode stop row: when the buyer confirmed the drop-off
  ///
  /// In en, this message translates to:
  /// **'delivered {time}'**
  String tripModeDeliveredAt(String time);

  /// Trip mode stop row: this is the next stop
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get tripModeNextLabel;

  /// Trip mode: the trucker's pay for the trip
  ///
  /// In en, this message translates to:
  /// **'Your pay for this trip'**
  String get tripModePayTitle;

  /// Trip mode: when the pay is released
  ///
  /// In en, this message translates to:
  /// **'Paid 48 h after each drop-off'**
  String get tripModePayNote;

  /// Snackbar: a check-in the trucker asked for was recorded
  ///
  /// In en, this message translates to:
  /// **'Check-in saved.'**
  String get tripModeCheckInSaved;

  /// Snackbar: no GPS fix in time
  ///
  /// In en, this message translates to:
  /// **'No location right now. Check that location is on, then try again.'**
  String get tripModeNoFix;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Trip mode snackbar (Check in now, I've arrived, Share trip location): no fix because location is switched off on the phone
  ///
  /// In en, this message translates to:
  /// **'Location is off. Turn it on, then try again.'**
  String get tripModeLocationOff;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Trip mode snackbar: the location permission was refused this time (on web also a dismissed prompt); the next try asks again
  ///
  /// In en, this message translates to:
  /// **'Location was not allowed. Try again and allow it.'**
  String get tripModeLocationNotAllowed;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Trip mode snackbar on the phone, with the Open settings action: the location permission was denied for good
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this app. Allow it in the app settings, then try again.'**
  String get tripModeLocationBlocked;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. Trip mode snackbar on web: the browser blocks location for the site (no settings action on web)
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this site. Allow it in the browser\'s site settings, then try again.'**
  String get tripModeLocationBlockedWeb;

  /// Snackbar: the trip does not share now (scans only or ended)
  ///
  /// In en, this message translates to:
  /// **'This trip does not share its location.'**
  String get tripModeNotSharing;

  /// Fieldway structure pass. Trip detail, trucker: the booked orders could not be read (offline, server error); a Retry button follows
  ///
  /// In en, this message translates to:
  /// **'Could not load the bookings of this trip.'**
  String get tripBookingsLoadFailed;

  /// Trip mode: the deliveries of the trip could not be read
  ///
  /// In en, this message translates to:
  /// **'Could not load the stops of this trip.'**
  String get tripModeLoadFailed;

  /// Trip mode offline banner title
  ///
  /// In en, this message translates to:
  /// **'No network here'**
  String get tripModeOfflineTitle;

  /// Trip mode offline banner: how many check-ins wait on the phone
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Check-ins wait on this phone and send by themselves when you are back in coverage.} =1{1 check-in waits on this phone. It sends by itself when you are back in coverage.} other{{count} check-ins wait on this phone. They send by themselves when you are back in coverage.}}'**
  String tripModeOfflineWaiting(int count);

  /// Trucker home card that opens trip mode
  ///
  /// In en, this message translates to:
  /// **'Trip on the road'**
  String get tripModeCardTitle;

  /// Pause sheet title (LT-09)
  ///
  /// In en, this message translates to:
  /// **'Pause sharing?'**
  String get pauseSheetTitle;

  /// Pause sheet: what pausing does
  ///
  /// In en, this message translates to:
  /// **'For a rest stop or the night. Buyers and farmers see that sharing is paused and when it comes back.'**
  String get pauseSheetText;

  /// Pause sheet: heading of the durations
  ///
  /// In en, this message translates to:
  /// **'Pause for'**
  String get pauseSheetFor;

  /// Pause sheet option
  ///
  /// In en, this message translates to:
  /// **'15 minutes'**
  String get pauseSheet15;

  /// Pause sheet option
  ///
  /// In en, this message translates to:
  /// **'30 minutes'**
  String get pauseSheet30;

  /// Pause sheet option
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get pauseSheet60;

  /// Pause sheet option: until 06:00 in Ethiopia, {time} on the viewer's clock (12:00 in the morning on the Ethiopian clock)
  ///
  /// In en, this message translates to:
  /// **'Overnight, until {time}'**
  String pauseSheetOvernight(String time);

  /// Pause sheet: when sharing comes back for an option
  ///
  /// In en, this message translates to:
  /// **'back at {time}'**
  String pauseSheetBackAt(String time);

  /// Pause sheet note
  ///
  /// In en, this message translates to:
  /// **'Sharing comes back by itself. QR scans still record their place.'**
  String get pauseSheetNote;

  /// Pause sheet button: pause for the chosen time
  ///
  /// In en, this message translates to:
  /// **'Pause sharing'**
  String get pauseSheetConfirm;

  /// Pause sheet button: close without pausing
  ///
  /// In en, this message translates to:
  /// **'Keep sharing'**
  String get pauseSheetKeep;

  /// Settings row and dialog title for the trucker's location sharing default (LT-09)
  ///
  /// In en, this message translates to:
  /// **'Trip location'**
  String get sharingDefaultSetting;

  /// Settings dialog: what the trip location default controls
  ///
  /// In en, this message translates to:
  /// **'What happens at the first pickup scan of a trip. The buyer and farmer of each order see the truck until their delivery.'**
  String get sharingDefaultHint;

  /// Trip location setting option: show the consent sheet (default)
  ///
  /// In en, this message translates to:
  /// **'Ask on each trip'**
  String get sharingDefaultAsk;

  /// Trip location setting option: share without asking
  ///
  /// In en, this message translates to:
  /// **'Always share'**
  String get sharingDefaultShare;

  /// Trip location setting option: scans only without asking
  ///
  /// In en, this message translates to:
  /// **'Never share (scans only)'**
  String get sharingDefaultScansOnly;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Screen title and button: where the truck carrying the order is, after pickup
  ///
  /// In en, this message translates to:
  /// **'Live trip'**
  String get liveTripTitle;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Deliveries tab: heading over the deliveries a truck is carrying now
  ///
  /// In en, this message translates to:
  /// **'On the road now'**
  String get liveTripOnTheRoadNow;

  /// LT-11 live trip (specs/features/live-trip.md section 4). A delivery the truck has not picked up yet
  ///
  /// In en, this message translates to:
  /// **'Waiting for pickup'**
  String get liveTripWaitingForPickup;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Before pickup there is no map: it starts at the pickup scan
  ///
  /// In en, this message translates to:
  /// **'The map appears once the driver scans the farmer\'s QR.'**
  String get liveTripMapStartsAtPickup;

  /// LT-11 live trip (specs/features/live-trip.md section 4). A duration under an hour, used inside other live trip messages
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String liveTripDurationMinutes(int minutes);

  /// LT-11 live trip (specs/features/live-trip.md section 4). A duration of an hour or more, used inside other live trip messages
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String liveTripDurationHours(int hours, int minutes);

  /// LT-11 live trip (specs/features/live-trip.md section 4). How old the last check-in is; {duration} is liveTripDurationMinutes or liveTripDurationHours
  ///
  /// In en, this message translates to:
  /// **'{duration} ago'**
  String liveTripAgo(String duration);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The last check-in is under a minute old
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get liveTripJustNow;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Deliveries card: when the truck last reported where it is
  ///
  /// In en, this message translates to:
  /// **'Checked in {duration} ago'**
  String liveTripCheckedInAgo(String duration);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Deliveries card: the truck reported where it is under a minute ago
  ///
  /// In en, this message translates to:
  /// **'Checked in just now'**
  String get liveTripCheckedInJustNow;

  /// LT-11 live trip (specs/features/live-trip.md section 4). The last check-in is over 75 minutes old (usually no network on the road)
  ///
  /// In en, this message translates to:
  /// **'No check-in for {duration}'**
  String liveTripNoCheckInFor(String duration);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The driver paused sharing the location (rest stop, night)
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get liveTripPaused;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Until when sharing is paused; {time} is a clock time
  ///
  /// In en, this message translates to:
  /// **'until {time}'**
  String liveTripUntil(String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The driver chose not to share the location; only the QR scans record where the truck was
  ///
  /// In en, this message translates to:
  /// **'Scans only'**
  String get liveTripScansOnly;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Chip line under Scans only
  ///
  /// In en, this message translates to:
  /// **'Location not shared'**
  String get liveTripScansOnlyChip;

  /// LT-11 live trip (specs/features/live-trip.md section 4). After delivery the truck's location is no longer shared
  ///
  /// In en, this message translates to:
  /// **'Sharing ended at delivery'**
  String get liveTripSharingEnded;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Status: the truck carries the order
  ///
  /// In en, this message translates to:
  /// **'On the road'**
  String get liveTripStatusOnTheRoad;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Status: the truck is within 5 km of the drop-off
  ///
  /// In en, this message translates to:
  /// **'Arriving'**
  String get liveTripStatusArriving;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Heading over the arrival window; {place} is the buyer's drop-off landmark
  ///
  /// In en, this message translates to:
  /// **'Arriving at {place}'**
  String liveTripArrivingAt(String place);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Heading over the arrival window when the drop-off has no landmark
  ///
  /// In en, this message translates to:
  /// **'Expected arrival'**
  String get liveTripArrivalWindow;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Under the arrival window; {km} is whole from 10 km, one decimal below
  ///
  /// In en, this message translates to:
  /// **'About {km} km to go, from the last check-in'**
  String liveTripKmToGo(String km);

  /// Design canvas page M (specs/design-canvas). Buyer live trip: the control over the map that shows the whole route from the pickup; am and om words from the LiveTripAm and LiveTripOm boards
  ///
  /// In en, this message translates to:
  /// **'Whole route'**
  String get liveTripWholeRoute;

  /// Design canvas page M (specs/design-canvas). Buyer live trip: screen reader hint of the whole route control when the whole route is shown: tapping returns to the truck and the road ahead. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Near the truck'**
  String get liveTripNearTruck;

  /// Design canvas page M (specs/design-canvas). Web deliveries pane: the name of the plus button that magnifies the map (screen reader label and tooltip). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get liveTripZoomIn;

  /// Design canvas page M (specs/design-canvas). Web deliveries pane: the name of the minus button that shows more of the map (screen reader label and tooltip). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get liveTripZoomOut;

  /// Design canvas page M (specs/design-canvas). Buyer trip log, pickup proof: the link that opens the pickup photo larger. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'View photo'**
  String get liveTripViewPhoto;

  /// Design canvas page M (specs/design-canvas). Buyer live trip: screen reader label of the map legend. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Map legend'**
  String get liveTripLegendLabel;

  /// Design canvas page M (specs/design-canvas). Buyer live trip, map legend: the solid trail. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Driven'**
  String get liveTripLegendDriven;

  /// Design canvas page M (specs/design-canvas). Buyer live trip, map legend: the dashed estimate to the drop-off. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Road ahead'**
  String get liveTripLegendAhead;

  /// Design canvas page M (specs/design-canvas). Buyer live trip, map legend: the halo around the last check-in. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Truck is about here'**
  String get liveTripLegendTruck;

  /// Design canvas page M (specs/design-canvas). Live trip: the label under the Call button of a party; am and om words from the LiveTripAm and LiveTripOm boards
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get liveTripCall;

  /// Design canvas page M (specs/design-canvas). Buyer delivered: under the escrow amount; {time} is the end of the 48 h check window with its date. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you to do. The payment is released when the check window ends, {time}, unless you report a problem.'**
  String liveTripNothingToDoWindow(String time);

  /// Design canvas page M (specs/design-canvas). Farmer order on the road: under the payment steps. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you to do now. {buyer} must confirm delivery. Then the 48 h check window runs and the money is paid out to you.'**
  String liveTripFarmerNothingToDo(String buyer);

  /// Design canvas page M (specs/design-canvas). Farmer, after the buyer confirmed delivery: under the payment steps and on the delivered card. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you to do. You are paid when the check window ends, {time}, unless the buyer reports a problem.'**
  String liveTripFarmerNothingToDoWindow(String time);

  /// Design canvas page M (specs/design-canvas). Buyer trip log, under the price total: the buyer's next step; {place} is the drop-off landmark. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Next: you scan the driver\'s QR at {place}.'**
  String liveTripNextScanAt(String place);

  /// Design canvas page M (specs/design-canvas). Buyer trip log, under the price total, when the drop-off has no landmark. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Next: you scan the driver\'s QR when the truck arrives.'**
  String get liveTripNextScan;

  /// Design canvas page M (specs/design-canvas). Buyer trip log, the transport line: the quintals inside the parentheses, before the rate. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{count} quintals'**
  String liveTripQuintalsCount(String count);

  /// Design canvas page M (specs/design-canvas). Deliveries, the on the road card: the pill over the map. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Open map'**
  String get delivOpenMap;

  /// Design canvas page M (specs/design-canvas). Deliveries, the delivered card: opens the delivery. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get delivOpen;

  /// Design canvas page M (specs/design-canvas). Deliveries, the buyer's delivered card inside the 48 h window; {time} is its end. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you to do. The payment is released after {time} unless you report a problem.'**
  String delivNothingToDoReleased(String time);

  /// Design canvas page M (specs/design-canvas). Deliveries, the farmer's and the trucker's delivered card inside the 48 h window; {time} is its end. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you to do. You are paid after {time} unless the buyer reports a problem.'**
  String delivNothingToDoPaid(String time);

  /// Design canvas page M (specs/design-canvas). Deliveries, empty state title (BuyerDeliveriesEmpty board). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Nothing on the road yet'**
  String get delivEmptyTitle;

  /// Design canvas page M (specs/design-canvas). Deliveries, the buyer's empty state. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When a driver picks up one of your orders, you can follow the truck here.'**
  String get delivEmptyBodyBuyer;

  /// Design canvas page M (specs/design-canvas). Deliveries, the farmer's empty state. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When a driver picks up one of your crops, you can follow the truck here.'**
  String get delivEmptyBodyFarmer;

  /// Design canvas page M (specs/design-canvas). Deliveries, the trucker's empty state. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When you pick up a load, its delivery shows here.'**
  String get delivEmptyBodyTrucker;

  /// Design canvas page M (specs/design-canvas). Deliveries, the buyer's empty state: goes to the Market tab
  ///
  /// In en, this message translates to:
  /// **'Find crops'**
  String get delivEmptyFindCrops;

  /// Design canvas page M (specs/design-canvas). Deliveries, empty state: goes to the Orders tab. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'See my orders'**
  String get delivEmptySeeOrders;

  /// Design canvas page M (specs/design-canvas). Deliveries, the trucker's empty state: goes to the My Trips tab. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'See my trips'**
  String get delivEmptySeeTrips;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Under the arrival window when the last check-in is late
  ///
  /// In en, this message translates to:
  /// **'Wider window: no check-in for a while'**
  String get liveTripWiderWindow;

  /// LT-11 live trip (specs/features/live-trip.md section 4). The server has no arrival window yet (no drop-off point or no check-in)
  ///
  /// In en, this message translates to:
  /// **'No arrival estimate yet'**
  String get liveTripNoEta;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Progress step 1: the parties agreed
  ///
  /// In en, this message translates to:
  /// **'Agreed'**
  String get liveTripStepAgreed;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Progress step 2: the truck picked the crop up
  ///
  /// In en, this message translates to:
  /// **'Picked up'**
  String get liveTripStepPickedUp;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer: the money is safe; {amount} is the order total with its currency (etbCurrency)
  ///
  /// In en, this message translates to:
  /// **'Your {amount} stays in escrow until you scan the driver\'s QR.'**
  String liveTripEscrowNote(String amount);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer: the money is safe, when the order total is not on this device
  ///
  /// In en, this message translates to:
  /// **'Your money stays in escrow until you scan the driver\'s QR.'**
  String get liveTripEscrowNoteNoAmount;

  /// LT-11 live trip (specs/features/live-trip.md section 4). The last check-in is late; {trucker} is the driver's name
  ///
  /// In en, this message translates to:
  /// **'Likely no network on this road. Check-ins saved on {trucker}\'s phone will show when it reconnects.'**
  String liveTripLateNote(String trucker);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The driver paused; {time} is when sharing resumes (a clock time)
  ///
  /// In en, this message translates to:
  /// **'{trucker} paused sharing for a rest stop. It turns back on by itself at {time}.'**
  String liveTripPausedNote(String trucker, String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The driver declined sharing (Scans only)
  ///
  /// In en, this message translates to:
  /// **'{trucker} chose not to share the truck\'s location. The QR scans still record the pickup and the delivery.'**
  String liveTripScansOnlyNote(String trucker);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Offline: the map saved on the phone is shown; {time} is when it was fetched (a clock time)
  ///
  /// In en, this message translates to:
  /// **'You are offline. This is the map from {time}, it updates when you reconnect.'**
  String liveTripOfflineNote(String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Offline and no map saved on the phone yet
  ///
  /// In en, this message translates to:
  /// **'You are offline. The map shows when you reconnect.'**
  String get liveTripOfflineNoMap;

  /// LT-11 live trip (specs/features/live-trip.md section 4). The server could not read the track; the last saved map stays
  ///
  /// In en, this message translates to:
  /// **'The map cannot be updated right now.'**
  String get liveTripUnavailable;

  /// LT-11 live trip (specs/features/live-trip.md section 4). The server does not know this delivery for this person
  ///
  /// In en, this message translates to:
  /// **'This trip cannot be found.'**
  String get liveTripNotFound;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Link from the live trip to the trip log screen
  ///
  /// In en, this message translates to:
  /// **'Trip log and order'**
  String get liveTripTripLogLink;

  /// LT-11 live trip (specs/features/live-trip.md section 4). How many check-ins the truck sent
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 check-in} other{{count} check-ins}}'**
  String liveTripCheckIns(int count);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log screen title
  ///
  /// In en, this message translates to:
  /// **'Trip log'**
  String get liveTripTripLogTitle;

  /// LT-11 live trip (specs/features/live-trip.md section 4). A distance; {km} is whole from 10 km, one decimal below
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String liveTripKm(String km);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log stat label under a distance driven so far
  ///
  /// In en, this message translates to:
  /// **'done'**
  String get liveTripStatDone;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log stat label under the distance left
  ///
  /// In en, this message translates to:
  /// **'to go'**
  String get liveTripStatToGo;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Stat label under the time since pickup
  ///
  /// In en, this message translates to:
  /// **'on the road'**
  String get liveTripStatOnTheRoad;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Delivered summary stat label under the distance
  ///
  /// In en, this message translates to:
  /// **'driven'**
  String get liveTripStatDriven;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Delivered summary stat label under the check-in count
  ///
  /// In en, this message translates to:
  /// **'check-ins'**
  String get liveTripStatCheckIns;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: heading over the list of check-ins
  ///
  /// In en, this message translates to:
  /// **'Check-ins about every hour'**
  String get liveTripCheckInCadence;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: the viewer's pickup
  ///
  /// In en, this message translates to:
  /// **'Picked up, the farmer\'s QR was scanned'**
  String get liveTripLogPickup;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: the phone's hourly check-in
  ///
  /// In en, this message translates to:
  /// **'Hourly check-in'**
  String get liveTripLogHourly;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: a check-in every 15 minutes near a drop-off
  ///
  /// In en, this message translates to:
  /// **'Check-in near a stop'**
  String get liveTripLogNearStop;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: the driver tapped Check in now
  ///
  /// In en, this message translates to:
  /// **'The driver checked in'**
  String get liveTripLogManual;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: the driver tapped I've arrived
  ///
  /// In en, this message translates to:
  /// **'The driver arrived at a stop'**
  String get liveTripLogArrived;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: the driver turned sharing on
  ///
  /// In en, this message translates to:
  /// **'Sharing started'**
  String get liveTripLogStart;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: another order's stop on the same truck. Never named (privacy)
  ///
  /// In en, this message translates to:
  /// **'Another stop on this truck'**
  String get liveTripLogOtherStop;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: a check-in of an unknown kind
  ///
  /// In en, this message translates to:
  /// **'Check-in'**
  String get liveTripLogCheckIn;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log row: the driver paused sharing
  ///
  /// In en, this message translates to:
  /// **'Sharing paused'**
  String get liveTripLogPaused;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log tag on the newest check-in
  ///
  /// In en, this message translates to:
  /// **'latest'**
  String get liveTripLogLatest;

  /// Buyer trip log and the wide live trip (Fieldway boards): the title of the check-ins card; "about every hour" sits beside it
  ///
  /// In en, this message translates to:
  /// **'Check-ins'**
  String get liveTripCheckInsTitle;

  /// Buyer trip log (Fieldway board): how often the truck checks in, beside the Check-ins title
  ///
  /// In en, this message translates to:
  /// **'about every hour'**
  String get liveTripAboutEveryHour;

  /// Buyer trip log (Fieldway board): in the time column of the stop the truck goes to next
  ///
  /// In en, this message translates to:
  /// **'next'**
  String get liveTripLogNext;

  /// Buyer trip log and delivered screen (Fieldway boards): in the time column of what comes after the next stop, and beside the payout step after the check window
  ///
  /// In en, this message translates to:
  /// **'then'**
  String get liveTripLogThen;

  /// Buyer trip log (Fieldway board): tag on a check-in that waited on the phone; {time} is when it reached the server, on the viewer's clock
  ///
  /// In en, this message translates to:
  /// **'Sent late, no network until {time}'**
  String liveTripLogSentLateUntil(String time);

  /// Farmer order on the road (Fieldway board): beside the Buyer confirms delivery step while the truck arrives today
  ///
  /// In en, this message translates to:
  /// **'expected today'**
  String get liveTripExpectedToday;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log tag: the check-in waited on the phone over 15 minutes before it arrived
  ///
  /// In en, this message translates to:
  /// **'Sent late, no network'**
  String get liveTripLogSentLate;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log tag: another stop the truck has done
  ///
  /// In en, this message translates to:
  /// **'passed'**
  String get liveTripLogPassed;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log heading over the stops still to come
  ///
  /// In en, this message translates to:
  /// **'Ahead'**
  String get liveTripLogAhead;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: the buyer's own drop-off, last
  ///
  /// In en, this message translates to:
  /// **'Your drop-off: you scan the driver\'s QR here'**
  String get liveTripLogYourDropoff;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: what proves the pickup
  ///
  /// In en, this message translates to:
  /// **'Pickup proof'**
  String get liveTripPickupProof;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Delivered summary: what proves the drop-off
  ///
  /// In en, this message translates to:
  /// **'Drop-off proof'**
  String get liveTripDropoffProof;

  /// LT-11 live trip (specs/features/live-trip.md section 4). When the QR handoff was scanned; {time} is a clock time
  ///
  /// In en, this message translates to:
  /// **'QR scanned {time}'**
  String liveTripQrScannedAt(String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The phone recorded where the scan happened
  ///
  /// In en, this message translates to:
  /// **'GPS recorded'**
  String get liveTripGpsRecorded;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Chip: the order's money is held in escrow
  ///
  /// In en, this message translates to:
  /// **'In escrow'**
  String get liveTripInEscrow;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: who gets which part of the money; amounts carry their currency
  ///
  /// In en, this message translates to:
  /// **'{farmer} is paid {farmerAmount} and {trucker} {truckerAmount}, 48 h after you confirm delivery.'**
  String liveTripPayoutNote(
      String farmer, String farmerAmount, String trucker, String truckerAmount);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: the farmer's part of the money when the order has no transport cost
  ///
  /// In en, this message translates to:
  /// **'{farmer} is paid {amount}, 48 h after you confirm delivery.'**
  String liveTripPayoutNoteFarmerOnly(String farmer, String amount);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: help heading
  ///
  /// In en, this message translates to:
  /// **'Something wrong on the way?'**
  String get liveTripHelpTitle;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: no cancel after pickup, 48 h to report after delivery
  ///
  /// In en, this message translates to:
  /// **'A picked-up order can no longer be cancelled. Talk to {trucker} or {farmer} now. After delivery you have 48 h to report a problem, and the money waits until it is settled.'**
  String liveTripHelpBody(String trucker, String farmer);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Button: open the order chat with this party
  ///
  /// In en, this message translates to:
  /// **'Message {name}'**
  String liveTripMessageParty(String name);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Trip log: who sees the trail (privacy, spec section 7)
  ///
  /// In en, this message translates to:
  /// **'Only you and {farmer} see where this truck is, from the pickup until your delivery. Other stops are never named.'**
  String liveTripPrivacyNote(String farmer);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Under the map: what the grey rings are (privacy)
  ///
  /// In en, this message translates to:
  /// **'Grey rings are other stops on this truck. They are never named.'**
  String get liveTripGreyRingsNote;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving screen title: the truck is within 5 km
  ///
  /// In en, this message translates to:
  /// **'Truck arriving'**
  String get liveTripArrivingTitle;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving: minutes to the start of the arrival window
  ///
  /// In en, this message translates to:
  /// **'{trucker} is about {minutes} min away'**
  String liveTripArrivingMinutes(String trucker, int minutes);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving, when no arrival window is known
  ///
  /// In en, this message translates to:
  /// **'{trucker} is less than 5 km away'**
  String liveTripArrivingNear(String trucker);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving: the truck's distance to the drop-off; {km} is whole from 10 km, one decimal below
  ///
  /// In en, this message translates to:
  /// **'{km} km from the drop-off'**
  String liveTripKmFromDropoff(String km);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving: checklist heading
  ///
  /// In en, this message translates to:
  /// **'Before you scan'**
  String get liveTripBeforeYouScan;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving checklist item
  ///
  /// In en, this message translates to:
  /// **'Count the sacks and check the total weight'**
  String get liveTripCheckCount;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving checklist item
  ///
  /// In en, this message translates to:
  /// **'Check the crop is dry and clean'**
  String get liveTripCheckQuality;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving checklist item
  ///
  /// In en, this message translates to:
  /// **'Weigh a few sacks if you can'**
  String get liveTripCheckWeigh;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving: what the scan does to the money
  ///
  /// In en, this message translates to:
  /// **'Scanning confirms delivery. {farmer} and {trucker} are paid after a 48 h check window, unless you report a problem.'**
  String liveTripScanConfirmsNote(String farmer, String trucker);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Arriving: button that opens the delivery QR scan
  ///
  /// In en, this message translates to:
  /// **'Scan driver\'s QR'**
  String get liveTripScanDriversQr;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Delivered summary heading; {time} is a clock time
  ///
  /// In en, this message translates to:
  /// **'Delivered at {time}'**
  String liveTripDeliveredAt(String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The trip ended before this device saw the delivery's new status
  ///
  /// In en, this message translates to:
  /// **'This trip has ended'**
  String get liveTripEnded;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Delivered: button to report a problem while the 48 h window lasts; {time} is a date and clock time
  ///
  /// In en, this message translates to:
  /// **'Report a problem until {time}'**
  String liveTripReportProblemUntil(String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Delivered: heading over Rate Farmer and Rate Trucker
  ///
  /// In en, this message translates to:
  /// **'How did it go?'**
  String get liveTripHowDidItGo;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer: heading of the order on the road; {crop} is the crop name
  ///
  /// In en, this message translates to:
  /// **'Your {crop} is on the road'**
  String liveTripFarmerTitle(String crop);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer: heading when the crop is not known on this device
  ///
  /// In en, this message translates to:
  /// **'Your order is on the road'**
  String get liveTripFarmerTitleNoCrop;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer: how much goes to which buyer; {quantity} carries its unit
  ///
  /// In en, this message translates to:
  /// **'{quantity} to {buyer}'**
  String liveTripFarmerTo(String quantity, String buyer);

  /// LT-11 live trip (specs/features/live-trip.md section 4). The arrival window; {time} is a clock time range
  ///
  /// In en, this message translates to:
  /// **'Arrives {time}'**
  String liveTripArrives(String time);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer: heading over the payment steps
  ///
  /// In en, this message translates to:
  /// **'Your payment'**
  String get liveTripYourPayment;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer payment step 1
  ///
  /// In en, this message translates to:
  /// **'Buyer paid, held in escrow'**
  String get liveTripPayStepPaid;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer payment step 2
  ///
  /// In en, this message translates to:
  /// **'You handed over, QR scanned'**
  String get liveTripPayStepHandedOver;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer payment step 3
  ///
  /// In en, this message translates to:
  /// **'Buyer confirms delivery'**
  String get liveTripPayStepBuyerConfirms;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer payment step 4
  ///
  /// In en, this message translates to:
  /// **'48 h check window, then paid out'**
  String get liveTripPayStepPaidOut;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer: link to the order detail screen
  ///
  /// In en, this message translates to:
  /// **'Order details, price and timeline'**
  String get liveTripOrderDetailsLink;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Order detail, buyer and farmer, before pickup: where the live map will be
  ///
  /// In en, this message translates to:
  /// **'After pickup you will see the truck on a map in Deliveries.'**
  String get liveTripAfterPickupHint;

  /// Fieldway structure pass (specs/design-canvas). The trip's day on an order: buyer order detail header, trucker home Action needed card ("Thu 30 Oct trip")
  ///
  /// In en, this message translates to:
  /// **'{day} trip'**
  String orderTripOn(String day);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Deliveries card: the farmer the crop comes from
  ///
  /// In en, this message translates to:
  /// **'From {name}'**
  String liveTripFrom(String name);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Screen reader label of the map
  ///
  /// In en, this message translates to:
  /// **'Map of the trip. The truck was last near {place}.'**
  String liveTripMapSemantics(String place);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Screen reader label of the map without a town
  ///
  /// In en, this message translates to:
  /// **'Map of the trip'**
  String get liveTripMapSemanticsNoPlace;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Route ribbon: the buyer's own drop-off
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get liveTripYou;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Route ribbon: the drop-off, for the farmer
  ///
  /// In en, this message translates to:
  /// **'Drop-off'**
  String get liveTripDropoff;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Route ribbon: the pickup when its town is unknown
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get liveTripPickup;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Farmer card: when the truck picked the crop up; {time} is a clock time
  ///
  /// In en, this message translates to:
  /// **'On the road since {time}'**
  String liveTripOnTheRoadSince(String time);

  /// Fieldway design alignment (specs/design-canvas). Login: footer line under the register button, shown before the Telebirr label
  ///
  /// In en, this message translates to:
  /// **'Payments held safely in escrow'**
  String get loginEscrowFooter;

  /// Fieldway design alignment (specs/design-canvas). Login: outlined button that opens registration
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account? Register'**
  String get loginNoAccountRegister;

  /// Fieldway design alignment (specs/design-canvas). OTP screen: why the phone code is asked
  ///
  /// In en, this message translates to:
  /// **'We ask for this only when the number differs from your Fayda record.'**
  String get otpFaydaNumberNote;

  /// Fieldway design alignment (specs/design-canvas). Registration Fayda step: label on the dark ID card, shown in capitals
  ///
  /// In en, this message translates to:
  /// **'Digital ID'**
  String get faydaDigitalIdLabel;

  /// Fieldway design alignment (specs/design-canvas). Registration Fayda step: line under the verified legal name
  ///
  /// In en, this message translates to:
  /// **'Verified with Fayda'**
  String get faydaVerifiedWith;

  /// Fieldway design alignment (specs/design-canvas). Registration Fayda step: note at the bottom of the ID card
  ///
  /// In en, this message translates to:
  /// **'Your legal name comes from Fayda. Nobody can register in your name.'**
  String get faydaLegalNameNote;

  /// Fieldway design alignment (specs/design-canvas). Registration: step counter above the progress bar
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String registrationStepOf(int current, int total);

  /// Fieldway design alignment (specs/design-canvas). Registration role step: what comes next
  ///
  /// In en, this message translates to:
  /// **'Next you verify with Fayda, then add your details. Farmers skip the role details step.'**
  String get registrationRoleNextNote;

  /// Fieldway design alignment (specs/design-canvas). Registration Fayda step: line under the Verify with Fayda button
  ///
  /// In en, this message translates to:
  /// **'Needs internet for this step.'**
  String get joinFaydaNeedsInternet;

  /// Fieldway design alignment (specs/design-canvas). Registration personal info: helper under the Wereda field
  ///
  /// In en, this message translates to:
  /// **'Search places and towns, works offline'**
  String get joinWeredaHelper;

  /// Fieldway design alignment (specs/design-canvas). Registration personal info: tag on the locked legal name
  ///
  /// In en, this message translates to:
  /// **'From Fayda'**
  String get fromFayda;

  /// Fieldway design alignment (specs/design-canvas). Registration trucker step: text inside the camera frame
  ///
  /// In en, this message translates to:
  /// **'Place the license here'**
  String get placeLicenseHere;

  /// Fieldway design alignment (specs/design-canvas). Registration trucker step: button once a license photo exists
  ///
  /// In en, this message translates to:
  /// **'Retake License Photo'**
  String get retakeLicensePhoto;

  /// FUP-118. Registration trucker step: button under Retake that deletes the license photo and shows the empty camera frame again
  ///
  /// In en, this message translates to:
  /// **'Remove License Photo'**
  String get removeLicensePhoto;

  /// Fieldway design alignment (specs/design-canvas). Create crop listing: quantity times price preview
  ///
  /// In en, this message translates to:
  /// **'Total Listing Value'**
  String get totalListingValue;

  /// Fieldway design alignment (specs/design-canvas). Checkout: line under the amount
  ///
  /// In en, this message translates to:
  /// **'Held in escrow until you confirm delivery'**
  String get checkoutHeldInEscrowNote;

  /// Fieldway design alignment (specs/design-canvas). Place order: escrow assurance above the button
  ///
  /// In en, this message translates to:
  /// **'Your money is held safely. The farmer is asked first, then the trucker.'**
  String get placeOrderEscrowNote;

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen): search box hint; matches the crop and the names on a delivery
  ///
  /// In en, this message translates to:
  /// **'Crop, farmer or driver'**
  String get deliveriesSearchHint;

  /// Fieldway design alignment (specs/design-canvas). Deliveries: segmented switch, every delivery not delivered or cancelled
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get delivSegmentActive;

  /// Fieldway design alignment (specs/design-canvas). Deliveries card waiting for pickup: the trip's departure day after the farmer; {date} is a short date like Thu 30 Oct
  ///
  /// In en, this message translates to:
  /// **'pickup {date}'**
  String delivPickupOn(String date);

  /// Fieldway design alignment (specs/design-canvas). Deliveries card: a delivered delivery outside the buyer's report window; {date} is a short date
  ///
  /// In en, this message translates to:
  /// **'Delivered {date}'**
  String delivDeliveredOn(String date);

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) summary line under the title: trucks carrying the viewer's crops now
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 on the road} other{{count} on the road}}'**
  String delivSummaryOnTheRoad(int count);

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) summary line: deliveries not picked up yet
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 waiting for pickup} other{{count} waiting for pickup}}'**
  String delivSummaryWaiting(int count);

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) summary line: delivered within the last 48 hours, the buyer can still report a problem
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 in the check window} other{{count} in the check window}}'**
  String delivSummaryCheckWindow(int count);

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) list card: small word under the arrival window on the right, lowercase
  ///
  /// In en, this message translates to:
  /// **'arriving'**
  String get delivArrivingCaption;

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) list card of a delivery not picked up yet; {date} is a short date like Thu 30 Oct; followed by the map note
  ///
  /// In en, this message translates to:
  /// **'Waiting for pickup {date}'**
  String delivWaitingForPickupOn(String date);

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) list card: short note after the pickup day, lowercase, the live map begins once the truck scans the farmer's QR
  ///
  /// In en, this message translates to:
  /// **'map starts at pickup'**
  String get delivMapStartsAtPickup;

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen) list card of a delivered delivery, after 'Delivered Mon'; lowercase; {time} is a weekday and time like Wed 16:10
  ///
  /// In en, this message translates to:
  /// **'report a problem until {time}'**
  String delivReportProblemUntil(String time);

  /// Fieldway design alignment (specs/design-canvas). Create crop listing and create trip: offline save note under Save
  ///
  /// In en, this message translates to:
  /// **'Saved on your phone first, sent when you have network.'**
  String get savedOnPhoneFirstNote;

  /// Fieldway design alignment (specs/design-canvas). My Crops: note under the farmer's own listings
  ///
  /// In en, this message translates to:
  /// **'Only you see your listings here. Buyers see them in Find Crops.'**
  String get myCropsPrivacyNote;

  /// Fieldway design alignment (specs/design-canvas). Trucker home header: big title under the greeting
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get homeToday;

  /// Fieldway design alignment (specs/design-canvas). Home action card: a deadline that falls today, with the time of day
  ///
  /// In en, this message translates to:
  /// **'Due today {time}'**
  String homeDueToday(String time);

  /// Fieldway design alignment (specs/design-canvas). Home: link under the one Action needed card to the other orders waiting; opens the Orders list
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more} other{{count} more}}'**
  String homeActionMore(int count);

  /// Fieldway structure pass (specs/design-canvas). Trucker home trip card: the next stop is a drop-off near the town {place}, with the arrival the server estimates ("Next: drop-off in Dukem, about 12:35")
  ///
  /// In en, this message translates to:
  /// **'Next: drop-off in {place}, about {time}'**
  String homeNextDropoffAbout(String place, String time);

  /// Fieldway structure pass. Trucker home trip card: the next drop-off's town, before any arrival estimate
  ///
  /// In en, this message translates to:
  /// **'Next: drop-off in {place}'**
  String homeNextDropoffIn(String place);

  /// Fieldway structure pass. Trucker home trip card: the next pickup's town (the listing's place)
  ///
  /// In en, this message translates to:
  /// **'Next: pickup in {place}'**
  String homeNextPickupIn(String place);

  /// Fieldway design alignment (specs/design-canvas). Trucker home trip card: the next stop is a pickup at the farmer {name}
  ///
  /// In en, this message translates to:
  /// **'Next: pickup at {name}'**
  String homeNextPickup(String name);

  /// Fieldway design alignment (specs/design-canvas). Trucker home trip card: the next stop is a drop-off at the buyer {name}
  ///
  /// In en, this message translates to:
  /// **'Next: drop-off at {name}'**
  String homeNextDropoff(String name);

  /// Fieldway design alignment (specs/design-canvas). Trucker home trip card when no trip is posted: line under No active trip
  ///
  /// In en, this message translates to:
  /// **'Post a trip and buyers can book space on it.'**
  String get homeTripNoneHint;

  /// Fieldway design alignment (specs/design-canvas). Trucker home trip card, a booked trip not started: what to do on the trip day
  ///
  /// In en, this message translates to:
  /// **'Scan each farmer\'s QR at pickup'**
  String get homeTripMatchedLine;

  /// Fieldway design alignment (specs/design-canvas). Farmer home My Crops tile: line under the count
  ///
  /// In en, this message translates to:
  /// **'{active} active, {reserved} reserved'**
  String homeTileActiveReserved(int active, int reserved);

  /// Fieldway design alignment (specs/design-canvas). Farmer home Pending Orders tile: line under the count
  ///
  /// In en, this message translates to:
  /// **'waiting for you'**
  String get homeTileWaitingForYou;

  /// Farmer Orders filter: the orders waiting for the farmer to accept or reject, what Home's Pending Orders tile counts
  ///
  /// In en, this message translates to:
  /// **'Waiting for you'**
  String get ordersFilterWaitingForYou;

  /// Fieldway design alignment (specs/design-canvas). Buyer home Escrow tile: line under the amount (the buyer's money in escrow)
  ///
  /// In en, this message translates to:
  /// **'held in escrow'**
  String get homeTileHeldInEscrow;

  /// Fieldway design alignment (specs/design-canvas). Home Deliveries tile: line under the count of deliveries on the road
  ///
  /// In en, this message translates to:
  /// **'in transit'**
  String get homeTileInTransit;

  /// Fieldway design alignment (specs/design-canvas). Buyer home Active Orders tile: line under the count
  ///
  /// In en, this message translates to:
  /// **'in progress'**
  String get homeTileInProgress;

  /// Fieldway design alignment (specs/design-canvas). Buyer home Find Crops tile: line under the count of listings on the market
  ///
  /// In en, this message translates to:
  /// **'available now'**
  String get homeTileAvailableNow;

  /// Fieldway design alignment (specs/design-canvas). Buyer home Find Trips tile: line under the label (buyers browse every trucker's trips)
  ///
  /// In en, this message translates to:
  /// **'all trucks heading out'**
  String get homeTileBrowseAllTrips;

  /// Fieldway design alignment (specs/design-canvas). Home: the one-line Recent card; {event} is the latest activity line
  ///
  /// In en, this message translates to:
  /// **'Recent: {event}'**
  String homeRecentLine(String event);

  /// Fieldway design alignment (specs/design-canvas). Trip detail header: the trip's price; {price} is a number
  ///
  /// In en, this message translates to:
  /// **'{price} ETB per quintal'**
  String tripPricePerQuintalValue(String price);

  /// Fieldway design alignment (specs/design-canvas). Create trip: line under the route preview; no road data, so the distance is a straight line
  ///
  /// In en, this message translates to:
  /// **'About {km} km in a straight line, drawn on your phone'**
  String createTripRouteDistance(int km);

  /// Fieldway design alignment (specs/design-canvas). Create trip: screen reader label of the route preview
  ///
  /// In en, this message translates to:
  /// **'Route preview from {from} to {to}'**
  String createTripRoutePreviewLabel(String from, String to);

  /// Fieldway design alignment (specs/design-canvas). Create trip: icon button that swaps From and To
  ///
  /// In en, this message translates to:
  /// **'Swap origin and destination'**
  String get createTripSwapRoute;

  /// Fieldway design alignment (specs/design-canvas). Create trip: shown above the driver fields only when the profile did not prefill them
  ///
  /// In en, this message translates to:
  /// **'We could not fill your name and phone from your profile. Please add them.'**
  String get createTripDriverHint;

  /// Fieldway design alignment (specs/design-canvas). Trucker home trip card: heading over the load bar
  ///
  /// In en, this message translates to:
  /// **'Space on this trip'**
  String get tripSpaceTitle;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Create trip: the capacity typed in kilograms is outside the limits (the same limits as 0.1 to 1000 quintals)
  ///
  /// In en, this message translates to:
  /// **'Capacity must be between 10 and 100,000 kg'**
  String get invalidCapacityKg;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Create trip: label of the capacity field, entered in kilograms
  ///
  /// In en, this message translates to:
  /// **'Capacity (kg)'**
  String get capacityKg;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Create trip: label of the price field; 100 kg is one quintal
  ///
  /// In en, this message translates to:
  /// **'Price per 100 kg (ETB)'**
  String get pricePer100Kg;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Create trip: small muted line under the price field
  ///
  /// In en, this message translates to:
  /// **'(per quintal)'**
  String get perQuintalInParens;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip detail: small muted word after a price per 100 kg
  ///
  /// In en, this message translates to:
  /// **'(quintal)'**
  String get quintalInParens;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip detail and trip card: the trip's price
  ///
  /// In en, this message translates to:
  /// **'{price} ETB per 100 kg'**
  String tripPricePer100KgValue(String price);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip card: the unit after the price number
  ///
  /// In en, this message translates to:
  /// **'ETB/100 kg'**
  String get etbPer100KgShort;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip detail and trip mode: kilograms booked or loaded out of the truck's capacity; numbers
  ///
  /// In en, this message translates to:
  /// **'{amount} of {capacity} kg'**
  String tripKgOfKg(String amount, String capacity);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip detail: room left on the truck in kilograms; a number
  ///
  /// In en, this message translates to:
  /// **'{left} kg left'**
  String tripKgLeft(String left);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip card: kilograms booked out of the capacity; numbers
  ///
  /// In en, this message translates to:
  /// **'{booked} of {capacity} kg booked'**
  String tripKgBooked(String booked, String capacity);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip card and trip tile: room left on a trip in kilograms; a number
  ///
  /// In en, this message translates to:
  /// **'{kg} kg free'**
  String tripKgFree(String kg);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip detail: above Accept transport on the booking that waits for the trucker
  ///
  /// In en, this message translates to:
  /// **'It is your turn to answer. After you accept, contact opens.'**
  String get tripYourTurnNote;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip detail: the link at the end of the pickup scan note
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get tripOpenLink;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip mode: under Check in now, what the button does
  ///
  /// In en, this message translates to:
  /// **'Sends where you are now.'**
  String get tripModeCheckInSends;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip mode: under Check in now, when the next check-in is due (a clock time)
  ///
  /// In en, this message translates to:
  /// **'Next check-in is due by {time}.'**
  String tripModeNextDueBy(String time);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip mode: the estimated arrival at the next stop (a clock time)
  ///
  /// In en, this message translates to:
  /// **'about {time}'**
  String tripModeAboutTime(String time);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. Trip mode: the distance left to the next stop; a number
  ///
  /// In en, this message translates to:
  /// **'about {km} km'**
  String tripModeAboutKm(String km);

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. QR scan failed page: title
  ///
  /// In en, this message translates to:
  /// **'The scan did not work'**
  String get qrFailedTitle;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. QR scan failed page: after the reason
  ///
  /// In en, this message translates to:
  /// **'Nothing was lost.'**
  String get qrFailedNothingLost;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. QR scan failed page: the trucker leaves the scan
  ///
  /// In en, this message translates to:
  /// **'Back to trip'**
  String get qrFailedBackToTrip;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. QR scan failed page: note under the actions
  ///
  /// In en, this message translates to:
  /// **'Scanning also works without network.'**
  String get qrFailedOfflineNote;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. QR scan failed page: line beside Back at a pickup
  ///
  /// In en, this message translates to:
  /// **'Pickup scan'**
  String get qrFailedPickupScan;

  /// Design canvas page M (specs/design-canvas), am and om machine drafted, native review owed. QR scan failed page: line beside Back at a delivery
  ///
  /// In en, this message translates to:
  /// **'Delivery scan'**
  String get qrFailedDeliveryScan;

  /// Fieldway design alignment (specs/design-canvas). Trip detail: under the capacity once paid orders are booked (trip-listing-api 2.0.0 freezes them)
  ///
  /// In en, this message translates to:
  /// **'Booked trips keep their date, price and route.'**
  String get tripBookedTermsNote;

  /// Fieldway design alignment (specs/design-canvas). Trip detail, trucker with bookings: what to do at pickup (LT-09: sharing starts at the first pickup scan)
  ///
  /// In en, this message translates to:
  /// **'On the trip day, scan each farmer\'s QR at pickup. Live trip starts with the first scan.'**
  String get tripScanAtPickupNote;

  /// Fieldway design alignment (specs/design-canvas). Trip detail: under Cancel Trip when orders are booked (they move to awaiting_transport; the buyer may cancel for a full refund)
  ///
  /// In en, this message translates to:
  /// **'Cancelling hands booked orders back to their buyers, who can cancel for a full refund.'**
  String get tripCancelBookedNote;

  /// B-2. Trip detail, buyer only: the button that opens the crops listed where this truck starts, with this truck chosen for transport
  ///
  /// In en, this message translates to:
  /// **'Find crops on this route'**
  String get tripFindCrops;

  /// B-2. Trip detail, buyer only: the line under Find crops on this route; {from} is the place the truck starts from
  ///
  /// In en, this message translates to:
  /// **'Crops listed in {from}. Order one with this truck.'**
  String tripFindCropsNote(String from);

  /// B-2. Market opened from a trip (buyer): the page title; {from} is the place the truck starts from
  ///
  /// In en, this message translates to:
  /// **'Crops in {from}'**
  String tripCropsTitle(String from);

  /// B-2. Market opened from a trip (buyer): no listing at the truck's starting place; {from} is that place
  ///
  /// In en, this message translates to:
  /// **'No crops listed in {from} right now'**
  String tripCropsEmpty(String from);

  /// B-2. Market opened from a trip (buyer): the line under the empty message
  ///
  /// In en, this message translates to:
  /// **'New listings show here as farmers add them.'**
  String get tripCropsEmptyHint;

  /// B-2. Market opened from a trip (buyer): the line under the list; opening a listing has this truck chosen; {from} is the starting place
  ///
  /// In en, this message translates to:
  /// **'Crops listed in {from}, where this truck starts. Order one with transport to book this truck.'**
  String tripCropsFootnote(String from);

  /// B-2 and L-7. Shown when the buyer picks, or orders with, a truck whose departure day is over in Ethiopia; the phone falls back to choosing another truck
  ///
  /// In en, this message translates to:
  /// **'This truck already left. Choose another truck.'**
  String get tripLeftChooseAnother;

  /// L-7. My Trips, trucker: the status pill of an open trip whose departure day is over (buyers no longer see it)
  ///
  /// In en, this message translates to:
  /// **'Date passed'**
  String get tripStatusDatePassed;

  /// Fieldway design alignment (specs/design-canvas). Order detail summary, farmer: the crop money they are paid after delivery
  ///
  /// In en, this message translates to:
  /// **'You receive'**
  String get orderYouReceive;

  /// Fieldway design alignment (specs/design-canvas). Order detail summary, trucker: the transport cost of this order
  ///
  /// In en, this message translates to:
  /// **'Your transport pay'**
  String get orderYourTransportPay;

  /// Fieldway design alignment (specs/design-canvas). Deliveries (wide screen): the search box hides every delivery
  ///
  /// In en, this message translates to:
  /// **'No delivery matches that name.'**
  String get deliveriesNoSearchMatch;

  /// Fieldway design alignment (specs/design-canvas). Farmer reject reason sheet: what declining does to the buyer's money
  ///
  /// In en, this message translates to:
  /// **'The buyer gets a full refund.'**
  String get farmerRejectRefundNote;

  /// Fieldway design alignment (specs/design-canvas). Order detail, farmer answering a new order: note above Reject and Accept
  ///
  /// In en, this message translates to:
  /// **'Contact with the buyer opens when you accept. Rejecting asks why and refunds the buyer.'**
  String get farmerAnswerNote;

  /// Fieldway design alignment (specs/design-canvas). Checkout: how the payment asks the buyer to confirm it is them (AUTH_040 password up to 10,000 ETB, AUTH_041 Fayda above)
  ///
  /// In en, this message translates to:
  /// **'Payments over 10,000 ETB need Fayda. Smaller ones ask for your password.'**
  String get checkoutConfirmItsYouNote;

  /// Design canvas page M, PaymentM. Pill on the checkout's Confirm it's you card once the buyer confirmed for this payment. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Confirmed with Fayda'**
  String get checkoutConfirmedWithFayda;

  /// Design canvas page M, PaymentM. Pill on the checkout's Confirm it's you card once the buyer confirmed for this payment. am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Confirmed with your password'**
  String get checkoutConfirmedWithPassword;

  /// Fieldway design alignment (specs/design-canvas). My Crops card: paid orders out of the listing's quintals; numbers
  ///
  /// In en, this message translates to:
  /// **'{ordered} of {total} quintals ordered'**
  String myCropsOrderedOf(String ordered, String total);

  /// Fieldway design alignment (specs/design-canvas). My Crops card: a listing nobody has paid an order on; a number
  ///
  /// In en, this message translates to:
  /// **'{quantity} quintals, no orders yet'**
  String myCropsNoOrdersYet(String quantity);

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Farmer home header: the small line over the person's first name
  ///
  /// In en, this message translates to:
  /// **'Welcome back,'**
  String get homeWelcomeBack;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Home cards: the pill or link that opens the card's page (a verb)
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get homeOpen;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Farmer home Escrow tile: the line under the amount
  ///
  /// In en, this message translates to:
  /// **'held for you until the buyer confirms delivery'**
  String get homeTileHeldUntilConfirmed;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Trucker home trip card: booked kilograms out of the truck's capacity; numbers
  ///
  /// In en, this message translates to:
  /// **'{loaded} of {capacity} kg loaded'**
  String homeTripLoadedKg(String loaded, String capacity);

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. After a kilogram share, the same share in quintals, small and muted; numbers
  ///
  /// In en, this message translates to:
  /// **'({part} of {total} quintals)'**
  String quintalsOfInParens(String part, String total);

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Trucker home Payments row: the transport pay held in escrow; a number
  ///
  /// In en, this message translates to:
  /// **'{amount} ETB in escrow'**
  String homePaymentsInEscrow(String amount);

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. My Crops card: paid orders out of the listing's kilograms; numbers
  ///
  /// In en, this message translates to:
  /// **'{ordered} of {total} kg ordered'**
  String myCropsOrderedOfKg(String ordered, String total);

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. My Crops card: after the listing's kilograms, nobody has paid an order on it
  ///
  /// In en, this message translates to:
  /// **'no orders yet'**
  String get myCropsNoOrdersShort;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. My Crops with no listing: the title under the drawing
  ///
  /// In en, this message translates to:
  /// **'No crops listed yet'**
  String get myCropsEmptyTitle;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. My Crops with no listing: the line under the title
  ///
  /// In en, this message translates to:
  /// **'List your first crop so buyers can find it and send you orders.'**
  String get myCropsEmptyBody;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. My Crops with no listing: the orange button that opens Create listing
  ///
  /// In en, this message translates to:
  /// **'List a crop'**
  String get myCropsEmptyAction;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Create and edit listing: the quantity field's label, kilograms
  ///
  /// In en, this message translates to:
  /// **'Quantity (kg)'**
  String get quantityInKg;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. The kilogram unit after a number field
  ///
  /// In en, this message translates to:
  /// **'kg'**
  String get kgUnit;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Create and edit listing: the typed kilograms in quintals, short, beside the unit; a number
  ///
  /// In en, this message translates to:
  /// **'({count} q)'**
  String quintalsShortInParens(String count);

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Create and edit listing: the quantity is under one kilogram
  ///
  /// In en, this message translates to:
  /// **'Enter at least 1 kg.'**
  String get quantityKgTooSmall;

  /// Design canvas page M (specs/design-canvas); am and om machine drafted, native review owed. Create and edit listing: the quantity is over the server's limit (10,000 quintals)
  ///
  /// In en, this message translates to:
  /// **'Enter at most 1,000,000 kg.'**
  String get quantityKgTooLarge;

  /// Fieldway design alignment (specs/design-canvas). Create trip: under the departure date; the server refuses new orders on a trip leaving within 24 hours (ESC-15/17)
  ///
  /// In en, this message translates to:
  /// **'Buyers can book until 24 h before you leave.'**
  String get createTripBookingCutoffNote;

  /// Fieldway design alignment (specs/design-canvas). My Crops card: when the listing was posted; {date} is a short date
  ///
  /// In en, this message translates to:
  /// **'listed {date}'**
  String myCropsListedOn(String date);

  /// Fieldway design alignment (specs/design-canvas). My Crops card: a listing posted today, in place of "listed {date}"
  ///
  /// In en, this message translates to:
  /// **'listed today'**
  String get cropsListedToday;

  /// Fieldway design alignment (specs/design-canvas). My Crops: segmented switch label for the farmer's draft listings
  ///
  /// In en, this message translates to:
  /// **'Drafts'**
  String get cropsDrafts;

  /// Fieldway design alignment (specs/design-canvas). Trip detail booking card: under the trucker's transport pay for one booked order
  ///
  /// In en, this message translates to:
  /// **'your pay'**
  String get detailYourPay;

  /// Fieldway design alignment (specs/design-canvas). Trip detail booking card pill, first half: the farmer has not answered the order yet (followed by detailBookingAskedNext after a middle dot)
  ///
  /// In en, this message translates to:
  /// **'Waiting for the farmer'**
  String get detailBookingWaitingFarmer;

  /// Fieldway design alignment (specs/design-canvas). Trip detail booking card pill, second half: the trucker is asked after the farmer
  ///
  /// In en, this message translates to:
  /// **'you are asked next'**
  String get detailBookingAskedNext;

  /// Fieldway design alignment (specs/design-canvas). Trip detail booking card pill, after "Accepted" and a middle dot: the parties can reach each other
  ///
  /// In en, this message translates to:
  /// **'contact open'**
  String get detailBookingAcceptedContactOpen;

  /// Fieldway design alignment (specs/design-canvas). Trip detail header: booked quintals out of the capacity (followed by detailLeft after a middle dot); numbers
  ///
  /// In en, this message translates to:
  /// **'{booked} of {capacity} quintals'**
  String detailBookedOf(String booked, String capacity);

  /// Fieldway design alignment (specs/design-canvas). Trip detail header: the quintals of room left; a number
  ///
  /// In en, this message translates to:
  /// **'{left} left'**
  String detailLeft(String left);

  /// Fieldway design alignment (specs/design-canvas). Crop detail drawing: the label at the crop's place, after the place name and a middle dot
  ///
  /// In en, this message translates to:
  /// **'crop here'**
  String get detailCropHere;

  /// Fieldway design alignment (specs/design-canvas). Trip detail transport request: the farmer said yes and the trucker's deadline; {time} is the deadline on the viewer's clock
  ///
  /// In en, this message translates to:
  /// **'The farmer accepted. Please answer by {time}.'**
  String detailFarmerAcceptedAnswerBy(String time);

  /// Fieldway design alignment (specs/design-canvas). Trip detail header: the label over the load bar
  ///
  /// In en, this message translates to:
  /// **'Booked'**
  String get detailBooked;

  /// Fieldway design alignment (specs/design-canvas). Crop detail header: the listing's quantity still for sale; a number
  ///
  /// In en, this message translates to:
  /// **'{quintals} quintals left'**
  String detailQuintalsLeft(String quintals);

  /// Fieldway design alignment (specs/design-canvas). Crop detail drawing: straight-line distance from the crop to the buyer's place
  ///
  /// In en, this message translates to:
  /// **'About {km} km to you'**
  String detailKmToYou(int km);

  /// Fieldway design alignment (specs/design-canvas). Crop detail price card title: the quantity the price is for, with its unit ("For 1,500 kg")
  ///
  /// In en, this message translates to:
  /// **'For {quantity}'**
  String detailForQuantity(String quantity);

  /// Fieldway design alignment (specs/design-canvas). Suggested transport card: the unit under the price per quintal, short
  ///
  /// In en, this message translates to:
  /// **'ETB/q'**
  String get detailEtbPerQuintalShort;

  /// Fieldway design alignment (specs/design-canvas). Place order, under the quantity: the chosen trip has room for it; the room left
  ///
  /// In en, this message translates to:
  /// **'fits this trip ({quintals} quintals left)'**
  String detailFitsTrip(String quintals);

  /// Fieldway design alignment (specs/design-canvas). Place order, under the quantity: the chosen trip cannot carry it all; the room left
  ///
  /// In en, this message translates to:
  /// **'more than this trip has room for ({quintals} quintals left)'**
  String detailExceedsTrip(String quintals);

  /// Fieldway design alignment (specs/design-canvas). Place order transport card: link back to pick another trip
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get detailChange;

  /// Fieldway design alignment (specs/design-canvas). Place order quantity: screen reader label of the minus button (100 kg less)
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get detailLess;

  /// Fieldway design alignment (specs/design-canvas). Place order quantity: screen reader label of the plus button (100 kg more)
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get detailMore;

  /// Fieldway design alignment (specs/design-canvas). Create listing, under the location: what to do when the phone has no GPS fix
  ///
  /// In en, this message translates to:
  /// **'No GPS? Pick your wereda from the list instead.'**
  String get detailGpsPickFromList;

  /// Fieldway design alignment (specs/design-canvas). Create listing, under the description: why a phone number is refused there
  ///
  /// In en, this message translates to:
  /// **'No phone numbers: contact opens after payment is held in escrow.'**
  String get detailNoPhoneNumbersNote;

  /// Fieldway design alignment (specs/design-canvas). Create listing location drawing: the label at the farmer's position
  ///
  /// In en, this message translates to:
  /// **'Your farm'**
  String get detailYourFarm;

  /// Fieldway design alignment (specs/design-canvas). Order detail header, farmer answering: the page title
  ///
  /// In en, this message translates to:
  /// **'New order'**
  String get detailNewOrderTitle;

  /// Fieldway design alignment (specs/design-canvas). Order detail header, farmer answering: the crop and weight under the title ("Wheat · 1,200 kg from your listing")
  ///
  /// In en, this message translates to:
  /// **'{what} from your listing'**
  String detailFromYourListing(String what);

  /// Fieldway design alignment (specs/design-canvas). Order detail, farmer and trucker cards: the buyer's money is held
  ///
  /// In en, this message translates to:
  /// **'Paid into escrow'**
  String get detailPaidIntoEscrow;

  /// Fieldway design alignment (specs/design-canvas). Order detail, farmer card: the row naming who collects the crop
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get detailPickupLabel;

  /// Fieldway design alignment (specs/design-canvas). Order detail, farmer card pickup row: the trucker's truck
  ///
  /// In en, this message translates to:
  /// **'{name}\'s truck'**
  String detailTruckOf(String name);

  /// Fieldway design alignment (specs/design-canvas). Order detail, farmer card pickup row: a self-pickup order, no truck
  ///
  /// In en, this message translates to:
  /// **'The buyer collects it'**
  String get detailBuyerCollects;

  /// Fieldway design alignment (specs/design-canvas). Order detail, buyer: the row at the foot with the money held
  ///
  /// In en, this message translates to:
  /// **'Held in escrow'**
  String get detailHeldInEscrow;

  /// Fieldway design alignment (specs/design-canvas). Who has agreed, first row: the buyer paid; {party} is "You" or the buyer's name, drawn in bold
  ///
  /// In en, this message translates to:
  /// **'{party} paid'**
  String detailPartyPaid(String party);

  /// Fieldway design alignment (specs/design-canvas). Who has agreed rows: the party's name and role ("Almaz Bekele, farmer"); the name is drawn in bold
  ///
  /// In en, this message translates to:
  /// **'{name}, {role}'**
  String detailPartyRole(String name, String role);

  /// Fieldway design alignment (specs/design-canvas). Who has agreed rows: the viewer's own name
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get detailYou;

  /// Fieldway design alignment (specs/design-canvas). Order timeline card: the steps after the four shown, as a list; then the tap hint
  ///
  /// In en, this message translates to:
  /// **'Then {steps}. Tap a step to read what it means.'**
  String detailTimelineThen(String steps);

  /// Fieldway design alignment (specs/design-canvas). Order timeline card: the tap hint when every step is shown
  ///
  /// In en, this message translates to:
  /// **'Tap a step to read what it means.'**
  String get detailTimelineTapStep;

  /// Fieldway design alignment (specs/design-canvas). Joins a list's last item ("A, B and C"); {head} is the comma-joined start
  ///
  /// In en, this message translates to:
  /// **'{head} and {last}'**
  String detailListAnd(String head, String last);

  /// Fieldway design alignment (specs/design-canvas). Order detail contact card: the trucker's row while they have not answered the transport request
  ///
  /// In en, this message translates to:
  /// **'Contact opens when the trucker accepts'**
  String get detailContactOpensWhenTruckerAccepts;

  /// Fieldway design alignment (specs/design-canvas). Order detail contact card: screen reader label of the message button
  ///
  /// In en, this message translates to:
  /// **'Message {name}'**
  String detailMessageParty(String name);

  /// Fieldway design alignment (specs/design-canvas). Order detail contact card: screen reader label of the call button (opens Call and Copy)
  ///
  /// In en, this message translates to:
  /// **'Call {name}'**
  String detailCallParty(String name);

  /// Fieldway design alignment (specs/design-canvas). Trip log, buyer: an unnamed stop before the buyer's drop-off; {minutes} is the estimate at the pace of the arrival window
  ///
  /// In en, this message translates to:
  /// **'About {minutes} min, then on to you'**
  String liveTripLogStopAhead(int minutes);

  /// Fieldway structure pass (specs/design-canvas). Find Crops transport pill: the room left on the trip, short ("Transport Thu · 18 q room"); q is quintals
  ///
  /// In en, this message translates to:
  /// **'{quintals} q room'**
  String marketQuintalsRoom(String quintals);

  /// Fieldway structure pass. Crop detail suggested transport: the room left on the trip ("Meki → Addis Ababa · 18 quintals room · 4.7")
  ///
  /// In en, this message translates to:
  /// **'{quintals} quintals room'**
  String detailQuintalsRoom(String quintals);

  /// Fieldway design alignment (specs/design-canvas). Find Crops card: the one trip this week that can carry the crop; {day} is a short weekday, followed by the room left
  ///
  /// In en, this message translates to:
  /// **'Transport {day}'**
  String marketTransportOn(String day);

  /// Fieldway design alignment (specs/design-canvas). Find Crops card: how many trips this week can carry the crop
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 trip this week} other{{count} trips this week}}'**
  String marketTripsThisWeek(int count);

  /// Fieldway design alignment (specs/design-canvas). Find Crops card: no trip this week can carry the crop
  ///
  /// In en, this message translates to:
  /// **'No trip yet'**
  String get marketNoTripYet;

  /// Fieldway design alignment (specs/design-canvas). Find Crops: line under the list; the buyer sees every listing, those a trip this week can carry to their drop-off place first
  ///
  /// In en, this message translates to:
  /// **'Every farmer\'s listing, sorted by the best match for {place}.'**
  String marketFootnote(String place);

  /// Fieldway design alignment (specs/design-canvas). Find Crops: line under the list when the buyer's profile has no place; the listings with a trip this week come first
  ///
  /// In en, this message translates to:
  /// **'Every farmer\'s listing, sorted by the best transport match.'**
  String get marketFootnoteNoPlace;

  /// Lite (WC-281). Find Crops: line under the list; the buyer sees every listing, those nearest to their own area first, newest first among equally near ones. No transport in Lite. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Every farmer\'s listing, nearest to {place} first.'**
  String liteMarketFootnote(String place);

  /// Lite (WC-281). Find Crops: line under the list when the buyer's profile has no place the app can locate; the newest listings come first. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Every farmer\'s listing, newest first.'**
  String get liteMarketFootnoteNoPlace;

  /// Fieldway design alignment (specs/design-canvas). Find Crops card title after the crop: what the listing still has; a number
  ///
  /// In en, this message translates to:
  /// **'{quantity} quintals left'**
  String marketQuintalsLeft(String quantity);

  /// Action needed card (Home, and the buyer's Orders tab): the black pill that opens the waiting order. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get actionOpen;

  /// Order detail, Who has agreed: the pill on another party's row while their answer is awaited; {time} is a clock time, with the day when not today. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Answer due {time}'**
  String commitmentAnswerDue(String time);

  /// Order detail: names the farmer inside the buyer's waiting note when the farmer has no shown name. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'the farmer'**
  String get commitmentTheFarmer;

  /// Order detail: names the trucker inside the buyer's waiting note when the trucker has no shown name. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'the trucker'**
  String get commitmentTheTrucker;

  /// Order detail: names the farmer inside the buyer's waiting note ("Now waiting for Almaz Bekele, the farmer, to answer"). Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{name}, the farmer,'**
  String commitmentWhoFarmer(String name);

  /// Order detail: names the trucker inside the buyer's waiting note ("Now waiting for Dawit Tesfaye, the trucker, to answer"). Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{name}, the trucker,'**
  String commitmentWhoTrucker(String name);

  /// Order detail, buyer: who the paid order waits for and by when; the buyer has nothing to do. {who} is the party with their role. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Now waiting for {who} to answer by {time}. You do not need to do anything.'**
  String commitmentBuyerWaitingOnBy(String who, String time);

  /// Order detail, buyer: who the paid order waits for, when the order carries no deadline; the buyer has nothing to do. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Now waiting for {who} to answer. You do not need to do anything.'**
  String commitmentBuyerWaitingOn(String who);

  /// Order detail, buyer: follows the waiting note while the farmer decides on an order with transport. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When the farmer accepts, the trucker is asked next.'**
  String get commitmentThenTruckerAsked;

  /// Order detail, buyer: follows the waiting note while the trucker decides. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When the trucker accepts, contact opens here.'**
  String get commitmentContactOpensOnTruckerAccept;

  /// Order detail, farmer answering a new order: under the farmer's own row; {time} is a clock time, with the day when not today. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'It is your turn: accept or reject by {time}.'**
  String commitmentYourTurnBy(String time);

  /// Order detail, farmer answering a new order that carries no deadline: under the farmer's own row. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'It is your turn: accept or reject.'**
  String get commitmentYourTurn;

  /// Order detail, farmer answering a new order with transport: what accepting does, after the your-turn sentence. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When you accept, the trucker is asked next and the buyer\'s payment stays in escrow.'**
  String get commitmentFarmerAcceptThenTrucker;

  /// Order detail, farmer answering a new order the buyer collects: what accepting does, after the your-turn sentence. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'When you accept, the buyer\'s payment stays in escrow.'**
  String get commitmentFarmerAcceptEscrowStays;

  /// Farmer's confirm step before rejecting an order: the sheet's title. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Reject this order?'**
  String get rejectConfirmTitle;

  /// Farmer's confirm step before rejecting an order: what rejecting means for the buyer and their money. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The buyer is told you cannot fill this order, and their payment is refunded from escrow.'**
  String get rejectConfirmBody;

  /// Farmer's confirm step before rejecting an order: the reason the farmer just picked. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String rejectConfirmReason(String reason);

  /// Farmer's confirm step before rejecting an order: the red destructive button. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Yes, reject order'**
  String get rejectConfirmYes;

  /// Farmer's confirm step before rejecting an order: the way back, nothing is rejected. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Keep order'**
  String get rejectConfirmKeep;

  /// Order detail contact row: the label under the round Message button. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get contactMessageLabel;

  /// Place order, under the quantity: the chosen trip has room for it; {quantity} is the room left as a formatted kg amount with its unit, the quintals follow in parentheses. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'fits this trip, {quantity} left'**
  String placeOrderFitsTripKg(String quantity);

  /// Place order, under the quantity: the chosen trip has no room for it; {quantity} is the room left as a formatted kg amount with its unit, the quintals follow in parentheses. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'more than this trip has room for, {quantity} left'**
  String placeOrderExceedsTripKg(String quantity);

  /// Suggested transport card: the trip's price per quintal in birr, in parentheses under the price per kg ("1.50 ETB/kg (150/quintal)"). Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'({price}/quintal)'**
  String pricePerQuintalInParens(String price);

  /// Place Order transport row: the trip's price per kg first, the price per quintal in parentheses ("1.50 ETB per kg (150 per quintal)"). Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{perKg} ETB per kg ({perQuintal} per quintal)'**
  String transportPricePerKgAndQuintal(String perKg, String perQuintal);

  /// Create buying intent: label of the quantity field; the buyer types kilograms, the app stores quintals. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Quantity needed (kg)'**
  String get quantityNeededKg;

  /// Find Crops card title after the crop: what the listing still has, in kilograms ("2,800 kg left"); {quantity} is a formatted kg amount with its unit. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{quantity} left'**
  String marketKgLeft(String quantity);

  /// Find Crops transport pill and suggested transport line: the room left on the trip in kilograms ("1,800 kg room"); {quantity} is a formatted kg amount with its unit. Design canvas page M (specs/design-canvas). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{quantity} room'**
  String marketKgRoom(String quantity);

  /// Fieldway design alignment (specs/design-canvas). Find Crops: the header button that shows or hides the search box and the price range
  ///
  /// In en, this message translates to:
  /// **'Search and price filters'**
  String get marketSearchToggle;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer delivered board, escrow card: the order's money still held; {amount} is the sum with ETB
  ///
  /// In en, this message translates to:
  /// **'{amount} in escrow'**
  String liveTripEscrowAmount(String amount);

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer delivered board, escrow card: chip, the money is not paid out yet
  ///
  /// In en, this message translates to:
  /// **'Release pending'**
  String get liveTripReleasePending;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer delivered board, escrow card: step done when the buyer scanned the driver's QR
  ///
  /// In en, this message translates to:
  /// **'You confirmed delivery'**
  String get liveTripYouConfirmedDelivery;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer delivered board, escrow card: step, the end of the 48 h window to report a problem
  ///
  /// In en, this message translates to:
  /// **'Check window ends'**
  String get liveTripCheckWindowEnds;

  /// LT-11 live trip (specs/features/live-trip.md section 4). Buyer delivered board, escrow card: who is paid what after the window; {amount} is the sum with ETB
  ///
  /// In en, this message translates to:
  /// **'{name} gets {amount}'**
  String liveTripPartyGets(String name, String amount);

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: title of the required photo section
  ///
  /// In en, this message translates to:
  /// **'Photos of your crop'**
  String get cropPhotosTitle;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: what photos buyers need, under the section title
  ///
  /// In en, this message translates to:
  /// **'Add 2 to 4 clear photos in daylight: the whole pile and a close-up of the grain.'**
  String get cropPhotosHint;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: how many photos are added out of the most allowed
  ///
  /// In en, this message translates to:
  /// **'{count} of {max}'**
  String cropPhotosCount(int count, int max);

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: button that opens the camera
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get cropPhotosTake;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: button that opens the phone's photo gallery
  ///
  /// In en, this message translates to:
  /// **'From gallery'**
  String get cropPhotosGallery;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: tooltip of the button that removes one photo
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get cropPhotosRemove;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: error when saving with too few photos
  ///
  /// In en, this message translates to:
  /// **'Add at least {min} photos of your crop.'**
  String cropPhotosRequired(int min);

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: shown when the farmer picked more photos than fit
  ///
  /// In en, this message translates to:
  /// **'You can add up to {max} photos.'**
  String cropPhotosLimitReached(int max);

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: a picked file is not a usable image
  ///
  /// In en, this message translates to:
  /// **'That file is not a photo we can use. Choose a JPEG, PNG or WebP photo.'**
  String get cropPhotosUnsupported;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: a picked photo is over the 10 MB upload cap
  ///
  /// In en, this message translates to:
  /// **'That photo is too large. Choose a smaller one.'**
  String get cropPhotosTooLarge;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: the camera or gallery failed to open
  ///
  /// In en, this message translates to:
  /// **'Could not open the camera or gallery. Check the app\'s permissions and try again.'**
  String get cropPhotosPickFailed;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing (web): saving failed because a photo upload failed
  ///
  /// In en, this message translates to:
  /// **'The photos did not upload. Check your connection and save again.'**
  String get cropPhotosUploadFailed;

  /// crop-listing-api.md 1.6.0, crop photos. Create crop listing: tag on the first photo, the one buyers see in the list
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get cropPhotoCover;

  /// crop-listing-api.md 1.6.0, crop photos. Crop photos: screen reader label of one photo
  ///
  /// In en, this message translates to:
  /// **'Photo {index} of {count}'**
  String cropPhotoPosition(int index, int count);

  /// crop-listing-api.md 1.6.0, crop photos. Marketplace card: screen reader label of the listing photo with its photo count
  ///
  /// In en, this message translates to:
  /// **'{count} photos'**
  String cropPhotosCountLabel(int count);

  /// crop-listing-api.md 1.6.0, crop photos. Crop photos: screen reader label when a photo cannot be shown (still processing or offline)
  ///
  /// In en, this message translates to:
  /// **'Photo not available yet'**
  String get cropPhotoUnavailable;

  /// Crop photos: tooltip of the arrow button that shows the photo before this one (listing detail and full-screen viewer)
  ///
  /// In en, this message translates to:
  /// **'Previous photo'**
  String get cropPhotoPrevious;

  /// Crop photos: tooltip of the arrow button that shows the photo after this one (listing detail and full-screen viewer)
  ///
  /// In en, this message translates to:
  /// **'Next photo'**
  String get cropPhotoNext;

  /// QR scan (T-1): button under the camera, and on the camera error panel, to type the 9-digit handoff code instead of scanning
  ///
  /// In en, this message translates to:
  /// **'Type the code instead'**
  String get qrTypeCodeInstead;

  /// QR scan (T-1): title of the page where the 9-digit handoff code is typed
  ///
  /// In en, this message translates to:
  /// **'Type the code'**
  String get qrTypeCodeTitle;

  /// QR scan (T-1), trucker at pickup: where the typed code comes from
  ///
  /// In en, this message translates to:
  /// **'Ask the farmer to tap \"Camera not working?\" on their QR screen, then type the 9 digits shown there.'**
  String get qrTypeCodePickupHint;

  /// QR scan (T-1), buyer at drop-off: where the typed code comes from, and the warning not to type it before the crops arrived
  ///
  /// In en, this message translates to:
  /// **'Ask the trucker to open the drop-off QR and tap \"Camera not working?\", then type the 9 digits shown there. Type it only when the crops are in front of you.'**
  String get qrTypeCodeDropoffHint;

  /// QR scan (T-1), buyer collecting at the farm (self-pickup): where the typed code comes from, and the warning
  ///
  /// In en, this message translates to:
  /// **'Ask the farmer to tap \"Camera not working?\" on their QR screen, then type the 9 digits shown there. Type it only when the crops are in front of you.'**
  String get qrTypeCodeSelfPickupHint;

  /// QR scan (T-1): label of the field for the typed handoff code
  ///
  /// In en, this message translates to:
  /// **'9-digit code'**
  String get qrTypeCodeLabel;

  /// QR scan (T-1): button that checks the typed code's check digit on the phone
  ///
  /// In en, this message translates to:
  /// **'Check code'**
  String get qrTypeCodeCheck;

  /// QR scan (T-1): the typed code's check digit is wrong (a mistyped or swapped digit)
  ///
  /// In en, this message translates to:
  /// **'This code has a typo. Check each digit and type it again.'**
  String get qrTypeCodeTypo;

  /// QR scan (T-1): the typed code has fewer than 9 digits
  ///
  /// In en, this message translates to:
  /// **'Type all 9 digits.'**
  String get qrTypeCodeIncomplete;

  /// QR scan: after a scan the phone has only read the code; the server checks it once the confirm reaches it (replaces "Verification Passed")
  ///
  /// In en, this message translates to:
  /// **'QR code read. The server checks it when your phone is online.'**
  String get deliveryQrReadCheckedOnline;

  /// QR scan (T-1): after a typed code passed its check digit; the server checks the code itself
  ///
  /// In en, this message translates to:
  /// **'Code typed. The server checks it when your phone is online.'**
  String get deliveryCodeTypedCheckedOnline;

  /// QR scan (T-1): no GPS fix, and a typed code cannot be confirmed without one. FUP-447: the headline only (am and om cut to their first sentence); the reason (location off, not allowed, blocked, no signal), Try location again and on the phone Open settings follow
  ///
  /// In en, this message translates to:
  /// **'A typed code needs your location.'**
  String get qrTypedCodeNeedsGps;

  /// QR scan (T-1): button that asks for a GPS fix again
  ///
  /// In en, this message translates to:
  /// **'Try location again'**
  String get qrRetryLocation;

  /// FUP-138. am and om machine drafted, native review owed. QR scan, self-pickup: no usable GPS fix, so Confirm stays off (the server refuses a self-pickup confirm without one). The reason follows on its own line
  ///
  /// In en, this message translates to:
  /// **'Confirming a pickup at the farm needs your location.'**
  String get qrSelfPickupNeedsGps;

  /// FUP-138. am and om machine drafted, native review owed. QR scan, self-pickup: no fix came in time, or the browser gave no position (web cannot tell that location is off). FUP-447: also on the QR scan of every other leg
  ///
  /// In en, this message translates to:
  /// **'No location signal yet. Check that location is on, move to an open spot outside, then tap Try location again.'**
  String get qrLocationNoSignal;

  /// FUP-447 (SPK-01 1.5). am and om machine drafted, native review owed. QR scan, a scanned trucker pickup or a buyer at a trucker's drop-off: no usable fix, and Confirm still works without one. The reason, Try location again and (phone, denied for good) Open settings follow
  ///
  /// In en, this message translates to:
  /// **'No location added. You can still confirm without it.'**
  String get qrLocationOptionalMissing;

  /// QR scan (T-1), mobile: snackbar after a pickup confirmed with a typed code was queued
  ///
  /// In en, this message translates to:
  /// **'Pickup saved. The code is checked when your phone is online.'**
  String get qrPickupSavedCheckOnline;

  /// QR scan (T-1), mobile: snackbar after a delivery confirmed with a typed code was queued
  ///
  /// In en, this message translates to:
  /// **'Delivery saved. The code is checked when your phone is online.'**
  String get qrDeliverySavedCheckOnline;

  /// QR scan (T-1): camera error panel title when the camera permission was refused
  ///
  /// In en, this message translates to:
  /// **'The camera is not allowed'**
  String get qrCameraDeniedTitle;

  /// QR scan (T-1), Android: how to allow the camera
  ///
  /// In en, this message translates to:
  /// **'Allow the camera for WeredaConnect in your phone\'s settings, then tap Try Again.'**
  String get qrCameraDeniedText;

  /// QR scan (T-1), web: how to allow the camera
  ///
  /// In en, this message translates to:
  /// **'Allow the camera for this site in your browser\'s settings, then tap Try Again.'**
  String get qrCameraDeniedTextWeb;

  /// QR scan (T-1): camera error panel title when the camera is missing or busy
  ///
  /// In en, this message translates to:
  /// **'The camera is not working'**
  String get qrCameraUnavailableTitle;

  /// QR scan (T-1): what to do when the camera is missing or busy
  ///
  /// In en, this message translates to:
  /// **'Close other apps that use the camera, then tap Try Again. You can also type the code instead.'**
  String get qrCameraUnavailableText;

  /// QR scan (T-1), Android: opens the app's page in the phone's settings
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get qrCameraOpenSettings;

  /// QR screen (T-1): reveals the 9-digit code under the QR
  ///
  /// In en, this message translates to:
  /// **'Camera not working?'**
  String get qrCameraNotWorking;

  /// QR screen (T-1): heading over the revealed 9-digit code
  ///
  /// In en, this message translates to:
  /// **'Code to type instead of scanning'**
  String get qrShowCodeTitle;

  /// QR screen (T-1): warning under the revealed 9-digit code
  ///
  /// In en, this message translates to:
  /// **'Show this code only to the person in front of you. Never read it out on the phone or send it in a message.'**
  String get qrShowCodeWarning;

  /// Trucker (T-3), trip mode and delivery detail: opens the QR the buyer scans at the drop-off
  ///
  /// In en, this message translates to:
  /// **'Show drop-off QR'**
  String get deliveryShowDropoffQr;

  /// Trucker (T-3): title of the drop-off QR screen
  ///
  /// In en, this message translates to:
  /// **'Drop-off QR'**
  String get deliveryDropoffQrTitle;

  /// Trucker (T-3): instruction on the drop-off QR screen
  ///
  /// In en, this message translates to:
  /// **'Show this QR code to the buyer when you hand over the crops'**
  String get deliveryDropoffQrInstruction;

  /// Trucker (T-3): note on the drop-off QR screen
  ///
  /// In en, this message translates to:
  /// **'Kept on this phone from your pickup scan. It works offline, and the buyer\'s scan confirms the delivery.'**
  String get deliveryDropoffQrNote;

  /// Trucker (T-3): drop-off screen when the pickup was confirmed with a typed code
  ///
  /// In en, this message translates to:
  /// **'You confirmed the pickup with a typed code, so there is no QR to show. The buyer types this code instead.'**
  String get deliveryDropoffCodeOnly;

  /// Delivery error (T-1, DELIVERY_CODE_MISMATCH): the server refused a typed handoff code
  ///
  /// In en, this message translates to:
  /// **'The typed code does not match this delivery, so it was not confirmed. Check the code and try again.'**
  String get deliveryErrorCodeMismatch;

  /// Delivery error (T-1, DELIVERY_CODE_LOCKED): five wrong typed codes
  ///
  /// In en, this message translates to:
  /// **'Too many wrong codes for this delivery, so typed codes are locked. Scan the QR code instead, or ask the person showing it to make a new code.'**
  String get deliveryErrorCodeLocked;

  /// Dispute screen on web (FUP-43): the server asked for the password again (AUTH_040) and the prompt was cancelled, so the dispute was not sent
  ///
  /// In en, this message translates to:
  /// **'Dispute not sent. Confirm it\'s you to send it.'**
  String get deliveryDisputeNotConfirmed;

  /// Delivery error (T-1, DELIVERY_CODE_GPS_REQUIRED): a paid delivery's typed code came without GPS
  ///
  /// In en, this message translates to:
  /// **'A typed code needs your location. Turn on location and try again.'**
  String get deliveryErrorCodeGpsRequired;

  /// Trip mode (T-5): button and confirm action that stop sharing the truck's location for the trip
  ///
  /// In en, this message translates to:
  /// **'Stop sharing'**
  String get tripModeStopSharing;

  /// Trip mode (T-5): confirm dialog title
  ///
  /// In en, this message translates to:
  /// **'Stop sharing for this trip?'**
  String get tripModeStopSharingTitle;

  /// Trip mode (T-5): confirm dialog text, what stopping costs
  ///
  /// In en, this message translates to:
  /// **'The buyer loses the truck\'s live position, and the automatic in-transit check-ins stop. QR scans still confirm pickup and delivery. Sharing cannot be turned back on for this trip.'**
  String get tripModeStopSharingBody;

  /// Trip mode (T-5): sharing card after the trucker stopped sharing
  ///
  /// In en, this message translates to:
  /// **'Sharing stopped'**
  String get tripModeStoppedTitle;

  /// Trip mode (T-5): sharing card text after the trucker stopped sharing
  ///
  /// In en, this message translates to:
  /// **'You stopped sharing for this trip. QR scans still confirm pickup and delivery.'**
  String get tripModeStoppedText;

  /// Trip mode (T-2): sharing card of a trip opened from the home card before any sharing answer
  ///
  /// In en, this message translates to:
  /// **'Your location is not shared for this trip yet. It is set at your first pickup scan.'**
  String get tripModeNotSharingYet;

  /// Trucker home (T-6): trip card when the trip cannot be read, with Retry
  ///
  /// In en, this message translates to:
  /// **'Could not load your trip. Check your connection and try again.'**
  String get homeTripLoadFailed;

  /// Trip detail, owner (T-2): button per pickup still waiting; name is the farmer
  ///
  /// In en, this message translates to:
  /// **'Scan pickup QR: {name}'**
  String tripScanPickupQrFor(String name);

  /// Delivery error (T-1, DELIVERY_CODE_LOCKED_DROPOFF): five wrong typed codes at a trucker's drop-off, whose code cannot be renewed; the way out is the trucker's QR or support
  ///
  /// In en, this message translates to:
  /// **'Too many wrong codes for this drop-off, so typed codes are locked. Scan the trucker\'s drop-off QR if they have one. If not, contact support: they can confirm the handoff with you and the trucker.'**
  String get deliveryErrorCodeLockedDropoff;

  /// Trucker (ESC-35): note on the drop-off QR screen for the trucker's own code
  ///
  /// In en, this message translates to:
  /// **'Made on this phone for this delivery. It works offline, and the buyer\'s scan or typed code confirms the delivery. Lost or locked? Make a new code.'**
  String get deliveryDropoffQrOwnNote;

  /// Trucker (ESC-35): button on the drop-off QR screen that makes a new code (replaces a lost or locked one)
  ///
  /// In en, this message translates to:
  /// **'New drop-off code'**
  String get deliveryDropoffNewCode;

  /// Trucker (ESC-35): the drop-off code could not be registered with the server (offline web)
  ///
  /// In en, this message translates to:
  /// **'Not on the server yet. It is sent again each time you open this QR while online, and the buyer\'s confirm waits for it.'**
  String get deliveryDropoffQrNotSent;

  /// Buyer at a trucker's drop-off (ESC-35): the server waits for the trucker's drop-off code to sync
  ///
  /// In en, this message translates to:
  /// **'The trucker\'s drop-off code has not reached the server yet. Ask the trucker to open the drop-off QR while online, then try again.'**
  String get deliveryErrorDropoffQrPending;

  /// Buyer at a trucker's drop-off (ESC-35, DELIVERY_CODE_LOCKED): five wrong codes for the trucker's own code, which the trucker can renew
  ///
  /// In en, this message translates to:
  /// **'Too many wrong codes for this drop-off, so typed codes are locked. Scan the trucker\'s drop-off QR instead, or ask the trucker to make a new code.'**
  String get deliveryErrorDropoffCodeLocked;

  /// Trucker (ESC-35): drop-off QR screen when this phone keeps no drop-off code
  ///
  /// In en, this message translates to:
  /// **'This phone has no drop-off code for this delivery. If you made one on another phone or browser, show that one. Or make a new code here.'**
  String get deliveryDropoffNoCodeHere;

  /// Trucker (ESC-35): the server keeps another drop-off code for this delivery (DROPOFF_CODE_SUPERSEDED)
  ///
  /// In en, this message translates to:
  /// **'A newer drop-off code was made on another phone or browser, so this one does not work. Show that one, or make a new code here.'**
  String get deliveryDropoffQrSuperseded;

  /// Trucker (ESC-35): title of the confirmation before New drop-off code
  ///
  /// In en, this message translates to:
  /// **'Make a new drop-off code?'**
  String get deliveryDropoffNewCodeConfirmTitle;

  /// Trucker (ESC-35): body of the confirmation before New drop-off code
  ///
  /// In en, this message translates to:
  /// **'Any drop-off code shown before, on this or another phone, stops working. Show the buyer only the new one.'**
  String get deliveryDropoffNewCodeConfirmBody;

  /// Farmer QR screen (T-1): the delivery left pending meanwhile, so no new QR (nonce) is made; the trucker shows a drop-off code of their own (ESC-35)
  ///
  /// In en, this message translates to:
  /// **'This delivery was already picked up, so no new QR code is made. The trucker now shows the buyer a drop-off code of their own.'**
  String get deliveryQrAlreadyPickedUp;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Place order: label of the optional field where the buyer names a landmark for the driver
  ///
  /// In en, this message translates to:
  /// **'Drop-off landmark (optional)'**
  String get dropoffNoteLabel;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Place order and edit sheet: example text inside the empty field
  ///
  /// In en, this message translates to:
  /// **'e.g. Merkato, near Anwar Mosque'**
  String get dropoffNoteHint;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Place order and edit sheet: who sees the landmark and until when it can change
  ///
  /// In en, this message translates to:
  /// **'Helps the driver find you. The farmer and the driver see it. You can change it until pickup.'**
  String get dropoffNoteHelper;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Order detail card title and the edit sheet title
  ///
  /// In en, this message translates to:
  /// **'Drop-off landmark'**
  String get dropoffNoteTitle;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Order detail card for the buyer when no landmark is set yet
  ///
  /// In en, this message translates to:
  /// **'Add a landmark so the driver finds you.'**
  String get dropoffNoteEmpty;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Order detail card button that opens the edit sheet when no landmark is set
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get dropoffNoteAdd;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Snackbar after the buyer saved the landmark and it reached the server
  ///
  /// In en, this message translates to:
  /// **'Drop-off landmark saved.'**
  String get dropoffNoteSaved;

  /// LT-12 drop-off landmark (specs/features/live-trip.md section 10, order-lifecycle.md 2.5.0). Error when the server refuses a landmark change after pickup (ORDER_DROPOFF_NOTE_LOCKED)
  ///
  /// In en, this message translates to:
  /// **'The goods were picked up, so the drop-off landmark can no longer be changed.'**
  String get errorDropoffNoteLocked;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Low-key button on a crop or trip detail screen, buyers only
  ///
  /// In en, this message translates to:
  /// **'Report this listing'**
  String get reportListing;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Title of the report sheet
  ///
  /// In en, this message translates to:
  /// **'What is wrong with this listing?'**
  String get reportListingTitle;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Note under the title: the reporter stays hidden from the listing's owner
  ///
  /// In en, this message translates to:
  /// **'The owner will not see who reported it. Our team reviews every report.'**
  String get reportListingPrivacyNote;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Reason: a phone number or contact in the listing, its photos or its voice note
  ///
  /// In en, this message translates to:
  /// **'Shares a phone number or other contact'**
  String get reportReasonContactInfo;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Reason: price, quantity, crop, route or photos are wrong
  ///
  /// In en, this message translates to:
  /// **'Wrong or misleading details'**
  String get reportReasonMisleading;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Reason: fraud, for example asks for payment outside the app
  ///
  /// In en, this message translates to:
  /// **'Looks like a scam'**
  String get reportReasonScam;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Reason: offensive or inappropriate content
  ///
  /// In en, this message translates to:
  /// **'Offensive or inappropriate'**
  String get reportReasonOffensive;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Reason: anything else
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get reportReasonOther;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Send button of the report sheet
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get reportListingSend;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Snackbar after the report was sent or queued to send when online
  ///
  /// In en, this message translates to:
  /// **'Thank you. Our team will review this listing.'**
  String get reportListingSent;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). Snackbar when the server already holds this buyer's report of the listing
  ///
  /// In en, this message translates to:
  /// **'You already reported this listing.'**
  String get reportListingAlreadySent;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). The server refused the report for good (for example the listing no longer exists)
  ///
  /// In en, this message translates to:
  /// **'Your report could not be sent.'**
  String get errorReportNotSent;

  /// FUP-67 report a listing (listing-report-api.md 1.0.0). The buyer reached the daily report limit
  ///
  /// In en, this message translates to:
  /// **'You can send up to {count} reports a day. Try again tomorrow.'**
  String errorReportLimitReached(int count);

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Place order and order detail: label of the place picker where the goods go (the order's own drop-off point)
  ///
  /// In en, this message translates to:
  /// **'Drop-off place'**
  String get deliveryPlaceLabel;

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Place order and change sheet: what the place is for, who sees it and until when it can change
  ///
  /// In en, this message translates to:
  /// **'Where the truck brings the goods. The farmer and the driver see it. You can change it until pickup.'**
  String get deliveryPlaceHelper;

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Order detail card when the order has no drop-off place of its own: the trip's destination is used
  ///
  /// In en, this message translates to:
  /// **'The truck\'s destination'**
  String get deliveryPlaceNone;

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Order detail card button that opens the sheet to pick another drop-off place
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get deliveryPlaceChange;

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Change sheet: shown when the buyer typed a name without picking a place from the list (Save waits)
  ///
  /// In en, this message translates to:
  /// **'Pick a place from the list.'**
  String get deliveryPlacePickFromList;

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Snackbar after the buyer saved the drop-off place and it reached the server
  ///
  /// In en, this message translates to:
  /// **'Drop-off place saved.'**
  String get deliveryPlaceSaved;

  /// LT-14 drop-off place (specs/features/live-trip.md section 10, order-lifecycle.md 2.9.0). Error when the server refuses a drop-off place change after pickup (ORDER_DELIVERY_LOCATION_LOCKED)
  ///
  /// In en, this message translates to:
  /// **'The goods were picked up, so the drop-off place can no longer be changed.'**
  String get errorDeliveryLocationLocked;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Chip a buyer sees on a card of a farmer or trucker whose public tier is low
  ///
  /// In en, this message translates to:
  /// **'Low reputation'**
  String get reputationLowTag;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). One line under the Low reputation chip on a detail screen, plain and without blame
  ///
  /// In en, this message translates to:
  /// **'Recently cancelled or missed several paid orders.'**
  String get reputationLowInfo;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The share of the owner's recent orders that were completed, a whole percent
  ///
  /// In en, this message translates to:
  /// **'{pct}% of orders completed'**
  String reputationReliability(String pct);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). When the shown reputation was last written by the server or saved on the device
  ///
  /// In en, this message translates to:
  /// **'As of {date}'**
  String reputationAsOf(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Title of the confirm a buyer gets before ordering from a low reputation farmer or trucker
  ///
  /// In en, this message translates to:
  /// **'Order anyway?'**
  String get reputationLowOrderTitle;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Body of the low reputation order confirm when the listing's farmer is tagged
  ///
  /// In en, this message translates to:
  /// **'This farmer has a Low reputation label. They recently cancelled or missed several paid orders. You can still order.'**
  String get reputationLowOrderFarmer;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Body of the low reputation order confirm when the chosen trip's trucker is tagged
  ///
  /// In en, this message translates to:
  /// **'This trucker has a Low reputation label. They recently cancelled or missed several paid orders. You can still order.'**
  String get reputationLowOrderTrucker;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Body of the low reputation order confirm when both the farmer and the trucker are tagged
  ///
  /// In en, this message translates to:
  /// **'This farmer and this trucker both have a Low reputation label. They recently cancelled or missed several paid orders. You can still order.'**
  String get reputationLowOrderBoth;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Button of the low reputation order confirm that places the order
  ///
  /// In en, this message translates to:
  /// **'Order anyway'**
  String get reputationLowOrderContinue;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The server refused a new listing, trip or order accept with REPUTATION_RESTRICTED and an until date; neutral wording, no blame
  ///
  /// In en, this message translates to:
  /// **'Your account can\'t take new orders, listings or trips until {date}, so this change was not saved. Your current orders continue.'**
  String errorReputationRestrictedUntil(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Title of the farmer's or trucker's own reputation screen and its Profile row
  ///
  /// In en, this message translates to:
  /// **'My reputation'**
  String get reputationMyTitle;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Subtitle of the My reputation row on Profile
  ///
  /// In en, this message translates to:
  /// **'Rating, penalty points and appeals'**
  String get reputationMySubtitle;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Own tier good: 0 to 2 penalty points
  ///
  /// In en, this message translates to:
  /// **'Good standing'**
  String get reputationTierGood;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Line under the good tier on My reputation
  ///
  /// In en, this message translates to:
  /// **'Nothing to do. Keep completing your orders.'**
  String get reputationTierGoodBody;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Own tier warning: private, buyers see nothing yet; respectful wording
  ///
  /// In en, this message translates to:
  /// **'Please take care'**
  String get reputationTierWarning;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Explains the low threshold from the live policy
  ///
  /// In en, this message translates to:
  /// **'At {threshold} points, buyers will see a Low reputation label.'**
  String reputationWarning(int threshold);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Line under the low tier on My reputation
  ///
  /// In en, this message translates to:
  /// **'Buyers see a Low reputation label on your listings and trips, and are asked to confirm before they order.'**
  String get reputationTierLowBody;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Own tier restricted: no new listings, trips or accepts for a while
  ///
  /// In en, this message translates to:
  /// **'New orders paused'**
  String get reputationTierRestricted;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Line under the restricted tier with its end date
  ///
  /// In en, this message translates to:
  /// **'You can\'t take new orders until {date}. Your current orders continue.'**
  String reputationRestrictedUntil(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Line under the restricted tier while an admin review is open (no end date)
  ///
  /// In en, this message translates to:
  /// **'You can\'t take new orders while our team reviews a late delivery. Your current orders continue.'**
  String get reputationRestrictedReview;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The party's active penalty points
  ///
  /// In en, this message translates to:
  /// **'{points, plural, =0{No penalty points} =1{1 penalty point} other{{points} penalty points}}'**
  String reputationMyPoints(int points);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Explains the restricted threshold from the live policy
  ///
  /// In en, this message translates to:
  /// **'At {threshold} points, new orders are paused for a while.'**
  String reputationRestrictAt(int threshold);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). When the oldest active penalty expires
  ///
  /// In en, this message translates to:
  /// **'Your oldest points expire on {date}.'**
  String reputationNextExpiry(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). How points go away: expiry and earn-back
  ///
  /// In en, this message translates to:
  /// **'Points expire with time, and a completed order can remove one.'**
  String get reputationRecoverHint;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The raw star average and the penalty deduction on the party's own screen
  ///
  /// In en, this message translates to:
  /// **'{stars} from buyers, {deduction} deducted for cancellations'**
  String reputationRatingBreakdown(String stars, String deduction);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The raw star average on the party's own screen when nothing is deducted
  ///
  /// In en, this message translates to:
  /// **'{stars} from buyers'**
  String reputationRatingFromBuyers(String stars);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The effective rating buyers see, on the party's own screen
  ///
  /// In en, this message translates to:
  /// **'Buyers see {stars}'**
  String reputationShownToBuyers(String stars);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Completed orders out of completed plus fault cancels plus no-shows in 90 days
  ///
  /// In en, this message translates to:
  /// **'{completed} of {total} orders completed in the last 90 days'**
  String reputationCompletedOrders(int completed, int total);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). An admin tag is in force; the admin's reason follows as plain text
  ///
  /// In en, this message translates to:
  /// **'Our team added the Low reputation label until {date}.'**
  String reputationOverrideLow(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). An admin untag is in force; the admin's reason follows as plain text
  ///
  /// In en, this message translates to:
  /// **'Our team removed the Low reputation label until {date}.'**
  String reputationOverrideClear(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Section title of the party's own reputation events
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get reputationEventsTitle;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Empty state of the event list
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded.'**
  String get reputationEventsEmpty;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event DECLINED_REQUEST
  ///
  /// In en, this message translates to:
  /// **'Declined a paid order'**
  String get reputationEventDeclined;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event RESPONSE_EXPIRED
  ///
  /// In en, this message translates to:
  /// **'Didn\'t respond in time'**
  String get reputationEventExpired;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event CANCELLED_AFTER_ACCEPT
  ///
  /// In en, this message translates to:
  /// **'Cancelled after accepting'**
  String get reputationEventCancelled;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event LATE_CANCEL
  ///
  /// In en, this message translates to:
  /// **'Cancelled less than a day before pickup'**
  String get reputationEventLateCancel;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event TRIP_CANCELLED_WITH_BOOKINGS
  ///
  /// In en, this message translates to:
  /// **'Cancelled a trip with booked orders'**
  String get reputationEventTripCancelled;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event NO_SHOW
  ///
  /// In en, this message translates to:
  /// **'Missed the pickup'**
  String get reputationEventNoShow;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event DELIVERY_OVERDUE
  ///
  /// In en, this message translates to:
  /// **'Delivery overdue'**
  String get reputationEventOverdue;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event CANCELLED_TRANSPORT_FAILED (never penalized)
  ///
  /// In en, this message translates to:
  /// **'Cancelled after the transport failed'**
  String get reputationEventTransportFailedCancel;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event ORDER_COMPLETED that earned a point back
  ///
  /// In en, this message translates to:
  /// **'Completed an order, one point removed'**
  String get reputationEventCompleted;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). An event code this build does not know
  ///
  /// In en, this message translates to:
  /// **'Order event'**
  String get reputationEventOther;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The points of one event
  ///
  /// In en, this message translates to:
  /// **'{points, plural, =1{1 point} other{{points} points}}'**
  String reputationEventPoints(int points);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). An event recorded with 0 points (a cap, not reachable, no fault)
  ///
  /// In en, this message translates to:
  /// **'No points counted'**
  String get reputationEventNoPoints;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Points of an event left after earn-back, when fewer than its points
  ///
  /// In en, this message translates to:
  /// **'{points} still counted'**
  String reputationEventRemaining(int points);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). When an active event's points expire
  ///
  /// In en, this message translates to:
  /// **'Expires {date}'**
  String reputationPointExpires(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event status expired: its points no longer count
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get reputationEventStatusExpired;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Event status excused by an admin
  ///
  /// In en, this message translates to:
  /// **'Excused'**
  String get reputationEventStatusExcused;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Button on an appealable event and title of the appeal sheet
  ///
  /// In en, this message translates to:
  /// **'Appeal'**
  String get reputationAppeal;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The appeal deadline of an event
  ///
  /// In en, this message translates to:
  /// **'You can appeal until {date}.'**
  String reputationAppealBy(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Appeal status pending
  ///
  /// In en, this message translates to:
  /// **'Appeal sent. Our team will review it.'**
  String get reputationAppealPending;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Appeal status review (admin review of a late delivery)
  ///
  /// In en, this message translates to:
  /// **'Our team is reviewing this.'**
  String get reputationAppealReview;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Appeal status excused
  ///
  /// In en, this message translates to:
  /// **'Appeal accepted. The points were removed.'**
  String get reputationAppealAccepted;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Appeal status upheld
  ///
  /// In en, this message translates to:
  /// **'Appeal reviewed. The points stay.'**
  String get reputationAppealUpheld;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The admin's note to the party after a decision
  ///
  /// In en, this message translates to:
  /// **'Note from our team: {note}'**
  String reputationAppealNote(String note);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Hint at the top of the appeal sheet
  ///
  /// In en, this message translates to:
  /// **'Explain what happened. Our team will review it. You can appeal each record once.'**
  String get reputationAppealHint;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Label of the appeal text field
  ///
  /// In en, this message translates to:
  /// **'What happened'**
  String get reputationAppealTextLabel;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Button that adds the optional appeal photo
  ///
  /// In en, this message translates to:
  /// **'Add a photo (optional)'**
  String get reputationAppealAddPhoto;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Shown when an appeal photo is attached
  ///
  /// In en, this message translates to:
  /// **'Photo added'**
  String get reputationAppealPhotoAdded;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Removes the attached appeal photo
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get reputationAppealRemovePhoto;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Note on the appeal sheet: the submit is an online request, the text is kept as a draft
  ///
  /// In en, this message translates to:
  /// **'Sending an appeal needs a connection. Your text is kept on this device until you send it.'**
  String get reputationAppealNeedsConnection;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Submit button of the appeal sheet
  ///
  /// In en, this message translates to:
  /// **'Send appeal'**
  String get reputationAppealSend;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Snackbar after the appeal reached the server
  ///
  /// In en, this message translates to:
  /// **'Appeal sent.'**
  String get reputationAppealSent;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The appeal request failed (offline or a server error); the draft is kept
  ///
  /// In en, this message translates to:
  /// **'The appeal was not sent. Check your connection and try again.'**
  String get reputationAppealFailed;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The server answered REPUTATION_APPEAL_CLOSED
  ///
  /// In en, this message translates to:
  /// **'This can no longer be appealed.'**
  String get reputationAppealClosed;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The server answered REPUTATION_APPEAL_EXISTS
  ///
  /// In en, this message translates to:
  /// **'An appeal was already sent for this.'**
  String get reputationAppealExists;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The picked appeal photo is over 200 KB or not a JPEG or WebP
  ///
  /// In en, this message translates to:
  /// **'This photo is too large or can\'t be used. Try another one, or send without a photo.'**
  String get reputationAppealPhotoProblem;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The server answered REPUTATION_UNAVAILABLE (the feature is switched off)
  ///
  /// In en, this message translates to:
  /// **'Appeals are not available right now.'**
  String get reputationAppealUnavailable;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). My reputation could not be loaded and nothing is saved on the device
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to see your reputation.'**
  String get reputationOfflineNoCopy;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). My reputation shows the saved copy because the request failed
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Showing what was saved on {date}.'**
  String reputationShowingSaved(String date);

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). Loads the next page of reputation events
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get reputationLoadMore;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The event list could not be loaded and nothing is saved
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to see your history.'**
  String get reputationHistoryNeedsConnection;

  /// ESC-31 reputation UI (reputation-api.md 1.6.0). The Profile Rating tile when a farmer or trucker has no ratings yet (a buyer is never rated and keeps the dash); short, it sits in a narrow tile above the word Rating
  ///
  /// In en, this message translates to:
  /// **'None yet'**
  String get profileRatingNone;

  /// ESC-31 reputation notifications (notifications-api.md 1.5.0, reputation-api.md section 10). Inbox title of penalty_recorded; plain, no blame
  ///
  /// In en, this message translates to:
  /// **'Penalty points added'**
  String get notifPenaltyRecordedTitle;

  /// ESC-31 reputation notifications (notifications-api.md 1.5.0, reputation-api.md section 10). Inbox body of penalty_recorded: what happened (the event line), the points it added, and where to look or appeal
  ///
  /// In en, this message translates to:
  /// **'{reason}. Points added: {points}. Open My reputation to see the details or appeal.'**
  String notifPenaltyRecordedBody(String reason, String points);

  /// ESC-31 reputation notifications (notifications-api.md 1.5.0, reputation-api.md section 10). Inbox title of tier_changed
  ///
  /// In en, this message translates to:
  /// **'Your reputation changed'**
  String get notifTierChangedTitle;

  /// ESC-31 reputation notifications (notifications-api.md 1.5.0, reputation-api.md section 10). Inbox body of tier_changed to good
  ///
  /// In en, this message translates to:
  /// **'You are back in good standing.'**
  String get notifTierGoodBody;

  /// ESC-31 reputation notifications (notifications-api.md 1.5.0, reputation-api.md section 10). Inbox body of tier_changed to warning: the private warning
  ///
  /// In en, this message translates to:
  /// **'You have penalty points. Buyers see nothing yet. Open My reputation for the details.'**
  String get notifTierWarningBody;

  /// Inbox title of appeal_decided when an admin excused the record (FUP-195, notifications-api.md 1.8.0). am and om machine drafted, native review owed
  ///
  /// In en, this message translates to:
  /// **'Penalty points removed'**
  String get notifAppealExcusedTitle;

  /// Inbox body of appeal_decided, excused: the record (the event line of My reputation, without a full stop) and that its points no longer count. The admin's note follows it in reputationAppealNote
  ///
  /// In en, this message translates to:
  /// **'{event}. Our team removed the points.'**
  String notifAppealExcusedBody(String event);

  /// Inbox title of appeal_decided when an admin upheld the record (an appeal, or a late delivery review)
  ///
  /// In en, this message translates to:
  /// **'The penalty points stay'**
  String get notifAppealUpheldTitle;

  /// Inbox body of appeal_decided, upheld: the record (the event line of My reputation, without a full stop) and that its points stay. The admin's note follows it in reputationAppealNote
  ///
  /// In en, this message translates to:
  /// **'{event}. Our team reviewed it and kept the points.'**
  String notifAppealUpheldBody(String event);

  /// Inbox title of appeal_decided with a decision this app version does not know
  ///
  /// In en, this message translates to:
  /// **'Your record was reviewed'**
  String get notifAppealDecidedTitle;

  /// Inbox body of appeal_decided with a decision this app version does not know: the record and where to read the decision
  ///
  /// In en, this message translates to:
  /// **'{event}. Open My reputation to see our team\'s decision.'**
  String notifAppealDecidedBody(String event);

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of pickup_reminder: the pickup check-in closes soon and the reader has not checked in
  ///
  /// In en, this message translates to:
  /// **'Check in for the pickup'**
  String get notifPickupReminderTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of pickup_reminder; the detail line shows when it closes
  ///
  /// In en, this message translates to:
  /// **'The pickup check-in closes soon. Please open the order and check in.'**
  String get notifPickupReminderBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of trucker_arrived, to the farmer
  ///
  /// In en, this message translates to:
  /// **'The trucker has arrived'**
  String get notifTruckerArrivedTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of trucker_arrived: the trucker's I have arrived at the farm was received
  ///
  /// In en, this message translates to:
  /// **'{trucker} has arrived to collect the order. Please have the crops and your QR code ready.'**
  String notifTruckerArrivedBody(String trucker);

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of buyer_arrived, to the farmer of a self-pickup
  ///
  /// In en, this message translates to:
  /// **'The buyer has arrived'**
  String get notifBuyerArrivedTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of buyer_arrived: the collecting buyer's I have arrived at the farm was received
  ///
  /// In en, this message translates to:
  /// **'{buyer} has arrived to collect the order. Please have the crops and your QR code ready.'**
  String notifBuyerArrivedBody(String buyer);

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of crops_ready, to the trucker or the buyer collecting
  ///
  /// In en, this message translates to:
  /// **'The crops are ready'**
  String get notifCropsReadyTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of crops_ready: the farmer's Crops are ready was received
  ///
  /// In en, this message translates to:
  /// **'{farmer} says the crops are ready for pickup.'**
  String notifCropsReadyBody(String farmer);

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of delivery_arrived, to the buyer
  ///
  /// In en, this message translates to:
  /// **'The truck has arrived'**
  String get notifDeliveryArrivedTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of delivery_arrived: the trucker checked in at the drop-off; the detail line shows T9. Must not read as a promise
  ///
  /// In en, this message translates to:
  /// **'{trucker} has checked in at the drop-off. Please confirm the delivery or report a problem. If you do neither by the time below, it may be confirmed for you.'**
  String notifDeliveryArrivedBody(String trucker);

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of delivery_confirm_reminder, to the buyer before T9
  ///
  /// In en, this message translates to:
  /// **'Confirm your delivery'**
  String get notifDeliveryConfirmReminderTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of delivery_confirm_reminder; the detail line shows T9. Must not read as a promise
  ///
  /// In en, this message translates to:
  /// **'Please confirm the delivery or report a problem. If you do neither by the time below, it may be confirmed for you.'**
  String get notifDeliveryConfirmReminderBody;

  /// GCR-12 rating reminder (notifications-api.md 1.9.0). am and om machine drafted, native review owed (GCR-14). Inbox title of rating_reminder, to the buyer 48 hours after delivery while the farmer or the trucker has no rating; tapping it opens the order, where the rate section is
  ///
  /// In en, this message translates to:
  /// **'Rate your order'**
  String get notifRateReminderTitle;

  /// GCR-12 rating reminder (notifications-api.md 1.9.0). am and om machine drafted, native review owed (GCR-14). Inbox body of rating_reminder. Names nobody on purpose: the server cannot say which party is unrated without telling the farmer and the trucker whether the buyer rated the other
  ///
  /// In en, this message translates to:
  /// **'Tell others how your order went.'**
  String get notifRateReminderBody;

  /// FUP-332, FUP-361 and FUP-342 notifications (notifications-api.md 1.10.0). am and om machine drafted, native review owed (FUP-631). Inbox title of pickup_reopened: an admin re-opened the judged pickup with a new deadline, to the parties who check in again: the trucker (or the buyer collecting) and the farmer
  ///
  /// In en, this message translates to:
  /// **'Pickup open again'**
  String get notifPickupReopenedTitle;

  /// FUP-332, FUP-361 and FUP-342 notifications (notifications-api.md 1.10.0). am and om machine drafted, native review owed (FUP-631). Inbox body of pickup_reopened; the detail line shows the new pickup deadline. Read by the trucker (or the buyer collecting) and the farmer
  ///
  /// In en, this message translates to:
  /// **'Our team opened the pickup again with a new deadline, shown below. Open the order to see what to do.'**
  String get notifPickupReopenedBody;

  /// FUP-332, FUP-361 and FUP-342 notifications (notifications-api.md 1.10.0). am and om machine drafted, native review owed (FUP-631). Inbox title of pickup_reopened_info: the same re-open, to the buyer of a trip order, who has nothing to do
  ///
  /// In en, this message translates to:
  /// **'Pickup open again'**
  String get notifPickupReopenedInfoTitle;

  /// FUP-332, FUP-361 and FUP-342 notifications (notifications-api.md 1.10.0). am and om machine drafted, native review owed (FUP-631). Inbox body of pickup_reopened_info; no due time is shown
  ///
  /// In en, this message translates to:
  /// **'Our team opened the pickup again for the trucker and the farmer. You do not need to do anything.'**
  String get notifPickupReopenedInfoBody;

  /// FUP-332, FUP-361 and FUP-342 notifications (notifications-api.md 1.10.0). am and om machine drafted, native review owed (FUP-631). Inbox title of delivery_cancelled: an admin cancelled the delivery after pickup, to its buyer, farmer and trucker
  ///
  /// In en, this message translates to:
  /// **'Delivery cancelled'**
  String get notifDeliveryCancelledTitle;

  /// FUP-332, FUP-361 and FUP-342 notifications (notifications-api.md 1.10.0). am and om machine drafted, native review owed (FUP-631). Inbox body of delivery_cancelled. The cancel is refused while any money is held, so the money was decided before (a refund or a dispute verdict)
  ///
  /// In en, this message translates to:
  /// **'Our team cancelled this delivery after pickup. Its money was already settled. Open the order for details.'**
  String get notifDeliveryCancelledBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of transport_failed and transport_failed_keep_crops with reason trucker_no_show. Plain, no blame
  ///
  /// In en, this message translates to:
  /// **'The trucker did not check in'**
  String get notifTruckerNoShowTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of transport_failed with reason trucker_no_show, to the buyer
  ///
  /// In en, this message translates to:
  /// **'The trucker did not check in at the farm by the deadline. Please decide: you can cancel for a full refund.'**
  String get notifTruckerNoShowBuyerBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of transport_failed_keep_crops with reason trucker_no_show, to the farmer
  ///
  /// In en, this message translates to:
  /// **'The trucker did not check in at your farm by the deadline. Please keep the crops until the buyer decides.'**
  String get notifTruckerNoShowFarmerBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of pickup_missed with reason trucker_no_show, to the trucker
  ///
  /// In en, this message translates to:
  /// **'Pickup check-in missed'**
  String get notifPickupCheckInMissedTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of pickup_missed with reason trucker_no_show, to the trucker
  ///
  /// In en, this message translates to:
  /// **'No arrival check-in reached us by the pickup deadline. The buyer now decides. If you were there, contact support.'**
  String get notifPickupCheckInMissedBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of order_cancelled with reason farmer_no_show, to every party
  ///
  /// In en, this message translates to:
  /// **'The order was cancelled because the crops were not marked ready by the deadline. The money goes back to the buyer.'**
  String get notifFarmerNoShowBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of order_cancelled with reason buyer_no_show, to the buyer and the farmer
  ///
  /// In en, this message translates to:
  /// **'The order was cancelled because it was not collected by the deadline. The money goes back to the buyer.'**
  String get notifBuyerNoShowBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of pickup_overdue and pickup_missed with reason both_present_no_scan or unchecked_check_in
  ///
  /// In en, this message translates to:
  /// **'Pickup under review'**
  String get notifPickupReviewTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of a pickup the judgement sent to an admin, to every party
  ///
  /// In en, this message translates to:
  /// **'The pickup was not confirmed with the QR code. Our team is checking it; the money stays held.'**
  String get notifPickupReviewBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of delivered with reason auto_confirmed, to the buyer
  ///
  /// In en, this message translates to:
  /// **'Delivery confirmed for you'**
  String get notifAutoConfirmedTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of delivered with reason auto_confirmed: the system confirmed for a silent buyer. Plain, no blame
  ///
  /// In en, this message translates to:
  /// **'Your order was confirmed as delivered because there was no answer. If something is wrong, report it before the time is up.'**
  String get notifAutoConfirmedBuyerBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of delivered_payout_pending with reason auto_confirmed, to the farmer
  ///
  /// In en, this message translates to:
  /// **'The delivery was confirmed by the system after the buyer did not answer. You are paid after the 48 hour check.'**
  String get notifAutoConfirmedPayeeBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox title of dispute_opened with a drop-off judgement reason (delivery_overdue, silent_buyer, dropoff_out_of_range)
  ///
  /// In en, this message translates to:
  /// **'Delivery under review'**
  String get notifDeliveryReviewTitle;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of dispute_opened with reason delivery_overdue, to every party. Plain, no blame
  ///
  /// In en, this message translates to:
  /// **'The delivery was not recorded by its deadline. Our team is checking it; the money stays held.'**
  String get notifDeliveryOverdueBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of dispute_opened with reason silent_buyer, to every party. Plain, no blame
  ///
  /// In en, this message translates to:
  /// **'The delivery was not confirmed after the truck arrived. Our team is checking it; the money stays held.'**
  String get notifSilentBuyerBody;

  /// FUP-286 and FUP-338 check-in notifications (notifications-api.md 1.6.0). am and om machine drafted, native review owed. Inbox body of dispute_opened with reason dropoff_out_of_range, to every party. Plain, no blame
  ///
  /// In en, this message translates to:
  /// **'The truck\'s arrival could not be matched to the drop-off place. Our team is checking it; the money stays held.'**
  String get notifDropoffOutOfRangeBody;

  /// FUP-400 (notifications-api.md 1.12.0). am and om machine drafted, native review owed (FUP-698). Inbox body of dispute_opened with reason queued, to every party: the drop-off judgement could move nothing (the money could be neither frozen nor confirmed) and waits for an admin. Says nothing of the money
  ///
  /// In en, this message translates to:
  /// **'Our team is checking the delivery and will decide what happens next.'**
  String get notifDeliveryQueuedBody;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Title of the edit screen and the Profile row that opens it
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get profileEditTitle;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Subtitle of the Profile row that opens the edit screen
  ///
  /// In en, this message translates to:
  /// **'Name and woreda'**
  String get profileEditSubtitle;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Note above the form: existing listings, trips and orders keep the name they were made with
  ///
  /// In en, this message translates to:
  /// **'Listings, trips and orders you create from now on show your new name and woreda. The ones you already made keep the old details.'**
  String get profileEditNote;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Snackbar after the web app saved the edit on the server
  ///
  /// In en, this message translates to:
  /// **'Profile saved.'**
  String get profileEditSaved;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Snackbar after the phone app saved the edit and queued it for the server
  ///
  /// In en, this message translates to:
  /// **'Profile saved on this phone. It is sent when you are online.'**
  String get profileEditSavedQueued;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Snackbar when nothing was saved (no connection, a full queue, a refusal)
  ///
  /// In en, this message translates to:
  /// **'Your profile could not be saved. Check your connection and try again.'**
  String get profileEditFailed;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Field error: the name, woreda or company name is over 100 characters
  ///
  /// In en, this message translates to:
  /// **'Use 100 characters or fewer.'**
  String get profileEditTooLong;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Field error: the name is the one deleted accounts carry
  ///
  /// In en, this message translates to:
  /// **'This name is not available. Choose another.'**
  String get profileEditNameUnavailable;

  /// SIM-56 profile edit (user-entity.md 2.2.0). Snackbar when the server refused the edit for a reason the form did not catch (web): not a connection problem
  ///
  /// In en, this message translates to:
  /// **'These details were not accepted. Check each field and try again.'**
  String get profileEditRefused;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Order detail: title of the card with the check-ins at the farm
  ///
  /// In en, this message translates to:
  /// **'Arrival check-ins'**
  String get checkInTitle;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the trucker's I have arrived
  ///
  /// In en, this message translates to:
  /// **'Trucker at the farm'**
  String get checkInPartyTrucker;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the self-pickup buyer's I have arrived
  ///
  /// In en, this message translates to:
  /// **'Buyer at the farm'**
  String get checkInPartyBuyer;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the farmer's Crops are ready
  ///
  /// In en, this message translates to:
  /// **'Crops ready'**
  String get checkInPartyFarmer;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the server received the check-in at this time (Ethiopia time)
  ///
  /// In en, this message translates to:
  /// **'Received {time}'**
  String checkInReceived(String time);

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the check-in reached the server after the pickup deadline; kept for review, not counted
  ///
  /// In en, this message translates to:
  /// **'Late, received {time}'**
  String checkInReceivedLate(String time);

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the viewer's own check-in waits in the phone's queue
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone {time}, not sent yet'**
  String checkInSavedOnPhone(String time);

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: the viewer's own check-in was sent; the server's copy comes with the next refresh
  ///
  /// In en, this message translates to:
  /// **'Sent {time}'**
  String checkInSentFromPhone(String time);

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in row: no check-in of this kind yet
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get checkInNotYet;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Order detail: the viewer's check-in opens 24 hours before the pickup day
  ///
  /// In en, this message translates to:
  /// **'You can check in from {time}.'**
  String checkInOpensAt(String time);

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Order detail: what the check-ins are for, under the rows while the pickup waits for its judgement
  ///
  /// In en, this message translates to:
  /// **'If the QR code is not scanned by the pickup deadline, these check-ins decide what happens. What counts is when the server receives each one.'**
  String get checkInPendingNote;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Order detail: the deadline passed and the server has not judged the pickup yet
  ///
  /// In en, this message translates to:
  /// **'The pickup deadline has passed. The outcome follows soon.'**
  String get checkInDeadlinePassedNote;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Button: the trucker (or the self-pickup buyer) says they are at the farm
  ///
  /// In en, this message translates to:
  /// **'I have arrived'**
  String get checkInArrivedButton;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Button: the farmer says the crops are ready for pickup
  ///
  /// In en, this message translates to:
  /// **'Crops are ready'**
  String get checkInCropsReadyButton;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Check-in button while the GPS fix is taken
  ///
  /// In en, this message translates to:
  /// **'Finding your location'**
  String get checkInLocating;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Snackbar: the arrival needs a GPS fix and none could be read. Also shown on the QR scan self-pickup panel (FUP-138). FUP-447: also on the QR scan at a trucker's pickup (a typed code, or a scan without a fix)
  ///
  /// In en, this message translates to:
  /// **'We could not read your location. Turn on location and try again at the farm.'**
  String get checkInNeedsLocation;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Snackbar: the check-in reached the server
  ///
  /// In en, this message translates to:
  /// **'Check-in sent.'**
  String get checkInSent;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome scanned
  ///
  /// In en, this message translates to:
  /// **'The crops were picked up.'**
  String get pickupJudgementScanned;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome trucker_no_show: the order waits in awaiting transport for the buyer
  ///
  /// In en, this message translates to:
  /// **'Nobody checked in at the farm by the deadline. The buyer now chooses what happens to the order.'**
  String get pickupJudgementTruckerNoShow;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome farmer_no_show (cancelReason farmer_no_show)
  ///
  /// In en, this message translates to:
  /// **'The farmer did not say the crops were ready by the deadline. The order was cancelled and the buyer gets a full refund.'**
  String get pickupJudgementFarmerNoShow;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome buyer_no_show of a self-pickup order (cancelReason buyer_no_show)
  ///
  /// In en, this message translates to:
  /// **'The buyer did not come to collect the crops by the deadline. The order was cancelled and the money goes back to the buyer.'**
  String get pickupJudgementBuyerNoShow;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome both_present_no_scan: the admin queue decides, money held
  ///
  /// In en, this message translates to:
  /// **'Both checked in, but the QR code was not scanned. Support is looking into it and the money stays held.'**
  String get pickupJudgementBothPresent;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome unchecked_check_in: the admin queue decides, money held
  ///
  /// In en, this message translates to:
  /// **'The arrival could not be checked against the farm\'s location. Support is looking into it and the money stays held.'**
  String get pickupJudgementUnchecked;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Pickup judgement outcome this app version does not know
  ///
  /// In en, this message translates to:
  /// **'The pickup was judged.'**
  String get pickupJudgementOther;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Commitment row for the trucker: truckerResponse no_show (the pickup judgement found nobody at the farm)
  ///
  /// In en, this message translates to:
  /// **'Did not come'**
  String get commitmentTruckerNoShow;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Commitment row for the farmer: farmerResponse no_show (the pickup judgement found the crops not ready)
  ///
  /// In en, this message translates to:
  /// **'Crops not ready'**
  String get commitmentFarmerNoShow;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. transportFailure trucker_no_show
  ///
  /// In en, this message translates to:
  /// **'The trucker did not come to the farm'**
  String get transportFailureTruckerNoShow;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Refusal CHECKIN_NOT_OPEN, or a server without check-ins: the order is no longer waiting for its pickup
  ///
  /// In en, this message translates to:
  /// **'Check-ins are not open for this order, so your check-in was not saved.'**
  String get errorCheckInNotOpen;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Refusal CHECKIN_NOT_PARTY
  ///
  /// In en, this message translates to:
  /// **'Only the order\'s farmer says the crops are ready, and only its trucker (or the buyer collecting it) says they have arrived. Your check-in was not saved.'**
  String get errorCheckInNotParty;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Refusal CHECKIN_TOO_EARLY
  ///
  /// In en, this message translates to:
  /// **'Too early: check-ins open 24 hours before the pickup day. Your check-in was not saved, so check in again then.'**
  String get errorCheckInTooEarly;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Refusal CHECKIN_TOO_FAR: an arrival more than 5 km from the farm. FUP-390: says the check-in was far from the listing's pickup point, not that the user was far from the farm (the point is the farmer's own listing pin, which may be wrong), as FUP-373 did for the drop-off. am and om redrafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Your check-in was more than 5 km from the listing\'s pickup point, so it was not saved. Check in again nearer that point.'**
  String get errorCheckInTooFar;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Refusal CHECKIN_TOO_LATE: kept on the order as late evidence, never counted
  ///
  /// In en, this message translates to:
  /// **'Your check-in reached the server after the pickup deadline, so it does not count. It was kept for review.'**
  String get errorCheckInTooLate;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Refusal CHECKIN_VALIDATION, or a CHECKIN_ code this version does not know
  ///
  /// In en, this message translates to:
  /// **'Your check-in was not saved. Try again, and update the app if it keeps happening.'**
  String get errorCheckInValidation;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. The device clock says the pickup deadline passed before the check-in was sent; nothing was queued or sent
  ///
  /// In en, this message translates to:
  /// **'The pickup deadline has passed, so check-ins are closed. Your check-in was not saved.'**
  String get errorCheckInClosed;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Snackbar on the phone: the arrival needs a GPS fix and the location permission was denied for good. Also shown on the QR scan self-pickup panel (FUP-138). FUP-447: also on the QR scan at a trucker's pickup (a typed code, or a scan without a fix)
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this app. Allow it in the app settings, then try again at the farm.'**
  String get checkInLocationBlocked;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Snackbar on web: the arrival needs a GPS fix and the browser blocks location for the site. Also shown on the QR scan self-pickup panel (FUP-138). FUP-447: also on the QR scan at a trucker's pickup (a typed code, or a scan without a fix)
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this site. Allow it in the browser\'s site settings, then try again at the farm.'**
  String get checkInLocationBlockedWeb;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Snackbar action: opens the app's page in the phone settings to allow location. Also shown on the QR scan self-pickup panel (FUP-138). FUP-447: also on the QR scan of every leg, on create listing and in trip mode
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get checkInOpenSettings;

  /// ESC-34 arrival check-ins, client part (FUP-285, delivery-verification-api.md 2.6.0, sync-protocol.md 1.55.0). am and om machine drafted, native review owed. Snackbar: a repeat tap found the check-in already given, nothing was sent again
  ///
  /// In en, this message translates to:
  /// **'You have already checked in.'**
  String get checkInAlreadyGiven;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Delivery detail: label of the trucker's arrival photo at the drop-off
  ///
  /// In en, this message translates to:
  /// **'Arrival Photo'**
  String get deliveryPhotoArrival;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Delivery detail: the order cron confirmed the delivery for a silent buyer (autoConfirmedAt, T9)
  ///
  /// In en, this message translates to:
  /// **'Confirmed by the system {time}, after the buyer did not respond to the trucker\'s check-in at the drop-off.'**
  String deliveryAutoConfirmedAt(String time);

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Order detail: title of the card with the trucker's check-in at the drop-off
  ///
  /// In en, this message translates to:
  /// **'Drop-off check-in'**
  String get dropoffCheckInTitle;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Check-in row: the trucker's Arrived at drop-off
  ///
  /// In en, this message translates to:
  /// **'Trucker at the drop-off'**
  String get dropoffCheckInPartyTrucker;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Button: the trucker says they are at the drop-off (takes the arrival photo, then a GPS fix)
  ///
  /// In en, this message translates to:
  /// **'Arrived at drop-off'**
  String get dropoffCheckInButton;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Under the trucker's button while the delivery has no arrival photo yet
  ///
  /// In en, this message translates to:
  /// **'First take a photo of the goods at the drop-off, then your location is read.'**
  String get dropoffCheckInPhotoHint;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Order detail, the trucker: the drop-off check-in is due by T8 (Ethiopia time)
  ///
  /// In en, this message translates to:
  /// **'Check in when you reach the drop-off, by {time}. Without a check-in by then, the delivery goes to support as overdue.'**
  String dropoffCheckInTruckerNote(String time);

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Order detail, the buyer and the farmer: the trucker's drop-off check-in is due by T8
  ///
  /// In en, this message translates to:
  /// **'The trucker checks in at the drop-off by {time}. Without a check-in by then, the delivery goes to support as overdue.'**
  String dropoffCheckInWaitingNote(String time);

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Order and delivery detail, the buyer: after the trucker's counted check-in; time is T9 (check-in receipt plus 48 hours)
  ///
  /// In en, this message translates to:
  /// **'The trucker has checked in at the drop-off. Confirm the delivery when you have the crops. If you have not confirmed by {time}, the delivery may be confirmed for you.'**
  String dropoffCheckInBuyerConfirmBy(String time);

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Order and delivery detail, the trucker and the farmer: after the trucker's counted check-in; time is T9
  ///
  /// In en, this message translates to:
  /// **'The trucker has checked in at the drop-off. If the buyer has not confirmed by {time}, the delivery may be confirmed for them.'**
  String dropoffCheckInPartyConfirmBy(String time);

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Order detail: T8 or T9 passed and the server has not judged the drop-off yet
  ///
  /// In en, this message translates to:
  /// **'The deadline has passed. The outcome follows soon.'**
  String get dropoffCheckInOutcomeSoon;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Snackbar: the drop-off check-in needs a GPS fix and none could be read. FUP-447: also on the QR scan of a buyer at a trucker's drop-off (a typed code, or a scan without a fix)
  ///
  /// In en, this message translates to:
  /// **'We could not read your location. Turn on location and try again at the drop-off.'**
  String get dropoffCheckInNeedsLocation;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Snackbar on the phone: the location permission was denied for good. FUP-447: also on the QR scan of a buyer at a trucker's drop-off (a typed code, or a scan without a fix)
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this app. Allow it in the app settings, then try again at the drop-off.'**
  String get dropoffCheckInLocationBlocked;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Snackbar on web: the browser blocks location for the site. FUP-447: also on the QR scan of a buyer at a trucker's drop-off (a typed code, or a scan without a fix)
  ///
  /// In en, this message translates to:
  /// **'Location is blocked for this site. Allow it in the browser\'s site settings, then try again at the drop-off.'**
  String get dropoffCheckInLocationBlockedWeb;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome closed: a party confirmed or disputed first
  ///
  /// In en, this message translates to:
  /// **'The delivery was confirmed or disputed before the deadline.'**
  String get dropoffJudgementClosed;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome auto_confirmed (T9); the normal dispute window runs
  ///
  /// In en, this message translates to:
  /// **'Confirmed by the system: the buyer did not respond after the trucker checked in at the drop-off. The buyer can still report a problem within the usual 48 hours.'**
  String get dropoffJudgementAutoConfirmed;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome silent_buyer (T9 dispute); also the label of a delivery the system disputed with that reason
  ///
  /// In en, this message translates to:
  /// **'The buyer did not respond after the trucker checked in, and the delivery could not be confirmed automatically. Support is looking into it and the money stays held.'**
  String get dropoffJudgementSilentBuyer;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome delivery_overdue (T8 dispute); plain, without blame
  ///
  /// In en, this message translates to:
  /// **'No drop-off check-in arrived by the delivery deadline. Support is looking into it and the money stays held.'**
  String get dropoffJudgementDeliveryOverdue;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome dropoff_out_of_range (T8 dispute after an out-of-range attempt). FUP-373: says the check-in was far from the order's drop-off point, not that the trucker was far away (the buyer's pin may be wrong, FUP-204).
  ///
  /// In en, this message translates to:
  /// **'The trucker\'s check-in was more than 5 km from the order\'s drop-off point. Support is looking into it and the money stays held.'**
  String get dropoffJudgementOutOfRange;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome queued (the admin queue, nothing moved)
  ///
  /// In en, this message translates to:
  /// **'Support is reviewing this delivery. The money stays held.'**
  String get dropoffJudgementQueued;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Drop-off judgement outcome this app version does not know
  ///
  /// In en, this message translates to:
  /// **'The delivery was judged.'**
  String get dropoffJudgementOther;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Refusal CHECKIN_PHOTO_REQUIRED: the drop-off check-in needs the attached arrival photo
  ///
  /// In en, this message translates to:
  /// **'The arrival photo has not reached the server. Take the arrival photo first, then check in at the drop-off again.'**
  String get errorCheckInPhotoRequired;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Refusal CHECKIN_NOT_OPEN of a drop-off check-in (not stamped, judged, or no longer on the road)
  ///
  /// In en, this message translates to:
  /// **'Drop-off check-ins are not open for this delivery, so your check-in was not saved.'**
  String get errorDropoffCheckInNotOpen;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Refusal CHECKIN_NOT_PARTY of a drop-off check-in
  ///
  /// In en, this message translates to:
  /// **'Only the order\'s trucker checks in at the drop-off. Your check-in was not saved.'**
  String get errorDropoffCheckInNotParty;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Refusal CHECKIN_TOO_FAR at the drop-off. FUP-373: says the check-in was far from the order's drop-off point, not that the trucker was far away (the buyer's pin may be wrong, FUP-204).
  ///
  /// In en, this message translates to:
  /// **'Your check-in was more than 5 km from the order\'s drop-off point, so it was not saved. Check in again nearer that point.'**
  String get errorDropoffCheckInTooFar;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Refusal CHECKIN_TOO_FAR at the drop-off whose attempt the server kept for review (message ends The attempt was kept for review.) FUP-373: says the check-in was far from the order's drop-off point, not that the trucker was far away (the buyer's pin may be wrong, FUP-204).
  ///
  /// In en, this message translates to:
  /// **'Your check-in was more than 5 km from the order\'s drop-off point, so it was not saved, but this attempt was kept for review. Check in again nearer that point.'**
  String get errorDropoffCheckInTooFarKept;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. Refusal CHECKIN_TOO_LATE at the drop-off: after T8, kept as late evidence
  ///
  /// In en, this message translates to:
  /// **'Your check-in reached the server after the delivery deadline, so it does not count. It was kept for review.'**
  String get errorDropoffCheckInTooLate;

  /// ESC-36 drop-off check-in, client part (FUP-336, delivery-verification-api.md 2.10.0 P.4, sync-protocol.md 1.59.0). am and om machine drafted, native review owed. The device clock says T8 passed before the drop-off check-in was sent; nothing was queued or sent
  ///
  /// In en, this message translates to:
  /// **'The delivery deadline has passed, so check-ins are closed. Your check-in was not saved.'**
  String get errorDropoffCheckInClosed;

  /// FUP-439 (sync-protocol.md 1.62.0, delivery-verification-api.md 2.15.0). am and om machine drafted, native review owed. Trucker: the server refused the pickup for good (DELIVERY_GPS_PROXIMITY pickup_far, more than 5 km from the listing's point); the local pickup was undone, so the goods still count as waiting at the farm. FUP-667 (in FUP-447): says the scan was far from the listing's pickup point, not that the user was far from the farm (the point is the farmer's own listing pin, which may be wrong), and gives support as the way out because the refusal is permanent and a wrong pin fails every rescan. am and om redrafted, native review owed (FUP-666).
  ///
  /// In en, this message translates to:
  /// **'Pickup not saved: the scan was more than 5 km from the listing\'s pickup point. Scan the farmer\'s QR code again at the farm before you leave with the goods. If you are at the farm already, contact support.'**
  String get deliveryErrorGpsPickupFar;

  /// FUP-439 (sync-protocol.md 1.62.0, delivery-verification-api.md 2.15.0). am and om machine drafted, native review owed. Self-pickup buyer: the server refused the confirm for good (DELIVERY_GPS_PROXIMITY self_pickup_no_fix, no GPS fix); the local confirm was undone and the payment stays held
  ///
  /// In en, this message translates to:
  /// **'Pickup not confirmed: your phone sent no location, and the farmer is not paid yet. Turn on location and scan the farmer\'s QR code again at the farm.'**
  String get deliveryErrorGpsSelfPickupNoFix;

  /// FUP-439 (sync-protocol.md 1.62.0, delivery-verification-api.md 2.15.0). am and om machine drafted, native review owed. Self-pickup buyer: the server refused the confirm for good (DELIVERY_GPS_PROXIMITY self_pickup_no_farm_point, the listing has no coordinates); the local confirm was undone and the payment stays held
  ///
  /// In en, this message translates to:
  /// **'Pickup not confirmed: this listing has no farm location to check yours against, and the farmer is not paid yet. Contact support.'**
  String get deliveryErrorGpsSelfPickupNoFarmPoint;

  /// FUP-439 (sync-protocol.md 1.62.0, delivery-verification-api.md 2.15.0). am and om machine drafted, native review owed. Self-pickup buyer: the server refused the confirm for good (DELIVERY_GPS_PROXIMITY self_pickup_far, more than 5 km from the listing's point); the local confirm was undone and the payment stays held. FUP-667 (in FUP-447): says the scan was far from the listing's pickup point, not that the user was far from the farm (the point is the farmer's own listing pin, which may be wrong), and gives support as the way out because the refusal is permanent and a wrong pin fails every rescan. am and om redrafted, native review owed (FUP-666).
  ///
  /// In en, this message translates to:
  /// **'Pickup not confirmed: the scan was more than 5 km from the listing\'s pickup point, and the farmer is not paid yet. Scan the farmer\'s QR code again at the farm. If you are at the farm already, contact support.'**
  String get deliveryErrorGpsSelfPickupFar;

  /// FUP-439 (sync-protocol.md 1.62.0, delivery-verification-api.md 2.15.0). am and om machine drafted, native review owed. Buyer at a trucker's drop-off: the server refused the confirm for good (DELIVERY_GPS_PROXIMITY dropoff_far, more than 5 km from both the trip's destination and the order's drop-off point); the local confirm was undone. Support is the way out when both stored points are wrong (a wrong pin, FUP-204), since every scan at the right place is refused then
  ///
  /// In en, this message translates to:
  /// **'Delivery not confirmed: your location was more than 5 km from the drop-off point. Scan the trucker\'s QR code again where you receive the goods, or contact support.'**
  String get deliveryErrorGpsDropoffFar;

  /// In-app Help (Profile > Help, the bundled user manual). am and om machine drafted, native review owed. Line under the Help screen's title
  ///
  /// In en, this message translates to:
  /// **'How to use WeredaConnect, step by step. You can read it without internet.'**
  String get helpIntro;

  /// In-app Help (Profile > Help, the bundled user manual). am and om machine drafted, native review owed. Section label over the chapter written for the signed-in person's role (farmer, trucker or buyer guide)
  ///
  /// In en, this message translates to:
  /// **'Your guide'**
  String get helpYourGuide;

  /// In-app Help (Profile > Help, the bundled user manual). am and om machine drafted, native review owed. Section label over the other chapters, under the person's own guide
  ///
  /// In en, this message translates to:
  /// **'More chapters'**
  String get helpMoreChapters;

  /// In-app Help (Profile > Help, the bundled user manual). am and om machine drafted, native review owed. Help screen when the app was built without any manual chapter
  ///
  /// In en, this message translates to:
  /// **'The guide is not in this version of the app yet. Update the app to read it here.'**
  String get helpEmpty;

  /// In-app Help (Profile > Help, the bundled user manual). am and om machine drafted, native review owed. Note on the Help screen while the app language is Amharic or Afan Oromo: the chapters themselves are English
  ///
  /// In en, this message translates to:
  /// **'The guide is in English only for now.'**
  String get helpEnglishOnly;

  /// In-app Help (Profile > Help, the bundled user manual). am and om machine drafted, native review owed. A Help chapter whose bundled file could not be read
  ///
  /// In en, this message translates to:
  /// **'This chapter could not be opened.'**
  String get helpChapterUnavailable;

  /// FUP-570, web: a crop listing, trip or order create refused because the user's profile has no name (CROP_, TRIP_, ORDER_PROFILE_INCOMPLETE). Nothing was saved. am and om machine drafted, native review owed (FUP-645).
  ///
  /// In en, this message translates to:
  /// **'Your profile has no name yet, so this was not saved. Add your name in Profile, Edit profile, then try again.'**
  String get errorProfileNameMissing;

  /// FUP-570, phone: a queued crop listing, trip or order create refused because the user's profile has no name, shown once its retries ran out. It stays queued and goes again once the name is saved. am and om machine drafted, native review owed (FUP-645).
  ///
  /// In en, this message translates to:
  /// **'Not sent yet: your profile has no name. Add your name in Profile, Edit profile. This change is kept on your phone and is sent after that.'**
  String get errorProfileNameMissingKept;

  /// FUP-570, web: a delivery create refused because one of the order's parties has no name on their profile (DELIVERY_PROFILE_INCOMPLETE). Says nobody's name or role. am and om machine drafted, native review owed (FUP-645).
  ///
  /// In en, this message translates to:
  /// **'The delivery was not created: someone on this order has no name on their profile yet. Once the name is added in Profile, Edit profile, try again.'**
  String get deliveryErrorPartyNameMissing;

  /// FUP-570, phone: a queued delivery create refused because one of the order's parties has no name on their profile, shown once its retries ran out. Retry is the sync sheet's button for failed changes (retry), not Send now. am and om machine drafted, native review owed (FUP-645).
  ///
  /// In en, this message translates to:
  /// **'The delivery is not created yet: someone on this order has no name on their profile. It is kept on your phone. Once the name is added in Profile, Edit profile, tap Retry.'**
  String get errorDeliveryPartyNameMissingKept;

  /// FUP-546: a rating refused because the order is in dispute (RATING_FORBIDDEN). The phone removed its copy. am and om machine drafted, native review owed (FUP-645).
  ///
  /// In en, this message translates to:
  /// **'This order is in dispute, so it cannot be rated. Your rating was not saved.'**
  String get errorRatingInDispute;

  /// FUP-546: a rating refused because the order is not marked delivered (RATING_FORBIDDEN; the server sends the same text for a disputed or cancelled order, so it says nothing about later). The phone removed its copy. am and om machine drafted, native review owed (FUP-645).
  ///
  /// In en, this message translates to:
  /// **'Rating not saved: this order is not marked delivered.'**
  String get errorRatingNotDelivered;

  /// WC-281: a rating refused because the account reached the ratings it may give in a day (RATING_RATE_LIMITED, lite-mode.md section 9). The phone removed its copy. am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You have reached today\'s limit of ratings. Your rating was not saved. Try again tomorrow.'**
  String get errorRatingRateLimited;

  /// Title of the Orders tab and list: a request is an order with no money. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get liteRequests;

  /// Title of the request detail screen. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get liteRequest;

  /// Status label and filter of a request both sides finished (status settled). Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get liteRequestCompleted;

  /// Status label of a new request, as the buyer sees it. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the farmer'**
  String get liteRequestWaitingForFarmer;

  /// Status label of a new request, as the farmer sees it. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your answer'**
  String get liteRequestWaitingForYourAnswer;

  /// Note on the decline reason sheet. Replaces the refund note of the full app. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The buyer is told that you declined.'**
  String get liteDeclineRequestNote;

  /// Farmer home tile: requests waiting for the farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'New requests'**
  String get liteHomeTileNewRequests;

  /// Buyer home tile: the buyer's open requests. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'My requests'**
  String get liteHomeTileMyRequests;

  /// Login screen tagline for a trucker. The full app promises payment on delivery; Lite holds no money. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Post your trips and let buyers reach you'**
  String get liteLoginTaglineTrucker;

  /// Market header line for a buyer. The full app says verified farmers; Lite verifies no identity. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Browse crops from farmers'**
  String get liteBrowseFarmers;

  /// Disclaimer on the Send request screen and before the first phone number is shown. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'WeredaConnect only connects people. It holds no money and checks no identity. Any deal you make is at your own risk.'**
  String get liteDisclaimer;

  /// Title and button of the screen that replaces Place Order. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Send request'**
  String get liteSendRequest;

  /// Note above the Send request button. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'No money moves in the app. You and the farmer agree on payment and transport yourselves.'**
  String get liteSendRequestNote;

  /// Snackbar after a request was sent. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request sent. The farmer will answer.'**
  String get liteRequestSent;

  /// Snackbar after a request was saved offline. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request saved on your phone. It is sent when the network is back.'**
  String get liteRequestSavedOffline;

  /// Label of quantity times price on the Send request screen and the request detail. Not a payment. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Estimated value'**
  String get liteEstimatedValue;

  /// Request detail, buyer, status created. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The farmer has 7 days to answer. You can call or message now.'**
  String get liteRequestCreatedBuyerNote;

  /// Request detail, farmer, status created. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'A buyer wants this crop. Accept or decline. You can message first. Calling opens once you accept.'**
  String get liteRequestCreatedFarmerNote;

  /// Request detail, buyer and farmer, status accepted. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Accepted. Agree on payment and pickup by phone or message, then mark it as completed.'**
  String get liteRequestAcceptedNote;

  /// Request detail, status rejected. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The farmer declined this request.'**
  String get liteRequestRejectedNote;

  /// Request detail, status cancelled by a person. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request was cancelled.'**
  String get liteRequestCancelledNote;

  /// Request detail, cancelled with cancelReason request_expired. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request ended because the farmer did not answer in 7 days.'**
  String get liteRequestExpiredNote;

  /// Request detail, cancelled with cancelReason request_closed_unconfirmed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request was closed because nobody marked it as completed in 14 days.'**
  String get liteRequestClosedUnconfirmedNote;

  /// Request detail, cancelled with cancelReason account_deleted. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request ended because the other person deleted their account.'**
  String get liteRequestAccountDeletedNote;

  /// Request detail, status settled. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This deal is marked as completed. You can rate each other.'**
  String get liteRequestCompletedNote;

  /// Button on an accepted request, for the buyer and the farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Mark as completed'**
  String get liteMarkCompleted;

  /// Body of the confirm dialog of Mark as completed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Do this once you and the other person have finished the deal. No money moves in the app.'**
  String get liteMarkCompletedConfirmBody;

  /// Snackbar after Mark as completed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Marked as completed'**
  String get liteRequestMarkedCompleted;

  /// Button and dialog title: the buyer withdraws a request, or either side cancels an accepted one. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Cancel request'**
  String get liteCancelRequest;

  /// Body of the confirm dialog of Cancel request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The other person is told. This cannot be undone.'**
  String get liteCancelRequestConfirmBody;

  /// Snackbar after a request was cancelled. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled'**
  String get liteRequestCancelled;

  /// Request timeline, first step. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request sent'**
  String get liteTimelineSent;

  /// Request timeline, second step. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Farmer answered'**
  String get liteTimelineAnswered;

  /// Request timeline, last step. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Deal completed'**
  String get liteTimelineCompleted;

  /// Button on a crop listing, buyers only. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Call the farmer'**
  String get liteCallFarmer;

  /// Button on a trip, buyers only. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Call the trucker'**
  String get liteCallTrucker;

  /// Line above the Call and Message buttons on a listing. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Call or message to agree on price, payment and pickup.'**
  String get liteContactListingNote;

  /// Button of the dialog shown before the first phone number is revealed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Show the number'**
  String get liteShowNumber;

  /// Title of the dialog shown before the first phone number is revealed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Before you call'**
  String get liteContactRevealTitle;

  /// Call tapped offline before the number was ever revealed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You need a network connection to see this number the first time. After that it stays on your phone.'**
  String get liteContactOfflineFirst;

  /// CONTACT_RATE_LIMITED: more than 30 listings today. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You have seen the most phone numbers allowed for today. Try again tomorrow, or send a message.'**
  String get liteContactRateLimited;

  /// CONTACT_BLOCKED: the listing owner blocked the buyer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This person is not taking calls or messages from you.'**
  String get liteContactBlocked;

  /// CONTACT_NOT_FOUND: the listing is gone or not active. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This listing is no longer available.'**
  String get liteContactNotFound;

  /// Any other failure of the phone number request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Could not get the number. Try again.'**
  String get liteContactFailed;

  /// MESSAGE_RATE_LIMITED. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You have sent the most messages allowed for today. This message was not sent.'**
  String get liteMessageRateLimited;

  /// MESSAGE_BLOCKED. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This person is not taking messages from you. This message was not sent.'**
  String get liteMessageBlocked;

  /// Listing chat, the listing owner before the buyer has written. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You can write here after the buyer sends the first message.'**
  String get liteChatOwnerRepliesOnly;

  /// Listing chat opened by someone who is neither a buyer nor the owner. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Only a buyer can start a chat about a listing.'**
  String get liteChatBuyersOnly;

  /// Conversation menu. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Block user'**
  String get liteBlockUser;

  /// Conversation menu. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Unblock user'**
  String get liteUnblockUser;

  /// Body of the Block user confirm dialog. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This person will not be able to call or message you about your listings.'**
  String get liteBlockUserConfirmBody;

  /// Snackbar after Block user. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'User blocked'**
  String get liteUserBlocked;

  /// Snackbar after Unblock user. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'User unblocked'**
  String get liteUserUnblocked;

  /// Conversation menu and title of the report sheet. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Report user'**
  String get liteReportUser;

  /// Snackbar after Report user. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Our team will review this report.'**
  String get liteReportUserSent;

  /// Delete account screen: what is kept. The full app names orders, deliveries and payment records. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Your requests'**
  String get liteDeleteAccountKeptRecords;

  /// Delete account screen: why requests are kept. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Open requests are cancelled. Past requests stay for the other person, and your name on them is replaced with Deleted user.'**
  String get liteDeleteAccountKeptReason;

  /// Home Action needed card of a farmer with an unanswered request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Answer the new request'**
  String get liteActionAnswerRequest;

  /// Request detail of a completed request, farmer side: opens the rating dialog for the buyer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Rate buyer'**
  String get liteRateBuyer;

  /// Snackbar after the farmer accepts a request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You accepted the request.'**
  String get liteRequestAcceptedSent;

  /// Snackbar after the farmer declines a request. No money is mentioned. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You declined the request.'**
  String get liteRequestDeclinedSent;

  /// Confirm dialogs of a request: the button that leaves it as it is. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Keep request'**
  String get liteKeepRequest;

  /// Request detail: label of the facts card. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request details'**
  String get liteRequestDetails;

  /// Inbox title in Lite for order_request. No money is mentioned. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'New request'**
  String get liteNotifRequestTitle;

  /// Inbox body in Lite for order_request; {buyer} is a display name. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{buyer} wants your crop. Accept or decline.'**
  String liteNotifRequestBody(String buyer);

  /// Inbox title in Lite for farmer_accepted and order_confirmed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request accepted'**
  String get liteNotifAcceptedTitle;

  /// Inbox body in Lite for farmer_accepted; {farmer} is a display name. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{farmer} accepted your request. Call or message to agree on payment and pickup.'**
  String liteNotifAcceptedBody(String farmer);

  /// Inbox title in Lite for order_rejected. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request declined'**
  String get liteNotifRejectedTitle;

  /// Inbox body in Lite for order_rejected; {farmer} is a display name. No refund is mentioned. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{farmer} declined your request.'**
  String liteNotifRejectedBody(String farmer);

  /// Inbox title in Lite for order_cancelled. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled'**
  String get liteNotifCancelledTitle;

  /// Inbox body in Lite for order_cancelled. No money is mentioned. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The request was cancelled.'**
  String get liteNotifCancelledBody;

  /// Inbox title in Lite for order_settled. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Deal completed'**
  String get liteNotifCompletedTitle;

  /// Inbox body in Lite for order_settled. No payout is mentioned. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The request is marked as completed. You can rate each other.'**
  String get liteNotifCompletedBody;

  /// ORDER_BLOCKED on a request create. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This farmer is not accepting requests from you. The request was not sent.'**
  String get liteOrderBlocked;

  /// ORDER_RATE_LIMITED on a request create: 20 requests a day. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You have sent 20 requests today, the most allowed. Try again tomorrow. The request was not sent.'**
  String get liteOrderRateLimited;

  /// CONTACT_UNAVAILABLE (503) on the phone number request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'The number cannot be shown right now. Try again in a little while.'**
  String get liteContactUnavailable;

  /// A 429 on the phone number request that is not the daily limit (per-minute limiter). Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Too many requests right now. Wait a minute and try again.'**
  String get liteContactBusy;

  /// MESSAGE_VALIDATION on a first message to a listing that is sold, closed or deleted. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This listing is no longer available. This message was not sent.'**
  String get liteMessageListingGone;

  /// A user report refused because the two never exchanged a message or a request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You can only report someone who has sent you a message or a request. The report was not sent.'**
  String get liteReportUserNoContact;

  /// Lite wording for a buying intent (what the buyer looks for), so it is not confused with a request sent to a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'My wanted crops'**
  String get liteMyWantedCrops;

  /// Lite wording for a buying intent (what the buyer looks for), so it is not confused with a request sent to a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Delete wanted crop'**
  String get liteDeleteWanted;

  /// Lite wording for a buying intent (what the buyer looks for), so it is not confused with a request sent to a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Delete this wanted crop? You will stop receiving match alerts for it.'**
  String get liteDeleteWantedConfirm;

  /// Lite wording for a buying intent (what the buyer looks for), so it is not confused with a request sent to a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Wanted crop deleted'**
  String get liteWantedDeleted;

  /// Lite wording for a buying intent (what the buyer looks for), so it is not confused with a request sent to a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Marked as found'**
  String get liteWantedFulfilled;

  /// Lite wording for a buying intent (what the buyer looks for), so it is not confused with a request sent to a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Saving this lets us alert you when new matches arrive'**
  String get liteWantedSaveHint;

  /// Status label of an order made in the full app (paid, in delivery and so on) when it is shown in the Lite build, which has no such status. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Older order'**
  String get liteOlderOrder;

  /// Request detail note for an order made in the full app, shown in the Lite build: nothing can be done with it here. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This is an older order. It is not available in this version of the app.'**
  String get liteOlderOrderNote;

  /// Eyebrow above the Requests tab title for a buyer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Track your requests'**
  String get liteTrackYourRequests;

  /// Eyebrow above the Requests tab title for a farmer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Answer incoming requests'**
  String get liteManageRequests;

  /// Empty state title of the Requests tab. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'No requests yet'**
  String get liteNoRequests;

  /// Empty state line of the Requests tab. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Your requests will appear here'**
  String get liteRequestsWillAppear;

  /// Trucker My Trips tab and trip status label in Lite for a trip that is no longer open. Lite has no booking, transit or delivery state. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get liteTripsClosed;

  /// Label of the place field on the wanted crop form in Lite, where the full app says Deliver to. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Your area'**
  String get liteYourArea;

  /// Buyer browse line before the place name in Lite, where the full app says Deliver to. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Your area:'**
  String get liteYourAreaLine;

  /// Helper under the needed-by date on the wanted crop form in Lite. No transport or delivery is promised. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'We use this to find crops that fit your date'**
  String get liteNeededByDateHint;

  /// Role card line for a trucker in Lite: the platform does not deliver. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'List your trips so buyers can call you'**
  String get liteTruckerDescription;

  /// Role card line for a farmer in Lite: a farmer does not see trips or truckers. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'List crops for sale and hear from buyers'**
  String get liteFarmerDescription;

  /// My Crops card in Lite: a listing nobody has sent a request on; a number. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{quantity} quintals, no requests yet'**
  String liteMyCropsNoRequestsYet(String quantity);

  /// My Crops card in Lite, short form after the quantity. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'no requests yet'**
  String get liteMyCropsNoRequestsShort;

  /// Login tagline for a farmer in Lite: no order is followed there. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'List your harvest and hear from buyers'**
  String get liteLoginTaglineFarmer;

  /// My Crops card in Lite: how much of a listing buyers have sent requests for; numbers. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{ordered} of {total} quintals requested'**
  String liteMyCropsRequestedOf(String ordered, String total);

  /// My Crops card in Lite, kilograms: how much of a listing buyers have sent requests for; numbers. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{ordered} of {total} kg requested'**
  String liteMyCropsRequestedOfKg(String ordered, String total);

  /// Role card line for a buyer in Lite: nothing is purchased on the platform. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Find crops and trips, then call or message'**
  String get liteBuyerDescription;

  /// Report user sheet: the privacy note, about a person and not a listing. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This person will not see who reported them. Our team reviews every report.'**
  String get liteReportUserPrivacyNote;

  /// Button and dialog title to rate the farmer of a completed request in Lite, in the same sentence case as Rate buyer. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Rate farmer'**
  String get liteRateFarmer;

  /// Lite: an edit was refused because the listing changed meanwhile. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This listing changed since you opened it. Check it and edit again.'**
  String get liteEditListingChanged;

  /// Lite: a listing with open requests cannot be deleted or changed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This listing has open requests. Answer them first.'**
  String get liteErrorCropHasOpenRequests;

  /// Lite home: the list of requests waiting for the user failed to load. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Could not check for requests that need you.'**
  String get liteActionNeededLoadFailed;

  /// Lite My Crops empty state. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'List your first crop so buyers can find it and send you requests.'**
  String get liteMyCropsEmptyBody;

  /// Lite edit profile note. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Listings, trips and requests you create from now on show your new name and woreda. The ones you already made keep the old details.'**
  String get liteProfileEditNote;

  /// Lite delete account blocker line: number of open requests. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Open requests: {count}'**
  String liteDeleteAccountBlockerRequest(int count);

  /// Lite: short request reference with its id. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request #{id}'**
  String liteRequestShort(String id);

  /// Lite: a refused action on a request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be done on the request now, so nothing was changed.'**
  String get liteErrorRequestRefused;

  /// Lite: a queued request was refused by the server and removed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request could not be sent, so it was removed. Please send it again.'**
  String get liteErrorRequestNotSent;

  /// Lite: cancelling the request was refused. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request can\'t be cancelled now.'**
  String get liteErrorRequestCancelNotAllowed;

  /// Lite: a rating was refused because the request is not completed. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Rating not saved: this request is not marked as completed.'**
  String get liteErrorRatingNotCompleted;

  /// Lite: the update banner. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Please update the app to send or change requests. Everything else still works.'**
  String get liteAppUpdateBannerMessage;

  /// Lite: the request belongs to other people. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'You are not allowed to view this request.'**
  String get liteUnauthorizedRequest;

  /// Lite: share of the owner's recent requests that were completed, a whole percent. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'{pct}% of requests completed'**
  String liteReputationReliability(String pct);

  /// Lite notification: reminder to answer a request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This request is waiting for your answer.'**
  String get liteNotifReminderBody;

  /// Lite notification title: reminder to rate after a completed request. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Rate your deal'**
  String get liteNotifRateReminderTitle;

  /// Lite notification body: reminder to rate. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Tell others how it went.'**
  String get liteNotifRateReminderBody;

  /// Lite notification title for a type this build does not know. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Request update'**
  String get liteNotifGenericTitle;

  /// Lite notification body for a type this build does not know. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'Open the request to see what changed.'**
  String get liteNotifGenericBody;

  /// First-launch splash subtitle in Lite: the full app's line promises escrow, Lite holds no money. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'One platform where farmers, truckers, and buyers find each other.'**
  String get liteSplashSubtitle;

  /// Shown when a delete-account blocker names a delivery of the full app: Lite has no delivery screen. Lite build only (WC-281, specs/contracts/lite-mode.md). am and om machine drafted, native review owed.
  ///
  /// In en, this message translates to:
  /// **'This is an older delivery. It is not available in this version of the app.'**
  String get liteOlderDeliveryNote;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['am', 'en', 'om'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'am':
      return AppLocalizationsAm();
    case 'en':
      return AppLocalizationsEn();
    case 'om':
      return AppLocalizationsOm();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
