// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Amharic (`am`).
class AppLocalizationsAm extends AppLocalizations {
  AppLocalizationsAm([String locale = 'am']) : super(locale);

  @override
  String get appName => 'ወረዳ ኮነክት';

  @override
  String get appNameLite => 'ወረዳ ኮነክት ላይት';

  @override
  String get appTitle => 'ወረዳ ኮነክት';

  @override
  String get welcomeMessage => 'ወደ ወረዳ ኮነክት እንኳን በደህና መጡ';

  @override
  String get welcomeTitle => 'እንኳን ወደ ወረዳ ኮነክት በደህና መጡ';

  @override
  String welcomeBackUser(String userName) {
    return 'እንኳን ደህና መጡ፣ $userName';
  }

  @override
  String get worksOffline => 'ከመስመር ውጭ ይሰራል';

  @override
  String get offlineMode => 'ከመስመር ውጭ';

  @override
  String get syncPending => 'ለመላክ እየጠበቀ ነው';

  @override
  String get taglineShort => 'ገበሬዎችን፣ መኪና ሹፌሮችን እና ገዢዎችን ማገናኘት';

  @override
  String get telebirrPayment => 'ቴሌብር ክፍያ';

  @override
  String get syncInProgress => 'በመላክ ላይ...';

  @override
  String get syncComplete => 'ሁሉም ተልኳል';

  @override
  String get syncFailed => 'አልተላከም';

  @override
  String get retry => 'እንደገና ሞክር';

  @override
  String get syncNow => 'አሁን ላክ';

  @override
  String get selectLanguagePrompt => 'ቋንቋዎን ይምረጡ';

  @override
  String get cancel => 'ይቅር';

  @override
  String get save => 'አስቀምጥ';

  @override
  String get delete => 'ሰርዝ';

  @override
  String get edit => 'አርትዕ';

  @override
  String get editProfile => 'መገለጫ አርትዕ';

  @override
  String get settings => 'ቅንብሮች';

  @override
  String get skip => 'ዝለል';

  @override
  String get language => 'ቋንቋ';

  @override
  String get dataUsage => 'የውሂብ አጠቃቀም';

  @override
  String get dataSaverMode => 'ውሂብ ቆጣቢ ሁነታ';

  @override
  String get kebele => 'ቀበሌ';

  @override
  String get wereda => 'ወረዳ';

  @override
  String get errorOccurred => 'ስህተት ተከስቷል';

  @override
  String get errorNoPermission => 'ይህን ለማየት ፈቃድ የለዎትም።';

  @override
  String get errorSecureConnectionFailed =>
      'ደህንነቱ የተጠበቀ ግንኙነት መፍጠር አልተቻለም። መተግበሪያውን ያዘምኑ ወይም ሌላ ኔትወርክ ይሞክሩ።';

  @override
  String get noInternetConnection => 'የበይነመረብ ግንኙነት የለም';

  @override
  String get errorSessionExpired => 'ክፍለ ጊዜዎ አብቅቷል። እባክዎ እንደገና ይግቡ።';

  @override
  String get errorConflict => 'ይህ በሌላ ቦታ ተቀይሯል። እባክዎ አድሰው እንደገና ይሞክሩ።';

  @override
  String get errorOrderRefused => 'ይህ የትዕዛዝ እርምጃ አሁን አይፈቀድም፣ ስለዚህ ምንም አልተቀየረም።';

  @override
  String get errorOrderNotPlaced =>
      'ይህ ትዕዛዝ ሊገባ አልቻለም፣ ስለዚህ ተወግዷል። እባክዎ እንደገና ይዘዙ።';

  @override
  String get errorChangeNotSaved => 'ይህ ለውጥ ተቀባይነት አላገኘም።';

  @override
  String get errorListingDetailsNotAccepted =>
      'የሰብል ዝርዝርዎ መረጃ ተቀባይነት አላገኘም። መረጃውን አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String get errorTripDetailsNotAccepted =>
      'የጉዞዎ መረጃ ተቀባይነት አላገኘም። መረጃውን አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String get showingCachedResults => 'የተቀመጡ ውጤቶችን በማሳየት ላይ — ማደስ አልተቻለም።';

  @override
  String get dataWillSyncWhenOnline => 'መስመር ላይ ሲሆኑ መረጃዎ ይመሳሰላል';

  @override
  String get offlineReady => 'ያለ ኔትወርክ ይሰራል';

  @override
  String get home => 'መነሻ';

  @override
  String get howItWorks => 'እንዴት እንደሚሰራ';

  @override
  String get listings => 'ዝርዝሮች';

  @override
  String get profile => 'መገለጫ';

  @override
  String get about => 'ስለ';

  @override
  String get logout => 'ውጣ';

  @override
  String get cropListings => 'የሰብል ዝርዝሮች';

  @override
  String get noCropListings => 'እስካሁን ምንም የሰብል ዝርዝር የለም';

  @override
  String get createListing => 'ዝርዝር ፍጠር';

  @override
  String get myProfile => 'የእኔ መገለጫ';

  @override
  String get next => 'ቀጣይ';

  @override
  String get notLoggedIn => 'ገብተው አይደሉም';

  @override
  String get notifications => 'ማሳወቂያዎች';

  @override
  String get login => 'ግባ';

  @override
  String get comingSoon => 'በቅርቡ ይመጣል';

  @override
  String get connectWithMarkets => 'ከአካባቢ ገበያዎች ጋር ይገናኙ';

  @override
  String get createAccount => 'መለያ ፍጠር';

  @override
  String get currentLanguage => 'አማርኛ';

  @override
  String get dataSaverDescription => 'የውሂብ አጠቃቀምን ይቀንሱ';

  @override
  String get aboutDescription => 'ከመስመር ውጭ የሚሰራ የግብርና ሎጂስቲክስ መድረክ';

  @override
  String get aboutTagline => 'የኢትዮጵያ ገበሬዎችን፣ የጭነት መኪና ሹፌሮችን እና ገዢዎችን ማገናኘት';

  @override
  String aboutMapDataCredit(String credit) {
    return 'የካርታ መረጃ: $credit';
  }

  @override
  String get activeListings => 'ንቁ ዝርዝሮች';

  @override
  String get register => 'ተመዝገብ';

  @override
  String get phoneNumber => 'ስልክ ቁጥር';

  @override
  String get password => 'የይለፍ ቃል';

  @override
  String get showPassword => 'የይለፍ ቃል አሳይ';

  @override
  String get hidePassword => 'የይለፍ ቃል ደብቅ';

  @override
  String get confirmPassword => 'የይለፍ ቃል አረጋግጥ';

  @override
  String get fullName => 'ሙሉ ስም';

  @override
  String get displayName => 'የመታያ ስም';

  @override
  String get displayNameHelper => 'በገበያ ላይ ለሌሎች የሚታይ ቅጽል ስም';

  @override
  String get verifiedLegalName => 'የተረጋገጠ ሕጋዊ ስም';

  @override
  String get selectRole => 'ሚና ምረጥ';

  @override
  String get farmer => 'ገበሬ';

  @override
  String get trucker => 'የጭነት መኪና ሹፌር';

  @override
  String get updateDetails => 'ስምዎን እና ዝርዝሮችዎን ያዘምኑ';

  @override
  String get buyer => 'ገዢ';

  @override
  String get enterOtp => 'የማረጋገጫ ኮድ አስገባ';

  @override
  String get otpSent => 'የማረጋገጫ ኮድ ወደ ስልክዎ ተልኳል';

  @override
  String get verifyOtp => 'አረጋግጥ';

  @override
  String get viewOrderHistory => 'የትዕዛዝ ታሪክዎን ይመልከቱ';

  @override
  String get voiceSupport => 'በቋንቋዎ የድምፅ ድጋፍ';

  @override
  String get resendOtp => 'እንደገና ላክ';

  @override
  String get signUp => 'ተመዝገብ';

  @override
  String get alreadyHaveAccount => 'አካውንት አለዎት?';

  @override
  String get dontHaveAccount => 'አካውንት የለዎትም?';

  @override
  String get forgotPassword => 'የይለፍ ቃል ረሳኽው?';

  @override
  String get loginYourRole => 'የእርስዎ ሚና';

  @override
  String get loginAsFarmer => 'እንደ ገበሬ ግባ';

  @override
  String get loginAsTrucker => 'እንደ ሹፌር ግባ';

  @override
  String get loginAsBuyer => 'እንደ ገዢ ግባ';

  @override
  String get loginTaglineFarmer => 'ምርትዎን ይሽጡ፣ እያንዳንዱን ትዕዛዝ ይከታተሉ';

  @override
  String get loginTaglineTrucker => 'መኪናዎን ይሙሉ፣ ሲያደርሱ ክፍያዎን ያግኙ';

  @override
  String get loginTaglineBuyer => 'ሰብልና ትራንስፖርት በአንድ ቦታ ያግኙ';

  @override
  String get orderCheckoutApproveNote =>
      'ክፍያውን በቴሌብር ማጽደቅ አለብዎት። ከዚያ ርክክቡን እስኪያረጋግጡ ድረስ ገንዘቡ በኢስክሮ ይያዛል።';

  @override
  String get paymentNotPaidPill => 'አልተከፈለም';

  @override
  String get paymentFailedTitle => 'ክፍያው አልተሳካም';

  @override
  String get paymentFailedBody =>
      'ከቴሌብር ሂሳብዎ ምንም ገንዘብ አልተወሰደም፣ ትዕዛዝዎም እንደተቀመጠ ነው።';

  @override
  String get paymentTryAgain => 'ክፍያውን እንደገና ይሞክሩ';

  @override
  String get paymentOfflineBody => 'ክፍያ ኔትወርክ ያስፈልገዋል። ትዕዛዝዎ በዚህ ስልክ ላይ ተቀምጧል።';

  @override
  String get paymentBackToOrder => 'ወደ ትዕዛዙ ተመለስ';

  @override
  String get getStarted => 'ጀምር';

  @override
  String get loginOnline => 'መስመር ላይ ግባ';

  @override
  String get loginOffline => 'ከመስመር ውጭ ግባ';

  @override
  String get offlineModeIndicator => 'ኔትወርክ የለም። ስራዎ በስልክዎ ላይ ተቀምጧል።';

  @override
  String get passwordRequirements =>
      'የይለፍ ቃል ቢያንስ 8 ቁምፊዎች ከትንሽ ፊደል እና ቁጥር ጋር መሆን አለበት';

  @override
  String get phoneNumberRequired => 'ስልክ ቁጥር ያስፈልጋል';

  @override
  String get invalidPhoneFormat =>
      'ልክ ያልሆነ ስልክ ቁጥር። +251XXXXXXXXX፣ 00251XXXXXXXXX ወይም 0XXXXXXXXX ይጠቀሙ';

  @override
  String get invalidCredentials => 'ልክ ያልሆነ ስልክ ቁጥር ወይም የይለፍ ቃል';

  @override
  String get resetCodeInvalid =>
      'የማረጋገጫ ኮዱ ትክክል አይደለም። እባክዎ አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String get resetCodeExpired => 'የማረጋገጫ ኮዱ ጊዜው አልፎበታል። እባክዎ አዲስ ይጠይቁ።';

  @override
  String get phoneAlreadyRegistered => 'ይህ ስልክ ቁጥር ቀደም ብሎ ተመዝግቧል';

  @override
  String get invalidOtp => 'ልክ ያልሆነ የማረጋገጫ ኮድ';

  @override
  String get otpExpired => 'የማረጋገጫ ኮድ ጊዜው አልፏል። አዲስ ይጠይቁ';

  @override
  String get authRateLimitExceeded => 'ብዙ ጊዜ ሞክረዋል። እባክዎ ቆይተው እንደገና ይሞክሩ።';

  @override
  String get authServerError => 'በእኛ በኩል ችግር ተፈጥሯል። እባክዎ ቆይተው እንደገና ይሞክሩ።';

  @override
  String get authServiceUnavailable =>
      'የማረጋገጫ አገልግሎት ጊዜያዊ አይገኝም። እባክዎ ቆይተው እንደገና ይሞክሩ።';

  @override
  String get authNetworkError => 'የበይነመረብ ግንኙነት የለም። እባክዎ ግንኙነትዎን ያረጋግጡ።';

  @override
  String authAccountLocked(String duration) {
    return 'ብዙ ጊዜ ያልተሳካ ሙከራ ስለነበር መለያዎ ተቆልፏል። ከ$duration በኋላ እንደገና ይሞክሩ።';
  }

  @override
  String durationSeconds(int count) {
    return '$count ሰከንዶች';
  }

  @override
  String durationMinutes(int count) {
    return '$count ደቂቃ';
  }

  @override
  String durationHours(int count) {
    return '$count ሰዓት';
  }

  @override
  String get phoneNotVerified => 'ስልክ ቁጥር አልተረጋገጠም። እባክዎ የOTP ማረጋገጫን ያጠናቅቁ።';

  @override
  String get authApiNotConfigured => 'የመተግበሪያ ማዋቀር አልተጠናቀቀም። እባክዎ ድጋፍን ያግኙ።';

  @override
  String get authOfflineNotAvailable =>
      'ከመስመር ውጭ ሁነታን ለማንቃት እባክዎ በመጀመሪያ በመስመር ላይ ይግቡ።';

  @override
  String get authAccountDisabled => 'መለያዎ ተሰናክሏል። ድጋፍን ያግኙ።';

  @override
  String get authPasswordResetRequired =>
      'የይለፍ ቃል ዳግም ማዘጋጀት ያስፈልጋል። እባክዎ የይለፍ ቃልዎን ያስተካክሉ።';

  @override
  String get authOtpAttemptsExceeded => 'ብዙ ያልተሳኩ ሙከራዎች። አዲስ ኮድ ይጠይቁ።';

  @override
  String get registrationSuccess => 'ምዝገባ ተሳክቷል! እባክዎ ስልክዎን ያረጋግጡ';

  @override
  String get loginSuccess => 'መግባት ተሳክቷል!';

  @override
  String get logoutConfirmation => 'መውጣት ይፈልጋሉ?';

  @override
  String get manageAlerts => 'ማንቂያዎችን ያስተዳድሩ';

  @override
  String get myListings => 'የእኔ ዝርዝሮች';

  @override
  String get browseListings => 'ዝርዝሮችን ያስሱ';

  @override
  String get market => 'ገበያ';

  @override
  String get marketCrops => 'ሰብሎች';

  @override
  String get marketTransport => 'ትራንስፖርት';

  @override
  String get orders => 'ትዕዛዞች';

  @override
  String get myOrders => 'የእኔ ትዕዛዞች';

  @override
  String get clearOfflineData => 'ከመስመር ውጭ መረጃ ይሰረዝ?';

  @override
  String get clearOfflineDataDescription => 'ይህን መረጃ ካላጠፉ ከመስመር ውጭ መግባት ይችላሉ';

  @override
  String get ethiopianPhoneExample => 'ምሳሌ: 0911234567 ወይም +251911234567';

  @override
  String get characters => 'ቁምፊዎች';

  @override
  String get cropTypeTeff => 'ጤፍ';

  @override
  String get cropTypeWheat => 'ስንዴ';

  @override
  String get cropTypeBarley => 'ገብስ';

  @override
  String get cropTypeMaize => 'በቆሎ';

  @override
  String get cropTypeChickpea => 'ሽምብራ';

  @override
  String get cropTypeLentils => 'ምስር';

  @override
  String get cropTypeSorghum => 'ማሽላ';

  @override
  String get cropTypeCoffee => 'ቡና';

  @override
  String get cropTypeSesame => 'ሰሊጥ';

  @override
  String get selectCropType => 'የሰብል ዓይነት ይምረጡ';

  @override
  String get priceInBirr => 'ዋጋ (ብር/ኪግ)';

  @override
  String get location => 'ቦታ';

  @override
  String get description => 'መግለጫ';

  @override
  String get audioNote => 'የድምጽ ማስታወሻ';

  @override
  String get recordAudioNote => 'የድምጽ ማስታወሻ ቅዳ';

  @override
  String get cropLocationCoordinatesRequired =>
      'ጂፒኤስ አይገኝም። ቦታዎን ከዝርዝሩ ይምረጡ ወይም ጂፒኤስን ያብሩ።';

  @override
  String get cropLocationOff =>
      'የቦታ አገልግሎት ጠፍቷል። ያብሩት እና እንደገና ይሞክሩ፣ ወይም ወረዳዎን ከዝርዝሩ ይምረጡ።';

  @override
  String get cropLocationNotAllowed =>
      'የቦታ ፈቃድ አልተሰጠም። እንደገና ይሞክሩ እና ይፍቀዱ፣ ወይም ወረዳዎን ከዝርዝሩ ይምረጡ።';

  @override
  String get cropLocationBlocked =>
      'ለዚህ መተግበሪያ የቦታ ፈቃድ ተከልክሏል። በመተግበሪያው ቅንብሮች ውስጥ ይፍቀዱ፣ ወይም ወረዳዎን ከዝርዝሩ ይምረጡ።';

  @override
  String get cropLocationBlockedWeb =>
      'ለዚህ ድረ ገጽ የቦታ ፈቃድ ተከልክሏል። በአሳሹ የድረ ገጽ ቅንብሮች ውስጥ ይፍቀዱ፣ ወይም ወረዳዎን ከዝርዝሩ ይምረጡ።';

  @override
  String get cropTypeRequired => 'እባክዎ የሰብል ዓይነት ይምረጡ';

  @override
  String get quantityRequired => 'እባክዎ መጠኑን ያስገቡ';

  @override
  String get priceRequired => 'ዋጋ ያስፈልጋል';

  @override
  String get locationRequired => 'እባክዎ ቦታውን ያስገቡ';

  @override
  String get listingSaved => 'ዝርዝሩ በተሳካ ሁኔታ ተቀምጧል';

  @override
  String get listingDeleted => 'ዝርዝሩ ተሰርዟል';

  @override
  String get editListing => 'ዝርዝሩን አርትዕ';

  @override
  String get editListingNote =>
      'የቀረውን መጠን፣ ዋጋውን ወይም መግለጫውን ይቀይሩ። ሰብሉን፣ ፎቶዎቹን ወይም ቦታውን ለመቀየር ይህን ዝርዝር ሰርዘው እንደገና ይዘርዝሩ።';

  @override
  String get deleteListingTitle => 'ይህ ዝርዝር ይሰረዝ?';

  @override
  String get deleteListingBody => 'ገዢዎች ከእንግዲህ አያዩትም። መመለስ አይቻልም።';

  @override
  String get editListingChanged =>
      'ይህ ዝርዝር ከከፈቱት በኋላ ተቀይሯል፤ ምናልባት ትዕዛዝ ከፊሉን ወስዶ ሊሆን ይችላል። ይመልከቱትና እንደገና ያስተካክሉ።';

  @override
  String get editListingWaiting =>
      'በዚህ ዝርዝር ላይ ያደረጉት የመጨረሻ ለውጥ ገና አልተላከም። በይነመረብ ሲኖርዎትና ከተላከ በኋላ እንደገና ያስተካክሉት።';

  @override
  String get deleteListingOrdersUnreadable =>
      'የዚህን ዝርዝር ትዕዛዞች ማረጋገጥ አልተቻለም። በይነመረብ ሲኖርዎት እንደገና ይሞክሩ።';

  @override
  String get allCrops => 'ሁሉም';

  @override
  String get quintals => 'ኩንታል';

  @override
  String get etbPerKg => 'ብር/ኪግ';

  @override
  String get exploreAsGuest => 'እንደ እንግዳ ያስሱ';

  @override
  String get notAuthenticated => 'ይህን እርምጃ ለመውሰድ መግባት አለብዎት';

  @override
  String get passwordsDoNotMatch => 'የይለፍ ቃል ቁምፊዎች አይዛመዱም';

  @override
  String get enterSixDigitCode => 'እባክዎ 6 አሃዝ ኮድ ያስገቡ';

  @override
  String resendCodeCountdown(int seconds) {
    return 'ኮድ እንደገና መላክ በ $seconds ሰከንድ';
  }

  @override
  String get listingStatusActive => 'ንቁ';

  @override
  String get listingStatusDraft => 'ረቂቅ';

  @override
  String get listingStatusSold => 'ተሽጧል';

  @override
  String get listingStatusReserved => 'ተይዟል';

  @override
  String get listingStatusExpired => 'ጊዜው አልፏል';

  @override
  String get listingFilterAll => 'ሁሉም';

  @override
  String get listingSeedTestButton => 'የሙከራ ዝርዝሮች ፍጠር';

  @override
  String get backToHome => 'ወደ መነሻ ይመለሱ';

  @override
  String get tripListings => 'የጉዞ ዝርዝሮች';

  @override
  String get createTrip => 'ጉዞ ፍጠር';

  @override
  String get browseTrips => 'ጉዞዎችን ያስሱ';

  @override
  String get myTrips => 'የእኔ ጉዞዎች';

  @override
  String get listsRouteFrom => 'ከ';

  @override
  String get listsRouteTo => 'ወደ';

  @override
  String get listsMyTripsPrivacyNote =>
      'ጉዞዎችዎን እዚህ የሚያዩት እርስዎ ብቻ ነዎት። ገዢዎች በገበያ ውስጥ ያገኟቸዋል።';

  @override
  String get listsAllTripsNote => 'ከሁሉም አሽከርካሪዎች የመጡ ክፍት ጉዞዎች።';

  @override
  String get listsKeepTrip => 'ጉዞውን አቆይ';

  @override
  String get tripDetails => 'የጉዞ ዝርዝር';

  @override
  String get fromWoreda => 'ከ (መነሻ)';

  @override
  String get toWoreda => 'ወደ (መድረሻ)';

  @override
  String get departureDate => 'የመነሻ ቀን';

  @override
  String get tripStatusOpen => 'ክፍት';

  @override
  String get tripStatusMatched => 'ተመዛግቦ';

  @override
  String get tripStatusInTransit => 'በመንገድ ላይ';

  @override
  String get tripStatusDelivered => 'ደርሷል';

  @override
  String get tripStatusCancelled => 'ተሰርዟል';

  @override
  String get noTripsFound => 'ጉዞ አልተገኘም';

  @override
  String get tripCreatedSuccess => 'ጉዞ በተሳካ ሁኔታ ተፈጠረ!';

  @override
  String get tripCancelledSuccess => 'ጉዞ ተሰርዟል';

  @override
  String get filterByRoute => 'በመንገድ ያጣሩ';

  @override
  String get availableCapacity => 'ያለ አቅም';

  @override
  String get selectDepartureDate => 'የመነሻ ቀን ይምረጡ';

  @override
  String get truckerContact => 'የጭነት ሹፌር አድራሻ';

  @override
  String get fromWoredaRequired => 'የመነሻ ወረዳ ያስፈልጋል';

  @override
  String get toWoredaRequired => 'የመድረሻ ወረዳ ያስፈልጋል';

  @override
  String get departureDateRequired => 'የመነሻ ቀን ያስፈልጋል';

  @override
  String get capacityRequired => 'አቅም ያስፈልጋል';

  @override
  String get invalidPrice => 'ዋጋ ከ0.01 እስከ 10000 ብር መሆን አለበት';

  @override
  String get sameOriginDestination => 'መነሻ እና መድረሻ አንድ ሊሆኑ አይችሉም';

  @override
  String get findTransport => 'ትራንስፖርት ፈልግ';

  @override
  String get viewCropListings => 'የሰብል ዝርዝሮችዎን ይመልከቱ';

  @override
  String get cancelTrip => 'ጉዞ ሰርዝ';

  @override
  String get cancelTripConfirmation =>
      'ይህን ጉዞ መሰረዝ ይፈልጋሉ? ይህ ድርጊት ሊቀለበስ አይችልም።';

  @override
  String get truckerName => 'የጭነት ሹፌር ስም';

  @override
  String get truckerPhone => 'የጭነት ሹፌር ስልክ';

  @override
  String get route => 'መንገድ';

  @override
  String get viewTripListings => 'የጉዞ ዝርዝሮችዎን ይመልከቱ';

  @override
  String get trips => 'ጉዞዎች';

  @override
  String get truckerNameRequired => 'የጭነት ሹፌር ስም ያስፈልጋል';

  @override
  String get vehiclePlate => 'የመኪና ሰሌዳ';

  @override
  String get vehicleDescription => 'የመኪና መግለጫ';

  @override
  String get deliveries => 'ማድረሻዎች';

  @override
  String get deliveryMyDeliveries => 'ማድረሻዎቼ';

  @override
  String get deliveryDetails => 'የማድረሻ ዝርዝሮች';

  @override
  String get restDeliveryTimeline => 'የማድረሻ የጊዜ መስመር';

  @override
  String get deliveryScanQrCode => 'ኪዩአር ኮድ ቃኝ';

  @override
  String get deliveryShowQrCode => 'ኪዩአር ኮድ';

  @override
  String get deliveryRaiseDispute => 'ክርክር አቅርብ';

  @override
  String get deliveryStatusPending => 'በመጠባበቅ';

  @override
  String get deliveryStatusPickedUp => 'ተነስቷል';

  @override
  String get deliveryStatusInTransit => 'በመጓጓዝ';

  @override
  String get deliveryStatusDelivered => 'ደርሷል';

  @override
  String get deliveryStatusDisputed => 'ክርክር';

  @override
  String get deliveryStatusCancelled => 'ተሰርዟል';

  @override
  String get deliveryConfirmPickup => 'ማንሳትን አረጋግጥ';

  @override
  String get deliveryConfirmDelivery => 'ማድረሻን አረጋግጥ';

  @override
  String get deliverySelfPickupConfirm => 'ለመረከብ የገበሬውን ኪዩአር ይቃኙ';

  @override
  String get deliverySelfPickupPayFirst =>
      'መጀመሪያ ወደ ኢስክሮ ይክፈሉ፣ ከዚያ በእርሻው ላይ ለመረከብ ይቃኙ።';

  @override
  String get orderOpenDelivery => 'ማድረሻውን ክፈት';

  @override
  String get orderCollectMyself => 'ራሴ እወስዳለሁ';

  @override
  String get deliveryScanQr => 'ኪዩአር ቃኝ';

  @override
  String get deliveryShowQr => 'ኪዩአር ኮድ አሳይ';

  @override
  String get deliveryRaiseDisputeAction => 'ክርክር ያቅርቡ';

  @override
  String get deliveryCancel => 'ማድረሻ ሰርዝ';

  @override
  String get deliveryTakePhoto => 'ፎቶ አንሳ';

  @override
  String get deliveryTimeLabel => 'ሰዓት';

  @override
  String get deliveryRegenerateQr => 'ኪዩአር እንደገና ፍጠር';

  @override
  String get deliveryFarmer => 'ገበሬ';

  @override
  String get deliveryTrucker => 'ሹፌር';

  @override
  String get deliveryBuyer => 'ገዥ';

  @override
  String deliveryGpsAccuracy(String meters) {
    return 'ትክክለኛነት: $metersሜ';
  }

  @override
  String get deliveryGpsCaptured => 'ጂፒኤስ ተቀርጿል';

  @override
  String get deliveryGpsUnavailable => 'ጂፒኤስ አይገኝም';

  @override
  String get deliveryGpsWithinRange => 'ክልል ውስጥ';

  @override
  String get deliveryGpsOutOfRange => 'ከክልል ውጪ';

  @override
  String get deliveryGpsCapturing => 'ጂፒኤስ በመቀረጽ...';

  @override
  String get deliveryGpsLabel => 'ጂፒኤስ';

  @override
  String get deliveryGpsNotCaptured => 'አልተቀረጸም';

  @override
  String get deliveryGpsPermissionDenied =>
      'የቦታ ፈቃድ አልተሰጠም። \"ቦታን እንደገና ሞክር\" የሚለውን ይንኩ እና ይፍቀዱ።';

  @override
  String get deliveryQrShowInstructionBuyer => 'ገዢው ሲወስድ ይህን ኪዩአር ለገዢው አሳይ';

  @override
  String get deliveryQrShowInstruction => 'ይህን ኪዩአር ለሹፌሩ አሳይ';

  @override
  String get deliveryQrOfflineNote => 'ይህ ኪዩአር ያለ ኢንተርኔት ይሰራል';

  @override
  String get deliveryQrVerified => 'ማረጋገጫ ተሳክቷል';

  @override
  String get deliveryQrFailed => 'ማረጋገጫ አልተሳካም';

  @override
  String get deliveryQrPointCamera => 'ካሜራውን ወደ ኪዩአር ኮድ አመልክት';

  @override
  String get deliveryDisputeReason => 'የክርክር ምክንያት';

  @override
  String get deliveryDisputeTimeRemaining => 'ቀሪ ጊዜ';

  @override
  String get deliveryDisputeExpired => 'የክርክር ጊዜ አልፏል';

  @override
  String get deliveryDisputeWarning =>
      'ክርክሮች በWeredaConnect ይገመገማሉ። ግልጽ ዝርዝር ያቅርቡ።';

  @override
  String get deliveryDisputeSubmit => 'ክርክር ያቅርቡ';

  @override
  String get deliveryFilterAll => 'ሁሉም';

  @override
  String get deliveryFilterPending => 'በመጠባበቅ';

  @override
  String get deliveryFilterPickedUp => 'ተነስቷል';

  @override
  String get deliveryFilterInTransit => 'በመጓጓዝ';

  @override
  String get deliveryFilterDelivered => 'ደርሷል';

  @override
  String get deliveryFilterRole => 'በሚና ያጣሩ';

  @override
  String get deliveryNoDeliveries => 'እስካሁን ማድረሻ የለም';

  @override
  String get deliveryNoDeliveriesHint => 'ማድረሻዎችዎ እዚህ ይታያሉ';

  @override
  String get deliveryOfflineNote => 'ያለ ኢንተርኔት ይሰራል';

  @override
  String get deliveryCreatedAt => 'የተፈጠረ';

  @override
  String get deliveryCancelConfirmTitle => 'ማድረሻ ይሰረዝ?';

  @override
  String get deliveryCancelConfirmMessage => 'ይህን ማድረሻ መሰረዝ ይፈልጋሉ?';

  @override
  String get deliveryDisputeConfirmTitle => 'ክርክር ያቅርቡ?';

  @override
  String get deliveryDisputeConfirmMessage => 'ክርክር ማቅረብ ይፈልጋሉ?';

  @override
  String get deliveryPhotoPickup => 'የማንሳት ፎቶ';

  @override
  String get deliveryPhotoDropoff => 'የማድረሻ ፎቶ';

  @override
  String get deliveryAddPhoto => 'ፎቶ ጨምር';

  @override
  String get restNoPhoto => 'ፎቶ የለም';

  @override
  String get deliveryPhotoOnlineOnly => 'በኢንተርኔት ሲገናኙ ይታያል';

  @override
  String get deliveryPhotoFailed => 'ፎቶው አልተቀመጠም። እንደገና ይሞክሩ።';

  @override
  String get deliveryMarkInTransit => 'በመጓጓዝ ላይ ምልክት';

  @override
  String get deliveryInTransitConfirmMessage =>
      'ይህን ማድረሻ በመጓጓዝ ላይ ምልክት ማድረግ ይፈልጋሉ?';

  @override
  String get deliveryReasonRequired => 'ምክንያት ያስገቡ';

  @override
  String get deliveryReasonTooLong => 'ምክንያት ከ500 ቁምፊ መብለጥ የለበትም';

  @override
  String get deliveryTryAgain => 'እንደገና ሞክር';

  @override
  String deliveryIdLabel(String id) {
    return 'ማድረሻ #$id';
  }

  @override
  String get deliveryPickupSection => 'ማንሳት';

  @override
  String get deliveryDeliverySection => 'ማድረሻ';

  @override
  String get deliveryNotYetPickedUp => 'እስካሁን አልተነሳም';

  @override
  String get deliveryNotYetDelivered => 'እስካሁን አልደረሰም';

  @override
  String get deliveryToggleFlash => 'ፍላሽ ቀያይር';

  @override
  String deliveryConfirmedAtLabel(String date) {
    return 'የተረጋገጠ: $date';
  }

  @override
  String get deliverySeedTestButton => 'የሙከራ ማድረሻ ፍጠር';

  @override
  String get escrowPayments => 'ክፍያዎች';

  @override
  String get escrowPayForDelivery => 'ለማድረሻ ክፈል';

  @override
  String get escrowPaymentStatus => 'የክፍያ ሁኔታ';

  @override
  String get escrowPaymentHistory => 'የክፍያ ታሪክ';

  @override
  String get escrowRaiseDispute => 'ክርክር አቅርብ';

  @override
  String get escrowStatusInitiated => 'ክፍያ በመጠባበቅ';

  @override
  String get escrowStatusEscrowed => 'ገንዘብ በጥበቃ ተይዟል';

  @override
  String get escrowStatusReleased => 'ገንዘብ ተለቋል';

  @override
  String get escrowStatusCompleted => 'ክፍያ ተጠናቋል';

  @override
  String get escrowStatusCancelled => 'ተሰርዟል';

  @override
  String get escrowStatusDisputed => 'ክርክር ቀርቧል';

  @override
  String get escrowStatusRefunded => 'ተመላሽ ሆኗል';

  @override
  String get escrowStatusHeld => 'በግምገማ ላይ';

  @override
  String get escrowStatusUnknown => 'ሁኔታው አይታወቅም';

  @override
  String get escrowProtectionInfo => 'ማድረሻ እስኪረጋገጥ ድረስ ክፍያዎ በጥበቃ ይቀመጣል።';

  @override
  String get escrowTotalAmount => 'ጠቅላላ መጠን';

  @override
  String escrowCommission(String rate) {
    return 'ኮሚሽን ($rate%)';
  }

  @override
  String get escrowPlatformCommission => 'የመድረክ ኮሚሽን';

  @override
  String get escrowFarmerReceives => 'ገበሬው የሚቀበለው';

  @override
  String get escrowTruckerReceives => 'አጓጓዡ የሚቀበለው';

  @override
  String get escrowConfirmPayment => 'ክፍያ አረጋግጥ';

  @override
  String escrowConfirmPaymentDialog(String amount, String farmerName) {
    return '$amount ብር ለ$farmerName ይከፈል?';
  }

  @override
  String get escrowFaydaWarning =>
      'ከ10,000 ብር በላይ ለሆኑ ክፍያዎች ፋይዳ መታወቂያ ማረጋገጫ ያስፈልጋል።';

  @override
  String get escrowFundsHeldInfo => 'ገንዘብ ቢበዛ ለ7 ቀናት ይቀመጣል። ካልደረሰ ተመላሽ ይሆናል።';

  @override
  String get escrowPaymentQueued => 'ክፍያ ተመዝግቧል። ኢንተርኔት ሲኖር ይከናወናል።';

  @override
  String get escrowPaymentSuccess => 'ክፍያ በተሳካ ሁኔታ ተጀምሯል።';

  @override
  String get escrowPaymentOpening => 'ቴሌብር በመክፈት ላይ…';

  @override
  String get escrowPaymentOpenFailed =>
      'የክፍያ ገጹን መክፈት አልተቻለም። ቴሌብር ወይም አሳሽ መጫኑን ያረጋግጡ።';

  @override
  String get escrowPaymentConfirmed => 'ክፍያ ተረጋግጧል። ገንዘቡ በአስተማማኝ ሁኔታ ተይዟል።';

  @override
  String get escrowAwaitingPayment => 'የቴሌብር ክፍያዎ እስኪረጋገጥ በመጠበቅ ላይ…';

  @override
  String get escrowOpenPaymentAgain => 'የቴሌብር ክፍያ ክፈት';

  @override
  String get escrowDeliveryLabel => 'ማድረሻ';

  @override
  String get escrowFarmerLabel => 'ገበሬ';

  @override
  String get escrowBuyerLabel => 'ገዢ';

  @override
  String get escrowCreatedLabel => 'የተፈጠረ';

  @override
  String get escrowExpiresLabel => 'የሚያልቅ';

  @override
  String get escrowTelebirrRefLabel => 'ቴሌብር ማጣቀሻ';

  @override
  String get escrowMayBeOutdated => 'ሁኔታ ያረጀ ሊሆን ይችላል። ለማዘመን ይጎትቱ።';

  @override
  String escrowLastUpdated(String time) {
    return 'ለመጨረሻ ጊዜ የዘመነ $time';
  }

  @override
  String get escrowFilterAll => 'ሁሉም';

  @override
  String get escrowFilterBuyer => 'እንደ ገዢ';

  @override
  String get escrowFilterFarmer => 'እንደ ገበሬ';

  @override
  String escrowPendingSection(int count) {
    return 'በመጠባበቅ ($count)';
  }

  @override
  String escrowFailedSection(int count) {
    return 'ያልተሳኩ ($count)';
  }

  @override
  String get escrowHistorySection => 'ታሪክ';

  @override
  String get escrowNoPayments => 'እስካሁን ክፍያ የለም።';

  @override
  String get escrowNoMatchingPayments => 'ተመሳሳይ ክፍያ አልተገኘም።';

  @override
  String get escrowCancelIntent => 'ሰርዝ';

  @override
  String get escrowCancelIntentDialog => 'ይህ በመጠባበቅ ላይ ያለ ክፍያ ይሰረዝ?';

  @override
  String get escrowIntentCancelled => 'በመጠባበቅ ላይ ያለ ክፍያ ተሰርዟል።';

  @override
  String escrowDisputeTimeRemaining(int hours, int minutes) {
    return 'ቀሪ ጊዜ: $hours ሰዓት $minutes ደቂቃ';
  }

  @override
  String get escrowDisputeWindowExpired => 'የክርክር ጊዜ አልፏል።';

  @override
  String get escrowDisputeReasonLabel => 'ምክንያት';

  @override
  String get escrowDisputeDescriptionLabel => 'ዝርዝር መግለጫ (አማራጭ)';

  @override
  String get escrowDisputeDescriptionHint => 'ችግሩን ይግለጹ...';

  @override
  String get escrowDisputeSubmit => 'ክርክር ያቅርቡ';

  @override
  String get escrowDisputeConfirmDialog => 'ይህ ክፍያውን ለክርክር ያቆማል። ይቀጥሉ?';

  @override
  String get escrowDisputeSuccess => 'ክርክር ተመዝግቧል። መድረኩ በ48 ሰዓት ውስጥ ይገመግማል።';

  @override
  String get escrowDisputeReviewInfo => 'ክርክሮች በመድረኩ በ48 ሰዓት ውስጥ ይገመገማሉ።';

  @override
  String get escrowDisputeRequiresInternet =>
      'ክርክር ለማቅረብ የኢንተርኔት ግንኙነት ያስፈልጋል።';

  @override
  String get escrowReasonDamagedGoods => 'የተበላሸ ዕቃ';

  @override
  String get escrowReasonWrongQuantity => 'የተሳሳተ መጠን';

  @override
  String get escrowReasonWrongCrop => 'የተሳሳተ የሰብል ዓይነት';

  @override
  String get escrowReasonNotDelivered => 'አልደረሰም';

  @override
  String get escrowReasonQualityMismatch => 'ጥራት አይዛመድም';

  @override
  String get escrowReasonOther => 'ሌላ';

  @override
  String get escrowErrorInvalidAmount => 'መጠን ከ100 ብር እስከ 500,000 ብር መሆን አለበት።';

  @override
  String get escrowErrorFaydaRequired =>
      'ከ10,000 ብር በላይ ለሆኑ ክፍያዎች ፋይዳ መታወቂያ ማረጋገጫ ያስፈልጋል።';

  @override
  String get escrowErrorAlreadyExists => 'ለዚህ ማድረሻ ክፍያ ቀድሞ ተከፍሏል።';

  @override
  String get escrowErrorOrderAlreadyFunded => 'ለዚህ ትዕዛዝ ክፍያ ቀድሞ በኢስክሮ ተይዟል።';

  @override
  String get escrowErrorGateway => 'የቴሌብር አገልግሎት ስህተት። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get escrowErrorServiceUnavailable =>
      'ቴሌብር በአሁኑ ጊዜ አይገኝም። እባክዎ ቆይተው ይሞክሩ።';

  @override
  String get escrowErrorGeneric => 'ያልተጠበቀ ስህተት ተፈጥሯል። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get escrowErrorAuthRequired => 'እባክዎ ለመቀጠል ይግቡ።';

  @override
  String get escrowErrorConflict => 'ይህ ጥያቄ ቀድሞ በሂደት ላይ ነው።';

  @override
  String get escrowErrorRateLimit => 'ብዙ ጥያቄዎች ተልከዋል። እባክዎ ቆይተው እንደገና ይሞክሩ።';

  @override
  String get escrowErrorOffline => 'ለዚህ ድርጊት የኢንተርኔት ግንኙነት ያስፈልጋል።';

  @override
  String get escrowErrorInvalidDelivery => 'ልክ ያልሆነ የማድረሻ ማጣቀሻ።';

  @override
  String get escrowErrorUnauthorized => 'ለዚህ ድርጊት ስልጣን የለዎትም።';

  @override
  String get escrowErrorDeliveryNotFound => 'ማድረሻ አልተገኘም።';

  @override
  String get escrowErrorInvalidDeliveryState => 'ማድረሻው ለክፍያ ልክ ባልሆነ ሁኔታ ላይ ነው።';

  @override
  String get escrowErrorInvalidDisputeReason => 'እባክዎ ልክ የሆነ የክርክር ምክንያት ይምረጡ።';

  @override
  String get escrowErrorDisputeWindowExpired =>
      'የክርክር ጊዜ አልፏል (ከማድረሻ በኋላ 48 ሰዓት)።';

  @override
  String get escrowErrorDisputeAlreadyExists => 'ለዚህ ክፍያ ቀድሞ ክርክር ተነስቷል።';

  @override
  String get escrowErrorPayoutInProgress =>
      'ይህ ክፍያ በአስተዳዳሪ እየተከፈለ ስለሆነ ከእንግዲህ ክርክር ማንሳት አይቻልም። ድጋፍ ሰጪን ያግኙ።';

  @override
  String get escrowErrorDeliveryPaymentUnavailable =>
      'ለማድረሻ የመስመር ላይ ክፍያ እዚህ አይገኝም። በምትኩ ይህን ትዕዛዝ ከትዕዛዙ ገጽ ይክፈሉ።';

  @override
  String get escrowErrorDisputeBeforePickup =>
      'ክርክር ማንሳት የሚቻለው እቃው ከተጫነ በኋላ ብቻ ነው። ከዚያ በፊት ትዕዛዙን ይሰርዙ ወይም ድጋፍ ሰጪን ያግኙ።';

  @override
  String get escrowErrorDisputeRefundScheduled =>
      'ለዚህ ክፍያ ገንዘቡ ለገዢው እንዲመለስ አስቀድሞ ተይዟል፣ ስለዚህ ከእንግዲህ ክርክር ማንሳት አይቻልም። ካልተስማሙ ድጋፍ ሰጪን ያግኙ።';

  @override
  String get escrowErrorDisputeGoodsOnTheWay =>
      'እቃው ገና በመንገድ ላይ ነው። አልደረሰም ብለው ማሳወቅ የሚችሉት የማድረሻው የጊዜ ገደብ ካለፈ በኋላ ነው። ለሌላ ችግር ሌላ ምክንያት ይምረጡ።';

  @override
  String escrowErrorDisputeGoodsOnTheWayAfter(String time) {
    return 'እቃው ገና በመንገድ ላይ ነው። አልደረሰም ብለው ማሳወቅ የሚችሉት ከ$time በኋላ ነው። ለሌላ ችግር ሌላ ምክንያት ይምረጡ።';
  }

  @override
  String get escrowErrorInvalidTransition => 'ይህ ድርጊት በአሁኑ የክፍያ ሁኔታ አይፈቀድም።';

  @override
  String escrowEtbAmount(String amount) {
    return '$amount ብር';
  }

  @override
  String get profileSectionAccount => 'አካውንት';

  @override
  String get profileSectionMoney => 'ገንዘብ';

  @override
  String get profileSectionApp => 'መተግበሪያ';

  @override
  String get profileSettingsLanguageTime => 'ቋንቋ እና ሰዓት';

  @override
  String get profileSettingsData => 'ዳታ';

  @override
  String get profileRestartApp => 'እባክዎ ፕሮግራሙን እንደገና ያስነሱ';

  @override
  String get profileLoadError => 'የተጠቃሚ መረጃ ሊጫን አልቻለም';

  @override
  String get escrowTimeline => 'ጊዜ ሰሌዳ';

  @override
  String get escrowDisputeDetailsTitle => 'የቅሬታ ዝርዝር';

  @override
  String get recording => 'በመቅዳት ላይ...';

  @override
  String get stopRecording => 'ቅዳት አቁም';

  @override
  String get playAudio => 'አጫውት';

  @override
  String get pauseAudio => 'አቁም';

  @override
  String get deleteRecording => 'ቅዳት ሰርዝ';

  @override
  String get deleteRecordingConfirm => 'ይህን የድምጽ ማስታወሻ ይሰርዙ?';

  @override
  String get microphonePermissionRequired => 'ድምጽ ለመቅዳት የማይክሮፎን ፈቃድ ያስፈልጋል';

  @override
  String get audioRecorded => 'የድምጽ ማስታወሻ ተቀድቷል';

  @override
  String get audioTooLong => 'ከፍተኛ የቅዳት ጊዜ 30 ሰከንድ ነው';

  @override
  String get audioRecordingLimit => 'ከፍተኛ 30 ሰከንድ';

  @override
  String get reRecord => 'እንደገና ቅዳ';

  @override
  String get audioRecordingFailed => 'ቅዳት አልተሳካም። እባክዎ እንደገና ይሞክሩ።';

  @override
  String secondsAbbreviation(int count) {
    return '$countሰ';
  }

  @override
  String get dataUsageDownloaded => 'የተቀበሉ';

  @override
  String get dataUsageUploaded => 'የተላኩ';

  @override
  String get dataUsageTotal => 'ጠቅላላ';

  @override
  String get dataUsageReset => 'ዳግም አስጀምር';

  @override
  String get dataUsageResetConfirm => 'የውሂብ አጠቃቀም ስታቲስቲክስ ይደመሰስ?';

  @override
  String get dataUsageTrackingSince => 'ከ ጀምሮ';

  @override
  String get dataUsageScopeNote =>
      'በዚህ መሣሪያ ላይ ይህ መለያ ወደ WeredaConnect የላካቸውን ጥያቄዎች ብቻ ይቆጥራል። የስልክዎ ጠቅላላ የውሂብ አጠቃቀም (የመተግበሪያ ዝማኔዎች፣ ምስሎች፣ ሌሎች መተግበሪያዎች) ከዚህ ሊበልጥ ይችላል። የመግቢያ ትራፊክ አይካተትም።';

  @override
  String get conflictTitle => 'ዳታ ተዘምኗል';

  @override
  String get conflictExplanation =>
      'ይህ መረጃ በሌላ ስልክ ወይም በወረዳ ኮነክት ላይ ተቀይሯል። በዚህ ስልክ ላይ ያለውም አብሮ ተስተካክሏል።';

  @override
  String get conflictAccept => 'እሺ፣ ገባኝ';

  @override
  String get conflictDismiss => 'ዝጋ';

  @override
  String get conflictEntityCropListing => 'የሰብል ዝርዝር';

  @override
  String get conflictEntityDelivery => 'ማድረስ';

  @override
  String get conflictEntityTrip => 'ጉዞ';

  @override
  String get conflictEntityOrder => 'ትዕዛዝ';

  @override
  String get conflictEntityRating => 'ደረጃ';

  @override
  String get conflictEntityPayment => 'ክፍያ';

  @override
  String get conflictServerValues => 'የአሁኑ እሴቶች';

  @override
  String get conflictNoDetails => 'ምንም ዝርዝሮች የሉም';

  @override
  String conflictBannerSingle(String entityType) {
    return 'የእርስዎ $entityType በሌላ መሳሪያ ተዘምኗል';
  }

  @override
  String conflictBannerMultiple(int count) {
    return '$count መዝገቦች ተዘምነዋል';
  }

  @override
  String get conflictBannerAction => 'ለውጦችን ይመልከቱ';

  @override
  String get conflictScreenTitle => 'ዝማኔዎች';

  @override
  String get conflictYourVersion => 'የእርስዎ ስሪት';

  @override
  String get conflictCurrentVersion => 'የአሁኑ ስሪት';

  @override
  String get conflictServerApplied => 'የአሁኑ ስሪት ተፈጽሟል';

  @override
  String get conflictGotIt => 'ገባኝ';

  @override
  String get conflictEmptyTitle => 'ሁሉም ወቅታዊ ነው';

  @override
  String get conflictEmptySubtitle => 'ምንም ዝማኔዎች የሉም';

  @override
  String conflictEntityDeleted(String entityType) {
    return 'ይህ $entityType ተሰርዟል';
  }

  @override
  String get conflictShowAllChanges => 'ሁሉንም ለውጦች አሳይ';

  @override
  String get fraudDuplicateListing =>
      'ተመሳሳይ ዝርዝር አስቀድሞ አለ። እባክዎ ያለውን ዝርዝር ያዘምኑ።';

  @override
  String fraudVelocityExceeded(int minutes) {
    return 'በጣም ብዙ ዝርዝሮች ፈጥረዋል። እባክዎ ከ$minutes ደቂቃ በኋላ ደግመው ይሞክሩ።';
  }

  @override
  String get fraudAccountHeld =>
      'መለያዎ በግምገማ ላይ ስለሆነ ይህ ድርጊት ለጊዜው ቆሟል። ድጋፍ ሰጪን ያግኙ።';

  @override
  String get profileSaved => 'መገለጫ ተዘምኗል';

  @override
  String get noNotificationsYet => 'እስካሁን ማሳወቂያዎች የሉም';

  @override
  String get noNotificationsDescription => 'ማስጠንቀቂያዎችዎ እዚህ ይታያሉ';

  @override
  String get createDelivery => 'ማድረስ ፍጠር';

  @override
  String get selectPaymentMethod => 'የክፍያ ዘዴ ይምረጡ';

  @override
  String get paymentMethodCbe => 'የኢትዮጵያ ንግድ ባንክ (CBE)';

  @override
  String get paymentMethodTelebirr => 'ቴሌብር';

  @override
  String get mockPaymentNotice =>
      'የማሳያ ሁነታ፡ ክፍያዎች የተመሰሉ ናቸው። ትክክለኛ ዝውውር አይደረግም።';

  @override
  String get telebirrPayInstructions =>
      'ለዚህ ትእዛዝ የቴሌብር ክፍያ ለማስመሰል ክፍያ አስገባን ይንኩ።';

  @override
  String get transactionIdOptional => 'የCBE የግብይት መለያ (አማራጭ)';

  @override
  String get copy => 'ቅዳ';

  @override
  String get call => 'ደውል';

  @override
  String get close => 'ዝጋ';

  @override
  String get farmerPhone => 'የገበሬ ስልክ';

  @override
  String get phoneNotAvailable => 'ስልክ ቁጥር አይገኝም';

  @override
  String get rateFarmer => 'ገበሬውን ደረጃ ይስጡ';

  @override
  String get rateTrucker => 'አሽከርካሪውን ደረጃ ይስጡ';

  @override
  String get submitRating => 'ደረጃ አስገባ';

  @override
  String get ratingCommentHint => 'አስተያየት ያክሉ (አማራጭ)';

  @override
  String get ratingThankYou => 'ስለ ደረጃዎ እናመሰግናለን!';

  @override
  String get alreadyRated => 'ደረጃ ተሰጥቷል';

  @override
  String get noRatingsYet => 'እስካሁን ደረጃ የለም';

  @override
  String get farmerRating => 'የገበሬ ደረጃ';

  @override
  String ratingsCount(int count) {
    return '$count ደረጃዎች';
  }

  @override
  String get contactFarmer => 'ገበሬውን አግኝ';

  @override
  String get detailQuantity => 'መጠን';

  @override
  String get detailPrice => 'ዋጋ';

  @override
  String get detailCreated => 'የተፈጠረ';

  @override
  String get filterMin => 'ዝቅተኛ';

  @override
  String get filterMax => 'ከፍተኛ';

  @override
  String get chooseTripHint => 'ጉዞ ይምረጡ';

  @override
  String get noOpenTrips => 'ክፍት ጉዞ የለም። መጀመሪያ ጉዞ ይፍጠሩ።';

  @override
  String get deliveryCreatedSuccess => 'ማድረስ በተሳካ ሁኔታ ተፈጥሯል';

  @override
  String get farmerContactInfo => 'የገበሬ መረጃ';

  @override
  String get copiedToClipboard => 'ተቀድቷል';

  @override
  String ratingStarsOf(int count, int max) {
    return 'ከ$max ኮከብ $count';
  }

  @override
  String get forgotPasswordContactSupport =>
      'የይለፍ ቃልዎን ለማስቀየር እባክዎ በ +251-111-234567 ድጋፍን ያግኙ።';

  @override
  String resendOtpIn(int seconds) {
    return 'በ$seconds ሰከንድ ውስጥ እንደገና ላክ';
  }

  @override
  String get otpResent => 'ኦቲፒ በተሳካ ሁኔታ ተልኳል';

  @override
  String get ok => 'እሺ';

  @override
  String get tutorialComingSoon =>
      'የመማሪያ ካሩሴል በቅርቡ ይመጣል። መለያ በመፍጠር መተግበሪያውን ማሰስ ይችላሉ!';

  @override
  String get escrowDescInitiated => 'የቴሌብር ማረጋገጫ በመጠበቅ ላይ';

  @override
  String get escrowDescEscrowed => 'ገንዘቡ እስከ ማድረስ ድረስ በጥበቃ ላይ ነው';

  @override
  String get escrowDescReleased => 'ገንዘቡ ለገበሬው ተልኳል';

  @override
  String get escrowDescCompleted => 'ግብይቱ ተጠናቋል';

  @override
  String get escrowDescCancelled => 'ክፍያው ተሰርዟል';

  @override
  String get escrowDescDisputed => 'በመድረኩ ግምገማ ላይ';

  @override
  String get escrowDescRefunded => 'ገንዘቡ ለገዢው ተመልሷል';

  @override
  String get escrowDescHeld => 'መድረኩ እስኪገመግመው ድረስ ክፍያው ቆሟል። ገንዘቡ በጥበቃ ላይ ነው።';

  @override
  String get escrowDescUnknown => 'የዚህን ክፍያ የቅርብ ጊዜ ሁኔታ ለማየት መተግበሪያውን ያዘምኑ።';

  @override
  String escrowPayoutExpectedOn(String date) {
    return 'ገንዘብዎ በ$date ይደርስዎታል ተብሎ ይጠበቃል';
  }

  @override
  String get escrowStatusRefundPending => 'ተመላሽ በመጠበቅ ላይ';

  @override
  String get escrowDescRefundPending => 'ትዕዛዙ ተሰርዟል። ገንዘቡ ለገዢው እየተመለሰ ነው';

  @override
  String escrowOrderShort(String id) {
    return 'ትዕዛዝ #$id';
  }

  @override
  String get conflictFieldCropType => 'የሰብል ዓይነት';

  @override
  String get conflictFieldQuantity => 'መጠን';

  @override
  String get conflictFieldPricePerKg => 'ዋጋ/ኪግ';

  @override
  String get conflictFieldStatus => 'ሁኔታ';

  @override
  String get conflictFieldRoute => 'መንገድ';

  @override
  String get conflictFieldCapacity => 'አቅም';

  @override
  String get conflictFieldTrip => 'ጉዞ';

  @override
  String get escrowPayButton => 'ክፈል';

  @override
  String escrowDisputeReasonPrefix(String reason) {
    return 'ምክንያት: $reason';
  }

  @override
  String escrowDeliveryNumber(String id) {
    return 'ማድረስ #$id';
  }

  @override
  String escrowPaymentTo(String name) {
    return 'ለ: $name';
  }

  @override
  String escrowPaymentAmount(String amount) {
    return 'ክፍያ፦ $amount ብር';
  }

  @override
  String escrowDeliveryShort(String id) {
    return 'ማድ. #$id';
  }

  @override
  String get escrowQueuedStatus => 'ተራ ላይ';

  @override
  String get escrowIntentFailedStatus => 'አልተሳካም';

  @override
  String get genericError => 'ችግር ተፈጥሯል። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get authErrorRegistrationFailed => 'ምዝገባ ያልተሳካ። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get authErrorOtpFailed => 'የኦቲፒ ማረጋገጫ ያልተሳካ። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get authErrorResendOtpFailed =>
      'ኦቲፒ እንደገና መላክ ያልተሳካ። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get authErrorLoginFailed => 'መግባት ያልተሳካ። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get authErrorOfflineLoginFailed =>
      'ከመስመር ውጭ መግባት ያልተሳካ። እባክዎ መጀመሪያ በመስመር ይግቡ።';

  @override
  String get authErrorSecureStorage =>
      'ደህንነታዊ ማከማቻ ላይ ስህተት። እባክዎ መተግበሪያውን እንደገና ያስጀምሩ።';

  @override
  String get authErrorDatabase => 'የዳታቤዝ ስህተት። እባክዎ መተግበሪያውን እንደገና ያስጀምሩ።';

  @override
  String get authErrorUserNotConfirmed => 'እባክዎ መጀመሪያ ስልክ ቁጥርዎን ያረጋግጡ።';

  @override
  String get authErrorTokenExpired => 'ክፍለ ጊዜ አልፏል። እባክዎ እንደገና ይግቡ።';

  @override
  String get deliveryErrorInvalidId => 'ልክ ያልሆነ የማድረስ መታወቂያ';

  @override
  String get deliveryErrorStatusInvalid => 'ለዚህ ድርጊት ልክ ያልሆነ የማድረስ ሁኔታ';

  @override
  String get deliveryErrorUnauthorized => 'ለዚህ ድርጊት ስልጣን የሎትም';

  @override
  String get deliveryErrorDisputeExpired => 'የክርክር ጊዜ አልፏል';

  @override
  String get deliveryErrorDisputeReasonRequired => 'እባክዎ ምክንያት ያቅርቡ';

  @override
  String get deliveryErrorGpsInvalid => 'ልክ ያልሆነ GPS ቅንጅት';

  @override
  String get deliveryErrorGeneric => 'የማድረስ ስራ ያልተሳካ';

  @override
  String get deliveryErrorNotFound => 'ማድረስ አልተገኘም';

  @override
  String get deliveryErrorQrPending =>
      'የገበሬው QR ኮድ ገና አልደረሰንም። ገበሬው በኢንተርኔት ላይ ሆኖ QR ኮዱን እንዲከፍት ይጠይቁ፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get deliveryErrorCancelNotAllowed =>
      'ሰብሉ ስለተነሳ ይህ ማድረስ ከእንግዲህ ሊሰረዝ አይችልም። ችግር ካለ ድጋፍ ሰጪን ያግኙ።';

  @override
  String get deliveryErrorDisputeRefused =>
      'ይህ ክርክር አሁን ሊከፈት አይችልም። ድጋፍ ሰጪን ያግኙ።';

  @override
  String get deliveryQrTooLarge => 'QR ኮድ በጣም ትልቅ ነው';

  @override
  String get deliveryQrIncomplete => 'ያልተሟላ QR ዳታ';

  @override
  String get deliveryQrInvalidData => 'ልክ ያልሆነ QR ዳታ';

  @override
  String get deliveryQrWrongDelivery => 'QR ኮድ ለዚህ ማድረስ አይገጥምም';

  @override
  String get deliveryQrInvalidFormat => 'ልክ ያልሆነ QR ኮድ ቅርጸት';

  @override
  String get deliveryQrProcessFailed => 'QR ኮድ ማስተናገድ አልተቻለም';

  @override
  String get escrowPaymentNotFound => 'ክፍያ አልተገኘም';

  @override
  String get escrowPaymentNotFoundForDelivery => 'ለዚህ ማድረስ ክፍያ አልተገኘም';

  @override
  String get pleaseWait => 'እባክዎ ይጠብቁ...';

  @override
  String get greeting => 'ሰላም';

  @override
  String get homeSubtitle => 'ዛሬ ምን ማድረግ ይፈልጋሉ?';

  @override
  String get bannerHeadline => 'ደላላ አያስፈልግም';

  @override
  String get bannerSubtitle => 'ለገበሬዎች ፍትሃዊ ዋጋ በቀጥታ';

  @override
  String get quickActions => 'ፈጣን ተግባራት';

  @override
  String get overview => 'አጠቃላይ';

  @override
  String get atAGlance => 'በጨረፍታ';

  @override
  String get recentActivity => 'የቅርብ ጊዜ';

  @override
  String get noRecentActivity => 'የቅርብ ጊዜ እንቅስቃሴ የለም';

  @override
  String get sell => 'ሸጥ';

  @override
  String get buy => 'ግዛ';

  @override
  String get truckers => 'አጓጓዦች';

  @override
  String get escrow => 'ኢስክሮ';

  @override
  String get availableLoads => 'ጭነቶች';

  @override
  String get activeFarmers => 'ንቁ ገበሬዎች';

  @override
  String get inTransit => 'በመጓጓዝ ላይ';

  @override
  String get matchedLoads => 'ተዛምደው';

  @override
  String get farmersBrowsed => 'ያሉ ሰብሎች';

  @override
  String get marketplace => 'የገበያ ቦታ';

  @override
  String get browseVerifiedFarmers => 'የተረጋገጡ ገበሬዎችን ያስሱ';

  @override
  String get manageYourListings => 'ዝርዝሮችዎን ያስተዳድሩ';

  @override
  String get searchListings => 'ሰብሎችን፣ ገበሬዎችን ይፈልጉ...';

  @override
  String get noListingsMatchFilters => 'ከፍለጋዎ ጋር የሚዛመድ ዝርዝር የለም';

  @override
  String get noListingsMatchFiltersHint =>
      'ሌላ ሰብል፣ ገበሬ ወይም ቦታ ይሞክሩ፣ ወይም ማጣሪያዎቹን ያጽዱ';

  @override
  String get clearFilters => 'ማጣሪያዎችን አጽዳ';

  @override
  String get trackTradesEscrow => 'ንግዶች እና ኢስክሮ ይከታተሉ';

  @override
  String get active => 'ንቁ';

  @override
  String get done => 'ተጠናቅቋል';

  @override
  String get all => 'ሁሉም';

  @override
  String get noOrders => 'ገና ማዘዣዎች የሉም';

  @override
  String get ordersWillAppear => 'ንግዶችዎ እዚህ ይታያሉ';

  @override
  String get trades => 'ንግዶች';

  @override
  String get rating => 'ደረጃ';

  @override
  String get inEscrowEtb => 'በኢስክሮ ውስጥ (ብር)';

  @override
  String get wallet => 'ዋሌት';

  @override
  String get escrowHistory => 'የኢስክሮ ታሪክ';

  @override
  String get ratings => 'ደረጃዎች';

  @override
  String get documents => 'ሰነዶች';

  @override
  String get idAndCerts => 'መታወቂያ፣ ምስክር ወረቀቶች';

  @override
  String get languageAndAlerts => 'ቋንቋ፣ ማሳወቂያዎች';

  @override
  String get help => 'እርዳታ';

  @override
  String get faqAndSupport => 'ጥያቄዎች፣ ድጋፍ';

  @override
  String get continueButton => 'ቀጥል';

  @override
  String get selectRoleDescription => 'WeredaConnect ን እንዴት እንደሚጠቀሙ ይምረጡ';

  @override
  String get farmerDescription => 'ሰብሎችን ለሽያጭ ይዘርዝሩ እና አጓጓዦችን ያግኙ';

  @override
  String get truckerDescription => 'ትራንስፖርት ያቅርቡ እና ዕቃዎችን ያድርሱ';

  @override
  String get buyerDescription => 'ከገበሬዎች ሰብሎችን ያስሱ እና ይግዙ';

  @override
  String get faydaIdVerification => 'ፋይዳ መታወቂያ ማረጋገጫ';

  @override
  String get faydaIdInstructions => 'የፋይዳ መታወቂያ ካርድዎን ይቃኙ ወይም ቁጥሩን ያስገቡ';

  @override
  String get scanFront => 'ፊት ቃኝ';

  @override
  String get scanBack => 'ጀርባ ቃኝ';

  @override
  String get enterManually => 'መታወቂያ ቁጥር ያስገቡ';

  @override
  String get faydaIdNumber => 'ፋይዳ መታወቂያ ቁጥር';

  @override
  String get drivingLicense => 'የመንጃ ፈቃድ';

  @override
  String get drivingLicenseInstructions => 'ማንነትዎን ለማረጋገጥ የመንጃ ፈቃድዎን ይቃኙ';

  @override
  String get drivingLicenseRequired => 'እንደ አሽከርካሪ ለመመዝገብ የመንጃ ፈቃድ ፎቶ ያስፈልጋል።';

  @override
  String get buyerType => 'የገዥ ዓይነት';

  @override
  String get buyerTypeDescription => 'እንደ ግለሰብ ወይም ኩባንያ ይገዛሉ?';

  @override
  String get privateBuyer => 'የግል ገዥ';

  @override
  String get companyBuyer => 'ኩባንያ';

  @override
  String get companyName => 'የኩባንያ ስም';

  @override
  String get companyNameRequired => 'ለመቀጠል የኩባንያዎን ስም ያስገቡ።';

  @override
  String get personalInfo => 'የግል መረጃ';

  @override
  String get personalInfoDescription => 'መለያ ለመፍጠር ዝርዝሮችዎን ያስገቡ';

  @override
  String get verified => 'የተረጋገጠ';

  @override
  String get scanLicense => 'ፈቃድ ቃኝ';

  @override
  String get statusFunded => 'ገንዘብ ተላልፏል';

  @override
  String get statusPlaced => 'ታዝዟል';

  @override
  String get statusAssigned => 'ተመድቧል';

  @override
  String get statusTransit => 'በመንገድ ላይ';

  @override
  String get statusDisputed => 'በክርክር ላይ';

  @override
  String deliveryTitle(int id) {
    return 'ማድረሻ #$id';
  }

  @override
  String paymentTitle(int id) {
    return 'ክፍያ #$id';
  }

  @override
  String listingCreatedActivity(String cropType) {
    return '$cropType ዝርዝር ተፈጥሯል';
  }

  @override
  String deliveryStatusActivity(String status) {
    return 'ማድረሻ $status';
  }

  @override
  String minutesAgo(int count) {
    return 'ከ$count ደቂቃ በፊት';
  }

  @override
  String hoursAgo(int count) {
    return 'ከ$count ሰዓት በፊት';
  }

  @override
  String daysAgo(int count) {
    return 'ከ$count ቀን በፊት';
  }

  @override
  String get fieldRequired => 'ይህ መስክ ያስፈልጋል';

  @override
  String get back => 'ተመለስ';

  @override
  String get clearAll => 'ሁሉንም አጽዳ';

  @override
  String get myDeliveries => 'ማድረሻዎቼ';

  @override
  String get myPayments => 'ክፍያዎቼ';

  @override
  String get trackDeliveries => 'የሰብል ማጓጓዣዎን ይከታተሉ';

  @override
  String get trackPayments => 'ገቢዎን እና ኢስክሮ ይከታተሉ';

  @override
  String get trackBuyerPayments => 'ክፍያዎን እና ኢስክሮ ይከታተሉ';

  @override
  String get listsPaymentsNote =>
      'እያንዳንዱ ረድፍ አንድ ኢስክሮ ነው። የጊዜ መስመሩን ለማየት ይንኩት።';

  @override
  String get noDeliveries => 'ገና ማድረሻ የለም';

  @override
  String get noPayments => 'ገና ክፍያ የለም';

  @override
  String get postTrip => 'ጉዞ ያስገቡ';

  @override
  String get browseMarket => 'ያስሱ';

  @override
  String get yourCropListings => 'የእርስዎ ሰብል ዝርዝሮች';

  @override
  String get payments => 'ክፍያዎች';

  @override
  String get trackDelivery => 'ማድረሻ ተከታተል';

  @override
  String get checkBalance => 'ቀሪ ሂሳብ';

  @override
  String get manageOrders => 'ገቢ ትዕዛዞችን ያስተዳድሩ';

  @override
  String get trackYourOrders => 'ትዕዛዞችዎን ይከታተሉ';

  @override
  String get orderPending => 'በመጠባበቅ';

  @override
  String get orderAccepted => 'ተቀብለዋል';

  @override
  String get orderRejected => 'ውድቅ ተደርጓል';

  @override
  String get acceptOrder => 'ተቀበል';

  @override
  String get rejectOrder => 'ውድቅ አድርግ';

  @override
  String get splashHeadline => 'አምርተው። አጓጉዘው።\nገዝተው። ተጠናቀቀ።';

  @override
  String get splashSubtitle =>
      'ለገበሬዎች፣ ለመኪና ሹፌሮች እና ለገዢዎች አንድ መድረክ፣ በተረጋገጠ ኢስክሮ።';

  @override
  String get orderFunded => 'ገንዘብ ተከፍሏል';

  @override
  String get orderCancelled => 'ተሰርዟል';

  @override
  String get orderCompleted => 'ተጠናቅቋል';

  @override
  String get faydaVerifyTitle => 'የፋይዳ ማንነት ማረጋገጫ';

  @override
  String get faydaVerifyDescription =>
      'የፋይዳ ዲጂታል መታወቂያዎን ተጠቅመው ማንነትዎን ያረጋግጡ። ወደ ፋይዳ ፖርታል ይዛወራሉ።';

  @override
  String get verifyWithFayda => 'በፋይዳ ያረጋግጡ';

  @override
  String get faydaVerifying => 'በፋይዳ በማረጋገጥ ላይ...';

  @override
  String get faydaVerifiedSuccess => 'ማንነት ተረጋግጧል';

  @override
  String get faydaVerificationFailed => 'የፋይዳ ማረጋገጫ አልተሳካም። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get faydaRequired =>
      'መለያ ለመፍጠር የተረጋገጠ የፋይዳ መታወቂያ ያስፈልጋል። አንድ ደቂቃ ብቻ ይወስዳል።';

  @override
  String get faydaUnavailable => 'የፋይዳ አገልግሎት በአሁኑ ጊዜ አይገኝም። እባክዎ ቆይተው ይሞክሩ።';

  @override
  String get faydaAlreadyLinked => 'ይህ የፋይዳ መታወቂያ ከሌላ መለያ ጋር ተገናኝቷል።';

  @override
  String get placeOrder => 'ትዕዛዝ ያስገቡ';

  @override
  String get viewDetails => 'ዝርዝር ይመልከቱ';

  @override
  String get cropCost => 'የሰብል ዋጋ';

  @override
  String get transportCost => 'የማጓጓዣ ወጪ';

  @override
  String get orderTotal => 'ጠቅላላ';

  @override
  String get payNow => 'አሁን ይክፈሉ';

  @override
  String get payLater => 'ቆይቶ ይክፈሉ';

  @override
  String get cbePaymentInstructions =>
      'ወደ ታች ወደሚታየው የኢትዮጵያ ንግድ ባንክ ሂሳብ ያስተላልፉ። ክፍያዎን ለማዛመድ የማጣቀሻ ቁጥሩን ይጠቀሙ።';

  @override
  String get enterTransactionId => 'የCBE የግብይት መታወቂያ ያስገቡ';

  @override
  String get submitPayment => 'ክፍያ ያስገቡ';

  @override
  String get statusCreated => 'ተፈጥሯል';

  @override
  String get statusPendingPayment => 'ክፍያ በመጠባበቅ';

  @override
  String get statusPaymentSubmitted => 'ክፍያ ገብቷል';

  @override
  String get statusPickupConfirmed => 'ማንሳት ተረጋግጧል';

  @override
  String get statusInTransit => 'በመጓጓዣ ላይ';

  @override
  String get statusDelivered => 'ተረክቧል';

  @override
  String get statusDisbursing => 'በማከፋፈል ላይ';

  @override
  String get statusSettled => 'ተጠናቅቋል';

  @override
  String get statusPaymentFailed => 'ክፍያ አልተሳካም';

  @override
  String get statusDisputeResolved => 'ክርክር ተፈቷል';

  @override
  String get statusCreatedInfo =>
      'ገዢው ይህን ትዕዛዝ አስገብቷል። እስካሁን ምንም ገንዘብ አልተከፈለም።';

  @override
  String get statusPendingPaymentInfo =>
      'ገዢው ክፍያ እንዲጀምር በመጠበቅ ላይ። ያልተከፈሉ ትዕዛዞች ከ24 ሰዓት በኋላ በራስ-ሰር ይሰረዛሉ።';

  @override
  String get statusPaymentSubmittedInfo =>
      'ገዢው ክፍያውን ልኳል፤ በማረጋገጥ ላይ ነው። ገንዘቡ ገና በኢስክሮ አልተረጋገጠም።';

  @override
  String get statusFundedInfo =>
      'ክፍያው ተረጋግጦ በኢስክሮ በደህና ተይዟል። የታዘዘው መጠን ከገበሬው ዝርዝር ተይዟል።';

  @override
  String get orderAcceptedInfo => 'ገበሬው ትዕዛዙን ተቀብሎ ሰብሉን ለርክክብ ያዘጋጃል።';

  @override
  String get statusPickupConfirmedInfo => 'ከገበሬው መረከብ በQR ኮድ ስካን ተረጋግጧል።';

  @override
  String get statusInTransitInfo => 'ሰብሉ ወደ ገዢው በመጓዝ ላይ ነው።';

  @override
  String get statusDeliveredInfo =>
      'ርክክብ በገዢው ተረጋግጧል። አደራው (ኢስክሮ) ክፍያውን ለገበሬው ይለቃል።';

  @override
  String get statusDisbursingInfo =>
      'ገንዘቡ ከኢስክሮ በመውጣት ላይ ነው፤ ለገበሬው እና ካለ ለጭነት መኪና ሹፌሩ እየተከፈለ ነው።';

  @override
  String get statusSettledInfo =>
      'ሁሉም ተከፍሏል፤ ገበሬው እና ካለ የጭነት መኪና ሹፌሩ። ትዕዛዙ ተጠናቅቋል።';

  @override
  String get orderCancelledInfo => 'ትዕዛዙ ተሰርዟል። በኢስክሮ የተያዘ ገንዘብ ካለ ለገዢው ይመለሳል።';

  @override
  String get orderRejectedInfo =>
      'ገበሬው ይህን ትዕዛዝ አልተቀበለም። በኢስክሮ የተያዘ ገንዘብ ለገዢው ይመለሳል።';

  @override
  String get statusPaymentFailedInfo =>
      'ክፍያውን ማረጋገጥ አልተቻለም። ገዢው እንደገና መክፈል ይችላል።';

  @override
  String get statusDisputedInfo =>
      'ክርክር ቀርቧል። ክርክሩ እስኪፈታ ድረስ ገንዘቡ በኢስክሮ ተይዞ ይቆያል።';

  @override
  String get statusDisputeResolvedInfo => 'ክርክሩ ተፈቷል፤ ገንዘቡ ላሸነፈው ወገን ተላልፏል።';

  @override
  String get cancelOrder => 'ትዕዛዝ ሰርዝ';

  @override
  String get cancelReason => 'የሰረዙበት ምክንያት';

  @override
  String get orderDetails => 'የትዕዛዝ ዝርዝር';

  @override
  String get priceBreakdown => 'የዋጋ ዝርዝር';

  @override
  String get cbeAccountNumber => 'የCBE ሂሳብ ቁጥር';

  @override
  String get cbeAccountValue => '1000XXXXXXXXXX';

  @override
  String get transferReference => 'ማጣቀሻ';

  @override
  String get paymentAmount => 'መጠን';

  @override
  String get quantity => 'ብዛት (ኪግ)';

  @override
  String get listingSummary => 'የዝርዝር ማጠቃለያ';

  @override
  String get orderPlacedSuccess => 'ትዕዛዝ በተሳካ ሁኔታ ገብቷል!';

  @override
  String get paymentSubmittedSuccess => 'ክፍያ በተሳካ ሁኔታ ገብቷል!';

  @override
  String get orderCancelledSuccess => 'ትዕዛዝ ተሰርዟል።';

  @override
  String get bankName => 'የኢትዮጵያ ንግድ ባንክ';

  @override
  String get paymentInstructions => 'የክፍያ መመሪያዎች';

  @override
  String get transactionIdRequired => 'የግብይት መታወቂያ ያስፈልጋል';

  @override
  String get orderTimeline => 'የትዕዛዝ ሂደት';

  @override
  String get orderTimelineStepDone => 'ተጠናቋል';

  @override
  String get orderTimelineStepNow => 'አሁን';

  @override
  String get orderTimelineStepLater => 'ገና';

  @override
  String etbCurrency(String amount) {
    return '$amount ብር';
  }

  @override
  String quantityKg(String amount) {
    return '$amount ኪግ';
  }

  @override
  String get pendingOrders => 'በመጠባበቅ ላይ ያሉ ትዕዛዞች';

  @override
  String get activeOrders => 'ንቁ ትዕዛዞች';

  @override
  String get listingNotFound => 'ዝርዝር አልተገኘም';

  @override
  String get unauthorizedAccess => 'ይህን ትዕዛዝ ለማየት ፍቃድ የሎትም።';

  @override
  String get whatDoYouNeed => 'ምን ይፈልጋሉ?';

  @override
  String get whatDoYouNeedSubtitle => 'የሚፈልጉትን ይንገሩን ተመሳሳይ እናገኝልዎታለን';

  @override
  String get findMatches => 'ተመሳሳይ ፈልግ';

  @override
  String get quantityNeeded => 'የሚፈለግ መጠን (ኩንታል)';

  @override
  String get maxPrice => 'ከፍተኛ ዋጋ (ብር/ኪግ)';

  @override
  String get deliverTo => 'ማድረሻ';

  @override
  String matchesFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ተመሳሳይ ተገኝቷል',
      one: '1 ተመሳሳይ ተገኝቷል',
      zero: 'ተመሳሳይ አልተገኘም',
    );
    return '$_temp0';
  }

  @override
  String restMatchesFor(String crop) {
    return 'ለ$crop ተመሳሳዮች';
  }

  @override
  String get noMatchesYet => 'ገና ምንም ተመሳሳይ የለም';

  @override
  String newMatchesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count አዲስ',
      one: '1 አዲስ',
    );
    return '$_temp0';
  }

  @override
  String get suggestedTransport => 'የተጠቆመ ትራንስፖርት';

  @override
  String get selectThisTrip => 'ይህን ጉዞ ይምረጡ';

  @override
  String get estimatedTotal => 'የተገመተ ጠቅላላ';

  @override
  String tripsAvailable(int count) {
    return '$count ጉዞዎች አሉ';
  }

  @override
  String get noTripsYet => 'ገና ጉዞ የለም';

  @override
  String get placeOrderWithTransport => 'ትዕዛዝ + ትራንስፖርት';

  @override
  String get placeOrderNoTransport => 'ትዕዛዝ (ያለ ትራንስፖርት)';

  @override
  String get activeBuyingIntents => 'ንቁ የግዢ ፍላጎቶች';

  @override
  String get newBuyingIntent => 'አዲስ የግዢ ፍላጎት';

  @override
  String get cropCostLabel => 'የሰብል ዋጋ';

  @override
  String get transportCostLabel => 'የትራንስፖርት ዋጋ';

  @override
  String syncedAgo(String time) {
    return 'ከ$time በፊት ታድሷል';
  }

  @override
  String get browseAllListings => 'ሁሉንም ዝርዝሮች ይመልከቱ';

  @override
  String get browseAllTrips => 'ሁሉንም ጉዞዎች ይመልከቱ';

  @override
  String get intentSaved => 'ተቀምጧል! አዲስ ተመሳሳይ ሲኖር እናሳውቅዎታለን';

  @override
  String get intentSaveHint => 'ይህን ጥያቄ ማስቀመጥ አዲስ ተዛማጆች ሲመጡ እንድናሳውቅዎ ያስችላል';

  @override
  String get selectCropTypeError => 'የሰብል አይነት ይምረጡ';

  @override
  String get enterQuantityError => 'የሚፈልጉትን መጠን ያስገቡ';

  @override
  String get enterValidPriceError => 'ትክክለኛ ዋጋ ያስገቡ ወይም ባዶ ይተዉት';

  @override
  String get enterDeliveryWoredaError => 'የመላኪያ ወረዳ ያስገቡ';

  @override
  String get maxPriceOptionalHint => 'አማራጭ — ሁሉንም ዋጋዎች ለማየት ባዶ ይተዉት';

  @override
  String get anyPrice => 'ማንኛውም ዋጋ';

  @override
  String get similarCrop => 'ተመሳሳይ ሰብል';

  @override
  String get withinBudget => 'በበጀት ውስጥ';

  @override
  String get slightlyOverBudget => 'ከበጀት ትንሽ በላይ';

  @override
  String get coversFullQuantity => 'ሙሉ መጠን ይሸፍናል';

  @override
  String get partialQuantity => 'ከፊል መጠን';

  @override
  String get nearYou => 'በአቅራቢያዎ';

  @override
  String get deleteRequest => 'ጥያቄ ሰርዝ';

  @override
  String get deleteRequestConfirm =>
      'ይህ የግዢ ጥያቄ ይሰረዝ? ለእሱ የተዛማጅ ማሳወቂያዎችን አያገኙም።';

  @override
  String get requestDeleted => 'ጥያቄው ተሰርዟል';

  @override
  String get markFulfilled => 'እንደተሟላ ምልክት አድርግ';

  @override
  String get requestFulfilled => 'ጥያቄው እንደተሟላ ምልክት ተደርጓል';

  @override
  String quintalEquivalent(String count) {
    return '= $count ኩንታል';
  }

  @override
  String quintalsInParens(String count) {
    return '($count ኩንታል)';
  }

  @override
  String get oneQuintalInParens => '(1 ኩንታል)';

  @override
  String orderQuantityExceedsStock(String available) {
    return 'የሚገኘው $available ኪ.ግ ብቻ ነው። ያነሰ መጠን ያስገቡ።';
  }

  @override
  String orderQuantityAvailable(String available) {
    return '$available ኪ.ግ ይገኛል';
  }

  @override
  String get cropFormPriceHighWarning =>
      'ይህ ዋጋ የ1 ኪ.ግ ነው፣ በጣም ከፍተኛ ይመስላል። የኩንታል ዋጋ ካስገቡ በ100 ያካፍሉት።';

  @override
  String get myCropsSegmentEmpty => 'እዚህ ምንም ዝርዝር የለም';

  @override
  String get myCropsSegmentEmptyHint => 'በዚህ ሁኔታ ያሉ ዝርዝሮች እዚህ ይታያሉ።';

  @override
  String get neededByDate => 'የሚያስፈልግበት ቀን (አማራጭ)';

  @override
  String get neededByDateHint => 'በጊዜው ማድረስ የሚችል መጓጓዣን እናስቀድማለን';

  @override
  String get selectDate => 'ቀን ይምረጡ';

  @override
  String get clearDate => 'አጽዳ';

  @override
  String get newMatchesAvailable => 'አዲስ ተመሳሳይ ተገኝቷል!';

  @override
  String get findCrops => 'ሰብል ፈልግ';

  @override
  String get findTrips => 'ጉዞ ፈልግ';

  @override
  String get totalLabel => 'ጠቅላላ';

  @override
  String get startTrip => 'ጉዞ ጀምር';

  @override
  String get startTripConfirmation => 'ይህን ጉዞ ይጀምሩ? ጭነቱን መውሰዳቸውን ያረጋግጣሉ።';

  @override
  String get tripStartedSuccess => 'ጉዞ ተጀመረ! በጥንቃቄ ይነዱ።';

  @override
  String get markDelivered => 'ተደርሷል ምልክት ያድርጉ';

  @override
  String get markDeliveredConfirmation => 'ተላልፏል ምልክት ያድርጉ? ሸቀጦቹ መላካቸውን ያረጋግጡ።';

  @override
  String get tripDeliveredSuccess => 'ማድረስ ተረጋግጧል!';

  @override
  String get waitingForMatch => 'ጥሪ እየተጠበቀ ነው...';

  @override
  String headingTo(String destination) {
    return 'ወደ $destination በመሄድ ላይ';
  }

  @override
  String get postNextTrip => 'ቀጣይ ጉዞ ይለጥፉ';

  @override
  String get recentRoutes => 'የቅርብ ጊዜ መንገዶች';

  @override
  String get noActiveTrip => 'ንቁ ጉዞ የለም';

  @override
  String get postATrip => 'ጉዞ ይለጥፉ';

  @override
  String get repeatLastTrip => 'ያለፈውን ጉዞ ድገም';

  @override
  String get quickFill => 'ፈጣን ሙሌት';

  @override
  String get somethingWentWrong => 'ችግር ተፈጥሯል';

  @override
  String get checkConnectionRetry => 'እባክዎ ግንኙነትዎን ያረጋግጡ እና እንደገና ይሞክሩ።';

  @override
  String get sellCrops => 'ሰብል ይሸጡ';

  @override
  String get sellYourHarvest => 'ምርትዎን ይሸጡ';

  @override
  String get tapToListCrops => 'ሰብልዎን ዘርዝረው ገዢዎችን በቀጥታ ያግኙ';

  @override
  String get synced => 'ሁሉም ተልኳል';

  @override
  String get offline => 'ኔትወርክ የለም';

  @override
  String syncFailureCount(int count) {
    return '$count ሊላኩ አልቻሉም';
  }

  @override
  String syncPendingCount(int count) {
    return '$count ለመላክ እየጠበቁ ነው';
  }

  @override
  String cropFormTotalLine(String total, String perQuintal) {
    return 'ጠቅላላ: $total ብር (በኩንታል $perQuintal ብር)';
  }

  @override
  String logoutUnsentChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'በዚህ ስልክ ላይ ያሉ $count ለውጦች ገና አልተላኩም። ከወጡ ይሰረዛሉ።',
      one: 'በዚህ ስልክ ላይ ያለ 1 ለውጥ ገና አልተላከም። ከወጡ ይሰረዛል።',
    );
    return '$_temp0';
  }

  @override
  String logoutUnpaidPayments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ለመላክ የሚጠብቁ $count ክፍያዎች ይሰረዛሉ።',
      one: 'ለመላክ የሚጠብቅ 1 ክፍያ ይሰረዛል።',
    );
    return '$_temp0';
  }

  @override
  String get logoutOfflineNeedsInternet =>
      'ከመስመር ውጭ ነዎት። እንደገና ለመግባት ኢንተርኔት ያስፈልጋል።';

  @override
  String get logoutAnyway => 'ቢሆንም ውጣ';

  @override
  String get savedOnPhoneWillSend => 'በስልክዎ ላይ ተቀምጧል። ኔትወርክ ሲኖር ይላካል።';

  @override
  String syncStillWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ለውጦች አሁንም በመጠባበቅ ላይ ናቸው። በራሳቸው እንደገና ይላካሉ።',
      one: '1 ለውጥ አሁንም በመጠባበቅ ላይ ነው። በራሱ እንደገና ይላካል።',
    );
    return '$_temp0';
  }

  @override
  String get listingNotSentYet => 'ገና አልተላከም';

  @override
  String get listingNotSentYetNote =>
      'በዚህ ስልክ ላይ ብቻ ተቀምጧል። ከተላከ በኋላ ገዢዎች ያዩታል።';

  @override
  String get myCropsNotSentNote =>
      '\"ገና አልተላከም\" የሚል ምልክት ያላቸው ዝርዝሮች በዚህ ስልክ ላይ ብቻ ተቀምጠዋል። ከተላኩ በኋላ ገዢዎች ያዩዋቸዋል።';

  @override
  String get myTripsNotSentNote =>
      '\"ገና አልተላከም\" የሚል ምልክት ያላቸው ጉዞዎች በዚህ ስልክ ላይ ብቻ ተቀምጠዋል። ከተላኩ በኋላ ገዢዎች ያዩዋቸዋል።';

  @override
  String get myTripsChangeNotSentNote =>
      '\"ገና አልተላከም\" የሚል ምልክት ያላቸው ለውጦች በዚህ ስልክ ላይ ተቀምጠዋል። ስልኩ ኔትወርክ ሲያገኝ ይላካሉ።';

  @override
  String get listingNotAccepted => 'ተቀባይነት አላገኘም';

  @override
  String get listingNotAcceptedNote =>
      'ይህ ዝርዝር ተቀባይነት አላገኘም፣ ስለዚህ ገዢዎች አያዩትም። ይሰርዙትና እንደገና ያቅርቡት።';

  @override
  String get tripNotAcceptedNote =>
      'ይህ ጉዞ ተቀባይነት አላገኘም፣ ስለዚህ ገዢዎች አያዩትም። ይሰርዙትና እንደገና ያቅርቡት።';

  @override
  String get myCropsNotAcceptedNote =>
      '\"ተቀባይነት አላገኘም\" የሚል ምልክት ያላቸውን ዝርዝሮች ገዢዎች አያዩም። እንዲህ ያለውን ዝርዝር ይሰርዙና እንደገና ያቅርቡት።';

  @override
  String get myTripsNotAcceptedNote =>
      '\"ተቀባይነት አላገኘም\" የሚል ምልክት ያላቸውን ጉዞዎች ገዢዎች አያዩም። እንዲህ ያለውን ጉዞ ይሰርዙና እንደገና ያቅርቡት።';

  @override
  String get authNetworkTooSlow =>
      'ኔትወርኩ አሁን በጣም ቀርፋፋ ነው። የተሻለ ኔትወርክ ወዳለበት ቦታ ሄደው እንደገና ይሞክሩ።';

  @override
  String get orderAcceptedSent => 'ትዕዛዙን ተቀብለዋል።';

  @override
  String get orderRejectedSent => 'ትዕዛዙን ውድቅ አድርገዋል። ገዢው ገንዘቡ ይመለስለታል።';

  @override
  String get homeTilesLoadFailed => 'እነዚህ ቁጥሮች ሊጫኑ አልቻሉም።';

  @override
  String get homeActionNeededLoadFailed => 'እርስዎን የሚጠብቁ ትዕዛዞችን ማረጋገጥ አልተቻለም።';

  @override
  String get deliveriesLoadFailed => 'ማድረሻዎችዎ ሊጫኑ አልቻሉም።';

  @override
  String paymentStatusTitle(String status) {
    return '$status ክፍያ';
  }

  @override
  String get myCrops => 'ሰብሎቼ';

  @override
  String get browseAll => 'ያስሱ';

  @override
  String get myRequests => 'ጥያቄዎቼ';

  @override
  String get enterPhoneForReset => 'የማረጋገጫ ኮድ ለማግኘት ስልክ ቁጥርዎን ያስገቡ';

  @override
  String get sendResetCode => 'የማስቀየሪያ ኮድ ላክ';

  @override
  String get resetCodeSent => 'የማረጋገጫ ኮድ ወደ ስልክዎ ተልኳል';

  @override
  String get enterResetCode => 'ወደ ስልክዎ የተላከውን የማረጋገጫ ኮድ ያስገቡ';

  @override
  String get verificationCode => 'የማረጋገጫ ኮድ';

  @override
  String get newPassword => 'አዲስ የይለፍ ቃል';

  @override
  String get confirmNewPassword => 'አዲስ የይለፍ ቃል ያረጋግጡ';

  @override
  String get resetPassword => 'የይለፍ ቃል ቀይር';

  @override
  String get passwordResetSuccess => 'የይለፍ ቃል በተሳካ ሁኔታ ተቀይሯል! አሁን መግባት ይችላሉ።';

  @override
  String get codeRequired => 'የማረጋገጫ ኮድ ያስፈልጋል';

  @override
  String get passwordTooShort => 'የይለፍ ቃል ቢያንስ 8 ቁምፊዎች ሊኖሩት ይገባል';

  @override
  String get placeSearchHint => 'ወረዳ ወይም ከተማ ይፈልጉ';

  @override
  String get placeNoResults => 'ተመሳሳይ የለም — የጻፉትን መጠቀም ይችላሉ';

  @override
  String get placeResultsLabel => 'የቦታ ውጤቶች';

  @override
  String get messages => 'መልእክቶች';

  @override
  String get noConversationsYet => 'እስካሁን መልእክት የለም';

  @override
  String get noConversationsHint =>
      'ከገበሬዎች፣ ከጫኝ አሽከርካሪዎችና ከገዢዎች ጋር ያደረጓቸው ውይይቶች እዚህ ይታያሉ።';

  @override
  String get noMessagesInThread => 'እስካሁን መልእክት የለም። ከታች ውይይቱን ይጀምሩ።';

  @override
  String get typeAMessage => 'መልእክት ይጻፉ…';

  @override
  String get send => 'ላክ';

  @override
  String get sendMessage => 'መልእክት ላክ';

  @override
  String get messageContact => 'መልእክት';

  @override
  String get messageFarmer => 'ለገበሬው መልእክት ላክ';

  @override
  String get messageTrucker => 'ለአሽከርካሪው መልእክት ላክ';

  @override
  String get messageBuyer => 'ለገዢው መልእክት ላክ';

  @override
  String get contact => 'አግኝ';

  @override
  String get contactAfterEscrowNote => 'ክፍያው በኢስክሮ ከተያዘ በኋላ መገናኘት ይቻላል።';

  @override
  String get contactAfterAcceptNote => 'ገበሬው ትዕዛዙን ከተቀበለ በኋላ መገናኘት ይቻላል።';

  @override
  String get contactBuyer => 'ገዢውን አግኝ';

  @override
  String get contactTrucker => 'አሽከርካሪውን አግኝ';

  @override
  String get contactClosedNote => 'ለዚህ ውይይት መገናኘት ተዘግቷል።';

  @override
  String get newMessage => 'አዲስ መልእክት';

  @override
  String newMessagesCount(int count) {
    return '$count አዲስ መልእክቶች';
  }

  @override
  String get messageContextCrop => 'ሰብል';

  @override
  String get messageContextTrip => 'ጉዞ';

  @override
  String get messageContextOrder => 'ትዕዛዝ';

  @override
  String get messageContextDelivery => 'ማድረሻ';

  @override
  String get contextUnavailable => 'ዝርዝሮች አሁን አይገኙም';

  @override
  String get stepUpRequiredMessage =>
      'ለደህንነትዎ ይህን ክፍያ ከመፈጸምዎ በፊት እርስዎ መሆንዎን ያረጋግጡ።';

  @override
  String get kycRequiredFaydaMessage =>
      'ከ10,000 ብር በላይ ለሆኑ ክፍያዎች የተረጋገጠ የፋይዳ መታወቂያ ያስፈልጋል። በፋይዳ ያረጋግጡ፣ ክፍያዎ ወዲያውኑ ይላካል።';

  @override
  String get kycRequiredPhoneMessage =>
      'ስልክ ቁጥርዎ ገና ስላልተረጋገጠ ይህ ክፍያ አልተላከም። በፋይዳ ያረጋግጡ፣ ክፍያዎ ወዲያውኑ ይላካል።';

  @override
  String get kycRequiredTitle => 'ማረጋገጫ ያስፈልጋል';

  @override
  String authRateLimitRetryIn(int seconds) {
    return 'በጣም ብዙ ሙከራዎች። ከ$seconds ሰከንድ በኋላ እንደገና ይሞክሩ።';
  }

  @override
  String get otpInvalidOrExpired =>
      'ኮዱ ትክክል አይደለም ወይም ጊዜው አልፏል። መልዕክቱን ያረጋግጡ ወይም አዲስ ኮድ ይጠይቁ።';

  @override
  String get otpVerificationTitle => 'ስልክዎን ያረጋግጡ';

  @override
  String otpSentTo(String phone) {
    return 'ባለ 6 አሃዝ ኮድ በኤስኤምኤስ ወደ $phone ልከናል።';
  }

  @override
  String get otpCodeHint => 'ባለ 6 አሃዝ ኮድ';

  @override
  String otpExpiresAt(String time) {
    return 'ኮዱ $time ላይ ጊዜው ያልፋል።';
  }

  @override
  String get stepUpDisputeMessage =>
      'ለደህንነትዎ ይህ ክርክር ከመላኩ በፊት እርስዎ መሆንዎን ያረጋግጡ።';

  @override
  String get faydaStepUpDisputeMessage =>
      'ይህን ክርክር ለመላክ እርስዎ መሆንዎን በፋይዳ ያረጋግጡ። የይለፍ ቃልዎም ሊጠየቅ ይችላል።';

  @override
  String get faydaStepUpMessage =>
      'ይህን ክፍያ ለመቀጠል እርስዎ መሆንዎን በፋይዳ ያረጋግጡ። የይለፍ ቃልዎም ሊጠየቅ ይችላል።';

  @override
  String get stepUpTitle => 'እርስዎ መሆንዎን ያረጋግጡ';

  @override
  String stepUpPhoneLabel(String phone) {
    return 'ስልክ፦ $phone';
  }

  @override
  String get stepUpConfirm => 'አረጋግጥ';

  @override
  String get stepUpOfflineError => 'ለማረጋገጥ ኢንተርኔት ያስፈልግዎታል። ይገናኙና እንደገና ይሞክሩ።';

  @override
  String get stepUpDone => 'ተረጋግጧል። ክፍያዎን እንደገና በመሞከር ላይ።';

  @override
  String get stepUpOtherMessage => 'ለደህንነትዎ ከመቀጠልዎ በፊት እርስዎ መሆንዎን ያረጋግጡ።';

  @override
  String get faydaStepUpOtherMessage =>
      'ለመቀጠል እርስዎ መሆንዎን በፋይዳ ያረጋግጡ። የይለፍ ቃልዎም ሊጠየቅ ይችላል።';

  @override
  String get stepUpDoneRetrying => 'ተረጋግጧል። እንደገና በመሞከር ላይ።';

  @override
  String get faydaStateMismatch => 'የፋይዳ ክፍለ ጊዜ አልፏል። እባክዎ ማረጋገጫውን እንደገና ይጀምሩ።';

  @override
  String get faydaStillWaiting =>
      'አሁንም ፋይዳን በመጠበቅ ላይ። በአሳሹ ውስጥ ይጨርሱ፣ ከዚያ ወደዚህ ይመለሳሉ።';

  @override
  String get faydaLinkSuccess => 'የፋይዳ መታወቂያዎ አሁን ከመለያዎ ጋር ተገናኝቷል።';

  @override
  String get faydaNotVerifiedSubtitle => 'ከ10,000 ብር በላይ ለሆኑ ክፍያዎች ያስፈልጋል';

  @override
  String get appLockTitle => 'የመተግበሪያ መቆለፊያ';

  @override
  String get appLockSubtitle => 'መተግበሪያውን ሲከፍቱ የጣት አሻራ ወይም የስልክ ፒን ይጠይቅ';

  @override
  String get appLockLockedTitle => 'ወረዳ ኮነክት ተቆልፏል';

  @override
  String get appLockUnlock => 'ክፈት';

  @override
  String get appLockReason => 'ወረዳ ኮነክትን ይክፈቱ';

  @override
  String get qrConfirmAuthReason => 'ይህን ርክክብ ለመቀበል እርስዎ መሆንዎን ያረጋግጡ';

  @override
  String get qrConfirmAuthFailed => 'እርስዎ መሆንዎን ማረጋገጥ አልተቻለም። ርክክቡ አልተረጋገጠም።';

  @override
  String get faydaRegistrationUnavailable =>
      'ብዙ ጊዜ ሞክረንም ከፋይዳ ጋር መገናኘት አልቻልንም። የኢንተርኔት ግንኙነትዎን ያረጋግጡ እና ከጥቂት ደቂቃዎች በኋላ እንደገና ይሞክሩ።';

  @override
  String get faydaUnavailableOnWeb =>
      'የፋይዳ ማረጋገጫ በአሳሽ ላይ ገና አይገኝም። እባክዎ የWeredaConnect የሞባይል መተግበሪያን ይጠቀሙ።';

  @override
  String get faydaCouldNotOpen => 'የፋይዳ ገጹን መክፈት አልቻልንም። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get faydaRequiredToRegister =>
      'የፋይዳ ማረጋገጫዎ የለም ወይም ጊዜው አልፏል። መለያዎን ለመፍጠር እባክዎ በፋይዳ እንደገና ያረጋግጡ።';

  @override
  String faydaRetrying(int attempt, int total) {
    return 'አሁንም ከፋይዳ ጋር ለመገናኘት እየሞከርን ነው ($attempt/$total)...';
  }

  @override
  String get kycFarmerPhoneMessage =>
      'የገበሬው ስልክ ቁጥር ገና ስላልተረጋገጠ ይህ ክፍያ አልተላከም። ገበሬው ካረጋገጠ በኋላ መክፈል ይችላሉ።';

  @override
  String get kycFarmerFaydaMessage =>
      'ከ10,000 ብር በላይ ለሆኑ ክፍያዎች ገበሬውም የተረጋገጠ የፋይዳ መታወቂያ ሊኖረው ይገባል፣ ስለዚህ ይህ ክፍያ አልተላከም። ገበሬው ካረጋገጠ በኋላ መክፈል ይችላሉ።';

  @override
  String get kycFarmerNotVerifiedMessage =>
      'የገበሬው ማንነት ገና ስላልተረጋገጠ ይህ ክፍያ አልተላከም። ገበሬው ካረጋገጠ በኋላ መክፈል ይችላሉ።';

  @override
  String get kycUnknownReasonMessage =>
      'የማንነት ማረጋገጫ ገና ስለሚቀር ይህ ክፍያ አልተላከም። ምን እንደሚያስፈልግ ለማየት መተግበሪያውን ያዘምኑ ወይም ድጋፍ ሰጪን ያግኙ።';

  @override
  String get kycUnavailableMessage =>
      'አሁን የማንነት ማረጋገጫን ማየት አልቻልንም፣ ስለዚህ ይህ ክፍያ አልተላከም። እባክዎ ቆይተው እንደገና ይሞክሩ።';

  @override
  String get kycPaymentNotSent => 'ክፍያው አልተላከም። ማንነትዎ አልተረጋገጠም።';

  @override
  String get kycPaymentResubmitted => 'ማንነትዎ ተረጋግጧል። ክፍያዎ እንደገና ይላካል።';

  @override
  String get kycVerifiedPayAgain =>
      'ማንነትዎ ተረጋግጧል። ትዕዛዙን ከፍተው ክፍያውን እንደገና ያስገቡ።';

  @override
  String get faydaPaymentPrompt =>
      'እርስዎ መሆንዎን በፋይዳ ያረጋግጡ። የዚህን መለያ የፋይዳ መታወቂያ ይጠቀሙ፣ ክፍያዎ ወዲያውኑ ይቀጥላል።';

  @override
  String get faydaLinkPrompt =>
      'የፋይዳ መታወቂያዎን ከዚህ መለያ ጋር ያገናኙ። የራስዎን የፋይዳ መታወቂያ ይጠቀሙ፤ ከዚህ መለያ ስልክ ቁጥር ጋር መመሳሰል አለበት።';

  @override
  String get faydaPaymentContinues => 'ማንነትዎ ተረጋግጧል። ክፍያዎን በመቀጠል ላይ...';

  @override
  String get faydaIdMismatch =>
      'ይህ የፋይዳ መታወቂያ በመለያዎ ላይ ካለው ጋር አይዛመድም። በራስዎ የፋይዳ መታወቂያ ያረጋግጡ።';

  @override
  String get faydaPhoneMismatch =>
      'በዚህ የፋይዳ መታወቂያ ላይ ያለው ስልክ ቁጥር ከመለያዎ ጋር አይዛመድም። በራስዎ የፋይዳ መታወቂያ ያረጋግጡ።';

  @override
  String get faydaIdentityUnconfirmed =>
      'ይህ የፋይዳ መታወቂያ የመለያዎ መሆኑን ማረጋገጥ አልቻልንም። በስልክ ቁጥርዎ በተመዘገበው የፋይዳ መታወቂያ ያረጋግጡ።';

  @override
  String get kycPhoneNotProven =>
      'የፋይዳ መታወቂያዎ ተረጋግጧል፣ ነገር ግን ፋይዳ የዚህን መለያ ስልክ ቁጥር አልያዘም፣ ስለዚህ ስልክዎ አሁንም አልተረጋገጠም። ክፍያው አልተላከም።';

  @override
  String get payWithTelebirr => 'በቴሌብር ይክፈሉ';

  @override
  String telebirrLivePayInstructions(String amount) {
    return '$amount በቴሌብር ይከፍላሉ። ሲጨርሱ ወደዚህ መተግበሪያ ይመለሱ። ክፍያው በራስ-ሰር ይረጋገጣል።';
  }

  @override
  String get orderCheckoutTitle => 'የቴሌብር ክፍያ';

  @override
  String get orderCheckoutWaitingToSend =>
      'ክፍያዎ ለመላክ እየጠበቀ ነው። ሲላክ ቴሌብር ይከፈታል።';

  @override
  String orderCheckoutOpenUntil(String time) {
    return 'ይህን ክፍያ በቴሌብር እስከ $time ድረስ ማጠናቀቅ ይችላሉ።';
  }

  @override
  String get orderCheckoutWindowClosed =>
      'ይህ የቴሌብር ክፍያ ገጽ ተዘግቷል። ለመክፈል አዲስ ይጀምሩ።';

  @override
  String get orderCheckoutStartNew => 'አዲስ የቴሌብር ክፍያ ይጀምሩ';

  @override
  String get orderCheckoutCheckAgain => 'የክፍያ ሁኔታን ያረጋግጡ';

  @override
  String get orderCheckoutStillWaiting =>
      'ክፍያውን እስካሁን አልተቀበልንም። ከከፈሉ፣ የክፍያ ሁኔታን ያረጋግጡ የሚለውን ይንኩ።';

  @override
  String get orderCheckoutTimeRanOut =>
      'የዚህ ትዕዛዝ የመክፈያ ጊዜ አልፏል። ትዕዛዙ እንዳልተሳካ ምልክት ይደረግበታል፣ ከዚያ እንደገና መክፈል ይችላሉ።';

  @override
  String get orderCheckoutNotWaiting => 'ይህ ትዕዛዝ ከእንግዲህ ክፍያ እየጠበቀ አይደለም።';

  @override
  String get orderCheckoutNotPayableOnline =>
      'ይህ ትዕዛዝ በመስመር ላይ ሊከፈል አይችልም። ድጋፍ ሰጪን ያግኙ።';

  @override
  String get orderCheckoutConfirmedAutomatically =>
      'እዚህ ክፍያዎች በራስ-ሰር ይረጋገጣሉ። ትዕዛዝዎን በማረጋገጥ ላይ...';

  @override
  String get orderCheckoutAlreadyOpen =>
      'ለዚህ ትዕዛዝ የቴሌብር ክፍያ እየተዘጋጀ ነው ወይም ተቋርጧል። አስቀድመው ከከፈሉ፣ እዚህ ይረጋገጣል። ካልሆነ ቆይተው እንደገና ይሞክሩ (እስከ 2 ሰዓት ሊወስድ ይችላል)።';

  @override
  String get orderCheckoutGatewayProblem =>
      'ቴሌብር ክፍያውን መጀመር አልቻለም። አስቀድመው ከከፈሉ፣ እዚህ ይረጋገጣል። ካልሆነ እንደገና ይሞክሩ።';

  @override
  String get orderCheckoutOrderMissing =>
      'ይህ ትዕዛዝ ገና አልተላከም። ከተላከ በኋላ እንደገና ይሞክሩ።';

  @override
  String get orderCheckoutPaymentFailed =>
      'ይህ ክፍያ በጊዜው ሊረጋገጥ አልቻለም። እንደገና መክፈል ይችላሉ።';

  @override
  String get orderCheckoutNotSent =>
      'ክፍያዎ አልተላከም። ማንነትዎን እንዲያረጋግጡ ከተጠየቁ፣ ካረጋገጡ በኋላ እንደገና ይላካል፤ ካልሆነ እንደገና ለመክፈል ትዕዛዙን ይክፈቱ።';

  @override
  String get orderCheckoutCheckingPayment => 'ክፍያዎን በማረጋገጥ ላይ...';

  @override
  String get paymentTotalOutOfRange =>
      'ቴሌብር በአንድ ክፍያ ከ100 እስከ 500,000 ብር ይቀበላል። የዚህ ትዕዛዝ ጠቅላላ ዋጋ ከዚህ ውጭ ስለሆነ በቴሌብር ሊከፈል አይችልም።';

  @override
  String get paymentMethodUnavailable => 'ይህ የክፍያ ዘዴ ገና አይገኝም። በቴሌብር ይክፈሉ።';

  @override
  String get continuePayment => 'ክፍያውን ይቀጥሉ';

  @override
  String get payAgain => 'እንደገና ይክፈሉ';

  @override
  String get orderPickupDeadline => 'የማንሳት የመጨረሻ ቀን';

  @override
  String get orderTransportFailedBuyerHint =>
      'ሰብሉ በጊዜው አልተነሳም። ይህን ትዕዛዝ ሰርዘው የከፈሉትን ገንዘብ በሙሉ መመለስ ይችላሉ።';

  @override
  String get orderTransportFailedPartyHint =>
      'ሰብሉ በጊዜው አልተነሳም። ገዢው አሁን ይህን ትዕዛዝ መሰረዝ ይችላል።';

  @override
  String get cancelOrderTransportFailedBody =>
      'የትራንስፖርትና የመድረክ ኮሚሽንን ጨምሮ የከፈሉት ሁሉ ይመለስልዎታል።';

  @override
  String get errorOrderCancelPaymentBusy =>
      'ክፍያው በክርክር ላይ ስለሆነ ወይም እየተጠናቀቀ ስለሆነ ይህ ትዕዛዝ አሁን ሊሰረዝ አይችልም። ውጤቱን ይጠብቁ ወይም ድጋፍ ሰጪን ያግኙ።';

  @override
  String get errorOrderCancelPaymentHeld =>
      'የትዕዛዙ ክፍያ በቡድናችን እየተመረመረ ስለሆነ ይህ ትዕዛዝ አሁን ሊሰረዝ አይችልም። ምርመራው እስኪጠናቀቅ ይጠብቁ ወይም ድጋፍ ሰጪን ያግኙ።';

  @override
  String get errorOrderCancelNotAllowed =>
      'ይህ ትዕዛዝ አሁን ሊሰረዝ አይችልም። መሰረዝ የሚቻለው ሰብሉ በጊዜው ካልተነሳና ምንም ካልተወሰደ ብቻ ነው።';

  @override
  String get errorDeadlinePassed => 'ጊዜው አልፏል። የዚህ እርምጃ ጊዜ አብቅቷል።';

  @override
  String get errorTripNotEligible => 'ያ የጭነት መኪና ከእንግዲህ አይገኝም። እንደገና ይምረጡ።';

  @override
  String get errorTransportAttemptsExceeded =>
      'ለዚህ ትዕዛዝ ሌላ የጭነት መኪና መሞከር አይቻልም። ሰብሉን ራስዎ ይውሰዱ፣ ወይም ትዕዛዙን ሰርዘው የከፈሉትን ገንዘብ በሙሉ መመለስ ይችላሉ።';

  @override
  String get errorTripCapacityExceeded =>
      'ይህ የጭነት መኪና ለዚህ ትዕዛዝ ቦታ የለውም። ሌላ የጭነት መኪና ይምረጡ።';

  @override
  String get errorReputationRestricted =>
      'መለያዎ ለጊዜው ይህን ማድረግ አይችልም፣ ስለዚህ ይህ ለውጥ አልተቀመጠም። ያሉዎት ትዕዛዞች ይቀጥላሉ።';

  @override
  String get errorCounterpartyRestricted =>
      'ይህ ገበሬ ወይም የጭነት መኪና ሹፌር አሁን አዲስ ትዕዛዝ መቀበል አይችልም፣ ስለዚህ ትዕዛዙ አልገባም። እባክዎ ሌላ ይምረጡ።';

  @override
  String get errorTripHasBookings => 'ይህ ጉዞ የተያዙ ትዕዛዞች ስላሉት ይህ ለውጥ ሊደረግ አይችልም።';

  @override
  String get errorDuplicateTrip =>
      'በዚህ መስመር በዚያ ቀን ጉዞ አስቀድመው አለዎት፣ ስለዚህ ይህ ጉዞ አልተለጠፈም። ያንን ጉዞ ያስተካክሉ። ይህ ሁለተኛ መኪና ከሆነ የሰሌዳ ቁጥሩን ያክሉ።';

  @override
  String get errorCropHasActiveOrders =>
      'ይህ ዝርዝር ክፍት ትዕዛዞች አሉት። መጀመሪያ እነሱን ያስተናግዱ።';

  @override
  String get errorAppUpdateRequired =>
      'ለመቀጠል እባክዎ መተግበሪያውን ያዘምኑ። ይህ ለውጥ አልተቀመጠም።';

  @override
  String get errorAppUpdateRequiredKept =>
      'እባክዎ መተግበሪያውን ያዘምኑ። ይህ ለውጥ በስልክዎ ላይ ተቀምጧል፣ ከዝማኔው በኋላ ይላካል።';

  @override
  String get appUpdateBannerMessage =>
      'ትዕዛዝ ለማስገባት ወይም ለመቀየር እባክዎ መተግበሪያውን ያዘምኑ። ሌላው ሁሉ እንደተለመደው ይሰራል።';

  @override
  String get appUpdateBannerUpdate => 'ያዘምኑ';

  @override
  String get appUpdateBannerReload => 'ገጹን እንደገና ይጫኑ';

  @override
  String get appUpdateBannerStoreHint =>
      'ያዘምኑ የቅርብ ጊዜውን WeredaConnect ከWeredaConnect ድረ-ገጽ ያወርዳል። ለመጫን የወረደውን ፋይል ይክፈቱ።';

  @override
  String get appUpdateReloadFailed =>
      'የቅርብ ጊዜውን ስሪት ማግኘት አልተቻለም። ግንኙነትዎን ያረጋግጡና እንደገና ይሞክሩ።';

  @override
  String get errorContactInText =>
      'እዚህ ስልክ ቁጥር አይፈቀድም። ቁጥሩን ያስወግዱ፤ ክፍያው በኢስክሮ ከተያዘ በኋላ መገናኘት ይቻላል።';

  @override
  String get authProfileContactInText =>
      'ስልክ ቁጥሩን ከስምዎ፣ ከወረዳዎ ወይም ከኩባንያዎ ስም ያስወግዱ። ክፍያው በኢስክሮ ከተያዘ በኋላ መገናኘት ይቻላል።';

  @override
  String get deleteAccount => 'መለያ ሰርዝ';

  @override
  String get deleteAccountSubtitle => 'መለያዎን እና የግል መረጃዎን ያጥፉ';

  @override
  String get deleteAccountWarning => 'መለያዎን መሰረዝ ዘላቂ ነው። መመለስ አይቻልም።';

  @override
  String get deleteAccountDeletedHeading => 'የሚሰረዘው';

  @override
  String get deleteAccountDeletedProfile => 'መገለጫዎ፣ ስምዎ እና ስልክ ቁጥርዎ';

  @override
  String get deleteAccountDeletedFayda => 'ከፋይዳ መታወቂያዎ ጋር ያለው ትስስር';

  @override
  String get deleteAccountDeletedListings => 'የሰብል ዝርዝሮችዎ፣ ጉዞዎችዎ እና የግዢ ፍላጎቶችዎ';

  @override
  String get deleteAccountDeletedMessages => 'መልእክቶችዎ';

  @override
  String get deleteAccountDeletedNotifications => 'ወደ ስልክዎ የሚላኩ ማሳወቂያዎች';

  @override
  String get deleteAccountKeptHeading => 'ያለ ስምዎ የሚቀመጠው';

  @override
  String get deleteAccountKeptRecords => 'የትዕዛዝ፣ የማድረሻ እና የክፍያ መዝገቦች';

  @override
  String get deleteAccountKeptReason =>
      'የገንዘብ መዝገቦች መቀመጥ አለባቸው። በእነሱ ላይ ያለው ስምዎ የተሰረዘ ተጠቃሚ በሚል ይተካል።';

  @override
  String get deleteAccountNeedsInternet =>
      'ለዚህ ኢንተርኔት ያስፈልግዎታል። የይለፍ ቃልዎን እንዲያስገቡ ሊጠየቁ ይችላሉ።';

  @override
  String get deleteAccountButton => 'መለያዬን ሰርዝ';

  @override
  String get deleteAccountConfirmTitle => 'መለያዎ ይሰረዝ?';

  @override
  String get deleteAccountConfirmBody =>
      'ይህ መመለስ አይቻልም። መገለጫዎ፣ ዝርዝሮችዎ እና መልእክቶችዎ ይሰረዛሉ።';

  @override
  String get deleteAccountDeleting => 'መለያዎ እየተሰረዘ ነው...';

  @override
  String get deleteAccountFinishing => 'ስረዛው እየተጠናቀቀ ነው...';

  @override
  String get deleteAccountDone => 'መለያዎ ተሰርዟል።';

  @override
  String get deleteAccountOffline =>
      'ከመስመር ውጭ ነዎት። መለያዎን ለመሰረዝ ከኢንተርኔት ጋር ይገናኙ።';

  @override
  String get deleteAccountNetworkError =>
      'መገናኘት አልቻልንም፣ ስለዚህ መለያዎ መሰረዙን ማወቅ አንችልም። ግንኙነትዎን አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String get deleteAccountIncomplete =>
      'ስረዛው ተጀምሯል ግን ገና አልተጠናቀቀም። ከትንሽ ቆይታ በኋላ እንደገና ይሞክሩ።';

  @override
  String get deleteAccountSuspended =>
      'ይህ መለያ ታግዷል፣ ስለዚህ እዚህ ሊሰረዝ አይችልም። ድጋፍ ሰጪን ያግኙ።';

  @override
  String get deleteAccountFailed => 'መለያዎ ሊሰረዝ አልቻለም። ቆይተው እንደገና ይሞክሩ።';

  @override
  String get deleteAccountOtherAccount =>
      'እዚህ አሁን ሌላ መለያ ገብቷል፣ ስለዚህ ምንም አልተሰረዘም። ገጹን እንደገና ይጫኑ ወይም መተግበሪያውን እንደገና ይክፈቱ፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get deleteAccountBlockedTitle => 'መለያዎን ገና መሰረዝ አይችሉም';

  @override
  String get deleteAccountBlockedIntro => 'መጀመሪያ እነዚህን ይጨርሱ ወይም ይሰርዙ፦';

  @override
  String deleteAccountBlockerOrder(int count) {
    return 'በሂደት ላይ ያሉ ትዕዛዞች፦ $count';
  }

  @override
  String deleteAccountBlockerEscrow(int count) {
    return 'በኢስክሮ የተያዙ ክፍያዎች፦ $count';
  }

  @override
  String deleteAccountBlockerDelivery(int count) {
    return 'ያልተጠናቀቁ ማድረሻዎች፦ $count';
  }

  @override
  String deleteAccountBlockerDispute(int count) {
    return 'ያልተፈቱ ክርክሮች፦ $count';
  }

  @override
  String deleteAccountBlockerPaymentReview(int count) {
    return 'ተመላሽ የሚጠብቁ ክፍያዎች፦ $count። ተመላሹን ለማጠናቀቅ ድጋፍ ሰጪን ያግኙ።';
  }

  @override
  String deleteAccountBlockerOther(int count) {
    return 'ሌሎች በሂደት ላይ ያሉ ነገሮች፦ $count';
  }

  @override
  String deleteAccountBlockersMore(int count) {
    return 'እና $count ተጨማሪ።';
  }

  @override
  String get finishDeletingTitle => 'የመለያዎ ስረዛ ይጠናቀቅ?';

  @override
  String get finishDeletingBody =>
      'ይህን መለያ መሰረዝ ጀምረዋል፣ ግን ስረዛው ገና አልተጠናቀቀም። እስኪጠናቀቅ ድረስ መተግበሪያው ለውጦችዎን ማስቀመጥ አይችልም።';

  @override
  String get finishDeletingButton => 'ስረዛውን ጨርስ';

  @override
  String get finishDeletingLater => 'አሁን አይደለም';

  @override
  String get deletedUser => 'የተሰረዘ ተጠቃሚ';

  @override
  String get unnamedUser => 'ተጠቃሚ';

  @override
  String get statusAwaitingTransport => 'ማጓጓዣ አልተገኘም';

  @override
  String get statusAwaitingTransportInfo =>
      'የጭነት መኪና ሹፌሩ ይህን ትዕዛዝ ማጓጓዝ አልቻለም። ገንዘቡ በጥንቃቄ ተይዞ ይቆያል። ገዢው ሰርዘው ገንዘቡን ሙሉ በሙሉ ማስመለስ ይችላሉ፤ በጊዜው ካልወሰኑ ትዕዛዙ ተሰርዞ ገንዘቡ ይመለሳል።';

  @override
  String get orderStatusUpdating => 'በመዘመን ላይ';

  @override
  String get orderStatusUpdatingInfo =>
      'ይህ ትዕዛዝ ይህ የመተግበሪያ ስሪት ሊያሳየው በማይችለው መንገድ ተቀይሯል። እባክዎ መተግበሪያውን ያዘምኑ።';

  @override
  String get commitmentTitle => 'ማን ተስማምቷል';

  @override
  String get commitmentAccepted => 'ተቀብለዋል';

  @override
  String commitmentWaitingUntil(String time) {
    return 'እየተጠበቀ ነው፤ መልሱ እስከ $time';
  }

  @override
  String get commitmentWaiting => 'መልስ እየተጠበቀ ነው';

  @override
  String get commitmentDeclined => 'ውድቅ አድርገዋል';

  @override
  String get commitmentExpired => 'በጊዜው አልመለሱም';

  @override
  String get commitmentNotAskedYet => 'ገበሬው ሲቀበሉ ይጠየቃሉ';

  @override
  String get commitmentTripCancelled => 'ጉዞው ተሰርዟል';

  @override
  String get commitmentTripFull => 'ጉዞው ሞልቶ ነበር';

  @override
  String get commitmentDroppedOut => 'አቋርጠዋል';

  @override
  String commitmentAnswerBy(String time) {
    return 'እባክዎ እስከ $time ይመልሱ።';
  }

  @override
  String get commitmentBuyerWaitingNote =>
      'ገንዘብዎ በጥንቃቄ ተይዟል። መጀመሪያ ገበሬው ይጠየቃሉ፣ ከዚያ የጭነት መኪና ሹፌሩ። እነሱ እስኪወስኑ ድረስ የተከፈለ ትዕዛዝ መሰረዝ አይቻልም።';

  @override
  String get commitmentTruckerNotAskedNote => 'ገበሬው ገና አልተቀበሉም። ሲቀበሉ ይጠየቃሉ።';

  @override
  String get truckerAcceptRequest => 'ማጓጓዙን ተቀበል';

  @override
  String get truckerDeclineRequest => 'ውድቅ አድርግ';

  @override
  String get declineReasonTitle => 'ለምን ውድቅ ያደርጋሉ?';

  @override
  String get declineReasonDate => 'ቀኑ አይመቸኝም';

  @override
  String get declineReasonCapacity => 'በቂ ቦታ የለም';

  @override
  String get declineReasonPrice => 'ዋጋው አይመቸኝም';

  @override
  String get declineReasonRoute => 'መንገዱ አይመቸኝም';

  @override
  String get declineReasonCropNotReady => 'ሰብሉ ዝግጁ አይደለም';

  @override
  String get declineReasonOther => 'ሌላ ምክንያት';

  @override
  String get truckerDropOut => 'ይህን ማጓጓዝ አልችልም';

  @override
  String get truckerDropOutWarning =>
      'ገዢው ይነገራቸዋል፣ ሰርዘው ገንዘባቸውን ሙሉ በሙሉ ማስመለስ ይችላሉ። ከተቀበሉ በኋላ ማቋረጥ በእርስዎ ላይ ይቆጠራል። እንደገና እንዲገቡ ይጠየቃሉ።';

  @override
  String get farmerCancelWithoutPenalty => 'ያለ ቅጣት ሰርዝ';

  @override
  String get farmerCancelCommittedWarning =>
      'ከተቀበሉ በኋላ መሰረዝ በእርስዎ ላይ ይቆጠራል፣ ገዢውም ገንዘባቸውን ሙሉ በሙሉ ይመለስላቸዋል። እንደገና እንዲገቡ ይጠየቃሉ።';

  @override
  String get farmerCancelAwaitingTransportBody =>
      'ማጓጓዣው ስለቀረ መሰረዝ በእርስዎ ላይ አይቆጠርም። ገዢው ገንዘባቸውን ሙሉ በሙሉ ይመለስላቸዋል።';

  @override
  String transportFailedBuyerBody(String deadline) {
    return 'የጭነት መኪና ሹፌሩ ይህን ትዕዛዝ ማጓጓዝ አልቻለም። እስከ $deadline ሰርዘው ገንዘብዎን ሙሉ በሙሉ ያስመልሱ። እስከዚያ ካልወሰኑ ትዕዛዙ ተሰርዞ ገንዘብዎ ይመለሳል።';
  }

  @override
  String get transportFailedBuyerBodyNoDeadline =>
      'የጭነት መኪና ሹፌሩ ይህን ትዕዛዝ ማጓጓዝ አልቻለም። ሰርዘው ገንዘብዎን ሙሉ በሙሉ ማስመለስ ይችላሉ።';

  @override
  String get transportFailedFarmerBody =>
      'የዚህ ትዕዛዝ ማጓጓዣ ቀርቷል። ገዢው እስኪወስኑ ድረስ እባክዎ ሰብሉን ይያዙ።';

  @override
  String get cancelOrderAwaitingTransportBody =>
      'ለዚህ ትዕዛዝ የተያዘው ገንዘብ ሙሉ በሙሉ ይመለስልዎታል።';

  @override
  String get errorResponseNotPending =>
      'ይህ ጥያቄ ለእርስዎ ክፍት አይደለም፤ ገበሬው ገና አልተቀበሉም ወይም ቀድሞ መልስ ተሰጥቶታል።';

  @override
  String get transportFailureTruckerDeclined => 'የጭነት መኪና ሹፌሩ ውድቅ አድርገዋል';

  @override
  String get transportFailureTruckerExpired => 'የጭነት መኪና ሹፌሩ በጊዜው አልመለሱም';

  @override
  String get transportFailureTruckerCancelled => 'የጭነት መኪና ሹፌሩ አቋርጠዋል';

  @override
  String get transportFailureTripCancelled => 'ጉዞው ተሰርዟል';

  @override
  String get transportFailureTripFull => 'ጉዞው ሞልቶ ነበር';

  @override
  String get actionNeededTitle => 'እርምጃ ያስፈልጋል';

  @override
  String get actionAnswerOrder => 'ለአዲሱ ትዕዛዝ መልስ ይስጡ';

  @override
  String get actionAnswerTransport => 'ለማጓጓዣ ጥያቄው መልስ ይስጡ';

  @override
  String get actionKeepCrops => 'ሰብሉን ይያዙ፤ ገዢው እየወሰኑ ነው';

  @override
  String get actionSetUpDelivery => 'ማጓጓዣውን ያዘጋጁ';

  @override
  String get actionPay => 'ለትዕዛዙ ይክፈሉ';

  @override
  String get actionPayAgain => 'ክፍያው አልተሳካም፤ እንደገና ይክፈሉ';

  @override
  String get actionDecideTransport => 'ማጓጓዣ አልተገኘም፤ ይወስኑ';

  @override
  String get actionCheckDelivery => 'የደረሰውን ያረጋግጡ';

  @override
  String get actionCheckInAtFarm => 'እርሻው ሲደርሱ ያረጋግጡ';

  @override
  String get actionCropsReady => 'ምርቱ ሲዘጋጅ ያረጋግጡ';

  @override
  String get actionCheckInAtDropoff => 'ማውረጃ ቦታ ሲደርሱ ያረጋግጡ';

  @override
  String get actionConfirmDelivery => 'ማድረሱን ያረጋግጡ';

  @override
  String actionDueBy(String time) {
    return 'እስከ $time';
  }

  @override
  String get tripBookings => 'የተያዙ ትዕዛዞች';

  @override
  String get tripNoBookings => 'ገና የተያዘ ትዕዛዝ የለም';

  @override
  String get chooseTrip => 'የጭነት መኪና ይምረጡ';

  @override
  String get notifGenericTitle => 'የትዕዛዝ መረጃ';

  @override
  String get notifGenericBody => 'ምን እንደተለወጠ ለማየት ትዕዛዙን ይክፈቱ።';

  @override
  String get notifPaymentConfirmedTitle => 'ክፍያዎ ደርሷል';

  @override
  String get notifPaymentConfirmedBody =>
      'የከፈሉት ገንዘብ በጥንቃቄ ተይዟል። ገበሬው መልስ ሲሰጡ እናሳውቅዎታለን።';

  @override
  String get notifOrderRequestTitle => 'አዲስ ትዕዛዝ';

  @override
  String notifOrderRequestBody(String buyer) {
    return '$buyer ከፍለዋል፤ ገንዘቡ እስከ ርክክብ በጥንቃቄ ይቆያል። እባክዎ ይቀበሉ ወይም ውድቅ ያድርጉ።';
  }

  @override
  String get notifFarmerAcceptedTitle => 'ገበሬው ተቀብለዋል';

  @override
  String notifFarmerAcceptedBody(String farmer) {
    return '$farmer ትዕዛዝዎን ተቀብለዋል። አሁን የጭነት መኪና ሹፌሩን እየጠየቅን ነው።';
  }

  @override
  String get notifTransportRequestTitle => 'የማጓጓዝ ጥያቄ';

  @override
  String notifTransportRequestBody(String farmer) {
    return '$farmer በጉዞዎ ላይ ያለ ትዕዛዝ ተቀብለዋል። እባክዎ ማጓጓዙን ይቀበሉ ወይም ውድቅ ያድርጉ።';
  }

  @override
  String get notifOrderConfirmedTitle => 'ትዕዛዙ ተረጋግጧል';

  @override
  String get notifOrderConfirmedBody => 'ሁሉም ወገኖች በትዕዛዙ ተስማምተዋል።';

  @override
  String get notifOrderRejectedTitle => 'ትዕዛዙ ውድቅ ሆኗል';

  @override
  String notifOrderRejectedBody(String farmer) {
    return '$farmer ትዕዛዝዎን አልተቀበሉም። ገንዘብዎ ይመለስልዎታል።';
  }

  @override
  String get notifTransportFailedTitle => 'ማጓጓዣ አልተገኘም';

  @override
  String get notifTransportFailedBody =>
      'የጭነት መኪና ሹፌሩ ትዕዛዝዎን ማጓጓዝ አልቻለም። እባክዎ ይወስኑ፤ ሰርዘው ገንዘብዎን ሙሉ በሙሉ ማስመለስ ይችላሉ።';

  @override
  String get notifTransportFailedKeepCropsTitle => 'ማጓጓዣው ቀርቷል';

  @override
  String get notifTransportFailedKeepCropsBody =>
      'የዚህ ትዕዛዝ የጭነት መኪና ሹፌር አቋርጠዋል። ገዢው እስኪወስኑ ድረስ እባክዎ ሰብሉን ይያዙ።';

  @override
  String get notifRequestExpiredTitle => 'ጥያቄው ተዘግቷል';

  @override
  String get notifRequestExpiredBody => 'በጊዜው መልስ ስላልተሰጠ ጥያቄው ተዘግቷል።';

  @override
  String get notifRequestOnHoldTitle => 'ጥያቄው ለጊዜው ቆሟል';

  @override
  String get notifRequestOnHoldBody =>
      'ለዚህ ትዕዛዝ ማጓጓዣ አልተገኘም። ገዢው እየወሰኑ ስለሆነ አሁን መልስ መስጠት አያስፈልግዎትም።';

  @override
  String get notifOrderCancelledTitle => 'ትዕዛዙ ተሰርዟል';

  @override
  String get notifOrderCancelledBody => 'ትዕዛዙ ተሰርዟል። የተያዘ ገንዘብ ካለ ለገዢው ይመለሳል።';

  @override
  String get notifOrderExpiredUnpaidTitle => 'ትዕዛዙ ተዘግቷል';

  @override
  String get notifOrderExpiredUnpaidBody =>
      'ትዕዛዝዎ በጊዜው ስላልተከፈለ ተዘግቷል። አዲስ ትዕዛዝ ማስገባት ይችላሉ።';

  @override
  String get notifCommissionChangedTitle => 'የትዕዛዙ ጠቅላላ ዋጋ ተቀይሯል';

  @override
  String notifCommissionChangedBody(String rate, String total) {
    return 'የዚህ ትዕዛዝ የመድረክ ኮሚሽን አሁን $rate ነው። አዲሱ ጠቅላላ፦ $total። እስካሁን ምንም አልተከፈለም።';
  }

  @override
  String get notifCommissionChangedBodyNoTotal =>
      'የዚህ ትዕዛዝ የመድረክ ኮሚሽን ተቀይሯል። ከመክፈልዎ በፊት አዲሱን ጠቅላላ ለማየት ትዕዛዙን ይክፈቱ።';

  @override
  String get notifPaymentFailedTitle => 'ክፍያው አልተሳካም';

  @override
  String get notifPaymentFailedBody => 'ክፍያዎ አልተሳካም። እባክዎ እንደገና ይሞክሩ።';

  @override
  String get notifRequestReminderTitle => 'መልስዎ ያስፈልጋል';

  @override
  String get notifRequestReminderBody => 'ይህ ትዕዛዝ መልስዎን እየጠበቀ ነው።';

  @override
  String get notifPickupOverdueTitle => 'ሰብሉ በጊዜው አልተነሳም';

  @override
  String get notifPickupOverdueBody =>
      'ትዕዛዝዎ በጊዜው አልተነሳም። ሙሉ ገንዘብ ማስመለስን ጨምሮ አማራጮችዎን ለማየት ይክፈቱት።';

  @override
  String get notifPickupMissedTitle => 'የመጫኛ ጊዜው አልፏል';

  @override
  String get notifPickupMissedBody =>
      'ትዕዛዙ በጊዜው አልተነሳም። ገዢው አሁን ሰርዘው ገንዘባቸውን ማስመለስ ይችላሉ።';

  @override
  String get notifDeliveryScheduledTitle => 'ማጓጓዣ ተዘጋጅቷል';

  @override
  String notifDeliveryScheduledBody(String trucker) {
    return '$trucker ትዕዛዙን ያጓጉዛሉ።';
  }

  @override
  String get notifBuyerCollectingTitle => 'ገዢው ሊወስዱ ይመጣሉ';

  @override
  String notifBuyerCollectingBody(String buyer) {
    return '$buyer ትዕዛዙን ከእርስዎ ይወስዳሉ። እባክዎ ሰብሉን ያዘጋጁ።';
  }

  @override
  String get notifPickedUpTitle => 'ሰብሉ ተነስቷል';

  @override
  String get notifPickedUpBody => 'ትዕዛዝዎ ከገበሬው ተነስቷል።';

  @override
  String get notifHandoffRecordedTitle => 'ርክክቡ ተመዝግቧል';

  @override
  String get notifHandoffRecordedBody =>
      'ርክክቡ ተመዝግቧል። ገዢው ሰብሉን ከተረከቡ በኋላ ይከፈልዎታል።';

  @override
  String get notifInTransitTitle => 'በመንገድ ላይ ነው';

  @override
  String get notifInTransitBody => 'ትዕዛዝዎ ወደ እርስዎ በመንገድ ላይ ነው።';

  @override
  String get notifTruckNearbyTitle => 'የጭነት መኪናው ቀርቧል';

  @override
  String notifTruckNearbyBody(String trucker) {
    return '$trucker ከእርስዎ ከ5 ኪ.ሜ ባነሰ ርቀት ላይ ናቸው። እባክዎ ሰብሉን ለመረከብ ይዘጋጁ።';
  }

  @override
  String get notifDeliveredTitle => 'ትዕዛዝዎ ደርሷል';

  @override
  String get notifDeliveredBody =>
      'ትዕዛዝዎ ደርሷል። ችግር ካለ ጊዜው ከማለቁ በፊት ያሳውቁ፤ ካልሆነ ገበሬው ይከፈላቸዋል።';

  @override
  String get notifDeliveredPayoutPendingTitle => 'ደርሷል፤ ክፍያዎ ይመጣል';

  @override
  String get notifDeliveredPayoutPendingBody =>
      'ትዕዛዙ ደርሷል። የገዢው የ48 ሰዓት ማረጋገጫ ካለቀ በኋላ ክፍያዎ ይላካል።';

  @override
  String get notifOrderSettledTitle => 'ትዕዛዙ ተጠናቋል';

  @override
  String get notifOrderSettledBody => 'ትዕዛዙ ተጠናቋል፤ ሁሉም ተከፍሏቸዋል። እናመሰግናለን።';

  @override
  String get notifRefundSentTitle => 'ገንዘብዎ ተመልሷል';

  @override
  String get notifRefundSentBody => 'ተመላሽ ገንዘብዎ ተልኮልዎታል።';

  @override
  String get notifPayoutSentTitle => 'ክፍያ ተልኳል';

  @override
  String get notifPayoutSentBody => 'ክፍያዎ ተልኮልዎታል። እናመሰግናለን።';

  @override
  String get notifPayoutBlockedTitle => 'ክፍያዎ ቆሟል';

  @override
  String notifPayoutBlockedBody(String hint) {
    return 'ክፍያዎ እየጠበቀ ነው። $hint';
  }

  @override
  String get notifPayoutProcessingTitle => 'ክፍያዎ እየተሰራ ነው';

  @override
  String get notifPayoutProcessingBody =>
      'ቡድናችን ክፍያዎን በእጅ እየላከ ነው። ጥቂት ቀናት ሊወስድ ይችላል።';

  @override
  String get notifDisputeOpenedTitle => 'ችግር ሪፖርት ተደርጓል';

  @override
  String get notifDisputeOpenedBody =>
      'ትዕዛዝዎ ላይ ችግር ሪፖርት ተደርጓል። ቡድናችን እስኪወስን ድረስ ገንዘቡ ተይዞ ይቆያል።';

  @override
  String get notifDisputeReceivedTitle => 'ሪፖርትዎ ደርሶናል';

  @override
  String get notifDisputeReceivedBody =>
      'ሪፖርትዎ ደርሶናል። ቡድናችን እስኪወስን ድረስ ገንዘቡ ተይዞ ይቆያል።';

  @override
  String get notifDisputeResolvedTitle => 'ውሳኔ ተሰጥቷል';

  @override
  String get notifUnderReviewTitle => 'ክፍያው እየተገመገመ ነው';

  @override
  String get notifUnderReviewBody =>
      'የትዕዛዝዎ ክፍያ በቡድናችን እየተመረመረ ነው። ሲጠናቀቅ እናሳውቅዎታለን።';

  @override
  String get notifDisputeResolvedFarmerWins => 'ቡድናችን ወስኗል፤ ገንዘቡ ለገበሬው ይከፈላል።';

  @override
  String get notifDisputeResolvedBuyerWins => 'ቡድናችን ወስኗል፤ ገንዘቡ ለገዢው ይመለሳል።';

  @override
  String get notifDisputeResolvedBody =>
      'ቡድናችን ሪፖርት በተደረገው ችግር ላይ ወስኗል። ዝርዝሩን ለማየት ትዕዛዙን ይክፈቱ።';

  @override
  String get notifPayoutHintFayda => 'እባክዎ በመተግበሪያው የፋይዳ መታወቂያዎን ያረጋግጡ።';

  @override
  String get notifPayoutHintPhone => 'እባክዎ በመተግበሪያው ስልክ ቁጥርዎን ያረጋግጡ።';

  @override
  String get notifPayoutHintProfile => 'እባክዎ በመተግበሪያው መገለጫዎን ያሟሉ።';

  @override
  String get notifPayoutHintOther => 'ምን እንደሚያስፈልግ ለማየት መተግበሪያውን ይክፈቱ።';

  @override
  String get clockSetting => 'የሰዓት አቆጣጠር';

  @override
  String get clockAuto => 'ራስ-ሰር';

  @override
  String get clockAutoHint => 'የመተግበሪያውን ቋንቋ ይከተላል';

  @override
  String get clockEthiopian => 'የኢትዮጵያ';

  @override
  String get clockInternational => 'ዓለም አቀፍ (24 ሰዓት)';

  @override
  String clockNight(String time) {
    return 'ከሌሊቱ $time';
  }

  @override
  String clockMorning(String time) {
    return 'ከጠዋቱ $time';
  }

  @override
  String clockDay(String time) {
    return 'ከቀኑ $time';
  }

  @override
  String clockEvening(String time) {
    return 'ከምሽቱ $time';
  }

  @override
  String get liveTripNotificationTitle => 'የመኪናው ቦታ እየተጋራ ነው';

  @override
  String get liveTripNotificationText =>
      'በዚህ ጉዞ ያሉ ገዥዎችና ገበሬዎች መኪናው የት እንዳለ ያያሉ። ከመጨረሻው ርክክብ በኋላ ማጋራቱ ይቆማል።';

  @override
  String get liveTripNotificationChannel => 'የጉዞ ቦታ';

  @override
  String get liveTripConsentTitle => 'መኪናው የት እንዳለ ይጋራ?';

  @override
  String get liveTripConsentLede =>
      'መኪናውን ማየት የሚችሉ ገዥዎችና ገበሬዎች ያነሰ ይጨነቃሉ፤ በሚነዱበት ጊዜም ያነሰ ይደውሉልዎታል።';

  @override
  String get liveTripConsentWhoTitle => 'ማን ያየዋል';

  @override
  String get liveTripConsentWhoText =>
      'በዚህ ጉዞ ላይ ያለው የእያንዳንዱ ትዕዛዝ ገዥና ገበሬ፣ እያንዳንዳቸው ለራሳቸው ትዕዛዝ ብቻ። ሌሎች ሹፌሮችና ጉዞዎችን የሚመለከቱ ገዥዎች በፍጹም አያዩትም።';

  @override
  String get liveTripConsentOftenTitle => 'ምን ያህል ጊዜ';

  @override
  String get liveTripConsentOftenText =>
      'በሰዓት አንድ ጊዜ ገደማ እና በእያንዳንዱ የኪዩአር ቅኝት። ወደ ማውረጃ ቦታ ሲቀርቡ በየ15 ደቂቃው።';

  @override
  String get liveTripConsentStopsTitle => 'መቼ ይቆማል';

  @override
  String get liveTripConsentStopsText =>
      'በዚህ ጉዞ ላይ የመጨረሻው ርክክብ ሲጠናቀቅ በራሱ ይቆማል። በማንኛውም ጊዜ ለአፍታ ማቆም ይችላሉ።';

  @override
  String get liveTripConsentDataTitle => 'ውሂብ';

  @override
  String get liveTripConsentDataText =>
      'በቀን 170 KB ገደማ። ኔትወርክ ከሌለ የቦታ ሪፖርቶች ስልኩ ላይ ይቆያሉ፤ በኋላ ይላካሉ።';

  @override
  String get liveTripConsentAndroidNote => 'ማጋራቱ በርቶ ሳለ አንድሮይድ ማሳወቂያ ያሳያል።';

  @override
  String get liveTripConsentWebNote =>
      'በድር ላይ የቦታ ሪፖርቶች የሚላኩት ይህ ገጽ ክፍት ሲሆን ብቻ ነው።';

  @override
  String get liveTripConsentShare => 'የጉዞ ቦታን አጋራ';

  @override
  String get liveTripConsentDecline => 'አሁን አይደለም፣ ቅኝት ብቻ';

  @override
  String get liveTripSharingStarted => 'ለዚህ ጉዞ የመኪናው ቦታ እየተጋራ ነው።';

  @override
  String get liveTripScansOnlyChosen =>
      'ለዚህ ጉዞ ቅኝት ብቻ። ከጉዞ ሁኔታ ገጽ አሁንም ማጋራት ይችላሉ።';

  @override
  String get tripModeTitle => 'የጉዞ ሁኔታ';

  @override
  String get tripModeOpen => 'ጉዞውን ክፈት';

  @override
  String tripModeOrders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ትዕዛዞች',
      one: '1 ትዕዛዝ',
    );
    return '$_temp0';
  }

  @override
  String get tripModeSharingLive => 'ቦታዎ እየተጋራ ነው';

  @override
  String tripModeLastCheckIn(String time) {
    return 'የመጨረሻ ሪፖርት $time';
  }

  @override
  String get tripModeNoCheckInYet => 'እስካሁን ሪፖርት የለም';

  @override
  String tripModeNextBy(String time) {
    return 'ቀጣዩ $time ላይ';
  }

  @override
  String get tripModePrivacy => 'እያንዳንዱ ገዥና ገበሬ የሚያየው የራሱን ትዕዛዝ ክፍል ብቻ ነው።';

  @override
  String get tripModePause => 'ለአፍታ አቁም';

  @override
  String get tripModeCheckInNow => 'አሁን ሪፖርት አድርግ';

  @override
  String get tripModePausedTitle => 'ማጋራቱ ለአፍታ ቆሟል';

  @override
  String tripModePausedUntil(String time) {
    return '$time ላይ በራሱ ይመለሳል';
  }

  @override
  String get tripModeResume => 'አሁን ቀጥል';

  @override
  String get tripModeScansOnlyTitle => 'ቅኝት ብቻ';

  @override
  String get tripModeScansOnlyText =>
      'ቦታዎ አይጋራም። የኪዩአር ቅኝቶች አሁንም ማንሳትንና ማድረስን ይመዘግባሉ።';

  @override
  String get tripModeEndedTitle => 'ማጋራቱ አብቅቷል';

  @override
  String get tripModeEndedText => 'በዚህ ጉዞ ላይ ያሉ ሁሉም ርክክቦች ስለተጠናቀቁ ማጋራቱ ቆሟል።';

  @override
  String get tripModeNoTrip =>
      'በመንገድ ላይ ያለ ጉዞ የለም። የጉዞ ሁኔታ የሚጀምረው በመጀመሪያው የማንሳት ቅኝት ነው።';

  @override
  String get tripModeNextPickup => 'ቀጣይ ማቆሚያ: ማንሳት';

  @override
  String get tripModeNextDropoff => 'ቀጣይ ማቆሚያ: ማውረድ';

  @override
  String get tripModeArrived => 'ደርሻለሁ';

  @override
  String get tripModeStops => 'ማቆሚያዎች';

  @override
  String tripModeStopPickup(String name) {
    return 'ማንሳት: $name';
  }

  @override
  String tripModeStopDropoff(String name) {
    return 'ማውረድ: $name';
  }

  @override
  String tripModeScannedAt(String time) {
    return '$time ላይ ተቃኝቷል';
  }

  @override
  String tripModeDeliveredAt(String time) {
    return '$time ላይ ደርሷል';
  }

  @override
  String get tripModeNextLabel => 'ቀጣይ';

  @override
  String get tripModePayTitle => 'የዚህ ጉዞ ክፍያዎ';

  @override
  String get tripModePayNote => 'ከእያንዳንዱ ማውረድ 48 ሰዓት በኋላ ይከፈላል';

  @override
  String get tripModeCheckInSaved => 'ሪፖርቱ ተቀምጧል።';

  @override
  String get tripModeNoFix =>
      'አሁን ቦታ ማግኘት አልተቻለም። የቦታ አገልግሎት መብራቱን አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String get tripModeLocationOff => 'የቦታ አገልግሎት ጠፍቷል። ያብሩት፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get tripModeLocationNotAllowed =>
      'የቦታ ፈቃድ አልተሰጠም። እንደገና ይሞክሩ እና ይፍቀዱ።';

  @override
  String get tripModeLocationBlocked =>
      'ለዚህ መተግበሪያ የቦታ ፈቃድ ተከልክሏል። በመተግበሪያው ቅንብሮች ውስጥ ይፍቀዱ፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get tripModeLocationBlockedWeb =>
      'ለዚህ ድረ ገጽ የቦታ ፈቃድ ተከልክሏል። በአሳሹ የድረ ገጽ ቅንብሮች ውስጥ ይፍቀዱ፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get tripModeNotSharing => 'ይህ ጉዞ ቦታውን አያጋራም።';

  @override
  String get tripBookingsLoadFailed => 'የዚህን ጉዞ ቦታ ማስያዣዎች መጫን አልተቻለም።';

  @override
  String get tripModeLoadFailed => 'የዚህን ጉዞ ማቆሚያዎች መጫን አልተቻለም።';

  @override
  String get tripModeOfflineTitle => 'እዚህ ኔትወርክ የለም';

  @override
  String tripModeOfflineWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ሪፖርቶች ስልኩ ላይ እየጠበቁ ነው። ኔትወርክ ሲመለስ በራሳቸው ይላካሉ።',
      one: '1 ሪፖርት ስልኩ ላይ እየጠበቀ ነው። ኔትወርክ ሲመለስ በራሱ ይላካል።',
      zero: 'ሪፖርቶች ስልኩ ላይ ይቆያሉ፤ ኔትወርክ ሲመለስ በራሳቸው ይላካሉ።',
    );
    return '$_temp0';
  }

  @override
  String get tripModeCardTitle => 'በመንገድ ላይ ያለ ጉዞ';

  @override
  String get pauseSheetTitle => 'ማጋራቱን ለአፍታ ላቁም?';

  @override
  String get pauseSheetText =>
      'ለእረፍት ወይም ለሌሊት። ገዥዎችና ገበሬዎች ማጋራቱ መቆሙንና መቼ እንደሚመለስ ያያሉ።';

  @override
  String get pauseSheetFor => 'ለምን ያህል ጊዜ';

  @override
  String get pauseSheet15 => '15 ደቂቃ';

  @override
  String get pauseSheet30 => '30 ደቂቃ';

  @override
  String get pauseSheet60 => '1 ሰዓት';

  @override
  String pauseSheetOvernight(String time) {
    return 'ሌሊቱን ሙሉ፣ $time ድረስ';
  }

  @override
  String pauseSheetBackAt(String time) {
    return '$time ላይ ይመለሳል';
  }

  @override
  String get pauseSheetNote => 'ማጋራቱ በራሱ ይመለሳል። የኪዩአር ቅኝቶች አሁንም ቦታቸውን ይመዘግባሉ።';

  @override
  String get pauseSheetConfirm => 'ማጋራቱን ለአፍታ አቁም';

  @override
  String get pauseSheetKeep => 'ማጋራቱን ቀጥል';

  @override
  String get sharingDefaultSetting => 'የጉዞ ቦታ';

  @override
  String get sharingDefaultHint =>
      'በጉዞ የመጀመሪያ የማንሳት ቅኝት ላይ የሚሆነው። የእያንዳንዱ ትዕዛዝ ገዥና ገበሬ መኪናውን እስከ ርክክባቸው ድረስ ያያሉ።';

  @override
  String get sharingDefaultAsk => 'በየጉዞው ጠይቀኝ';

  @override
  String get sharingDefaultShare => 'ሁልጊዜ አጋራ';

  @override
  String get sharingDefaultScansOnly => 'በፍጹም አታጋራ (ቅኝት ብቻ)';

  @override
  String get liveTripTitle => 'የቀጥታ ጉዞ';

  @override
  String get liveTripOnTheRoadNow => 'አሁን በመንገድ ላይ';

  @override
  String get liveTripWaitingForPickup => 'መነሻን በመጠበቅ ላይ';

  @override
  String get liveTripMapStartsAtPickup => 'ሹፌሩ የገበሬውን ኪዩአር ኮድ ሲቃኙ ካርታው ይታያል።';

  @override
  String liveTripDurationMinutes(int minutes) {
    return '$minutes ደቂቃ';
  }

  @override
  String liveTripDurationHours(int hours, int minutes) {
    return '$hours ሰዓት $minutes ደቂቃ';
  }

  @override
  String liveTripAgo(String duration) {
    return 'ከ$duration በፊት';
  }

  @override
  String get liveTripJustNow => 'አሁን';

  @override
  String liveTripCheckedInAgo(String duration) {
    return 'ከ$duration በፊት ሪፖርት አድርጓል';
  }

  @override
  String get liveTripCheckedInJustNow => 'አሁን ሪፖርት አድርጓል';

  @override
  String liveTripNoCheckInFor(String duration) {
    return 'ለ$duration ሪፖርት የለም';
  }

  @override
  String get liveTripPaused => 'ቆሟል';

  @override
  String liveTripUntil(String time) {
    return 'እስከ $time';
  }

  @override
  String get liveTripScansOnly => 'ስካን ብቻ';

  @override
  String get liveTripScansOnlyChip => 'ቦታው አልተጋራም';

  @override
  String get liveTripSharingEnded => 'ማጋራቱ በማድረሻው ጊዜ አብቅቷል';

  @override
  String get liveTripStatusOnTheRoad => 'በመጓጓዣ ላይ';

  @override
  String get liveTripStatusArriving => 'እየደረሰ ነው';

  @override
  String liveTripArrivingAt(String place) {
    return '$place የሚደርስበት';
  }

  @override
  String get liveTripArrivalWindow => 'የሚደርስበት ጊዜ';

  @override
  String liveTripKmToGo(String km) {
    return '$km ኪ.ሜ ገደማ ቀርቷል፣ ከመጨረሻው ሪፖርት';
  }

  @override
  String get liveTripWholeRoute => 'ሙሉ መንገዱን አሳይ';

  @override
  String get liveTripNearTruck => 'መኪናው አካባቢ';

  @override
  String get liveTripZoomIn => 'አጉላ';

  @override
  String get liveTripZoomOut => 'አሳንስ';

  @override
  String get liveTripViewPhoto => 'ፎቶውን ይመልከቱ';

  @override
  String get liveTripLegendLabel => 'የካርታ መፍቻ';

  @override
  String get liveTripLegendDriven => 'የተጓዘው';

  @override
  String get liveTripLegendAhead => 'የቀረው መንገድ';

  @override
  String get liveTripLegendTruck => 'መኪናው እዚህ አካባቢ ነው';

  @override
  String get liveTripCall => 'ይደውሉ';

  @override
  String liveTripNothingToDoWindow(String time) {
    return 'ምንም ማድረግ አይጠበቅብዎትም። ችግር ካላሳወቁ በስተቀር ክፍያው የማጣሪያ ጊዜው ሲያበቃ፣ $time፣ ይለቀቃል።';
  }

  @override
  String liveTripFarmerNothingToDo(String buyer) {
    return 'አሁን ምንም ማድረግ አይጠበቅብዎትም። $buyer መረከቡን ማረጋገጥ አለበት። ከዚያ የ48 ሰዓት የማጣሪያ ጊዜ ያልፋል፣ ገንዘቡም ለእርስዎ ይከፈላል።';
  }

  @override
  String liveTripFarmerNothingToDoWindow(String time) {
    return 'ምንም ማድረግ አይጠበቅብዎትም። ገዢው ችግር ካላሳወቀ በስተቀር የማጣሪያ ጊዜው ሲያበቃ፣ $time፣ ይከፈልዎታል።';
  }

  @override
  String liveTripNextScanAt(String place) {
    return 'ቀጣይ፦ $place ላይ የሹፌሩን ኪዩአር ይቃኛሉ።';
  }

  @override
  String get liveTripNextScan => 'ቀጣይ፦ መኪናው ሲደርስ የሹፌሩን ኪዩአር ይቃኛሉ።';

  @override
  String liveTripQuintalsCount(String count) {
    return '$count ኩንታል';
  }

  @override
  String get delivOpenMap => 'ካርታ ክፈት';

  @override
  String get delivOpen => 'ክፈት';

  @override
  String delivNothingToDoReleased(String time) {
    return 'ምንም ማድረግ አይጠበቅብዎትም። ችግር ካላሳወቁ በስተቀር ክፍያው ከ$time በኋላ ይለቀቃል።';
  }

  @override
  String delivNothingToDoPaid(String time) {
    return 'ምንም ማድረግ አይጠበቅብዎትም። ገዢው ችግር ካላሳወቀ በስተቀር ከ$time በኋላ ይከፈልዎታል።';
  }

  @override
  String get delivEmptyTitle => 'እስካሁን በመንገድ ላይ ያለ ነገር የለም';

  @override
  String get delivEmptyBodyBuyer =>
      'ሹፌር ከትዕዛዞችዎ አንዱን ሲያነሳ መኪናውን እዚህ መከታተል ይችላሉ።';

  @override
  String get delivEmptyBodyFarmer =>
      'ሹፌር ከሰብሎችዎ አንዱን ሲያነሳ መኪናውን እዚህ መከታተል ይችላሉ።';

  @override
  String get delivEmptyBodyTrucker => 'ጭነት ሲያነሱ ማድረሻው እዚህ ይታያል።';

  @override
  String get delivEmptyFindCrops => 'ሰብል ፈልግ';

  @override
  String get delivEmptySeeOrders => 'ትዕዛዞቼን አሳይ';

  @override
  String get delivEmptySeeTrips => 'ጉዞዎቼን አሳይ';

  @override
  String get liveTripWiderWindow => 'ሰፊ የጊዜ ክልል፤ ለተወሰነ ጊዜ ሪፖርት አልመጣም';

  @override
  String get liveTripNoEta => 'የሚደርስበት ግምት ገና የለም';

  @override
  String get liveTripStepAgreed => 'ተስማምተዋል';

  @override
  String get liveTripStepPickedUp => 'ተነስቷል';

  @override
  String liveTripEscrowNote(String amount) {
    return '$amountዎ የሹፌሩን ኪዩአር ኮድ እስኪቃኙ ድረስ በኢስክሮ ይቆያል።';
  }

  @override
  String get liveTripEscrowNoteNoAmount =>
      'ገንዘብዎ የሹፌሩን ኪዩአር ኮድ እስኪቃኙ ድረስ በኢስክሮ ይቆያል።';

  @override
  String liveTripLateNote(String trucker) {
    return 'በዚህ መንገድ ላይ ኔትወርክ ላይኖር ይችላል። በ$trucker ስልክ ላይ የተቀመጡ ሪፖርቶች ስልኩ ሲገናኝ ይታያሉ።';
  }

  @override
  String liveTripPausedNote(String trucker, String time) {
    return '$trucker ለእረፍት ማጋራቱን አቁመዋል። $time ላይ በራሱ እንደገና ይጀምራል።';
  }

  @override
  String liveTripScansOnlyNote(String trucker) {
    return '$trucker የመኪናውን ቦታ ላለማጋራት መርጠዋል። የኪዩአር ስካኖቹ አሁንም መነሻውንና ማድረሻውን ይመዘግባሉ።';
  }

  @override
  String liveTripOfflineNote(String time) {
    return 'ከመስመር ውጭ ነዎት። ይህ ከ$time የተቀመጠ ካርታ ነው፤ ሲገናኙ ይዘምናል።';
  }

  @override
  String get liveTripOfflineNoMap => 'ከመስመር ውጭ ነዎት። ካርታው ሲገናኙ ይታያል።';

  @override
  String get liveTripUnavailable => 'ካርታው አሁን ሊዘምን አልቻለም።';

  @override
  String get liveTripNotFound => 'ይህ ጉዞ አልተገኘም።';

  @override
  String get liveTripTripLogLink => 'የጉዞ መዝገብ እና ትዕዛዝ';

  @override
  String liveTripCheckIns(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ሪፖርቶች',
      one: '1 ሪፖርት',
    );
    return '$_temp0';
  }

  @override
  String get liveTripTripLogTitle => 'የጉዞ መዝገብ';

  @override
  String liveTripKm(String km) {
    return '$km ኪ.ሜ';
  }

  @override
  String get liveTripStatDone => 'ተጉዟል';

  @override
  String get liveTripStatToGo => 'ቀርቷል';

  @override
  String get liveTripStatOnTheRoad => 'በጉዞ ላይ';

  @override
  String get liveTripStatDriven => 'ተነድቷል';

  @override
  String get liveTripStatCheckIns => 'ሪፖርቶች';

  @override
  String get liveTripCheckInCadence => 'ሪፖርቶች በየሰዓቱ ገደማ';

  @override
  String get liveTripLogPickup => 'ተነስቷል፤ የገበሬው ኪዩአር ተቃኝቷል';

  @override
  String get liveTripLogHourly => 'የሰዓት ሪፖርት';

  @override
  String get liveTripLogNearStop => 'በማቆሚያ አቅራቢያ ሪፖርት';

  @override
  String get liveTripLogManual => 'ሹፌሩ ሪፖርት አድርገዋል';

  @override
  String get liveTripLogArrived => 'ሹፌሩ ማቆሚያ ደርሰዋል';

  @override
  String get liveTripLogStart => 'ማጋራት ተጀመረ';

  @override
  String get liveTripLogOtherStop => 'የዚህ መኪና ሌላ ማቆሚያ';

  @override
  String get liveTripLogCheckIn => 'ሪፖርት';

  @override
  String get liveTripLogPaused => 'ማጋራት ቆሟል';

  @override
  String get liveTripLogLatest => 'የመጨረሻ';

  @override
  String get liveTripCheckInsTitle => 'ሪፖርቶች';

  @override
  String get liveTripAboutEveryHour => 'በየሰዓቱ ገደማ';

  @override
  String get liveTripLogNext => 'ቀጣይ';

  @override
  String get liveTripLogThen => 'ከዚያ';

  @override
  String liveTripLogSentLateUntil(String time) {
    return 'ዘግይቶ ደርሷል፣ እስከ $time ኔትወርክ አልነበረም';
  }

  @override
  String get liveTripExpectedToday => 'ዛሬ ይጠበቃል';

  @override
  String get liveTripLogSentLate => 'ዘግይቶ ደርሷል፤ ኔትወርክ አልነበረም';

  @override
  String get liveTripLogPassed => 'ታልፏል';

  @override
  String get liveTripLogAhead => 'ወደፊት';

  @override
  String get liveTripLogYourDropoff => 'የእርስዎ መረከቢያ፤ እዚህ የሹፌሩን ኪዩአር ይቃኛሉ';

  @override
  String get liveTripPickupProof => 'የመነሻ ማረጋገጫ';

  @override
  String get liveTripDropoffProof => 'የመረከቢያ ማረጋገጫ';

  @override
  String liveTripQrScannedAt(String time) {
    return 'ኪዩአር የተቃኘው $time';
  }

  @override
  String get liveTripGpsRecorded => 'ጂፒኤስ ተመዝግቧል';

  @override
  String get liveTripInEscrow => 'በኢስክሮ';

  @override
  String liveTripPayoutNote(String farmer, String farmerAmount, String trucker,
      String truckerAmount) {
    return 'ማድረሻውን ካረጋገጡ ከ48 ሰዓት በኋላ $farmer $farmerAmount፣ $trucker ደግሞ $truckerAmount ይከፈላቸዋል።';
  }

  @override
  String liveTripPayoutNoteFarmerOnly(String farmer, String amount) {
    return 'ማድረሻውን ካረጋገጡ ከ48 ሰዓት በኋላ $farmer $amount ይከፈላቸዋል።';
  }

  @override
  String get liveTripHelpTitle => 'በመንገድ ላይ ችግር አለ?';

  @override
  String liveTripHelpBody(String trucker, String farmer) {
    return 'የተነሳ ትዕዛዝ ከእንግዲህ ሊሰረዝ አይችልም። አሁን $truckerን ወይም $farmerን ያነጋግሩ። ከደረሰ በኋላ ችግር ለማሳወቅ 48 ሰዓት አለዎት፤ ጉዳዩ እስኪፈታ ገንዘቡ ይጠብቃል።';
  }

  @override
  String liveTripMessageParty(String name) {
    return 'ለ$name መልእክት ይላኩ';
  }

  @override
  String liveTripPrivacyNote(String farmer) {
    return 'ይህ መኪና የት እንዳለ የሚያዩት እርስዎና $farmer ብቻ ናቸው፤ ከመነሻው እስከ ማድረሻዎ ድረስ። ሌሎች ማቆሚያዎች ፈጽሞ አይጠቀሱም።';
  }

  @override
  String get liveTripGreyRingsNote =>
      'ግራጫ ቀለበቶቹ የዚህ መኪና ሌሎች ማቆሚያዎች ናቸው። ስማቸው ፈጽሞ አይገለጽም።';

  @override
  String get liveTripArrivingTitle => 'መኪናው እየደረሰ ነው';

  @override
  String liveTripArrivingMinutes(String trucker, int minutes) {
    return '$trucker $minutes ደቂቃ ገደማ ቀርቷቸዋል';
  }

  @override
  String liveTripArrivingNear(String trucker) {
    return '$trucker ከ5 ኪ.ሜ ባነሰ ርቀት ላይ ናቸው';
  }

  @override
  String liveTripKmFromDropoff(String km) {
    return 'ከመረከቢያው $km ኪ.ሜ';
  }

  @override
  String get liveTripBeforeYouScan => 'ከመቃኘትዎ በፊት';

  @override
  String get liveTripCheckCount => 'ጆንያዎቹን ይቁጠሩ፤ ጠቅላላ ክብደቱን ያረጋግጡ';

  @override
  String get liveTripCheckQuality => 'ሰብሉ ደረቅና ንጹሕ መሆኑን ያረጋግጡ';

  @override
  String get liveTripCheckWeigh => 'ከተቻለ ጥቂት ጆንያዎችን ይመዝኑ';

  @override
  String liveTripScanConfirmsNote(String farmer, String trucker) {
    return 'መቃኘት ማድረሻውን ያረጋግጣል። ችግር ካላሳወቁ በቀር $farmer እና $trucker ከ48 ሰዓት የማጣሪያ ጊዜ በኋላ ይከፈላቸዋል።';
  }

  @override
  String get liveTripScanDriversQr => 'የሹፌሩን ኪዩአር ይቃኙ';

  @override
  String liveTripDeliveredAt(String time) {
    return '$time ደርሷል';
  }

  @override
  String get liveTripEnded => 'ይህ ጉዞ አብቅቷል';

  @override
  String liveTripReportProblemUntil(String time) {
    return 'እስከ $time ችግር ያሳውቁ';
  }

  @override
  String get liveTripHowDidItGo => 'እንዴት ነበር?';

  @override
  String liveTripFarmerTitle(String crop) {
    return '$cropዎ በመንገድ ላይ ነው';
  }

  @override
  String get liveTripFarmerTitleNoCrop => 'ትዕዛዝዎ በመንገድ ላይ ነው';

  @override
  String liveTripFarmerTo(String quantity, String buyer) {
    return '$quantity ለ$buyer';
  }

  @override
  String liveTripArrives(String time) {
    return 'የሚደርስበት $time';
  }

  @override
  String get liveTripYourPayment => 'ክፍያዎ';

  @override
  String get liveTripPayStepPaid => 'ገዢው ከፍለዋል፤ በኢስክሮ ተይዟል';

  @override
  String get liveTripPayStepHandedOver => 'አስረክበዋል፤ ኪዩአር ተቃኝቷል';

  @override
  String get liveTripPayStepBuyerConfirms => 'ገዢው ማድረሻውን ያረጋግጣሉ';

  @override
  String get liveTripPayStepPaidOut => 'የ48 ሰዓት የማጣሪያ ጊዜ፣ ከዚያም ይከፈላል';

  @override
  String get liveTripOrderDetailsLink => 'የትዕዛዝ ዝርዝር፣ ዋጋ እና ሂደት';

  @override
  String get liveTripAfterPickupHint =>
      'ከተነሳ በኋላ መኪናውን በማድረሻዎች ውስጥ በካርታ ላይ ያያሉ።';

  @override
  String orderTripOn(String day) {
    return 'የ$day ጉዞ';
  }

  @override
  String liveTripFrom(String name) {
    return 'ከ$name';
  }

  @override
  String liveTripMapSemantics(String place) {
    return 'የጉዞው ካርታ። መኪናው መጨረሻ የታየው በ$place አቅራቢያ ነው።';
  }

  @override
  String get liveTripMapSemanticsNoPlace => 'የጉዞው ካርታ';

  @override
  String get liveTripYou => 'እርስዎ';

  @override
  String get liveTripDropoff => 'መረከቢያ';

  @override
  String get liveTripPickup => 'መነሻ';

  @override
  String liveTripOnTheRoadSince(String time) {
    return 'ከ$time ጀምሮ በመንገድ ላይ';
  }

  @override
  String get loginEscrowFooter => 'ክፍያዎች በኢስክሮ በደህና ይያዛሉ';

  @override
  String get loginNoAccountRegister => 'አካውንት የለዎትም? ይመዝገቡ';

  @override
  String get otpFaydaNumberNote => 'ይህንን የምንጠይቀው ቁጥሩ ከፋይዳ መዝገብዎ ሲለይ ብቻ ነው።';

  @override
  String get faydaDigitalIdLabel => 'ዲጂታል መታወቂያ';

  @override
  String get faydaVerifiedWith => 'በፋይዳ የተረጋገጠ';

  @override
  String get faydaLegalNameNote => 'ሕጋዊ ስምዎ ከፋይዳ ይመጣል። ማንም በስምዎ መመዝገብ አይችልም።';

  @override
  String registrationStepOf(int current, int total) {
    return 'ደረጃ $current ከ$total';
  }

  @override
  String get registrationRoleNextNote =>
      'ቀጥሎ በፋይዳ ያረጋግጣሉ፣ ከዚያ ዝርዝሮችዎን ያክላሉ። ገበሬዎች የሚና ዝርዝሮችን ደረጃ ይዘላሉ።';

  @override
  String get joinFaydaNeedsInternet => 'ለዚህ ደረጃ ኢንተርኔት ያስፈልጋል።';

  @override
  String get joinWeredaHelper => 'ቦታዎችንና ከተሞችን ይፈልጉ፣ ያለ ኢንተርኔት ይሰራል';

  @override
  String get fromFayda => 'ከፋይዳ';

  @override
  String get placeLicenseHere => 'መንጃ ፈቃዱን እዚህ ያስቀምጡ';

  @override
  String get retakeLicensePhoto => 'የፈቃድ ፎቶውን እንደገና አንሳ';

  @override
  String get removeLicensePhoto => 'የፈቃድ ፎቶውን አስወግድ';

  @override
  String get totalListingValue => 'ጠቅላላ የዝርዝር ዋጋ';

  @override
  String get checkoutHeldInEscrowNote => 'ርክክቡን እስኪያረጋግጡ ድረስ በኢስክሮ ይያዛል';

  @override
  String get placeOrderEscrowNote =>
      'ገንዘብዎ በደህና ይያዛል። መጀመሪያ ገበሬው፣ ከዚያ ሹፌሩ ይጠየቃሉ።';

  @override
  String get deliveriesSearchHint => 'ሰብል፣ ገበሬ ወይም ሹፌር';

  @override
  String get delivSegmentActive => 'ንቁ';

  @override
  String delivPickupOn(String date) {
    return 'መነሻ $date';
  }

  @override
  String delivDeliveredOn(String date) {
    return '$date ደርሷል';
  }

  @override
  String delivSummaryOnTheRoad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count በመንገድ ላይ',
      one: '1 በመንገድ ላይ',
    );
    return '$_temp0';
  }

  @override
  String delivSummaryWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count መነሻን በመጠበቅ ላይ',
      one: '1 መነሻን በመጠበቅ ላይ',
    );
    return '$_temp0';
  }

  @override
  String delivSummaryCheckWindow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count በማረጋገጫ ጊዜ ውስጥ',
      one: '1 በማረጋገጫ ጊዜ ውስጥ',
    );
    return '$_temp0';
  }

  @override
  String get delivArrivingCaption => 'በመድረስ ላይ';

  @override
  String delivWaitingForPickupOn(String date) {
    return 'መነሻን በመጠበቅ ላይ $date';
  }

  @override
  String get delivMapStartsAtPickup => 'ካርታው በመነሻ ይጀምራል';

  @override
  String delivReportProblemUntil(String time) {
    return 'እስከ $time ችግር ያሳውቁ';
  }

  @override
  String get savedOnPhoneFirstNote => 'መጀመሪያ በስልክዎ ይቀመጣል፣ ኔትወርክ ሲኖር ይላካል።';

  @override
  String get myCropsPrivacyNote =>
      'ዝርዝሮችዎን እዚህ የሚያዩት እርስዎ ብቻ ነዎት። ገዢዎች በሰብል ፈልግ ውስጥ ያዩዋቸዋል።';

  @override
  String get homeToday => 'ዛሬ';

  @override
  String homeDueToday(String time) {
    return 'እስከ ዛሬ $time';
  }

  @override
  String homeActionMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ተጨማሪ',
      one: '1 ተጨማሪ',
    );
    return '$_temp0';
  }

  @override
  String homeNextDropoffAbout(String place, String time) {
    return 'ቀጣይ፦ ማውረጃ በ$place፣ በግምት $time';
  }

  @override
  String homeNextDropoffIn(String place) {
    return 'ቀጣይ፦ ማውረጃ በ$place';
  }

  @override
  String homeNextPickupIn(String place) {
    return 'ቀጣይ፦ መጫኛ በ$place';
  }

  @override
  String homeNextPickup(String name) {
    return 'ቀጣይ፦ መጫኛ በ$name';
  }

  @override
  String homeNextDropoff(String name) {
    return 'ቀጣይ፦ ማውረጃ በ$name';
  }

  @override
  String get homeTripNoneHint => 'ጉዞ ይለጥፉ፣ ገዢዎች በላዩ ቦታ መያዝ ይችላሉ።';

  @override
  String get homeTripMatchedLine => 'በመጫኛ ቦታ የእያንዳንዱን ገበሬ QR ይቃኙ';

  @override
  String homeTileActiveReserved(int active, int reserved) {
    return '$active ንቁ፣ $reserved የተያዘ';
  }

  @override
  String get homeTileWaitingForYou => 'እርስዎን ይጠብቃል';

  @override
  String get ordersFilterWaitingForYou => 'እርስዎን የሚጠብቁ';

  @override
  String get homeTileHeldInEscrow => 'በኢስክሮ ተይዟል';

  @override
  String get homeTileInTransit => 'በመጓጓዝ ላይ';

  @override
  String get homeTileInProgress => 'በሂደት ላይ';

  @override
  String get homeTileAvailableNow => 'አሁን ይገኛል';

  @override
  String get homeTileBrowseAllTrips => 'ሁሉም የሚነሱ መኪናዎች';

  @override
  String homeRecentLine(String event) {
    return 'የቅርብ፦ $event';
  }

  @override
  String tripPricePerQuintalValue(String price) {
    return 'በኩንታል $price ብር';
  }

  @override
  String createTripRouteDistance(int km) {
    return 'በቀጥታ መስመር በግምት $km ኪ.ሜ፣ በስልክዎ ላይ የተሳለ';
  }

  @override
  String createTripRoutePreviewLabel(String from, String to) {
    return 'ከ$from ወደ $to የመንገድ ቅድመ እይታ';
  }

  @override
  String get createTripSwapRoute => 'መነሻና መድረሻን አቀያይር';

  @override
  String get createTripDriverHint =>
      'ስምዎንና ስልክዎን ከመገለጫዎ መሙላት አልቻልንም። እባክዎ ያስገቡ።';

  @override
  String get tripSpaceTitle => 'በዚህ ጉዞ ላይ ያለ ቦታ';

  @override
  String get invalidCapacityKg => 'አቅም ከ10 እስከ 100,000 ኪግ መሆን አለበት';

  @override
  String get capacityKg => 'አቅም (ኪግ)';

  @override
  String get pricePer100Kg => 'ዋጋ በ100 ኪግ (ብር)';

  @override
  String get perQuintalInParens => '(በኩንታል)';

  @override
  String get quintalInParens => '(ኩንታል)';

  @override
  String tripPricePer100KgValue(String price) {
    return 'በ100 ኪግ $price ብር';
  }

  @override
  String get etbPer100KgShort => 'ብር/100 ኪግ';

  @override
  String tripKgOfKg(String amount, String capacity) {
    return 'ከ$capacity ኪግ $amount';
  }

  @override
  String tripKgLeft(String left) {
    return '$left ኪግ ቀርቷል';
  }

  @override
  String tripKgBooked(String booked, String capacity) {
    return 'ከ$capacity ኪግ $booked ተይዟል';
  }

  @override
  String tripKgFree(String kg) {
    return '$kg ኪግ ክፍት';
  }

  @override
  String get tripYourTurnNote =>
      'መልስ የመስጠት ተራው የእርስዎ ነው። ከተቀበሉ በኋላ መገናኛ ይከፈታል።';

  @override
  String get tripOpenLink => 'ክፈት';

  @override
  String get tripModeCheckInSends => 'አሁን ያሉበትን ቦታ ይልካል።';

  @override
  String tripModeNextDueBy(String time) {
    return 'ቀጣዩ ሪፖርት እስከ $time መላክ አለበት።';
  }

  @override
  String tripModeAboutTime(String time) {
    return '$time ገደማ';
  }

  @override
  String tripModeAboutKm(String km) {
    return '$km ኪ.ሜ ገደማ';
  }

  @override
  String get qrFailedTitle => 'ስካኑ አልሰራም';

  @override
  String get qrFailedNothingLost => 'ምንም አልጠፋም።';

  @override
  String get qrFailedBackToTrip => 'ወደ ጉዞው ተመለስ';

  @override
  String get qrFailedOfflineNote => 'ስካን ማድረግ ያለ ኔትወርክም ይሰራል።';

  @override
  String get qrFailedPickupScan => 'የማንሳት ስካን';

  @override
  String get qrFailedDeliveryScan => 'የማድረሻ ስካን';

  @override
  String get tripBookedTermsNote => 'የተያዙ ጉዞዎች ቀናቸውን፣ ዋጋቸውንና መንገዳቸውን ይይዛሉ።';

  @override
  String get tripScanAtPickupNote =>
      'በጉዞው ቀን፣ በመጫኛ ቦታ የእያንዳንዱን ገበሬ QR ይቃኙ። የቀጥታ ጉዞ በመጀመሪያው ቅኝት ይጀምራል።';

  @override
  String get tripCancelBookedNote =>
      'መሰረዝ የተያዙ ትዕዛዞችን ለገዢዎቻቸው ይመልሳል፤ እነሱም ሙሉ ገንዘባቸው ተመላሽ እንዲሆን መሰረዝ ይችላሉ።';

  @override
  String get tripFindCrops => 'በዚህ መስመር ሰብል ፈልግ';

  @override
  String tripFindCropsNote(String from) {
    return 'በ$from የተመዘገቡ ሰብሎች። አንዱን በዚህ የጭነት መኪና ይዘዙ።';
  }

  @override
  String tripCropsTitle(String from) {
    return 'በ$from ያሉ ሰብሎች';
  }

  @override
  String tripCropsEmpty(String from) {
    return 'አሁን በ$from የተመዘገበ ሰብል የለም';
  }

  @override
  String get tripCropsEmptyHint => 'ገበሬዎች አዲስ ሰብል ሲመዘግቡ እዚህ ይታያል።';

  @override
  String tripCropsFootnote(String from) {
    return 'ይህ የጭነት መኪና በሚነሳበት በ$from የተመዘገቡ ሰብሎች። ይህን መኪና ለመያዝ አንዱን ከትራንስፖርት ጋር ይዘዙ።';
  }

  @override
  String get tripLeftChooseAnother =>
      'ይህ የጭነት መኪና አስቀድሞ ሄዷል። ሌላ የጭነት መኪና ይምረጡ።';

  @override
  String get tripStatusDatePassed => 'ቀኑ አልፏል';

  @override
  String get orderYouReceive => 'የሚደርስዎ';

  @override
  String get orderYourTransportPay => 'የትራንስፖርት ክፍያዎ';

  @override
  String get deliveriesNoSearchMatch => 'በዚያ ስም የሚመሳሰል ርክክብ የለም።';

  @override
  String get farmerRejectRefundNote => 'ገዢው ሙሉ ገንዘቡ ይመለስለታል።';

  @override
  String get farmerAnswerNote =>
      'ከገዢው ጋር ያለው ግንኙነት ሲቀበሉ ይከፈታል። ውድቅ ማድረግ ምክንያቱን ይጠይቃል፣ ገዢውም ገንዘቡ ይመለስለታል።';

  @override
  String get checkoutConfirmItsYouNote =>
      'ከ10,000 ብር በላይ የሆኑ ክፍያዎች ፋይዳ ያስፈልጋቸዋል። ያነሱት የይለፍ ቃልዎን ይጠይቃሉ።';

  @override
  String get checkoutConfirmedWithFayda => 'በፋይዳ ተረጋግጧል';

  @override
  String get checkoutConfirmedWithPassword => 'በይለፍ ቃልዎ ተረጋግጧል';

  @override
  String myCropsOrderedOf(String ordered, String total) {
    return 'ከ$total ኩንታል $ordered ታዝዟል';
  }

  @override
  String myCropsNoOrdersYet(String quantity) {
    return '$quantity ኩንታል፣ እስካሁን ትዕዛዝ የለም';
  }

  @override
  String get homeWelcomeBack => 'እንኳን ደህና መጡ፣';

  @override
  String get homeOpen => 'ክፈት';

  @override
  String get homeTileHeldUntilConfirmed => 'ገዢው መድረሱን እስኪያረጋግጥ ለእርስዎ ተይዟል';

  @override
  String homeTripLoadedKg(String loaded, String capacity) {
    return 'ከ$capacity ኪግ $loaded ተጭኗል';
  }

  @override
  String quintalsOfInParens(String part, String total) {
    return '(ከ$total ኩንታል $part)';
  }

  @override
  String homePaymentsInEscrow(String amount) {
    return '$amount ብር በኢስክሮ';
  }

  @override
  String myCropsOrderedOfKg(String ordered, String total) {
    return 'ከ$total ኪግ $ordered ታዝዟል';
  }

  @override
  String get myCropsNoOrdersShort => 'እስካሁን ትዕዛዝ የለም';

  @override
  String get myCropsEmptyTitle => 'እስካሁን የተዘረዘረ ሰብል የለም';

  @override
  String get myCropsEmptyBody =>
      'ገዢዎች እንዲያገኙት እና ትዕዛዝ እንዲልኩልዎ የመጀመሪያ ሰብልዎን ይዘርዝሩ።';

  @override
  String get myCropsEmptyAction => 'ሰብል ይዘርዝሩ';

  @override
  String get quantityInKg => 'መጠን (ኪግ)';

  @override
  String get kgUnit => 'ኪግ';

  @override
  String quintalsShortInParens(String count) {
    return '($count ኩ.)';
  }

  @override
  String get quantityKgTooSmall => 'ቢያንስ 1 ኪግ ያስገቡ።';

  @override
  String get quantityKgTooLarge => 'ከ1,000,000 ኪግ በላይ አያስገቡ።';

  @override
  String get createTripBookingCutoffNote =>
      'ገዢዎች ከመነሳትዎ 24 ሰዓት በፊት ድረስ መያዝ ይችላሉ።';

  @override
  String myCropsListedOn(String date) {
    return '$date የተዘረዘረ';
  }

  @override
  String get cropsListedToday => 'ዛሬ ተዘርዝሯል';

  @override
  String get cropsDrafts => 'ረቂቆች';

  @override
  String get detailYourPay => 'የእርስዎ ክፍያ';

  @override
  String get detailBookingWaitingFarmer => 'ገበሬውን በመጠበቅ ላይ';

  @override
  String get detailBookingAskedNext => 'ቀጥሎ እርስዎ ይጠየቃሉ';

  @override
  String get detailBookingAcceptedContactOpen => 'ግንኙነት ተከፍቷል';

  @override
  String detailBookedOf(String booked, String capacity) {
    return 'ከ$capacity ኩንታል $booked';
  }

  @override
  String detailLeft(String left) {
    return '$left ቀርቷል';
  }

  @override
  String get detailCropHere => 'ሰብሉ እዚህ';

  @override
  String detailFarmerAcceptedAnswerBy(String time) {
    return 'ገበሬው ተቀብሏል። እባክዎ እስከ $time ይመልሱ።';
  }

  @override
  String get detailBooked => 'ተይዟል';

  @override
  String detailQuintalsLeft(String quintals) {
    return '$quintals ኩንታል ቀርቷል';
  }

  @override
  String detailKmToYou(int km) {
    return 'እስከ እርስዎ ወደ $km ኪ.ሜ ገደማ';
  }

  @override
  String detailForQuantity(String quantity) {
    return 'ለ$quantity';
  }

  @override
  String get detailEtbPerQuintalShort => 'ብር/ኩ';

  @override
  String detailFitsTrip(String quintals) {
    return 'በዚህ ጉዞ ይገባል ($quintals ኩንታል ቀርቷል)';
  }

  @override
  String detailExceedsTrip(String quintals) {
    return 'ከዚህ ጉዞ ቦታ በላይ ነው ($quintals ኩንታል ቀርቷል)';
  }

  @override
  String get detailChange => 'ቀይር';

  @override
  String get detailLess => 'ቀንስ';

  @override
  String get detailMore => 'ጨምር';

  @override
  String get detailGpsPickFromList => 'GPS የለም? በምትኩ ወረዳዎን ከዝርዝሩ ይምረጡ።';

  @override
  String get detailNoPhoneNumbersNote =>
      'ስልክ ቁጥር የለም፦ ክፍያ በኢስክሮ ከተያዘ በኋላ ግንኙነት ይከፈታል።';

  @override
  String get detailYourFarm => 'እርሻዎ';

  @override
  String get detailNewOrderTitle => 'አዲስ ትዕዛዝ';

  @override
  String detailFromYourListing(String what) {
    return '$what ከዝርዝርዎ';
  }

  @override
  String get detailPaidIntoEscrow => 'በኢስክሮ ተከፍሏል';

  @override
  String get detailPickupLabel => 'መውሰጃ';

  @override
  String detailTruckOf(String name) {
    return 'የ$name መኪና';
  }

  @override
  String get detailBuyerCollects => 'ገዢው ራሱ ይወስዳል';

  @override
  String get detailHeldInEscrow => 'በኢስክሮ ተይዟል';

  @override
  String detailPartyPaid(String party) {
    return '$party ከፍሏል';
  }

  @override
  String detailPartyRole(String name, String role) {
    return '$name፣ $role';
  }

  @override
  String get detailYou => 'እርስዎ';

  @override
  String detailTimelineThen(String steps) {
    return 'ከዚያ $steps። ትርጉሙን ለማንበብ ደረጃ ይንኩ።';
  }

  @override
  String get detailTimelineTapStep => 'ትርጉሙን ለማንበብ ደረጃ ይንኩ።';

  @override
  String detailListAnd(String head, String last) {
    return '$head እና $last';
  }

  @override
  String get detailContactOpensWhenTruckerAccepts => 'አሽከርካሪው ሲቀበል ግንኙነት ይከፈታል';

  @override
  String detailMessageParty(String name) {
    return 'ለ$name መልእክት ላክ';
  }

  @override
  String detailCallParty(String name) {
    return 'ለ$name ደውል';
  }

  @override
  String liveTripLogStopAhead(int minutes) {
    return 'በግምት $minutes ደቂቃ፣ ከዚያ ወደ እርስዎ';
  }

  @override
  String marketQuintalsRoom(String quintals) {
    return '$quintals ኩ. ቦታ';
  }

  @override
  String detailQuintalsRoom(String quintals) {
    return '$quintals ኩንታል ቦታ';
  }

  @override
  String marketTransportOn(String day) {
    return 'ትራንስፖርት $day';
  }

  @override
  String marketTripsThisWeek(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'በዚህ ሳምንት $count ጉዞዎች',
      one: 'በዚህ ሳምንት 1 ጉዞ',
    );
    return '$_temp0';
  }

  @override
  String get marketNoTripYet => 'እስካሁን ጉዞ የለም';

  @override
  String marketFootnote(String place) {
    return 'የሁሉም ገበሬዎች ዝርዝር፣ ለ$place በተሻለ ተዛማጅነት ተደርድሯል።';
  }

  @override
  String get marketFootnoteNoPlace =>
      'የሁሉም ገበሬዎች ዝርዝር፣ በተሻለ የትራንስፖርት ተዛማጅነት ተደርድሯል።';

  @override
  String liteMarketFootnote(String place) {
    return 'የሁሉም ገበሬዎች ዝርዝር፣ ለ$place ቅርብ የሆነው በመጀመሪያ።';
  }

  @override
  String get liteMarketFootnoteNoPlace => 'የሁሉም ገበሬዎች ዝርዝር፣ አዲሱ በመጀመሪያ።';

  @override
  String marketQuintalsLeft(String quantity) {
    return '$quantity ኩንታል ቀርቷል';
  }

  @override
  String get actionOpen => 'ክፈት';

  @override
  String commitmentAnswerDue(String time) {
    return 'መልስ እስከ $time';
  }

  @override
  String get commitmentTheFarmer => 'ገበሬው';

  @override
  String get commitmentTheTrucker => 'የጭነት መኪና ሹፌሩ';

  @override
  String commitmentWhoFarmer(String name) {
    return 'ገበሬው $name';
  }

  @override
  String commitmentWhoTrucker(String name) {
    return 'የጭነት መኪና ሹፌሩ $name';
  }

  @override
  String commitmentBuyerWaitingOnBy(String who, String time) {
    return 'አሁን $who እስከ $time እንዲመልሱ እየተጠበቀ ነው። እርስዎ ምንም ማድረግ አያስፈልግዎትም።';
  }

  @override
  String commitmentBuyerWaitingOn(String who) {
    return 'አሁን $who እንዲመልሱ እየተጠበቀ ነው። እርስዎ ምንም ማድረግ አያስፈልግዎትም።';
  }

  @override
  String get commitmentThenTruckerAsked => 'ገበሬው ሲቀበል ቀጥሎ የጭነት መኪና ሹፌሩ ይጠየቃል።';

  @override
  String get commitmentContactOpensOnTruckerAccept =>
      'የጭነት መኪና ሹፌሩ ሲቀበል መገናኛው እዚህ ይከፈታል።';

  @override
  String commitmentYourTurnBy(String time) {
    return 'ተራው የእርስዎ ነው፦ እስከ $time ይቀበሉ ወይም ውድቅ ያድርጉ።';
  }

  @override
  String get commitmentYourTurn => 'ተራው የእርስዎ ነው፦ ይቀበሉ ወይም ውድቅ ያድርጉ።';

  @override
  String get commitmentFarmerAcceptThenTrucker =>
      'ሲቀበሉ ቀጥሎ የጭነት መኪና ሹፌሩ ይጠየቃል፣ የገዢው ክፍያም በኢስክሮ ይቆያል።';

  @override
  String get commitmentFarmerAcceptEscrowStays => 'ሲቀበሉ የገዢው ክፍያ በኢስክሮ ይቆያል።';

  @override
  String get rejectConfirmTitle => 'ይህን ትዕዛዝ ውድቅ ያድርጉ?';

  @override
  String get rejectConfirmBody =>
      'ገዢው ይህን ትዕዛዝ ማሟላት እንደማይችሉ ይነገረዋል፣ ክፍያውም ከኢስክሮ ይመለስለታል።';

  @override
  String rejectConfirmReason(String reason) {
    return 'ምክንያት፦ $reason';
  }

  @override
  String get rejectConfirmYes => 'አዎ፣ ትዕዛዙን ውድቅ አድርግ';

  @override
  String get rejectConfirmKeep => 'ትዕዛዙን አቆይ';

  @override
  String get contactMessageLabel => 'መልዕክት';

  @override
  String placeOrderFitsTripKg(String quantity) {
    return 'በዚህ ጉዞ ይገባል፣ $quantity ቀርቷል';
  }

  @override
  String placeOrderExceedsTripKg(String quantity) {
    return 'ከዚህ ጉዞ ቦታ በላይ ነው፣ $quantity ቀርቷል';
  }

  @override
  String pricePerQuintalInParens(String price) {
    return '($price/ኩንታል)';
  }

  @override
  String transportPricePerKgAndQuintal(String perKg, String perQuintal) {
    return 'በኪግ $perKg ብር (በኩንታል $perQuintal)';
  }

  @override
  String get quantityNeededKg => 'የሚፈለገው መጠን (ኪግ)';

  @override
  String marketKgLeft(String quantity) {
    return '$quantity ቀርቷል';
  }

  @override
  String marketKgRoom(String quantity) {
    return '$quantity ቦታ';
  }

  @override
  String get marketSearchToggle => 'ፍለጋ እና የዋጋ ማጣሪያዎች';

  @override
  String liveTripEscrowAmount(String amount) {
    return '$amount በኢስክሮ';
  }

  @override
  String get liveTripReleasePending => 'ክፍያው ገና አልተለቀቀም';

  @override
  String get liveTripYouConfirmedDelivery => 'ማድረሻውን አረጋግጠዋል';

  @override
  String get liveTripCheckWindowEnds => 'የማጣሪያ ጊዜው ያበቃል';

  @override
  String liveTripPartyGets(String name, String amount) {
    return '$name $amount ያገኛል';
  }

  @override
  String get cropPhotosTitle => 'የሰብልዎ ፎቶዎች';

  @override
  String get cropPhotosHint =>
      'ከ2 እስከ 4 ግልጽ ፎቶዎችን በቀን ብርሃን ያክሉ፦ ሙሉውን ክምር እና የእህሉን ቅርብ ፎቶ።';

  @override
  String cropPhotosCount(int count, int max) {
    return '$count ከ$max';
  }

  @override
  String get cropPhotosTake => 'ፎቶ አንሳ';

  @override
  String get cropPhotosGallery => 'ከጋለሪ';

  @override
  String get cropPhotosRemove => 'ፎቶውን አስወግድ';

  @override
  String cropPhotosRequired(int min) {
    return 'ቢያንስ $min የሰብልዎን ፎቶዎች ያክሉ።';
  }

  @override
  String cropPhotosLimitReached(int max) {
    return 'እስከ $max ፎቶዎች ማከል ይችላሉ።';
  }

  @override
  String get cropPhotosUnsupported =>
      'ይህ ፋይል ልንጠቀምበት የምንችለው ፎቶ አይደለም። JPEG፣ PNG ወይም WebP ፎቶ ይምረጡ።';

  @override
  String get cropPhotosTooLarge => 'ፎቶው በጣም ትልቅ ነው። ትንሽ ይምረጡ።';

  @override
  String get cropPhotosPickFailed =>
      'ካሜራውን ወይም ጋለሪውን መክፈት አልተቻለም። የመተግበሪያውን ፈቃዶች ያረጋግጡና እንደገና ይሞክሩ።';

  @override
  String get cropPhotosUploadFailed =>
      'ፎቶዎቹ አልተጫኑም። ግንኙነትዎን ያረጋግጡና እንደገና ያስቀምጡ።';

  @override
  String get cropPhotoCover => 'ሽፋን';

  @override
  String cropPhotoPosition(int index, int count) {
    return 'ፎቶ $index ከ$count';
  }

  @override
  String cropPhotosCountLabel(int count) {
    return '$count ፎቶዎች';
  }

  @override
  String get cropPhotoUnavailable => 'ፎቶው ገና አልተገኘም';

  @override
  String get cropPhotoPrevious => 'ያለፈው ፎቶ';

  @override
  String get cropPhotoNext => 'ቀጣይ ፎቶ';

  @override
  String get qrTypeCodeInstead => 'በምትኩ ኮዱን ይተይቡ';

  @override
  String get qrTypeCodeTitle => 'ኮዱን ይተይቡ';

  @override
  String get qrTypeCodePickupHint =>
      'ገበሬው በQR ገጹ ላይ \"ካሜራው አይሰራም?\" የሚለውን እንዲነካ ይጠይቁ፣ ከዚያ እዚያ የሚታዩትን 9 አሃዞች ይተይቡ።';

  @override
  String get qrTypeCodeDropoffHint =>
      'ሹፌሩ የማውረጃ QR ከፍቶ \"ካሜራው አይሰራም?\" የሚለውን እንዲነካ ይጠይቁ፣ ከዚያ እዚያ የሚታዩትን 9 አሃዞች ይተይቡ። ሰብሉ ፊትዎ ሲደርስ ብቻ ይተይቡት።';

  @override
  String get qrTypeCodeSelfPickupHint =>
      'ገበሬው በQR ገጹ ላይ \"ካሜራው አይሰራም?\" የሚለውን እንዲነካ ይጠይቁ፣ ከዚያ እዚያ የሚታዩትን 9 አሃዞች ይተይቡ። ሰብሉ ፊትዎ ሲደርስ ብቻ ይተይቡት።';

  @override
  String get qrTypeCodeLabel => 'ባለ 9 አሃዝ ኮድ';

  @override
  String get qrTypeCodeCheck => 'ኮዱን አረጋግጥ';

  @override
  String get qrTypeCodeTypo =>
      'ይህ ኮድ የትየባ ስህተት አለበት። እያንዳንዱን አሃዝ አረጋግጠው እንደገና ይተይቡ።';

  @override
  String get qrTypeCodeIncomplete => '9ኙንም አሃዞች ይተይቡ።';

  @override
  String get deliveryQrReadCheckedOnline =>
      'QR ኮዱ ተነቧል። ስልክዎ ከኢንተርኔት ሲገናኝ ይረጋገጣል።';

  @override
  String get deliveryCodeTypedCheckedOnline =>
      'ኮዱ ተተይቧል። ስልክዎ ከኢንተርኔት ሲገናኝ ይረጋገጣል።';

  @override
  String get qrTypedCodeNeedsGps => 'የተተየበ ኮድ አካባቢዎን ይፈልጋል።';

  @override
  String get qrRetryLocation => 'ቦታን እንደገና ሞክር';

  @override
  String get qrSelfPickupNeedsGps => 'እርሻው ላይ ማንሳቱን ለማረጋገጥ አካባቢዎ ያስፈልጋል።';

  @override
  String get qrLocationNoSignal =>
      'እስካሁን የቦታ ምልክት አልተገኘም። የቦታ አገልግሎት መብራቱን አረጋግጠው ወደ ክፍት ቦታ ይውጡ፣ ከዚያ \"ቦታን እንደገና ሞክር\" የሚለውን ይንኩ።';

  @override
  String get qrLocationOptionalMissing => 'ቦታ አልተጨመረም። ያለ ቦታም ማረጋገጥ ይችላሉ።';

  @override
  String get qrPickupSavedCheckOnline =>
      'ማንሳቱ ተቀምጧል። ስልክዎ ከኢንተርኔት ሲገናኝ ኮዱ ይረጋገጣል።';

  @override
  String get qrDeliverySavedCheckOnline =>
      'ርክክቡ ተቀምጧል። ስልክዎ ከኢንተርኔት ሲገናኝ ኮዱ ይረጋገጣል።';

  @override
  String get qrCameraDeniedTitle => 'ካሜራው አልተፈቀደም';

  @override
  String get qrCameraDeniedText =>
      'በስልክዎ ቅንብሮች ውስጥ ለWeredaConnect ካሜራውን ይፍቀዱ፣ ከዚያ \"እንደገና ሞክር\" የሚለውን ይንኩ።';

  @override
  String get qrCameraDeniedTextWeb =>
      'በአሳሽዎ ቅንብሮች ውስጥ ለዚህ ድረ ገጽ ካሜራውን ይፍቀዱ፣ ከዚያ \"እንደገና ሞክር\" የሚለውን ይንኩ።';

  @override
  String get qrCameraUnavailableTitle => 'ካሜራው አይሰራም';

  @override
  String get qrCameraUnavailableText =>
      'ካሜራውን የሚጠቀሙ ሌሎች መተግበሪያዎችን ይዝጉ፣ ከዚያ \"እንደገና ሞክር\" የሚለውን ይንኩ። በምትኩ ኮዱን መተየብም ይችላሉ።';

  @override
  String get qrCameraOpenSettings => 'ቅንብሮችን ክፈት';

  @override
  String get qrCameraNotWorking => 'ካሜራው አይሰራም?';

  @override
  String get qrShowCodeTitle => 'ከመቃኘት ይልቅ የሚተየብ ኮድ';

  @override
  String get qrShowCodeWarning =>
      'ይህን ኮድ ፊትዎ ላለው ሰው ብቻ ያሳዩ። በስልክ በፍጹም አያንብቡት፤ በመልዕክትም አይላኩት።';

  @override
  String get deliveryShowDropoffQr => 'የማውረጃ QR አሳይ';

  @override
  String get deliveryDropoffQrTitle => 'የማውረጃ QR';

  @override
  String get deliveryDropoffQrInstruction => 'ሰብሉን ሲያስረክቡ ይህን QR ኮድ ለገዢው ያሳዩ';

  @override
  String get deliveryDropoffQrNote =>
      'ከማንሳት ቅኝትዎ በዚህ ስልክ ላይ የተቀመጠ ነው። ያለ ኢንተርኔት ይሰራል፣ የገዢው ቅኝትም ርክክቡን ያረጋግጣል።';

  @override
  String get deliveryDropoffCodeOnly =>
      'ማንሳቱን በተተየበ ኮድ ስላረጋገጡ የሚታይ QR የለም። ገዢው በምትኩ ይህን ኮድ ይተይባል።';

  @override
  String get deliveryErrorCodeMismatch =>
      'የተተየበው ኮድ ከዚህ ርክክብ ጋር አይዛመድም፣ ስለዚህ አልተረጋገጠም። ኮዱን አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String get deliveryErrorCodeLocked =>
      'ለዚህ ርክክብ ብዙ የተሳሳቱ ኮዶች ስለገቡ የተተየቡ ኮዶች ተቆልፈዋል። በምትኩ QR ኮዱን ይቃኙ፣ ወይም ኮዱን የሚያሳየው ሰው አዲስ ኮድ እንዲሰራ ይጠይቁ።';

  @override
  String get deliveryDisputeNotConfirmed =>
      'ክርክሩ አልተላከም። ለመላክ እርስዎ መሆንዎን ያረጋግጡ።';

  @override
  String get deliveryErrorCodeGpsRequired =>
      'የተተየበ ኮድ አካባቢዎን ይፈልጋል። የቦታ አገልግሎትን አብርተው እንደገና ይሞክሩ።';

  @override
  String get tripModeStopSharing => 'ማጋራት አቁም';

  @override
  String get tripModeStopSharingTitle => 'ለዚህ ጉዞ ማጋራት ይቁም?';

  @override
  String get tripModeStopSharingBody =>
      'ገዢው የመኪናውን የቀጥታ ቦታ አያይም፣ አውቶማቲክ የጉዞ ላይ ምዝገባዎችም ይቆማሉ። የQR ቅኝቶች አሁንም ማንሳትንና ማድረስን ያረጋግጣሉ። ለዚህ ጉዞ ማጋራትን እንደገና ማብራት አይቻልም።';

  @override
  String get tripModeStoppedTitle => 'ማጋራት ቆሟል';

  @override
  String get tripModeStoppedText =>
      'ለዚህ ጉዞ ማጋራትን አቁመዋል። የQR ቅኝቶች አሁንም ማንሳትንና ማድረስን ያረጋግጣሉ።';

  @override
  String get tripModeNotSharingYet =>
      'ቦታዎ ለዚህ ጉዞ ገና አልተጋራም። በመጀመሪያው የማንሳት ቅኝትዎ ይወሰናል።';

  @override
  String get homeTripLoadFailed =>
      'ጉዞዎን መጫን አልተቻለም። ግንኙነትዎን አረጋግጠው እንደገና ይሞክሩ።';

  @override
  String tripScanPickupQrFor(String name) {
    return 'የማንሳት QR ቃኝ: $name';
  }

  @override
  String get deliveryErrorCodeLockedDropoff =>
      'ለዚህ ማውረጃ ብዙ የተሳሳቱ ኮዶች ስለገቡ የተተየቡ ኮዶች ተቆልፈዋል። ሹፌሩ የማውረጃ QR ካለው ይቃኙት። ከሌለው ድጋፍ ሰጪን ያግኙ፤ ርክክቡን ከእርስዎና ከሹፌሩ ጋር ማረጋገጥ ይችላሉ።';

  @override
  String get deliveryDropoffQrOwnNote =>
      'ለዚህ ርክክብ በዚህ ስልክ የተሰራ ነው። ያለ ኢንተርኔት ይሰራል፣ የገዢው ቅኝት ወይም የተተየበ ኮድ ርክክቡን ያረጋግጣል። ከጠፋ ወይም ከተቆለፈ አዲስ ኮድ ይስሩ።';

  @override
  String get deliveryDropoffNewCode => 'አዲስ የማውረጃ ኮድ';

  @override
  String get deliveryDropoffQrNotSent =>
      'ገና አልተላከም። ይህን QR በኢንተርኔት ላይ ሆነው በከፈቱ ቁጥር እንደገና ይላካል፤ የገዢው ማረጋገጫም እስኪደርስ ይጠብቃል።';

  @override
  String get deliveryErrorDropoffQrPending =>
      'የሹፌሩ የማውረጃ ኮድ ገና አልደረሰንም። ሹፌሩ በኢንተርኔት ላይ ሆኖ የማውረጃ QR እንዲከፍት ይጠይቁ፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get deliveryErrorDropoffCodeLocked =>
      'ለዚህ ማውረጃ ብዙ የተሳሳቱ ኮዶች ስለገቡ የተተየቡ ኮዶች ተቆልፈዋል። በምትኩ የሹፌሩን የማውረጃ QR ይቃኙ፣ ወይም ሹፌሩ አዲስ ኮድ እንዲሰራ ይጠይቁ።';

  @override
  String get deliveryDropoffNoCodeHere =>
      'ይህ ስልክ ለዚህ ርክክብ የማውረጃ ኮድ የለውም። በሌላ ስልክ ወይም አሳሽ ላይ ሰርተው ከሆነ ያንን ያሳዩ። ወይም እዚህ አዲስ ኮድ ይስሩ።';

  @override
  String get deliveryDropoffQrSuperseded =>
      'በሌላ ስልክ ወይም አሳሽ ላይ አዲስ የማውረጃ ኮድ ስለተሰራ ይህኛው አይሰራም። ያንን ያሳዩ፣ ወይም እዚህ አዲስ ኮድ ይስሩ።';

  @override
  String get deliveryDropoffNewCodeConfirmTitle => 'አዲስ የማውረጃ ኮድ ይሰራ?';

  @override
  String get deliveryDropoffNewCodeConfirmBody =>
      'ከዚህ በፊት በዚህ ወይም በሌላ ስልክ የታየ ማንኛውም የማውረጃ ኮድ መስራት ያቆማል። ለገዢው አዲሱን ብቻ ያሳዩ።';

  @override
  String get deliveryQrAlreadyPickedUp =>
      'ይህ ርክክብ አስቀድሞ ተነስቷል፣ ስለዚህ አዲስ QR ኮድ አይፈጠርም። ሹፌሩ አሁን የራሱን የማውረጃ ኮድ ለገዢው ያሳያል።';

  @override
  String get dropoffNoteLabel => 'የማውረጃ ምልክት (አማራጭ)';

  @override
  String get dropoffNoteHint => 'ለምሳሌ፦ መርካቶ፣ አንዋር መስጊድ አጠገብ';

  @override
  String get dropoffNoteHelper =>
      'ሹፌሩ እንዲያገኝዎ ይረዳል። ገበሬውና ሹፌሩ ያዩታል። እስኪነሳ ድረስ መቀየር ይችላሉ።';

  @override
  String get dropoffNoteTitle => 'የማውረጃ ምልክት';

  @override
  String get dropoffNoteEmpty => 'ሹፌሩ እንዲያገኝዎ ምልክት ያክሉ።';

  @override
  String get dropoffNoteAdd => 'አክል';

  @override
  String get dropoffNoteSaved => 'የማውረጃ ምልክቱ ተቀምጧል።';

  @override
  String get errorDropoffNoteLocked =>
      'ዕቃው ስለተነሳ የማውረጃ ምልክቱን ከእንግዲህ መቀየር አይቻልም።';

  @override
  String get reportListing => 'ይህን ዝርዝር ሪፖርት አድርግ';

  @override
  String get reportListingTitle => 'በዚህ ዝርዝር ላይ ምን ችግር አለ?';

  @override
  String get reportListingPrivacyNote =>
      'ባለቤቱ ማን ሪፖርት እንዳደረገ አያይም። ቡድናችን እያንዳንዱን ሪፖርት ይመረምራል።';

  @override
  String get reportReasonContactInfo => 'ስልክ ቁጥር ወይም ሌላ አድራሻ ያጋራል';

  @override
  String get reportReasonMisleading => 'የተሳሳተ ወይም አሳሳች መረጃ';

  @override
  String get reportReasonScam => 'ማጭበርበር ይመስላል';

  @override
  String get reportReasonOffensive => 'አጸያፊ ወይም ተገቢ ያልሆነ';

  @override
  String get reportReasonOther => 'ሌላ ነገር';

  @override
  String get reportListingSend => 'ሪፖርቱን ላክ';

  @override
  String get reportListingSent => 'እናመሰግናለን። ቡድናችን ይህን ዝርዝር ይመረምራል።';

  @override
  String get reportListingAlreadySent => 'ይህን ዝርዝር ቀደም ብለው ሪፖርት አድርገዋል።';

  @override
  String get errorReportNotSent => 'ሪፖርትዎ ሊላክ አልቻለም።';

  @override
  String errorReportLimitReached(int count) {
    return 'በቀን እስከ $count ሪፖርቶች መላክ ይችላሉ። ነገ እንደገና ይሞክሩ።';
  }

  @override
  String get deliveryPlaceLabel => 'የማውረጃ ቦታ';

  @override
  String get deliveryPlaceHelper =>
      'መኪናው ዕቃውን የሚያመጣበት ቦታ። ገበሬውና ሹፌሩ ያዩታል። እስኪነሳ ድረስ መቀየር ይችላሉ።';

  @override
  String get deliveryPlaceNone => 'የመኪናው መድረሻ';

  @override
  String get deliveryPlaceChange => 'ቀይር';

  @override
  String get deliveryPlacePickFromList => 'ከዝርዝሩ ቦታ ይምረጡ።';

  @override
  String get deliveryPlaceSaved => 'የማውረጃ ቦታው ተቀምጧል።';

  @override
  String get errorDeliveryLocationLocked =>
      'ዕቃው ስለተነሳ የማውረጃ ቦታውን ከእንግዲህ መቀየር አይቻልም።';

  @override
  String get reputationLowTag => 'ዝቅተኛ ተዓማኒነት';

  @override
  String get reputationLowInfo => 'በቅርቡ በርካታ የተከፈለባቸው ትዕዛዞችን ሰርዟል ወይም አላሟላም።';

  @override
  String reputationReliability(String pct) {
    return 'ከትዕዛዞች $pct% ተጠናቀዋል';
  }

  @override
  String reputationAsOf(String date) {
    return 'እስከ $date ድረስ ያለ መረጃ';
  }

  @override
  String get reputationLowOrderTitle => 'ቢሆንም ማዘዝ ይፈልጋሉ?';

  @override
  String get reputationLowOrderFarmer =>
      'ይህ ገበሬ የዝቅተኛ ተዓማኒነት ምልክት አለው። በቅርቡ በርካታ የተከፈለባቸው ትዕዛዞችን ሰርዟል ወይም አላሟላም። አሁንም ማዘዝ ይችላሉ።';

  @override
  String get reputationLowOrderTrucker =>
      'ይህ የጭነት መኪና ሹፌር የዝቅተኛ ተዓማኒነት ምልክት አለው። በቅርቡ በርካታ የተከፈለባቸው ትዕዛዞችን ሰርዟል ወይም አላሟላም። አሁንም ማዘዝ ይችላሉ።';

  @override
  String get reputationLowOrderBoth =>
      'ይህ ገበሬ እና ይህ የጭነት መኪና ሹፌር ሁለቱም የዝቅተኛ ተዓማኒነት ምልክት አላቸው። በቅርቡ በርካታ የተከፈለባቸው ትዕዛዞችን ሰርዘዋል ወይም አላሟሉም። አሁንም ማዘዝ ይችላሉ።';

  @override
  String get reputationLowOrderContinue => 'ቢሆንም እዘዝ';

  @override
  String errorReputationRestrictedUntil(String date) {
    return 'መለያዎ እስከ $date ድረስ አዲስ ትዕዛዝ፣ ዝርዝር ወይም ጉዞ መውሰድ አይችልም፣ ስለዚህ ይህ ለውጥ አልተቀመጠም። ያሉዎት ትዕዛዞች ይቀጥላሉ።';
  }

  @override
  String get reputationMyTitle => 'የእኔ ተዓማኒነት';

  @override
  String get reputationMySubtitle => 'ደረጃ፣ የቅጣት ነጥቦች እና ይግባኝ';

  @override
  String get reputationTierGood => 'ጥሩ አቋም';

  @override
  String get reputationTierGoodBody =>
      'ምንም ማድረግ አያስፈልግም። ትዕዛዞችዎን ማጠናቀቅዎን ይቀጥሉ።';

  @override
  String get reputationTierWarning => 'እባክዎ ይጠንቀቁ';

  @override
  String reputationWarning(int threshold) {
    return 'በ$threshold ነጥብ ገዢዎች የዝቅተኛ ተዓማኒነት ምልክት ያያሉ።';
  }

  @override
  String get reputationTierLowBody =>
      'ገዢዎች በዝርዝሮችዎ እና በጉዞዎችዎ ላይ የዝቅተኛ ተዓማኒነት ምልክት ያያሉ፣ ከማዘዛቸው በፊትም እንዲያረጋግጡ ይጠየቃሉ።';

  @override
  String get reputationTierRestricted => 'አዲስ ትዕዛዞች ለጊዜው ቆመዋል';

  @override
  String reputationRestrictedUntil(String date) {
    return 'እስከ $date ድረስ አዲስ ትዕዛዝ መውሰድ አይችሉም። ያሉዎት ትዕዛዞች ይቀጥላሉ።';
  }

  @override
  String get reputationRestrictedReview =>
      'ቡድናችን የዘገየ ማድረስን እስኪመረምር ድረስ አዲስ ትዕዛዝ መውሰድ አይችሉም። ያሉዎት ትዕዛዞች ይቀጥላሉ።';

  @override
  String reputationMyPoints(int points) {
    String _temp0 = intl.Intl.pluralLogic(
      points,
      locale: localeName,
      other: '$points የቅጣት ነጥቦች',
      one: '1 የቅጣት ነጥብ',
      zero: 'የቅጣት ነጥብ የለም',
    );
    return '$_temp0';
  }

  @override
  String reputationRestrictAt(int threshold) {
    return 'በ$threshold ነጥብ አዲስ ትዕዛዞች ለጊዜው ይቆማሉ።';
  }

  @override
  String reputationNextExpiry(String date) {
    return 'የቆዩ ነጥቦችዎ በ$date ጊዜያቸው ያበቃል።';
  }

  @override
  String get reputationRecoverHint =>
      'ነጥቦች ከጊዜ በኋላ ይጠፋሉ፣ የተጠናቀቀ ትዕዛዝም አንድ ነጥብ ሊያስወግድ ይችላል።';

  @override
  String reputationRatingBreakdown(String stars, String deduction) {
    return '$stars ከገዢዎች፣ $deduction በስረዛዎች ምክንያት ተቀንሷል';
  }

  @override
  String reputationRatingFromBuyers(String stars) {
    return '$stars ከገዢዎች';
  }

  @override
  String reputationShownToBuyers(String stars) {
    return 'ገዢዎች $stars ያያሉ';
  }

  @override
  String reputationCompletedOrders(int completed, int total) {
    return 'ባለፉት 90 ቀናት ከ$total ትዕዛዞች $completed ተጠናቀዋል';
  }

  @override
  String reputationOverrideLow(String date) {
    return 'ቡድናችን የዝቅተኛ ተዓማኒነት ምልክቱን እስከ $date ድረስ አክሏል።';
  }

  @override
  String reputationOverrideClear(String date) {
    return 'ቡድናችን የዝቅተኛ ተዓማኒነት ምልክቱን እስከ $date ድረስ አንስቷል።';
  }

  @override
  String get reputationEventsTitle => 'ታሪክ';

  @override
  String get reputationEventsEmpty => 'ምንም የተመዘገበ ነገር የለም።';

  @override
  String get reputationEventDeclined => 'የተከፈለበትን ትዕዛዝ አልተቀበሉም';

  @override
  String get reputationEventExpired => 'በጊዜው ምላሽ አልሰጡም';

  @override
  String get reputationEventCancelled => 'ከተቀበሉ በኋላ ሰርዘዋል';

  @override
  String get reputationEventLateCancel => 'ከመረከብ ከአንድ ቀን ባነሰ ጊዜ ውስጥ ሰርዘዋል';

  @override
  String get reputationEventTripCancelled => 'የተያዙ ትዕዛዞች ያሉትን ጉዞ ሰርዘዋል';

  @override
  String get reputationEventNoShow => 'መረከቢያው ላይ አልተገኙም';

  @override
  String get reputationEventOverdue => 'ማድረሱ ዘግይቷል';

  @override
  String get reputationEventTransportFailedCancel => 'ትራንስፖርቱ ከከሸፈ በኋላ ሰርዘዋል';

  @override
  String get reputationEventCompleted => 'ትዕዛዝ አጠናቀዋል፣ አንድ ነጥብ ተወግዷል';

  @override
  String get reputationEventOther => 'የትዕዛዝ ክስተት';

  @override
  String reputationEventPoints(int points) {
    String _temp0 = intl.Intl.pluralLogic(
      points,
      locale: localeName,
      other: '$points ነጥቦች',
      one: '1 ነጥብ',
    );
    return '$_temp0';
  }

  @override
  String get reputationEventNoPoints => 'ነጥብ አልተቆጠረም';

  @override
  String reputationEventRemaining(int points) {
    return '$points አሁንም ይቆጠራል';
  }

  @override
  String reputationPointExpires(String date) {
    return 'በ$date ያበቃል';
  }

  @override
  String get reputationEventStatusExpired => 'ጊዜው አብቅቷል';

  @override
  String get reputationEventStatusExcused => 'ይቅር ተብሏል';

  @override
  String get reputationAppeal => 'ይግባኝ';

  @override
  String reputationAppealBy(String date) {
    return 'እስከ $date ድረስ ይግባኝ ማለት ይችላሉ።';
  }

  @override
  String get reputationAppealPending => 'ይግባኙ ተልኳል። ቡድናችን ይመረምረዋል።';

  @override
  String get reputationAppealReview => 'ቡድናችን ይህን እየመረመረ ነው።';

  @override
  String get reputationAppealAccepted => 'ይግባኙ ተቀባይነት አግኝቷል። ነጥቦቹ ተወግደዋል።';

  @override
  String get reputationAppealUpheld => 'ይግባኙ ተመርምሯል። ነጥቦቹ ይቆያሉ።';

  @override
  String reputationAppealNote(String note) {
    return 'ከቡድናችን ማስታወሻ፦ $note';
  }

  @override
  String get reputationAppealHint =>
      'ምን እንደተፈጠረ ያብራሩ። ቡድናችን ይመረምረዋል። ለእያንዳንዱ መዝገብ አንድ ጊዜ ብቻ ይግባኝ ማለት ይችላሉ።';

  @override
  String get reputationAppealTextLabel => 'ምን ተፈጠረ';

  @override
  String get reputationAppealAddPhoto => 'ፎቶ ያክሉ (አማራጭ)';

  @override
  String get reputationAppealPhotoAdded => 'ፎቶ ታክሏል';

  @override
  String get reputationAppealRemovePhoto => 'ፎቶውን አስወግድ';

  @override
  String get reputationAppealNeedsConnection =>
      'ይግባኝ ለመላክ የበይነመረብ ግንኙነት ያስፈልጋል። ጽሑፍዎ እስኪልኩት ድረስ በዚህ መሣሪያ ላይ ይቀመጣል።';

  @override
  String get reputationAppealSend => 'ይግባኝ ላክ';

  @override
  String get reputationAppealSent => 'ይግባኙ ተልኳል።';

  @override
  String get reputationAppealFailed =>
      'ይግባኙ አልተላከም። ግንኙነትዎን ያረጋግጡና እንደገና ይሞክሩ።';

  @override
  String get reputationAppealClosed => 'ለዚህ ከአሁን በኋላ ይግባኝ ማለት አይቻልም።';

  @override
  String get reputationAppealExists => 'ለዚህ ይግባኝ አስቀድሞ ተልኳል።';

  @override
  String get reputationAppealPhotoProblem =>
      'ይህ ፎቶ በጣም ትልቅ ነው ወይም መጠቀም አይቻልም። ሌላ ይሞክሩ፣ ወይም ያለ ፎቶ ይላኩ።';

  @override
  String get reputationAppealUnavailable => 'ይግባኝ አሁን አይገኝም።';

  @override
  String get reputationOfflineNoCopy => 'ተዓማኒነትዎን ለማየት ከበይነመረብ ጋር ይገናኙ።';

  @override
  String reputationShowingSaved(String date) {
    return 'ከመስመር ውጭ ነዎት። በ$date የተቀመጠው እየታየ ነው።';
  }

  @override
  String get reputationLoadMore => 'ተጨማሪ አሳይ';

  @override
  String get reputationHistoryNeedsConnection => 'ታሪክዎን ለማየት ከበይነመረብ ጋር ይገናኙ።';

  @override
  String get profileRatingNone => 'ገና የለም';

  @override
  String get notifPenaltyRecordedTitle => 'የቅጣት ነጥቦች ተጨምረዋል';

  @override
  String notifPenaltyRecordedBody(String reason, String points) {
    return '$reason። የተጨመሩ ነጥቦች፦ $points። ዝርዝሩን ለማየት ወይም ይግባኝ ለማለት \"የእኔ ተዓማኒነት\"ን ይክፈቱ።';
  }

  @override
  String get notifTierChangedTitle => 'ተዓማኒነትዎ ተቀይሯል';

  @override
  String get notifTierGoodBody => 'ወደ ጥሩ አቋም ተመልሰዋል።';

  @override
  String get notifTierWarningBody =>
      'የቅጣት ነጥቦች አሉዎት። ገዢዎች እስካሁን ምንም አያዩም። ለዝርዝሩ \"የእኔ ተዓማኒነት\"ን ይክፈቱ።';

  @override
  String get notifAppealExcusedTitle => 'የቅጣት ነጥቦች ተወግደዋል';

  @override
  String notifAppealExcusedBody(String event) {
    return '$event። ቡድናችን ነጥቦቹን አስወግዷል።';
  }

  @override
  String get notifAppealUpheldTitle => 'የቅጣት ነጥቦቹ ይቆያሉ';

  @override
  String notifAppealUpheldBody(String event) {
    return '$event። ቡድናችን መርምሮ ነጥቦቹን አቆይቷል።';
  }

  @override
  String get notifAppealDecidedTitle => 'መዝገብዎ ተመርምሯል';

  @override
  String notifAppealDecidedBody(String event) {
    return '$event። የቡድናችንን ውሳኔ ለማየት \"የእኔ ተዓማኒነት\"ን ይክፈቱ።';
  }

  @override
  String get notifPickupReminderTitle => 'ለመጫኛው ያረጋግጡ';

  @override
  String get notifPickupReminderBody =>
      'የመጫኛ ማረጋገጫው በቅርቡ ይዘጋል። እባክዎ ትዕዛዙን ከፍተው ያረጋግጡ።';

  @override
  String get notifTruckerArrivedTitle => 'የጭነት መኪና ሹፌሩ ደርሰዋል';

  @override
  String notifTruckerArrivedBody(String trucker) {
    return '$trucker ትዕዛዙን ለመውሰድ ደርሰዋል። እባክዎ ሰብሉንና የQR ኮድዎን ያዘጋጁ።';
  }

  @override
  String get notifBuyerArrivedTitle => 'ገዢው ደርሰዋል';

  @override
  String notifBuyerArrivedBody(String buyer) {
    return '$buyer ትዕዛዙን ለመውሰድ ደርሰዋል። እባክዎ ሰብሉንና የQR ኮድዎን ያዘጋጁ።';
  }

  @override
  String get notifCropsReadyTitle => 'ሰብሉ ዝግጁ ነው';

  @override
  String notifCropsReadyBody(String farmer) {
    return '$farmer ሰብሉ ለመጫን ዝግጁ መሆኑን አሳውቀዋል።';
  }

  @override
  String get notifDeliveryArrivedTitle => 'የጭነት መኪናው ደርሷል';

  @override
  String notifDeliveryArrivedBody(String trucker) {
    return '$trucker ማውረጃ ቦታ መድረሳቸውን አረጋግጠዋል። እባክዎ ርክክቡን ያረጋግጡ ወይም ችግር ያሳውቁ። ከታች ባለው ሰዓት ሁለቱንም ካላደረጉ ለእርስዎ ሊረጋገጥ ይችላል።';
  }

  @override
  String get notifDeliveryConfirmReminderTitle => 'ርክክቡን ያረጋግጡ';

  @override
  String get notifDeliveryConfirmReminderBody =>
      'እባክዎ ርክክቡን ያረጋግጡ ወይም ችግር ያሳውቁ። ከታች ባለው ሰዓት ሁለቱንም ካላደረጉ ለእርስዎ ሊረጋገጥ ይችላል።';

  @override
  String get notifRateReminderTitle => 'ትዕዛዝዎን ደረጃ ይስጡ';

  @override
  String get notifRateReminderBody => 'ትዕዛዝዎ እንዴት እንደነበር ለሌሎች ያሳውቁ።';

  @override
  String get notifPickupReopenedTitle => 'መጫኛው እንደገና ተከፍቷል';

  @override
  String get notifPickupReopenedBody =>
      'ቡድናችን መጫኛውን በአዲስ የመጨረሻ ጊዜ እንደገና ከፍቷል፤ ጊዜው ከታች ይታያል። ምን ማድረግ እንዳለብዎ ለማየት ትዕዛዙን ይክፈቱ።';

  @override
  String get notifPickupReopenedInfoTitle => 'መጫኛው እንደገና ተከፍቷል';

  @override
  String get notifPickupReopenedInfoBody =>
      'ቡድናችን መጫኛውን ለጭነት መኪና ሹፌሩና ለገበሬው እንደገና ከፍቷል። እርስዎ ምንም ማድረግ አያስፈልግዎትም።';

  @override
  String get notifDeliveryCancelledTitle => 'ማጓጓዣው ተሰርዟል';

  @override
  String get notifDeliveryCancelledBody =>
      'ቡድናችን ይህን ማጓጓዣ ከተጫነ በኋላ ሰርዞታል። ገንዘቡ ቀደም ብሎ ተወስኗል። ዝርዝሩን ለማየት ትዕዛዙን ይክፈቱ።';

  @override
  String get notifTruckerNoShowTitle => 'የጭነት መኪና ሹፌሩ አላረጋገጠም';

  @override
  String get notifTruckerNoShowBuyerBody =>
      'የጭነት መኪና ሹፌሩ እስከ መጨረሻው ጊዜ እርሻው ላይ መድረሱን አላረጋገጠም። እባክዎ ይወስኑ፤ ሰርዘው ገንዘብዎን ሙሉ በሙሉ ማስመለስ ይችላሉ።';

  @override
  String get notifTruckerNoShowFarmerBody =>
      'የጭነት መኪና ሹፌሩ እስከ መጨረሻው ጊዜ እርሻዎ ላይ መድረሱን አላረጋገጠም። ገዢው እስኪወስን ድረስ እባክዎ ሰብሉን ይያዙ።';

  @override
  String get notifPickupCheckInMissedTitle => 'የመድረስ ማረጋገጫ አልደረሰም';

  @override
  String get notifPickupCheckInMissedBody =>
      'እስከ መጨረሻው ጊዜ የመድረስ ማረጋገጫ አልደረሰንም። አሁን ገዢው ይወስናል። እዚያ ከነበሩ ድጋፍ ሰጪዎችን ያነጋግሩ።';

  @override
  String get notifFarmerNoShowBody =>
      'ትዕዛዙ ተሰርዟል፤ እስከ መጨረሻው ጊዜ ሰብሉ ዝግጁ መሆኑ አልተረጋገጠም። ገንዘቡ ለገዢው ይመለሳል።';

  @override
  String get notifBuyerNoShowBody =>
      'ትዕዛዙ እስከ መጨረሻው ጊዜ ስላልተወሰደ ተሰርዟል። ገንዘቡ ለገዢው ይመለሳል።';

  @override
  String get notifPickupReviewTitle => 'መጫኛው እየተጣራ ነው';

  @override
  String get notifPickupReviewBody =>
      'መጫኛው በQR ኮድ አልተረጋገጠም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።';

  @override
  String get notifAutoConfirmedTitle => 'ርክክቡ ለእርስዎ ተረጋግጧል';

  @override
  String get notifAutoConfirmedBuyerBody =>
      'ምላሽ ስላልተሰጠ ትዕዛዝዎ እንደደረሰ ተረጋግጧል። ችግር ካለ ጊዜው ከማለቁ በፊት ያሳውቁ።';

  @override
  String get notifAutoConfirmedPayeeBody =>
      'ገዢው ምላሽ ስላልሰጡ ርክክቡ በሲስተሙ ተረጋግጧል። ከ48 ሰዓት ማረጋገጫ በኋላ ይከፈልዎታል።';

  @override
  String get notifDeliveryReviewTitle => 'ርክክቡ እየተጣራ ነው';

  @override
  String get notifDeliveryOverdueBody =>
      'ርክክቡ እስከ መጨረሻው ጊዜ አልተመዘገበም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።';

  @override
  String get notifSilentBuyerBody =>
      'ርክክቡ የጭነት መኪናው ከደረሰ በኋላ አልተረጋገጠም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።';

  @override
  String get notifDropoffOutOfRangeBody =>
      'የጭነት መኪናው መድረስ ከማውረጃ ቦታው ጋር ሊገናኝ አልቻለም። ቡድናችን እያጣራው ነው፤ ገንዘቡ ተይዞ ይቆያል።';

  @override
  String get notifDeliveryQueuedBody =>
      'ቡድናችን ርክክቡን እያጣራ ነው፤ ቀጥሎ የሚሆነውን ይወስናል።';

  @override
  String get profileEditTitle => 'መገለጫ አርትዕ';

  @override
  String get profileEditSubtitle => 'ስም እና ወረዳ';

  @override
  String get profileEditNote =>
      'ከአሁን በኋላ የሚፈጥሯቸው ዝርዝሮች፣ ጉዞዎች እና ትዕዛዞች አዲሱን ስምዎን እና ወረዳዎን ያሳያሉ። ቀደም ብለው የፈጠሯቸው የቀድሞውን መረጃ ይይዛሉ።';

  @override
  String get profileEditSaved => 'መገለጫው ተቀምጧል።';

  @override
  String get profileEditSavedQueued =>
      'መገለጫው በዚህ ስልክ ላይ ተቀምጧል። በይነመረብ ሲኖር ይላካል።';

  @override
  String get profileEditFailed =>
      'መገለጫዎን ማስቀመጥ አልተቻለም። ግንኙነትዎን ያረጋግጡ እና እንደገና ይሞክሩ።';

  @override
  String get profileEditTooLong => 'ከ100 ቁምፊዎች ያልበለጠ ይጠቀሙ።';

  @override
  String get profileEditNameUnavailable => 'ይህ ስም አይገኝም። ሌላ ይምረጡ።';

  @override
  String get profileEditRefused =>
      'እነዚህ መረጃዎች ተቀባይነት አላገኙም። እያንዳንዱን መስክ ያረጋግጡ እና እንደገና ይሞክሩ።';

  @override
  String get checkInTitle => 'የመድረስ ማረጋገጫዎች';

  @override
  String get checkInPartyTrucker => 'ሹፌሩ እርሻው ላይ';

  @override
  String get checkInPartyBuyer => 'ገዢው እርሻው ላይ';

  @override
  String get checkInPartyFarmer => 'ምርቱ ዝግጁ';

  @override
  String checkInReceived(String time) {
    return 'የደረሰው $time';
  }

  @override
  String checkInReceivedLate(String time) {
    return 'ዘግይቶ የደረሰው $time';
  }

  @override
  String checkInSavedOnPhone(String time) {
    return 'በዚህ ስልክ $time ተቀምጧል፤ ገና አልተላከም';
  }

  @override
  String checkInSentFromPhone(String time) {
    return 'የተላከው $time';
  }

  @override
  String get checkInNotYet => 'ገና አልሆነም';

  @override
  String checkInOpensAt(String time) {
    return 'ከ$time ጀምሮ ማረጋገጥ ይችላሉ።';
  }

  @override
  String get checkInPendingNote =>
      'QR ኮዱ እስከ ማንሳቻው የመጨረሻ ጊዜ ካልተቃኘ፣ እነዚህ ማረጋገጫዎች የሚሆነውን ይወስናሉ። የሚቆጠረው እያንዳንዱ እኛ ጋር የደረሰበት ጊዜ ነው።';

  @override
  String get checkInDeadlinePassedNote =>
      'የማንሳቻው የመጨረሻ ጊዜ አልፏል። ውጤቱ በቅርቡ ይገለጻል።';

  @override
  String get checkInArrivedButton => 'ደርሻለሁ';

  @override
  String get checkInCropsReadyButton => 'ምርቱ ዝግጁ ነው';

  @override
  String get checkInLocating => 'ቦታዎን በማግኘት ላይ';

  @override
  String get checkInNeedsLocation =>
      'ቦታዎን ማግኘት አልቻልንም። የቦታ አገልግሎትን አብርተው እርሻው ላይ እንደገና ይሞክሩ።';

  @override
  String get checkInSent => 'ማረጋገጫው ተልኳል።';

  @override
  String get pickupJudgementScanned => 'ምርቱ ተነስቷል።';

  @override
  String get pickupJudgementTruckerNoShow =>
      'እስከ መጨረሻው ጊዜ ማንም እርሻው ላይ መድረሱን አላረጋገጠም። አሁን ገዢው በትዕዛዙ ላይ የሚሆነውን ይመርጣል።';

  @override
  String get pickupJudgementFarmerNoShow =>
      'ገበሬው እስከ መጨረሻው ጊዜ ምርቱ ዝግጁ መሆኑን አላሳወቀም። ትዕዛዙ ተሰርዟል፤ ገዢው ሙሉ ገንዘቡ ይመለስለታል።';

  @override
  String get pickupJudgementBuyerNoShow =>
      'ገዢው እስከ መጨረሻው ጊዜ ምርቱን ለመውሰድ አልመጣም። ትዕዛዙ ተሰርዟል፤ ገንዘቡ ለገዢው ይመለሳል።';

  @override
  String get pickupJudgementBothPresent =>
      'ሁለቱም መድረሳቸውን አረጋግጠዋል፣ ነገር ግን QR ኮዱ አልተቃኘም። ድጋፍ ሰጪዎች እያጣሩት ነው፤ ገንዘቡ እንደተያዘ ይቆያል።';

  @override
  String get pickupJudgementUnchecked =>
      'መድረሱ ከእርሻው ቦታ ጋር ሊረጋገጥ አልቻለም። ድጋፍ ሰጪዎች እያጣሩት ነው፤ ገንዘቡ እንደተያዘ ይቆያል።';

  @override
  String get pickupJudgementOther => 'የማንሳቱ ውሳኔ ተሰጥቷል።';

  @override
  String get commitmentTruckerNoShow => 'አልመጡም';

  @override
  String get commitmentFarmerNoShow => 'ምርቱ ዝግጁ አልነበረም';

  @override
  String get transportFailureTruckerNoShow => 'ሹፌሩ ወደ እርሻው አልመጡም';

  @override
  String get errorCheckInNotOpen =>
      'ለዚህ ትዕዛዝ ማረጋገጫ አልተከፈተም፤ ስለዚህ ማረጋገጫዎ አልተቀመጠም።';

  @override
  String get errorCheckInNotParty =>
      'ምርቱ ዝግጁ መሆኑን የሚናገረው የትዕዛዙ ገበሬ ብቻ ነው፤ መድረሱን የሚናገረው ደግሞ ሹፌሩ (ወይም ራሱ የሚወስደው ገዢ) ብቻ ነው። ማረጋገጫዎ አልተቀመጠም።';

  @override
  String get errorCheckInTooEarly =>
      'ገና ነው፤ ማረጋገጫ የሚከፈተው ከማንሳቻው ቀን 24 ሰዓት በፊት ነው። ማረጋገጫዎ አልተቀመጠም፤ ያኔ እንደገና ያረጋግጡ።';

  @override
  String get errorCheckInTooFar =>
      'ማረጋገጫዎ በዝርዝሩ ላይ ካለው የመጫኛ ቦታ ከ5 ኪ.ሜ በላይ ርቆ ስለነበር አልተቀመጠም። ወደዚያ ቦታ ሲቀርቡ እንደገና ያረጋግጡ።';

  @override
  String get errorCheckInTooLate =>
      'ማረጋገጫዎ እኛ ጋር የደረሰው ከማንሳቻው የመጨረሻ ጊዜ በኋላ ስለሆነ አይቆጠርም። ለግምገማ ተቀምጧል።';

  @override
  String get errorCheckInValidation =>
      'ማረጋገጫዎ አልተቀመጠም። እንደገና ይሞክሩ፤ ደጋግሞ ከሆነ መተግበሪያውን ያዘምኑ።';

  @override
  String get errorCheckInClosed =>
      'የማንሳቻው የመጨረሻ ጊዜ ስላለፈ ማረጋገጫ ተዘግቷል። ማረጋገጫዎ አልተቀመጠም።';

  @override
  String get checkInLocationBlocked =>
      'ለዚህ መተግበሪያ የቦታ ፈቃድ ተከልክሏል። በመተግበሪያው ቅንብሮች ውስጥ ይፍቀዱ፣ ከዚያ እርሻው ላይ እንደገና ይሞክሩ።';

  @override
  String get checkInLocationBlockedWeb =>
      'ለዚህ ድረ ገጽ የቦታ ፈቃድ ተከልክሏል። በአሳሹ የድረ ገጽ ቅንብሮች ውስጥ ይፍቀዱ፣ ከዚያ እርሻው ላይ እንደገና ይሞክሩ።';

  @override
  String get checkInOpenSettings => 'ቅንብሮችን ክፈት';

  @override
  String get checkInAlreadyGiven => 'አስቀድመው አረጋግጠዋል።';

  @override
  String get deliveryPhotoArrival => 'የመድረሻ ፎቶ';

  @override
  String deliveryAutoConfirmedAt(String time) {
    return 'ሹፌሩ ማውረጃ ቦታ መድረሱን ካረጋገጠ በኋላ ገዢው ምላሽ ስላልሰጠ ሲስተሙ $time አረጋግጦታል።';
  }

  @override
  String get dropoffCheckInTitle => 'ማውረጃ ቦታ መድረስ';

  @override
  String get dropoffCheckInPartyTrucker => 'ሹፌሩ ማውረጃ ቦታ ላይ';

  @override
  String get dropoffCheckInButton => 'ማውረጃ ቦታ ደርሻለሁ';

  @override
  String get dropoffCheckInPhotoHint =>
      'መጀመሪያ ማውረጃ ቦታ ላይ የእቃውን ፎቶ ያንሱ፤ ከዚያ ቦታዎ ይነበባል።';

  @override
  String dropoffCheckInTruckerNote(String time) {
    return 'ማውረጃ ቦታ ሲደርሱ እስከ $time ድረስ ያረጋግጡ። እስከዚያ ካላረጋገጡ ማድረሱ እንደዘገየ ለድጋፍ ሰጪዎች ይተላለፋል።';
  }

  @override
  String dropoffCheckInWaitingNote(String time) {
    return 'ሹፌሩ እስከ $time ድረስ ማውረጃ ቦታ መድረሱን ያረጋግጣል። እስከዚያ ካላረጋገጠ ማድረሱ እንደዘገየ ለድጋፍ ሰጪዎች ይተላለፋል።';
  }

  @override
  String dropoffCheckInBuyerConfirmBy(String time) {
    return 'ሹፌሩ ማውረጃ ቦታ መድረሱን አረጋግጧል። ምርቱን ሲቀበሉ ማድረሱን ያረጋግጡ። እስከ $time ካላረጋገጡ ማድረሱ በእርስዎ ምትክ ሊረጋገጥ ይችላል።';
  }

  @override
  String dropoffCheckInPartyConfirmBy(String time) {
    return 'ሹፌሩ ማውረጃ ቦታ መድረሱን አረጋግጧል። ገዢው እስከ $time ካላረጋገጠ ማድረሱ በገዢው ምትክ ሊረጋገጥ ይችላል።';
  }

  @override
  String get dropoffCheckInOutcomeSoon => 'የመጨረሻው ጊዜ አልፏል። ውጤቱ በቅርቡ ይገለጻል።';

  @override
  String get dropoffCheckInNeedsLocation =>
      'ቦታዎን ማግኘት አልቻልንም። የቦታ አገልግሎትን አብርተው ማውረጃ ቦታ ላይ እንደገና ይሞክሩ።';

  @override
  String get dropoffCheckInLocationBlocked =>
      'ለዚህ መተግበሪያ የቦታ ፈቃድ ተከልክሏል። በመተግበሪያው ቅንብሮች ውስጥ ይፍቀዱ፣ ከዚያ ማውረጃ ቦታ ላይ እንደገና ይሞክሩ።';

  @override
  String get dropoffCheckInLocationBlockedWeb =>
      'ለዚህ ድረ ገጽ የቦታ ፈቃድ ተከልክሏል። በአሳሹ የድረ ገጽ ቅንብሮች ውስጥ ይፍቀዱ፣ ከዚያ ማውረጃ ቦታ ላይ እንደገና ይሞክሩ።';

  @override
  String get dropoffJudgementClosed =>
      'ማድረሱ ከመጨረሻው ጊዜ በፊት ተረጋግጧል ወይም ቅሬታ ቀርቦበታል።';

  @override
  String get dropoffJudgementAutoConfirmed =>
      'በሲስተሙ ተረጋግጧል፤ ሹፌሩ ማውረጃ ቦታ መድረሱን ካረጋገጠ በኋላ ገዢው ምላሽ አልሰጠም። ገዢው በተለመደው 48 ሰዓት ውስጥ አሁንም ችግር ማሳወቅ ይችላል።';

  @override
  String get dropoffJudgementSilentBuyer =>
      'ሹፌሩ መድረሱን ካረጋገጠ በኋላ ገዢው ምላሽ አልሰጠም፤ ማድረሱም በራሱ ሊረጋገጥ አልቻለም። ድጋፍ ሰጪዎች እያጣሩት ነው፤ ገንዘቡ እንደተያዘ ይቆያል።';

  @override
  String get dropoffJudgementDeliveryOverdue =>
      'እስከ ማድረሻው የመጨረሻ ጊዜ የማውረጃ ቦታ ማረጋገጫ አልደረሰም። ድጋፍ ሰጪዎች እያጣሩት ነው፤ ገንዘቡ እንደተያዘ ይቆያል።';

  @override
  String get dropoffJudgementOutOfRange =>
      'የሹፌሩ ማረጋገጫ ከትዕዛዙ ማውረጃ ቦታ ከ5 ኪ.ሜ በላይ ርቆ ነበር። ድጋፍ ሰጪዎች እያጣሩት ነው፤ ገንዘቡ እንደተያዘ ይቆያል።';

  @override
  String get dropoffJudgementQueued =>
      'ድጋፍ ሰጪዎች ይህን ማድረሻ እየገመገሙ ነው። ገንዘቡ እንደተያዘ ይቆያል።';

  @override
  String get dropoffJudgementOther => 'የማድረሱ ውሳኔ ተሰጥቷል።';

  @override
  String get errorCheckInPhotoRequired =>
      'የመድረሻ ፎቶው ገና አልደረሰንም። መጀመሪያ የመድረሻ ፎቶውን ያንሱ፣ ከዚያ ማውረጃ ቦታ ላይ እንደገና ያረጋግጡ።';

  @override
  String get errorDropoffCheckInNotOpen =>
      'ለዚህ ማድረሻ የማውረጃ ቦታ ማረጋገጫ አልተከፈተም፤ ስለዚህ ማረጋገጫዎ አልተቀመጠም።';

  @override
  String get errorDropoffCheckInNotParty =>
      'ማውረጃ ቦታ መድረሱን የሚያረጋግጠው የትዕዛዙ ሹፌር ብቻ ነው። ማረጋገጫዎ አልተቀመጠም።';

  @override
  String get errorDropoffCheckInTooFar =>
      'ማረጋገጫዎ ከትዕዛዙ ማውረጃ ቦታ ከ5 ኪ.ሜ በላይ ርቆ ስለነበር አልተቀመጠም። ወደዚያ ቦታ ሲቀርቡ እንደገና ያረጋግጡ።';

  @override
  String get errorDropoffCheckInTooFarKept =>
      'ማረጋገጫዎ ከትዕዛዙ ማውረጃ ቦታ ከ5 ኪ.ሜ በላይ ርቆ ስለነበር አልተቀመጠም፣ ነገር ግን ይህ ሙከራ ለግምገማ ተቀምጧል። ወደዚያ ቦታ ሲቀርቡ እንደገና ያረጋግጡ።';

  @override
  String get errorDropoffCheckInTooLate =>
      'ማረጋገጫዎ እኛ ጋር የደረሰው ከማድረሻው የመጨረሻ ጊዜ በኋላ ስለሆነ አይቆጠርም። ለግምገማ ተቀምጧል።';

  @override
  String get errorDropoffCheckInClosed =>
      'የማድረሻው የመጨረሻ ጊዜ ስላለፈ ማረጋገጫ ተዘግቷል። ማረጋገጫዎ አልተቀመጠም።';

  @override
  String get deliveryErrorGpsPickupFar =>
      'ማንሳቱ አልተቀመጠም፤ ቅኝቱ በዝርዝሩ ላይ ካለው የመጫኛ ቦታ ከ5 ኪ.ሜ በላይ ርቆ ነበር። እቃውን ይዘው ከመሄድዎ በፊት እርሻው ላይ የገበሬውን QR ኮድ እንደገና ይቃኙ። አሁን እርሻው ላይ ከሆኑ ድጋፍ ሰጪን ያግኙ።';

  @override
  String get deliveryErrorGpsSelfPickupNoFix =>
      'ማንሳቱ አልተረጋገጠም፤ ስልክዎ ቦታ አልላከም፣ ገበሬውም ገና አልተከፈለውም። የቦታ አገልግሎትን አብርተው እርሻው ላይ የገበሬውን QR ኮድ እንደገና ይቃኙ።';

  @override
  String get deliveryErrorGpsSelfPickupNoFarmPoint =>
      'ማንሳቱ አልተረጋገጠም፤ ለዚህ ምርት የተመዘገበ የእርሻ ቦታ ስለሌለ ቦታዎን ማረጋገጥ አልተቻለም፣ ገበሬውም ገና አልተከፈለውም። ድጋፍ ሰጪን ያግኙ።';

  @override
  String get deliveryErrorGpsSelfPickupFar =>
      'ማንሳቱ አልተረጋገጠም፤ ቅኝቱ በዝርዝሩ ላይ ካለው የመጫኛ ቦታ ከ5 ኪ.ሜ በላይ ርቆ ነበር፣ ገበሬውም ገና አልተከፈለውም። እርሻው ላይ የገበሬውን QR ኮድ እንደገና ይቃኙ። አሁን እርሻው ላይ ከሆኑ ድጋፍ ሰጪን ያግኙ።';

  @override
  String get deliveryErrorGpsDropoffFar =>
      'ማድረሻው አልተረጋገጠም፤ ቦታዎ ከማውረጃ ቦታው ከ5 ኪ.ሜ በላይ ርቆ ነበር። እቃውን በሚቀበሉበት ቦታ የሹፌሩን QR ኮድ እንደገና ይቃኙ፣ ወይም ድጋፍ ሰጪን ያግኙ።';

  @override
  String get helpIntro =>
      'WeredaConnect ን እንዴት እንደሚጠቀሙ ደረጃ በደረጃ። ያለ ኢንተርኔት ማንበብ ይችላሉ።';

  @override
  String get helpYourGuide => 'የእርስዎ መመሪያ';

  @override
  String get helpMoreChapters => 'ተጨማሪ ምዕራፎች';

  @override
  String get helpEmpty =>
      'መመሪያው በዚህ የመተግበሪያ ስሪት ውስጥ ገና የለም። እዚህ ለማንበብ መተግበሪያውን ያዘምኑ።';

  @override
  String get helpEnglishOnly => 'መመሪያው ለጊዜው በእንግሊዝኛ ብቻ ነው።';

  @override
  String get helpChapterUnavailable => 'ይህን ምዕራፍ መክፈት አልተቻለም።';

  @override
  String get errorProfileNameMissing =>
      'መገለጫዎ ገና ስም የለውም፣ ስለዚህ ይህ አልተቀመጠም። በመገለጫ፣ መገለጫ አርትዕ ውስጥ ስምዎን ያክሉ፣ ከዚያ እንደገና ይሞክሩ።';

  @override
  String get errorProfileNameMissingKept =>
      'ገና አልተላከም፤ መገለጫዎ ስም የለውም። በመገለጫ፣ መገለጫ አርትዕ ውስጥ ስምዎን ያክሉ። ይህ ለውጥ በስልክዎ ላይ ተቀምጧል፣ ከዚያ በኋላ ይላካል።';

  @override
  String get deliveryErrorPartyNameMissing =>
      'ማድረሱ አልተፈጠረም፤ በዚህ ትዕዛዝ ላይ ያለ አንድ ሰው በመገለጫው ላይ ገና ስም የለውም። ስሙ በመገለጫ፣ መገለጫ አርትዕ ውስጥ ከታከለ በኋላ እንደገና ይሞክሩ።';

  @override
  String get errorDeliveryPartyNameMissingKept =>
      'ማድረሱ ገና አልተፈጠረም፤ በዚህ ትዕዛዝ ላይ ያለ አንድ ሰው በመገለጫው ላይ ስም የለውም። በስልክዎ ላይ ተቀምጧል። ስሙ በመገለጫ፣ መገለጫ አርትዕ ውስጥ ከታከለ በኋላ እንደገና ሞክር የሚለውን ይንኩ።';

  @override
  String get errorRatingInDispute =>
      'ይህ ትዕዛዝ በክርክር ላይ ነው፣ ስለዚህ ደረጃ ሊሰጠው አይችልም። ደረጃዎ አልተቀመጠም።';

  @override
  String get errorRatingNotDelivered =>
      'ደረጃው አልተቀመጠም፤ ይህ ትዕዛዝ እንደደረሰ አልተመዘገበም።';

  @override
  String get errorRatingRateLimited =>
      'የዛሬውን የደረጃ አሰጣጥ ገደብ ደርሰዋል። ደረጃዎ አልተቀመጠም። ነገ እንደገና ይሞክሩ።';

  @override
  String get liteRequests => 'ጥያቄዎች';

  @override
  String get liteRequest => 'ጥያቄ';

  @override
  String get liteRequestCompleted => 'ተጠናቋል';

  @override
  String get liteRequestWaitingForFarmer => 'ገበሬውን በመጠበቅ ላይ';

  @override
  String get liteRequestWaitingForYourAnswer => 'መልስዎን በመጠበቅ ላይ';

  @override
  String get liteDeclineRequestNote => 'እንዳልተቀበሉት ለገዢው ይነገረዋል።';

  @override
  String get liteHomeTileNewRequests => 'አዲስ ጥያቄዎች';

  @override
  String get liteHomeTileMyRequests => 'የእኔ ጥያቄዎች';

  @override
  String get liteLoginTaglineTrucker => 'ጉዞዎን ይለጥፉ፣ ገዢዎች ያግኙዎት';

  @override
  String get liteBrowseFarmers => 'የገበሬዎችን ሰብሎች ያስሱ';

  @override
  String get liteDisclaimer =>
      'WeredaConnect ሰዎችን ብቻ ያገናኛል። ገንዘብ አይይዝም፣ ማንነትም አያረጋግጥም። የሚያደርጉት ማንኛውም ስምምነት በራስዎ ኃላፊነት ነው።';

  @override
  String get liteSendRequest => 'ጥያቄ ላክ';

  @override
  String get liteSendRequestNote =>
      'በመተግበሪያው ውስጥ ገንዘብ አይንቀሳቀስም። ክፍያውንና ማጓጓዣውን እርስዎና ገበሬው ትስማማላችሁ።';

  @override
  String get liteRequestSent => 'ጥያቄው ተልኳል። ገበሬው ይመልሳል።';

  @override
  String get liteRequestSavedOffline => 'ጥያቄው በስልክዎ ላይ ተቀምጧል። ኔትወርክ ሲመለስ ይላካል።';

  @override
  String get liteEstimatedValue => 'የተገመተ ዋጋ';

  @override
  String get liteRequestCreatedBuyerNote =>
      'ገበሬው ለመመለስ 7 ቀን አለው። አሁን መደወል ወይም መልእክት መላክ ይችላሉ።';

  @override
  String get liteRequestCreatedFarmerNote =>
      'አንድ ገዢ ይህን ሰብል ይፈልጋል። ይቀበሉ ወይም አይቀበሉ። አስቀድመው መልእክት መላክ ይችላሉ። ከተቀበሉ በኋላ መደወል ይችላሉ።';

  @override
  String get liteRequestAcceptedNote =>
      'ተቀባይነት አግኝቷል። ክፍያውንና ርክክቡን በስልክ ወይም በመልእክት ተስማሙ፣ ከዚያ እንደተጠናቀቀ ምልክት ያድርጉ።';

  @override
  String get liteRequestRejectedNote => 'ገበሬው ይህን ጥያቄ አልተቀበለውም።';

  @override
  String get liteRequestCancelledNote => 'ይህ ጥያቄ ተሰርዟል።';

  @override
  String get liteRequestExpiredNote => 'ገበሬው በ7 ቀን ውስጥ ስላልመለሰ ይህ ጥያቄ አብቅቷል።';

  @override
  String get liteRequestClosedUnconfirmedNote =>
      'በ14 ቀን ውስጥ ማንም እንደተጠናቀቀ ስላላመለከተ ይህ ጥያቄ ተዘግቷል።';

  @override
  String get liteRequestAccountDeletedNote =>
      'ሌላኛው ሰው መለያውን ስለሰረዘ ይህ ጥያቄ አብቅቷል።';

  @override
  String get liteRequestCompletedNote =>
      'ይህ ስምምነት እንደተጠናቀቀ ተመዝግቧል። እርስ በርስ ደረጃ መስጠት ትችላላችሁ።';

  @override
  String get liteMarkCompleted => 'እንደተጠናቀቀ ምልክት አድርግ';

  @override
  String get liteMarkCompletedConfirmBody =>
      'ይህን የሚያደርጉት እርስዎና ሌላኛው ሰው ስምምነቱን ከጨረሳችሁ በኋላ ነው። በመተግበሪያው ውስጥ ገንዘብ አይንቀሳቀስም።';

  @override
  String get liteRequestMarkedCompleted => 'እንደተጠናቀቀ ተመዝግቧል';

  @override
  String get liteCancelRequest => 'ጥያቄውን ሰርዝ';

  @override
  String get liteCancelRequestConfirmBody => 'ለሌላኛው ሰው ይነገረዋል። ይህ ሊመለስ አይችልም።';

  @override
  String get liteRequestCancelled => 'ጥያቄው ተሰርዟል';

  @override
  String get liteTimelineSent => 'ጥያቄ ተልኳል';

  @override
  String get liteTimelineAnswered => 'ገበሬው መልሷል';

  @override
  String get liteTimelineCompleted => 'ስምምነቱ ተጠናቋል';

  @override
  String get liteCallFarmer => 'ለገበሬው ደውል';

  @override
  String get liteCallTrucker => 'ለሹፌሩ ደውል';

  @override
  String get liteContactListingNote =>
      'በዋጋ፣ በክፍያና በርክክብ ለመስማማት ይደውሉ ወይም መልእክት ይላኩ።';

  @override
  String get liteShowNumber => 'ቁጥሩን አሳይ';

  @override
  String get liteContactRevealTitle => 'ከመደወልዎ በፊት';

  @override
  String get liteContactOfflineFirst =>
      'ይህን ቁጥር ለመጀመሪያ ጊዜ ለማየት ኔትወርክ ያስፈልጋል። ከዚያ በኋላ በስልክዎ ላይ ይቆያል።';

  @override
  String get liteContactRateLimited =>
      'ለዛሬ የተፈቀደውን የስልክ ቁጥር ብዛት አይተዋል። ነገ እንደገና ይሞክሩ፣ ወይም መልእክት ይላኩ።';

  @override
  String get liteContactBlocked => 'ይህ ሰው ከእርስዎ ጥሪ ወይም መልእክት አይቀበልም።';

  @override
  String get liteContactNotFound => 'ይህ ዝርዝር ከአሁን በኋላ የለም።';

  @override
  String get liteContactFailed => 'ቁጥሩን ማግኘት አልተቻለም። እንደገና ይሞክሩ።';

  @override
  String get liteMessageRateLimited =>
      'ለዛሬ የተፈቀደውን የመልእክት ብዛት ልከዋል። ይህ መልእክት አልተላከም።';

  @override
  String get liteMessageBlocked => 'ይህ ሰው ከእርስዎ መልእክት አይቀበልም። ይህ መልእክት አልተላከም።';

  @override
  String get liteChatOwnerRepliesOnly =>
      'ገዢው የመጀመሪያውን መልእክት ከላከ በኋላ እዚህ መጻፍ ይችላሉ።';

  @override
  String get liteChatBuyersOnly => 'ስለ ዝርዝር ውይይት መጀመር የሚችለው ገዢ ብቻ ነው።';

  @override
  String get liteBlockUser => 'ተጠቃሚውን አግድ';

  @override
  String get liteUnblockUser => 'እገዳውን አንሳ';

  @override
  String get liteBlockUserConfirmBody =>
      'ይህ ሰው ስለ ዝርዝሮችዎ ሊደውልልዎ ወይም መልእክት ሊልክልዎ አይችልም።';

  @override
  String get liteUserBlocked => 'ተጠቃሚው ታግዷል';

  @override
  String get liteUserUnblocked => 'እገዳው ተነስቷል';

  @override
  String get liteReportUser => 'ተጠቃሚውን ሪፖርት አድርግ';

  @override
  String get liteReportUserSent => 'እናመሰግናለን። ቡድናችን ይህን ሪፖርት ይመለከታል።';

  @override
  String get liteDeleteAccountKeptRecords => 'ጥያቄዎችዎ';

  @override
  String get liteDeleteAccountKeptReason =>
      'ክፍት ጥያቄዎች ይሰረዛሉ። ያለፉ ጥያቄዎች ለሌላኛው ሰው ይቆያሉ፣ በእነሱ ላይ ያለው ስምዎም የተሰረዘ ተጠቃሚ በሚል ይተካል።';

  @override
  String get liteActionAnswerRequest => 'አዲሱን ጥያቄ ይመልሱ';

  @override
  String get liteRateBuyer => 'ገዢውን ደረጃ ይስጡ';

  @override
  String get liteRequestAcceptedSent => 'ጥያቄውን ተቀብለዋል።';

  @override
  String get liteRequestDeclinedSent => 'ጥያቄውን አልተቀበሉም።';

  @override
  String get liteKeepRequest => 'ጥያቄውን አቆይ';

  @override
  String get liteRequestDetails => 'የጥያቄ ዝርዝር';

  @override
  String get liteNotifRequestTitle => 'አዲስ ጥያቄ';

  @override
  String liteNotifRequestBody(String buyer) {
    return '$buyer ሰብልዎን ይፈልጋል። ይቀበሉ ወይም አይቀበሉ።';
  }

  @override
  String get liteNotifAcceptedTitle => 'ጥያቄው ተቀባይነት አግኝቷል';

  @override
  String liteNotifAcceptedBody(String farmer) {
    return '$farmer ጥያቄዎን ተቀብሏል። ክፍያውንና ርክክቡን ለመስማማት ይደውሉ ወይም መልእክት ይላኩ።';
  }

  @override
  String get liteNotifRejectedTitle => 'ጥያቄው ተቀባይነት አላገኘም';

  @override
  String liteNotifRejectedBody(String farmer) {
    return '$farmer ጥያቄዎን አልተቀበለም።';
  }

  @override
  String get liteNotifCancelledTitle => 'ጥያቄው ተሰርዟል';

  @override
  String get liteNotifCancelledBody => 'ጥያቄው ተሰርዟል።';

  @override
  String get liteNotifCompletedTitle => 'ስምምነቱ ተጠናቋል';

  @override
  String get liteNotifCompletedBody =>
      'ጥያቄው እንደተጠናቀቀ ተመዝግቧል። እርስ በርስ ደረጃ መስጠት ትችላላችሁ።';

  @override
  String get liteOrderBlocked => 'ይህ አርሶ አደር ከእርስዎ ጥያቄ አይቀበልም። ጥያቄው አልተላከም።';

  @override
  String get liteOrderRateLimited =>
      'ዛሬ የተፈቀደውን 20 ጥያቄ ልከዋል። ነገ እንደገና ይሞክሩ። ጥያቄው አልተላከም።';

  @override
  String get liteContactUnavailable =>
      'ቁጥሩን አሁን ማሳየት አልተቻለም። ከጥቂት ጊዜ በኋላ እንደገና ይሞክሩ።';

  @override
  String get liteContactBusy => 'አሁን ብዙ ጥያቄዎች አሉ። አንድ ደቂቃ ጠብቀው እንደገና ይሞክሩ።';

  @override
  String get liteMessageListingGone => 'ይህ ዝርዝር ከአሁን በኋላ የለም። ይህ መልእክት አልተላከም።';

  @override
  String get liteReportUserNoContact =>
      'ሪፖርት ማድረግ የሚችሉት መልእክት ወይም ጥያቄ የላከልዎትን ሰው ብቻ ነው። ሪፖርቱ አልተላከም።';

  @override
  String get liteMyWantedCrops => 'የምፈልጋቸው ሰብሎች';

  @override
  String get liteDeleteWanted => 'ፍላጎቱን ሰርዝ';

  @override
  String get liteDeleteWantedConfirm =>
      'ይህ የሰብል ፍላጎት ይሰረዝ? ለእሱ የተዛማጅ ማሳወቂያዎችን አያገኙም።';

  @override
  String get liteWantedDeleted => 'ፍላጎቱ ተሰርዟል';

  @override
  String get liteWantedFulfilled => 'እንደተገኘ ምልክት ተደርጓል';

  @override
  String get liteWantedSaveHint => 'ይህን ማስቀመጥ አዲስ ተዛማጆች ሲመጡ እንድናሳውቅዎ ያስችላል';

  @override
  String get liteOlderOrder => 'የቆየ ትዕዛዝ';

  @override
  String get liteOlderOrderNote => 'ይህ የቆየ ትዕዛዝ ነው። በዚህ የመተግበሪያ ስሪት አይገኝም።';

  @override
  String get liteTrackYourRequests => 'ጥያቄዎችዎን ይከታተሉ';

  @override
  String get liteManageRequests => 'የመጡ ጥያቄዎችን ይመልሱ';

  @override
  String get liteNoRequests => 'እስካሁን ጥያቄ የለም';

  @override
  String get liteRequestsWillAppear => 'ጥያቄዎችዎ እዚህ ይታያሉ';

  @override
  String get liteTripsClosed => 'ተዘግቷል';

  @override
  String get liteYourArea => 'አካባቢዎ';

  @override
  String get liteYourAreaLine => 'አካባቢዎ፦';

  @override
  String get liteNeededByDateHint => 'ከቀንዎ ጋር የሚስማሙ ሰብሎችን ለማግኘት እንጠቀምበታለን';

  @override
  String get liteTruckerDescription => 'ገዢዎች እንዲደውሉልዎ ጉዞዎችዎን ይዘርዝሩ';

  @override
  String get liteFarmerDescription => 'ሰብሎችን ለሽያጭ ይዘርዝሩ፣ ገዢዎች ያገኙዎታል';

  @override
  String liteMyCropsNoRequestsYet(String quantity) {
    return '$quantity ኩንታል፣ እስካሁን ጥያቄ የለም';
  }

  @override
  String get liteMyCropsNoRequestsShort => 'እስካሁን ጥያቄ የለም';

  @override
  String get liteLoginTaglineFarmer => 'ምርትዎን ይዘርዝሩ፣ ገዢዎች ያገኙዎታል';

  @override
  String liteMyCropsRequestedOf(String ordered, String total) {
    return 'ከ$total ኩንታል $ordered ተጠይቋል';
  }

  @override
  String liteMyCropsRequestedOfKg(String ordered, String total) {
    return 'ከ$total ኪግ $ordered ተጠይቋል';
  }

  @override
  String get liteBuyerDescription => 'ሰብሎችንና ጉዞዎችን ያግኙ፣ ከዚያ ይደውሉ ወይም መልእክት ይላኩ';

  @override
  String get liteReportUserPrivacyNote =>
      'ይህ ሰው ማን ሪፖርት እንዳደረገው አያይም። ቡድናችን እያንዳንዱን ሪፖርት ይመረምራል።';

  @override
  String get liteRateFarmer => 'ገበሬውን ደረጃ ይስጡ';

  @override
  String get liteEditListingChanged =>
      'ይህ ዝርዝር ከከፈቱት በኋላ ተቀይሯል። ይመልከቱትና እንደገና ያስተካክሉ።';

  @override
  String get liteErrorCropHasOpenRequests =>
      'ይህ ዝርዝር ክፍት ጥያቄዎች አሉት። መጀመሪያ ይመልሷቸው።';

  @override
  String get liteActionNeededLoadFailed => 'እርስዎን የሚጠብቁ ጥያቄዎችን ማረጋገጥ አልተቻለም።';

  @override
  String get liteMyCropsEmptyBody =>
      'ገዢዎች እንዲያገኙት እና ጥያቄ እንዲልኩልዎ የመጀመሪያ ሰብልዎን ይዘርዝሩ።';

  @override
  String get liteProfileEditNote =>
      'ከአሁን በኋላ የሚፈጥሯቸው ዝርዝሮች፣ ጉዞዎች እና ጥያቄዎች አዲሱን ስምዎን እና ወረዳዎን ያሳያሉ። ቀደም ብለው የፈጠሯቸው የቀድሞውን መረጃ ይይዛሉ።';

  @override
  String liteDeleteAccountBlockerRequest(int count) {
    return 'ክፍት ጥያቄዎች፦ $count';
  }

  @override
  String liteRequestShort(String id) {
    return 'ጥያቄ #$id';
  }

  @override
  String get liteErrorRequestRefused =>
      'ይህ በጥያቄው ላይ አሁን አይፈቀድም፣ ስለዚህ ምንም አልተቀየረም።';

  @override
  String get liteErrorRequestNotSent =>
      'ይህ ጥያቄ ሊላክ አልቻለም፣ ስለዚህ ተወግዷል። እባክዎ እንደገና ይላኩ።';

  @override
  String get liteErrorRequestCancelNotAllowed => 'ይህ ጥያቄ አሁን ሊሰረዝ አይችልም።';

  @override
  String get liteErrorRatingNotCompleted =>
      'ደረጃው አልተቀመጠም፤ ይህ ጥያቄ እንደተጠናቀቀ አልተመዘገበም።';

  @override
  String get liteAppUpdateBannerMessage =>
      'ጥያቄ ለመላክ ወይም ለመቀየር እባክዎ መተግበሪያውን ያዘምኑ። ሌላው ሁሉ እንደተለመደው ይሰራል።';

  @override
  String get liteUnauthorizedRequest => 'ይህን ጥያቄ ለማየት ፍቃድ የሎትም።';

  @override
  String liteReputationReliability(String pct) {
    return 'ከጥያቄዎች $pct% ተጠናቀዋል';
  }

  @override
  String get liteNotifReminderBody => 'ይህ ጥያቄ መልስዎን እየጠበቀ ነው።';

  @override
  String get liteNotifRateReminderTitle => 'ስምምነትዎን ደረጃ ይስጡ';

  @override
  String get liteNotifRateReminderBody => 'እንዴት እንደነበር ለሌሎች ያሳውቁ።';

  @override
  String get liteNotifGenericTitle => 'የጥያቄ መረጃ';

  @override
  String get liteNotifGenericBody => 'ምን እንደተለወጠ ለማየት ጥያቄውን ይክፈቱ።';

  @override
  String get liteSplashSubtitle => 'ገበሬዎች፣ የመኪና ሹፌሮች እና ገዢዎች የሚገናኙበት አንድ መድረክ።';

  @override
  String get liteOlderDeliveryNote => 'ይህ የቆየ ማድረስ ነው። በዚህ የመተግበሪያ ስሪት አይገኝም።';
}
