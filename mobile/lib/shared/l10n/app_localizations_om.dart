// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Oromo (`om`).
class AppLocalizationsOm extends AppLocalizations {
  AppLocalizationsOm([String locale = 'om']) : super(locale);

  @override
  String get appName => 'WeredaConnect';

  @override
  String get appNameLite => 'WeredaConnect Lite';

  @override
  String get appTitle => 'WeredaConnect';

  @override
  String get welcomeMessage => 'Gara WeredaConnect baga nagaan dhuftan';

  @override
  String get welcomeTitle => 'Gara WeredaConnect Baga Nagaan Dhuftan';

  @override
  String welcomeBackUser(String userName) {
    return 'Baga nagaan dhuftan, $userName';
  }

  @override
  String get worksOffline => 'Neetworkii malee ni hojjeta';

  @override
  String get offlineMode => 'Neetworkii malee';

  @override
  String get syncPending => 'Ergamuuf eegaa jira';

  @override
  String get taglineShort =>
      'Qonnaan Bultootaa, Konkolaataa fi Bitootaa Walitti Hidhuu';

  @override
  String get telebirrPayment => 'Kaffaltii Telebirr';

  @override
  String get syncInProgress => 'Ergamaa jira...';

  @override
  String get syncComplete => 'Hundi ergameera';

  @override
  String get syncFailed => 'Hin ergamne';

  @override
  String get retry => 'Irra Deebi\'ii Yaali';

  @override
  String get syncNow => 'Amma ergi';

  @override
  String get selectLanguagePrompt => 'Afaan Kee Filadhu';

  @override
  String get cancel => 'Dhiisi';

  @override
  String get save => 'Olkaa\'i';

  @override
  String get delete => 'Haqi';

  @override
  String get edit => 'Gulaal';

  @override
  String get editProfile => 'Piroofaayilii Gulaaluu';

  @override
  String get settings => 'Qindaa\'ina';

  @override
  String get skip => 'Utaalu';

  @override
  String get language => 'Afaan';

  @override
  String get dataUsage => 'Itti Fayyadama Deetaa';

  @override
  String get dataSaverMode => 'Haalata Deetaa Qusachuu';

  @override
  String get kebele => 'Gandaa';

  @override
  String get wereda => 'Aanaa';

  @override
  String get errorOccurred => 'Dogongora Uumameera';

  @override
  String get errorNoPermission => 'Kana ilaaluuf hayyama hin qabdan.';

  @override
  String get errorSecureConnectionFailed =>
      'Walqunnamtii nageenya qabu uumuun hin danda\'amne. Appii haaromsaa yookiin neetworkii biraa yaalaa.';

  @override
  String get noInternetConnection => 'Walitti Dhufeenya Interneetii Hin Jiru';

  @override
  String get errorSessionExpired =>
      'Yeroon seensa keessanii xumurameera. Maaloo irra deebi\'aa seenaa.';

  @override
  String get errorConflict =>
      'Kun bakka biraatti jijjiirameera. Maaloo haaromsaa irra deebi\'aa yaalaa.';

  @override
  String get errorOrderRefused =>
      'Tarkaanfiin ajaja kanaa amma hin hayyamamu, kanaaf wanti jijjiirame hin jiru.';

  @override
  String get errorOrderNotPlaced =>
      'Ajajni kun galmaa\'uu hin dandeenye, kanaaf haqameera. Maaloo irra deebi\'aa ajajaa.';

  @override
  String get errorChangeNotSaved => 'Jijjiiramni kun hin fudhatamne.';

  @override
  String get errorListingDetailsNotAccepted =>
      'Odeeffannoon tarree midhaanii keessanii hin fudhatamne. Sirreessaatii irra deebi\'aa yaalaa.';

  @override
  String get errorTripDetailsNotAccepted =>
      'Odeeffannoon imala keessanii hin fudhatamne. Sirreessaatii irra deebi\'aa yaalaa.';

  @override
  String get showingCachedResults =>
      'Bu\'aawwan kuufaman agarsiisaa jira — haaromsuun hin dandaʼamne.';

  @override
  String get dataWillSyncWhenOnline =>
      'Yeroo neetworkiin jiru daataan keessan ni ergama';

  @override
  String get offlineReady => 'Neetworkii malee ni hojjeta';

  @override
  String get home => 'Mana';

  @override
  String get howItWorks => 'Akkamitti akka hojjetu';

  @override
  String get listings => 'Tarreewwan';

  @override
  String get profile => 'Ibsa';

  @override
  String get about => 'Waa\'ee';

  @override
  String get logout => 'Ba\'i';

  @override
  String get cropListings => 'Tarreewwan Midhaan';

  @override
  String get noCropListings => 'Tarreen midhaan amma hin jiru';

  @override
  String get createListing => 'Tarree Uumi';

  @override
  String get myProfile => 'Ibsa Koo';

  @override
  String get next => 'Itti Aanuu';

  @override
  String get notLoggedIn => 'Hin seenne';

  @override
  String get notifications => 'Beeksisa';

  @override
  String get login => 'Seeni';

  @override
  String get comingSoon => 'Dhiyoo Dhufa';

  @override
  String get connectWithMarkets => 'Gabaa Naannoo waliin Walquunnamuu';

  @override
  String get createAccount => 'Herrega Uumuu';

  @override
  String get currentLanguage => 'Afaan Oromoo';

  @override
  String get dataSaverDescription => 'Itti fayyadama daataa hir\'isi';

  @override
  String get aboutDescription =>
      'Waltajjii loojistikii qonnaa neetworkii malee hojjetu';

  @override
  String get aboutTagline =>
      'Qonnaan buultota Itoophiyaa, konkolaatota fe\'aa fi bitootaa walitti dhufeenya';

  @override
  String aboutMapDataCredit(String credit) {
    return 'Odeeffannoo kaartaa: $credit';
  }

  @override
  String get activeListings => 'tarreewwan socho\'oo';

  @override
  String get register => 'Galmaa\'i';

  @override
  String get phoneNumber => 'Lakkoofsa Bilbilaa';

  @override
  String get password => 'Jecha Icciitii';

  @override
  String get showPassword => 'Jecha icciitii agarsiisi';

  @override
  String get hidePassword => 'Jecha icciitii dhoksi';

  @override
  String get confirmPassword => 'Jecha Icciitii Mirkaneessi';

  @override
  String get fullName => 'Maqaa Guutuu';

  @override
  String get displayName => 'Maqaa Agarsiisaa';

  @override
  String get displayNameHelper => 'Maqaa gabaatti namoota birootiif mul\'atu';

  @override
  String get verifiedLegalName => 'Maqaa Seeraa Mirkanaa\'e';

  @override
  String get selectRole => 'Ga\'ee Filadhu';

  @override
  String get farmer => 'Qotee Bulaa';

  @override
  String get trucker => 'Konkolaataa Fe\'aa';

  @override
  String get updateDetails => 'Maqaa fi ibsa kee haaromsi';

  @override
  String get buyer => 'Bitaa';

  @override
  String get enterOtp => 'Koodii Mirkaneessaa Galchi';

  @override
  String get otpSent =>
      'Koodiin mirkaneessaa gara bilbila keessaniitti ergameera';

  @override
  String get verifyOtp => 'Mirkaneessi';

  @override
  String get viewOrderHistory => 'Seenaa ajaja kee ilaali';

  @override
  String get voiceSupport => 'Afaan Keetiin Deeggarsa Sagalee';

  @override
  String get resendOtp => 'Irra Deebi\'ii Ergi';

  @override
  String get signUp => 'Galmaa\'i';

  @override
  String get alreadyHaveAccount => 'Akkaawuntii qabduu?';

  @override
  String get dontHaveAccount => 'Akkaawuntii hin qabduu?';

  @override
  String get forgotPassword => 'Jecha Icciitii Irraanfatteettaa?';

  @override
  String get loginYourRole => 'Gahee kee';

  @override
  String get loginAsFarmer => 'Akka Qotee Bulaatti Seeni';

  @override
  String get loginAsTrucker => 'Akka Konkolaachisaatti Seeni';

  @override
  String get loginAsBuyer => 'Akka Bitaatti Seeni';

  @override
  String get loginTaglineFarmer => 'Oomisha kee gurguri, ajaja hunda hordofi';

  @override
  String get loginTaglineTrucker =>
      'Konkolaataa kee guuti, yeroo geessitu kaffaltii kee argadhu';

  @override
  String get loginTaglineBuyer =>
      'Midhaanii fi geejjiba bakka tokkotti argadhu';

  @override
  String get orderCheckoutApproveNote =>
      'Kaffaltii Telebirr keessatti mirkaneessuu qabdu. Sana booda hanga geessuu mirkaneessitanitti maallaqni Eeskiroo keessatti qabama.';

  @override
  String get paymentNotPaidPill => 'Hin kaffalamne';

  @override
  String get paymentFailedTitle => 'Kaffaltiin hin milkoofne';

  @override
  String get paymentFailedBody =>
      'Herrega Telebirr keessan irraa maallaqni hin fudhatamne, ajajni keessanis akkuma olkaa\'ametti jira.';

  @override
  String get paymentTryAgain => 'Kaffaltii irra deebi\'aa yaalaa';

  @override
  String get paymentOfflineBody =>
      'Kaffaltiin neetworkii barbaada. Ajajni keessan bilbila kana irratti olkaa\'ameera.';

  @override
  String get paymentBackToOrder => 'Gara ajajaatti deebi\'i';

  @override
  String get getStarted => 'Jalqabi';

  @override
  String get loginOnline => 'Interneetiin seeni';

  @override
  String get loginOffline => 'Neetworkii malee seeni';

  @override
  String get offlineModeIndicator =>
      'Neetworkiin hin jiru. Hojiin keessan bilbila keessan irratti olkaa\'ameera.';

  @override
  String get passwordRequirements =>
      'Jecha icciitiin yoo xiqqaate qubeelee 8, qubee xixiqqaa fi lakkoofsa of keessatti qabaachuu qaba';

  @override
  String get phoneNumberRequired => 'Lakkoofsi bilbilaa barbaachisaadha';

  @override
  String get invalidPhoneFormat =>
      'Lakkoofsi bilbilaa sirrii miti. +251XXXXXXXXX, 00251XXXXXXXXX, ykn 0XXXXXXXXX fayyadami';

  @override
  String get invalidCredentials =>
      'Lakkoofsi bilbilaa ykn jecha icciitii sirrii miti';

  @override
  String get resetCodeInvalid =>
      'Koodiin mirkaneessaa sirrii miti. Maaloo mirkaneessitanii irra deebi\'aa yaalaa.';

  @override
  String get resetCodeExpired =>
      'Koodiin mirkaneessaa yeroon isaa darbeera. Maaloo kan haaraa gaafadhaa.';

  @override
  String get phoneAlreadyRegistered =>
      'Lakkoofsi bilbilaa kun duraanuu galmaa\'eera';

  @override
  String get invalidOtp => 'Koodiin mirkaneessaa sirrii miti';

  @override
  String get otpExpired => 'Koodiin mirkaneessaa darbeeera. Haaraa gaafadhu';

  @override
  String get authRateLimitExceeded =>
      'Yaalii baay\'ee. Maaloo booda irra deebi\'ii yaali.';

  @override
  String get authServerError =>
      'Rakkoon gama keenyaan uumameera. Maaloo booda irra deebi\'ii yaali.';

  @override
  String get authServiceUnavailable =>
      'Tajaajilli mirkaneessuu yeroo ammaa hin argamu. Maaloo booda irra deebi\'ii yaali.';

  @override
  String get authNetworkError =>
      'Interneetiin hin jiru. Maaloo walqunnamtii keessan mirkaneessaa.';

  @override
  String authAccountLocked(String duration) {
    return 'Yaalii baay\'ee waan kufteef herregni keessan cufameera. Erga $duration booda irra deebi\'ii yaali.';
  }

  @override
  String durationSeconds(int count) {
    return 'sekoondii $count';
  }

  @override
  String durationMinutes(int count) {
    return 'daqiiqaa $count';
  }

  @override
  String durationHours(int count) {
    return 'sa\'aatii $count';
  }

  @override
  String get phoneNotVerified =>
      'Lakkoofsi bilbilaa hin mirkanaa\'iin. Maaloo mirkaneessa OTP xumuraa.';

  @override
  String get authApiNotConfigured =>
      'Qophiin appii hin xumuramne. Maaloo gargaarsa quunnamaa.';

  @override
  String get authOfflineNotAvailable =>
      'Neetworkii malee seenuuf, dursa interneetiin seenaa.';

  @override
  String get authAccountDisabled =>
      'Herregni keessan cufameera. Gargaarsa quunnamaa.';

  @override
  String get authPasswordResetRequired =>
      'Jecha icciitii haareffachuun barbaachisa. Maaloo jecha icciitii keessan haareffadhaa.';

  @override
  String get authOtpAttemptsExceeded =>
      'Yaalii baay\'ee kufee. Koodii haaraa gaafadhu.';

  @override
  String get registrationSuccess =>
      'Galmaa\'uun milkaa\'eera! Maaloo bilbila keessan mirkaneessaa';

  @override
  String get loginSuccess => 'Seenuun milkaa\'eera!';

  @override
  String get logoutConfirmation => 'Dhugumatti ba\'uu barbaadduu?';

  @override
  String get manageAlerts => 'Beeksisa bulchi';

  @override
  String get myListings => 'Tarree Koo';

  @override
  String get browseListings => 'Tarree Barbaadi';

  @override
  String get market => 'Gabaa';

  @override
  String get marketCrops => 'Midhaan';

  @override
  String get marketTransport => 'Geejjiba';

  @override
  String get orders => 'Ajaja';

  @override
  String get myOrders => 'Ajaja Koo';

  @override
  String get clearOfflineData => 'Daataa bilbila irratti olkaa\'ame haquu?';

  @override
  String get clearOfflineDataDescription =>
      'Yoo daataa kana hin haqiin neetworkii malee seenuu dandeessu';

  @override
  String get ethiopianPhoneExample => 'Fakkeenya: 0911234567 ykn +251911234567';

  @override
  String get characters => 'qubeelee';

  @override
  String get cropTypeTeff => 'Xaafii';

  @override
  String get cropTypeWheat => 'Qamadii';

  @override
  String get cropTypeBarley => 'Garbuu';

  @override
  String get cropTypeMaize => 'Boqqolloo';

  @override
  String get cropTypeChickpea => 'Shumburaa';

  @override
  String get cropTypeLentils => 'Misira';

  @override
  String get cropTypeSorghum => 'Mashilaa';

  @override
  String get cropTypeCoffee => 'Buna';

  @override
  String get cropTypeSesame => 'Saliixaa';

  @override
  String get selectCropType => 'Gosa Midhaan Filadhu';

  @override
  String get priceInBirr => 'Gatii (Birrii/kg)';

  @override
  String get location => 'Bakka';

  @override
  String get description => 'Ibsa';

  @override
  String get audioNote => 'Yaadannoo Sagalee';

  @override
  String get recordAudioNote => 'Yaadannoo Sagalee Galmeessi';

  @override
  String get cropLocationCoordinatesRequired =>
      'GPS hin argamu. Bakka keessan tarree keessaa filadhaa ykn GPS banaa.';

  @override
  String get cropLocationOff =>
      'Tajaajilli bakkaa cufameera. Banaatii irra deebi\'aa yaalaa, ykn aanaa keessan tarree irraa filadhaa.';

  @override
  String get cropLocationNotAllowed =>
      'Hayyamni bakkaa hin kennamne. Irra deebi\'aa yaalaatii hayyamaa, ykn aanaa keessan tarree irraa filadhaa.';

  @override
  String get cropLocationBlocked =>
      'Appii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina appii keessatti hayyamaa, ykn aanaa keessan tarree irraa filadhaa.';

  @override
  String get cropLocationBlockedWeb =>
      'Marsariitii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina marsariitii brawuzarii keessatti hayyamaa, ykn aanaa keessan tarree irraa filadhaa.';

  @override
  String get cropTypeRequired => 'Maaloo gosa midhaan filadhaa';

  @override
  String get quantityRequired => 'Maaloo hamma galchaa';

  @override
  String get priceRequired => 'Gatiin barbaachisaadha';

  @override
  String get locationRequired => 'Maaloo bakka galchaa';

  @override
  String get listingSaved => 'Tarreen milkaa\'inaan olkaa\'ameera';

  @override
  String get listingDeleted => 'Tarreen haqameera';

  @override
  String get editListing => 'Tarree Gulaali';

  @override
  String get editListingNote =>
      'Hamma hafe, gatii ykn ibsa jijjiiri. Midhaan, suuraawwan ykn bakka jijjiiruuf tarree kana haqiitii irra deebi\'ii galchi.';

  @override
  String get deleteListingTitle => 'Tarree kana haquu?';

  @override
  String get deleteListingBody =>
      'Bittoonni kana booda hin argan. Deebisuun hin danda\'amu.';

  @override
  String get editListingChanged =>
      'Tarreen kun erga banattee jijjiirameera, tarii ajajni tokko gariisaa fudhatee jira. Ilaaliitii irra deebi\'ii gulaali.';

  @override
  String get editListingWaiting =>
      'Jijjiirama dhumaa tarree kana irratti gootan ammallee hin ergamne. Yeroo interneetii qabdanii erga ergamee booda irra deebi\'aa gulaalaa.';

  @override
  String get deleteListingOrdersUnreadable =>
      'Ajajoota tarree kanaa mirkaneessuun hin danda\'amne. Yeroo interneetii qabdan irra deebi\'aa yaalaa.';

  @override
  String get allCrops => 'Hunda';

  @override
  String get quintals => 'kuntaala';

  @override
  String get etbPerKg => 'Birrii/kg';

  @override
  String get exploreAsGuest => 'Akka Keessummaatti Qoradhu';

  @override
  String get notAuthenticated => 'Tarkaanfii kana fudhachuuf seenuu qabdu';

  @override
  String get passwordsDoNotMatch => 'Jecha icciitiin wal hin simne';

  @override
  String get enterSixDigitCode => 'Maaloo koodii lakkoofsota 6 galchaa';

  @override
  String resendCodeCountdown(int seconds) {
    return 'Koodii irra deebi\'ii erguu sekoondii $seconds keessatti';
  }

  @override
  String get listingStatusActive => 'Ka\'aa Jiru';

  @override
  String get listingStatusDraft => 'Qophii';

  @override
  String get listingStatusSold => 'Gurguramee Jira';

  @override
  String get listingStatusReserved => 'Qabamee';

  @override
  String get listingStatusExpired => 'Darbe';

  @override
  String get listingFilterAll => 'Hunda';

  @override
  String get listingSeedTestButton => 'Tarree Qormaataa Uumi';

  @override
  String get backToHome => 'Gara Manatti Deebi\'i';

  @override
  String get tripListings => 'Tarree Imaltuu';

  @override
  String get createTrip => 'Imala Uumi';

  @override
  String get browseTrips => 'Imala Barbaadi';

  @override
  String get myTrips => 'Imala Koo';

  @override
  String get listsRouteFrom => 'Irraa';

  @override
  String get listsRouteTo => 'Gara';

  @override
  String get listsMyTripsPrivacyNote =>
      'Imala kee asitti si qofatu arga. Bitattoonni Gabaa keessatti argatu.';

  @override
  String get listsAllTripsNote => 'Imala banaa konkolaachisaa hunda irraa.';

  @override
  String get listsKeepTrip => 'Imala tursi';

  @override
  String get tripDetails => 'Bal\'ina Imaltuu';

  @override
  String get fromWoreda => 'Irraa (Ka\'umsaa)';

  @override
  String get toWoreda => 'Gara (Ga\'umsaa)';

  @override
  String get departureDate => 'Guyyaa Ka\'umsaa';

  @override
  String get tripStatusOpen => 'Banaa';

  @override
  String get tripStatusMatched => 'Walsiimame';

  @override
  String get tripStatusInTransit => 'Karaa Irra';

  @override
  String get tripStatusDelivered => 'Ga\'e';

  @override
  String get tripStatusCancelled => 'Haqame';

  @override
  String get noTripsFound => 'Imalti hin argamne';

  @override
  String get tripCreatedSuccess => 'Imalti milkaa\'inaan uumame!';

  @override
  String get tripCancelledSuccess => 'Imalti haqame';

  @override
  String get filterByRoute => 'Karaan cali';

  @override
  String get availableCapacity => 'Dandeettii jiru';

  @override
  String get selectDepartureDate => 'Guyyaa ka\'umsaa filadhu';

  @override
  String get truckerContact => 'Quunnamtii Konkolaachisaa';

  @override
  String get fromWoredaRequired => 'Aanaan ka\'umsaa barbaachisaadha';

  @override
  String get toWoredaRequired => 'Aanaan ga\'umsaa barbaachisaadha';

  @override
  String get departureDateRequired => 'Guyyaan ka\'umsaa barbaachisaadha';

  @override
  String get capacityRequired => 'Dandeettiin barbaachisaadha';

  @override
  String get invalidPrice =>
      'Gatiin Birrii 0.01 hanga Birrii 10000 ta\'uu qaba';

  @override
  String get sameOriginDestination =>
      'Ka\'umsaa fi ga\'umsaan tokko ta\'uu hin danda\'u';

  @override
  String get findTransport => 'Geejjiba Barbaadi';

  @override
  String get viewCropListings => 'Tarreewwan midhaan kee ilaali';

  @override
  String get cancelTrip => 'Imala Haqi';

  @override
  String get cancelTripConfirmation =>
      'Imala kana haquuf mirkanii? Tarkaanfiin kun deebi\'uu hin danda\'u.';

  @override
  String get truckerName => 'Maqaa Konkolaachisaa';

  @override
  String get truckerPhone => 'Bilbila Konkolaachisaa';

  @override
  String get route => 'Karaa';

  @override
  String get viewTripListings => 'Tarreewwan imaltuu kee ilaali';

  @override
  String get trips => 'Imaltuu';

  @override
  String get truckerNameRequired => 'Maqaan konkolaachisaa barbaachisaadha';

  @override
  String get vehiclePlate => 'Lakkoofsa Gabatee Konkolaataa';

  @override
  String get vehicleDescription => 'Ibsa Konkolaataa';

  @override
  String get deliveries => 'Geejjibaalee';

  @override
  String get deliveryMyDeliveries => 'Geejjibaalee Koo';

  @override
  String get deliveryDetails => 'Bal\'insa Geejjibaa';

  @override
  String get restDeliveryTimeline => 'Sarara Yeroo Geejjibaa';

  @override
  String get deliveryScanQrCode => 'Koodii QR Iskaan';

  @override
  String get deliveryShowQrCode => 'Koodii QR';

  @override
  String get deliveryRaiseDispute => 'Komii Dhiyeessi';

  @override
  String get deliveryStatusPending => 'Eeggataa';

  @override
  String get deliveryStatusPickedUp => 'Fudhatame';

  @override
  String get deliveryStatusInTransit => 'Daandii Irra';

  @override
  String get deliveryStatusDelivered => 'Geejjibame';

  @override
  String get deliveryStatusDisputed => 'Komii';

  @override
  String get deliveryStatusCancelled => 'Haqame';

  @override
  String get deliveryConfirmPickup => 'Fudhachuu Mirkaneessi';

  @override
  String get deliveryConfirmDelivery => 'Geejjiba Mirkaneessi';

  @override
  String get deliverySelfPickupConfirm =>
      'Fudhachuuf QR qonnaan bulaa iskaanii godhi';

  @override
  String get deliverySelfPickupPayFirst =>
      'Duraan eeskiroo keessa kaffali, ergasii qonnaan bulaa biratti fudhachuuf iskaanii godhi.';

  @override
  String get orderOpenDelivery => 'Geejjiba bani';

  @override
  String get orderCollectMyself => 'Ani ofiin nan fudhadha';

  @override
  String get deliveryScanQr => 'QR Iskaan';

  @override
  String get deliveryShowQr => 'Koodii QR Agarsiisi';

  @override
  String get deliveryRaiseDisputeAction => 'Komii Galchi';

  @override
  String get deliveryCancel => 'Geejjiba Haqi';

  @override
  String get deliveryTakePhoto => 'Suuraa Kaasi';

  @override
  String get deliveryTimeLabel => 'Yeroo';

  @override
  String get deliveryRegenerateQr => 'QR Haaromsi';

  @override
  String get deliveryFarmer => 'Qonnaan Bulaa';

  @override
  String get deliveryTrucker => 'Konkolaachisaa';

  @override
  String get deliveryBuyer => 'Bitaa';

  @override
  String deliveryGpsAccuracy(String meters) {
    return 'Sirrii: ${meters}m';
  }

  @override
  String get deliveryGpsCaptured => 'GPS Qabame';

  @override
  String get deliveryGpsUnavailable => 'GPS Hin Argamne';

  @override
  String get deliveryGpsWithinRange => 'Bal\'ina Keessa';

  @override
  String get deliveryGpsOutOfRange => 'Bal\'ina Alaa';

  @override
  String get deliveryGpsCapturing => 'GPS Qabamaa...';

  @override
  String get deliveryGpsLabel => 'GPS';

  @override
  String get deliveryGpsNotCaptured => 'Hin qabamne';

  @override
  String get deliveryGpsPermissionDenied =>
      'Hayyamni bakkaa hin kennamne. \"Bakka irra deebi\'ii yaali\" tuqiitii hayyami.';

  @override
  String get deliveryQrShowInstructionBuyer =>
      'Yeroo bitaan fudhatu koodii QR kana bitaaf agarsiisi';

  @override
  String get deliveryQrShowInstruction =>
      'Koodii QR kana konkolaachisaaf agarsiisi';

  @override
  String get deliveryQrOfflineNote =>
      'Koodiin QR kun intarneetii malee hojjata.';

  @override
  String get deliveryQrVerified => 'Mirkaneessiin Darbe';

  @override
  String get deliveryQrFailed => 'Mirkaneessiin Kufame';

  @override
  String get deliveryQrPointCamera => 'Kaameeraa gara koodii QR qajeelchi';

  @override
  String get deliveryDisputeReason => 'Sababii Komii';

  @override
  String get deliveryDisputeTimeRemaining => 'Yeroo Hafee';

  @override
  String get deliveryDisputeExpired => 'Yeroon Komii Darbee';

  @override
  String get deliveryDisputeWarning =>
      'Komiin WeredaConnect\'n ni ilaalama. Ibsa ifaa kenniiti.';

  @override
  String get deliveryDisputeSubmit => 'Komii Galchi';

  @override
  String get deliveryFilterAll => 'Hunda';

  @override
  String get deliveryFilterPending => 'Eeggataa';

  @override
  String get deliveryFilterPickedUp => 'Fudhatame';

  @override
  String get deliveryFilterInTransit => 'Daandii Irra';

  @override
  String get deliveryFilterDelivered => 'Geejjibame';

  @override
  String get deliveryFilterRole => 'Gahee\'n Caalchisi';

  @override
  String get deliveryNoDeliveries => 'Hanga ammaatti geejjiba hin jiru';

  @override
  String get deliveryNoDeliveriesHint =>
      'Geejjibaleen keessan as irratti mul\'atu';

  @override
  String get deliveryOfflineNote => 'Intarneetii malee hojjata';

  @override
  String get deliveryCreatedAt => 'Uumame';

  @override
  String get deliveryCancelConfirmTitle => 'Geejjiba Haquu?';

  @override
  String get deliveryCancelConfirmMessage => 'Geejjiba kana haquu barbaaddaa?';

  @override
  String get deliveryDisputeConfirmTitle => 'Komii Galchuu?';

  @override
  String get deliveryDisputeConfirmMessage => 'Komii dhiyeessuu barbaaddaa?';

  @override
  String get deliveryPhotoPickup => 'Suuraa Fudhachuu';

  @override
  String get deliveryPhotoDropoff => 'Suuraa Geejjibaa';

  @override
  String get deliveryAddPhoto => 'Suuraa Ida\'i';

  @override
  String get restNoPhoto => 'Suuraan hin jiru';

  @override
  String get deliveryPhotoOnlineOnly =>
      'Yeroo interneetiin walqabattan mul\'ata';

  @override
  String get deliveryPhotoFailed =>
      'Suuraan hin kuufamne. Irra deebi\'aa yaalaa.';

  @override
  String get deliveryMarkInTransit => 'Daandii Irra Mallatteessi';

  @override
  String get deliveryInTransitConfirmMessage =>
      'Geejjiba kana daandii irra mallatteessuu barbaaddaa?';

  @override
  String get deliveryReasonRequired => 'Maaloo sababii galchaa';

  @override
  String get deliveryReasonTooLong => 'Sababiin arfii 500 hin caalu';

  @override
  String get deliveryTryAgain => 'Irra Deebi\'i Yaali';

  @override
  String deliveryIdLabel(String id) {
    return 'Geejjiba #$id';
  }

  @override
  String get deliveryPickupSection => 'Fudhachuu';

  @override
  String get deliveryDeliverySection => 'Geejjiba';

  @override
  String get deliveryNotYetPickedUp => 'Hanga ammaatti hin fudhatamne';

  @override
  String get deliveryNotYetDelivered => 'Hanga ammaatti hin geejjibamne';

  @override
  String get deliveryToggleFlash => 'Ibsaa jijjiiri';

  @override
  String deliveryConfirmedAtLabel(String date) {
    return 'Mirkanaa\'e: $date';
  }

  @override
  String get deliverySeedTestButton => 'Geejjiba Qormaataa Uumi';

  @override
  String get escrowPayments => 'Kaffaltii';

  @override
  String get escrowPayForDelivery => 'Geejjibaaf Kaffali';

  @override
  String get escrowPaymentStatus => 'Haala Kaffaltii';

  @override
  String get escrowPaymentHistory => 'Kaffaltii Koo';

  @override
  String get escrowRaiseDispute => 'Komii Dhiyeessi';

  @override
  String get escrowStatusInitiated => 'Kaffaltiin Eeggataa';

  @override
  String get escrowStatusEscrowed => 'Maallaqni Nagaan Qabame';

  @override
  String get escrowStatusReleased => 'Maallaqni Gadhiifame';

  @override
  String get escrowStatusCompleted => 'Kaffaltiin Xumurameera';

  @override
  String get escrowStatusCancelled => 'Haqame';

  @override
  String get escrowStatusDisputed => 'Komii Keessa';

  @override
  String get escrowStatusRefunded => 'Deebifameera';

  @override
  String get escrowStatusHeld => 'Ilaalamaa Jira';

  @override
  String get escrowStatusUnknown => 'Haalli Hin Beekamu';

  @override
  String get escrowProtectionInfo =>
      'Kaffaltiin keessan geejjibni mirkanaa\'uu hanga gahutti nagaan qabama.';

  @override
  String get escrowTotalAmount => 'Hamma Waliigalaa';

  @override
  String escrowCommission(String rate) {
    return 'Komishiinii ($rate%)';
  }

  @override
  String get escrowPlatformCommission => 'Komishiinii Waltajjii';

  @override
  String get escrowFarmerReceives => 'Qonnaan Bulaan Kan Fudhatu';

  @override
  String get escrowTruckerReceives => 'Konkolaachisaan Kan Fudhatu';

  @override
  String get escrowConfirmPayment => 'Kaffaltii Mirkaneessi';

  @override
  String escrowConfirmPaymentDialog(String amount, String farmerName) {
    return 'Birrii $amount $farmerName\'f kaffaluu?';
  }

  @override
  String get escrowFaydaWarning =>
      'Hamma Birrii 10,000 olii tiif mirkaneessa Fayda ID barbaachisa.';

  @override
  String get escrowFundsHeldInfo =>
      'Maallaqni guyyaa 7 qabama. Yoo hin geejjibamiin deebifama.';

  @override
  String get escrowPaymentQueued =>
      'Kaffaltiin galmaa\'e. Intarneetii yeroo argattan raawwatama.';

  @override
  String get escrowPaymentSuccess => 'Kaffaltiin milkaa\'inaan jalqabame.';

  @override
  String get escrowPaymentOpening => 'Telebirr banaa jira…';

  @override
  String get escrowPaymentOpenFailed =>
      'Fuula kaffaltii banuun hin danda\'amne. Telebirr ykn barbaadaan (browser) akka jiraatu mirkaneeffadhu.';

  @override
  String get escrowPaymentConfirmed =>
      'Kaffaltiin mirkanaa\'e. Maallaqni nagaan qabameera.';

  @override
  String get escrowAwaitingPayment =>
      'Kaffaltiin Telebirr keessan akka mirkanaa\'u eegaa jira…';

  @override
  String get escrowOpenPaymentAgain => 'Kaffaltii Telebirr bani';

  @override
  String get escrowDeliveryLabel => 'Geejjiba';

  @override
  String get escrowFarmerLabel => 'Qonnaan Bulaa';

  @override
  String get escrowBuyerLabel => 'Bitaa';

  @override
  String get escrowCreatedLabel => 'Uumame';

  @override
  String get escrowExpiresLabel => 'Yeroon Darbu';

  @override
  String get escrowTelebirrRefLabel => 'Wabii Telebirr';

  @override
  String get escrowMayBeOutdated =>
      'Haalichi haaromfamuu dhiisuu danda\'a. Haaromsuuf harkisi.';

  @override
  String escrowLastUpdated(String time) {
    return 'Dhumarratti haaromfame $time';
  }

  @override
  String get escrowFilterAll => 'Hunda';

  @override
  String get escrowFilterBuyer => 'Akka Bitaa';

  @override
  String get escrowFilterFarmer => 'Akka Qonnaan Bulaa';

  @override
  String escrowPendingSection(int count) {
    return 'Eeggataa ($count)';
  }

  @override
  String escrowFailedSection(int count) {
    return 'Kan hin milkoofne ($count)';
  }

  @override
  String get escrowHistorySection => 'Seenaa';

  @override
  String get escrowNoPayments => 'Hanga ammaatti kaffaltiin hin jiru.';

  @override
  String get escrowNoMatchingPayments => 'Kaffaltiin walsimatu hin argamne.';

  @override
  String get escrowCancelIntent => 'Haqi';

  @override
  String get escrowCancelIntentDialog => 'Kaffaltii eeggataa kana haquu?';

  @override
  String get escrowIntentCancelled => 'Kaffaltiin eeggataa haqameera.';

  @override
  String escrowDisputeTimeRemaining(int hours, int minutes) {
    return 'Yeroo hafee: sa\'a $hours daqiiqaa $minutes';
  }

  @override
  String get escrowDisputeWindowExpired => 'Yeroon komii darbee jira.';

  @override
  String get escrowDisputeReasonLabel => 'Sababii';

  @override
  String get escrowDisputeDescriptionLabel => 'Ibsa (filannoo)';

  @override
  String get escrowDisputeDescriptionHint => 'Rakkoo ibsi...';

  @override
  String get escrowDisputeSubmit => 'Komii Galchi';

  @override
  String get escrowDisputeConfirmDialog =>
      'Kun maallaqa hanga ilaalametti dhaaba. Itti fufuu?';

  @override
  String get escrowDisputeSuccess =>
      'Komiin galmaa\'eera. Waltajjiin sa\'aatii 48 keessatti ilaala.';

  @override
  String get escrowDisputeReviewInfo =>
      'Komiin waltajjiidhaan sa\'aatii 48 keessatti ilaalama.';

  @override
  String get escrowDisputeRequiresInternet =>
      'Komii dhiyeessuuf intarneetiin barbaachisaadha.';

  @override
  String get escrowReasonDamagedGoods => 'Meeshaa miidhame';

  @override
  String get escrowReasonWrongQuantity => 'Hamma dogoggoraa';

  @override
  String get escrowReasonWrongCrop => 'Gosa midhaan dogoggoraa';

  @override
  String get escrowReasonNotDelivered => 'Hin geejjibamne';

  @override
  String get escrowReasonQualityMismatch => 'Qulqullinni wal hin simne';

  @override
  String get escrowReasonOther => 'Kan biroo';

  @override
  String get escrowErrorInvalidAmount =>
      'Hammni Birrii 100 hanga Birrii 500,000 ta\'uu qaba.';

  @override
  String get escrowErrorFaydaRequired =>
      'Hamma Birrii 10,000 olii tiif mirkaneessa Fayda ID barbaachisa.';

  @override
  String get escrowErrorAlreadyExists =>
      'Geejjiba kanaaf kaffaltiin duraan jira.';

  @override
  String get escrowErrorOrderAlreadyFunded =>
      'Kaffaltiin ajaja kanaa duraan eeskiroo keessatti qabamee jira.';

  @override
  String get escrowErrorGateway =>
      'Dogoggora tajaajila Telebirr. Maaloo irra deebi\'ii yaali.';

  @override
  String get escrowErrorServiceUnavailable =>
      'Telebirr yeroo ammaa hin argamu. Maaloo booda yaali.';

  @override
  String get escrowErrorGeneric =>
      'Wanti dogoggoraa ta\'eera. Maaloo irra deebi\'ii yaali.';

  @override
  String get escrowErrorAuthRequired => 'Maaloo itti fufuuf seeni.';

  @override
  String get escrowErrorConflict => 'Gaaffiin kun duraan adeemsifamaa jira.';

  @override
  String get escrowErrorRateLimit =>
      'Gaaffiiwwan baay\'ee ergamaniiru. Maaloo turtii booda yaali.';

  @override
  String get escrowErrorOffline => 'Hojii kanaaf interneetiin barbaachisaadha.';

  @override
  String get escrowErrorInvalidDelivery => 'Wabii geejjibsiisaa sirrii miti.';

  @override
  String get escrowErrorUnauthorized => 'Gocha kanaaf mirga hin qabdan.';

  @override
  String get escrowErrorDeliveryNotFound => 'Geejjibsiisni hin argamne.';

  @override
  String get escrowErrorInvalidDeliveryState =>
      'Geejjibsiisni kaffaltiidhaf haala sirrii keessa hin jiru.';

  @override
  String get escrowErrorInvalidDisputeReason =>
      'Maaloo sababa komii sirrii filadhaa.';

  @override
  String get escrowErrorDisputeWindowExpired =>
      'Yeroon komii darbera (sa\'aatii 48 geejjibsiisa booda).';

  @override
  String get escrowErrorDisputeAlreadyExists =>
      'Kaffaltii kanaaf komiin duraan ka\'era.';

  @override
  String get escrowErrorPayoutInProgress =>
      'Kaffaltiin kun bulchaan kaffalamaa waan jiruuf, amma komiin itti ka\'uu hin danda\'u. Deeggarsa qunnamaa.';

  @override
  String get escrowErrorDeliveryPaymentUnavailable =>
      'Kaffaltiin online geejjibsiisaaf asitti hin argamu. Qooda isaa ajaja kana fuula ajajaa irraa kaffalaa.';

  @override
  String get escrowErrorDisputeBeforePickup =>
      'Komiin kan ka\'uu danda\'u erga meeshaan fe\'amee booda qofa. Sana dura ajaja haqaa, ykn deeggarsa qunnamaa.';

  @override
  String get escrowErrorDisputeRefundScheduled =>
      'Kaffaltii kanaaf maallaqni bitataaf akka deebi\'u duraan qabameera, kanaaf amma komiin itti ka\'uu hin danda\'u. Yoo itti hin walii galle deeggarsa qunnamaa.';

  @override
  String get escrowErrorDisputeGoodsOnTheWay =>
      'Meeshaan ammayyuu karaa irra jira. Hin geenye jettanii gabaasuu kan dandeessan erga yeroon geejjibsiisaaf murtaa\'e darbee booda. Rakkoo biraatiif sababa biraa filadhaa.';

  @override
  String escrowErrorDisputeGoodsOnTheWayAfter(String time) {
    return 'Meeshaan ammayyuu karaa irra jira. Hin geenye jettanii gabaasuu kan dandeessan $time booda. Rakkoo biraatiif sababa biraa filadhaa.';
  }

  @override
  String get escrowErrorInvalidTransition =>
      'Gochi kun haala kaffaltii ammaa keessatti hin hayyamamu.';

  @override
  String escrowEtbAmount(String amount) {
    return 'Birrii $amount';
  }

  @override
  String get profileSectionAccount => 'Akkaawuntii';

  @override
  String get profileSectionMoney => 'Maallaqa';

  @override
  String get profileSectionApp => 'Appii';

  @override
  String get profileSettingsLanguageTime => 'Afaan fi yeroo';

  @override
  String get profileSettingsData => 'Daataa';

  @override
  String get profileRestartApp => 'Maaloo app irra deebi\'i bani';

  @override
  String get profileLoadError => 'Profaayilii fayyadamaa fe\'uu hin dandeenye';

  @override
  String get escrowTimeline => 'Tartiiba Yeroo';

  @override
  String get escrowDisputeDetailsTitle => 'Ibsa Dhibdee';

  @override
  String get recording => 'Waraabamaa jira...';

  @override
  String get stopRecording => 'Waraabbii Dhaabi';

  @override
  String get playAudio => 'Taphadhu';

  @override
  String get pauseAudio => 'Dhaabi';

  @override
  String get deleteRecording => 'Waraabbii Haqi';

  @override
  String get deleteRecordingConfirm => 'Yaadannoo sagalee kana haquu?';

  @override
  String get microphonePermissionRequired =>
      'Sagalee waraabbuuf hayyama maayikiroofoonii barbaachisa';

  @override
  String get audioRecorded => 'Yaadannoon sagalee waraabame';

  @override
  String get audioTooLong => 'Dheerinni waraabbii guddaan sekoondii 30';

  @override
  String get audioRecordingLimit => 'Guddaan sekoondii 30';

  @override
  String get reRecord => 'Irra Deebi\'ii Waraabi';

  @override
  String get audioRecordingFailed =>
      'Waraabbiiin hin milkoofne. Maaloo irra deebi\'ii yaali.';

  @override
  String secondsAbbreviation(int count) {
    return '${count}s';
  }

  @override
  String get dataUsageDownloaded => 'Buufame';

  @override
  String get dataUsageUploaded => 'Ergame';

  @override
  String get dataUsageTotal => 'Waliigalaa';

  @override
  String get dataUsageReset => 'Deebi\'i';

  @override
  String get dataUsageResetConfirm => 'Tilaaloo itti fayyadama daataa haquu?';

  @override
  String get dataUsageTrackingSince => 'Irraa eegalee';

  @override
  String get dataUsageScopeNote =>
      'Kun gaaffii herregni kun meeshaa kana irraa gara WeredaConnect ergu qofa lakkaa\'a. Itti fayyadamni daataa bilbila keessanii waliigalaa (haaromsa appii, suuraalee, appiiwwan biroo) kana caaluu danda\'a. Daataan seensaa (sign-in) hin dabalamne.';

  @override
  String get conflictTitle => 'Deetaan Haaromfame';

  @override
  String get conflictExplanation =>
      'Odeeffannoon kun bilbila biraa ykn WeredaConnect irratti jijjiirameera. Kan bilbila kana irra jirus sirreeffameera.';

  @override
  String get conflictAccept => 'Tole, Hubadhe';

  @override
  String get conflictDismiss => 'Cufi';

  @override
  String get conflictEntityCropListing => 'Tarree Midhaan';

  @override
  String get conflictEntityDelivery => 'Geejjiba';

  @override
  String get conflictEntityTrip => 'Imala';

  @override
  String get conflictEntityOrder => 'Ajaja';

  @override
  String get conflictEntityRating => 'Madaallii';

  @override
  String get conflictEntityPayment => 'Kaffaltii';

  @override
  String get conflictServerValues => 'Gatii Ammaa';

  @override
  String get conflictNoDetails => 'Bal\'inni hin jiru';

  @override
  String conflictBannerSingle(String entityType) {
    return '$entityType kee meeshaa biraan haaromfame';
  }

  @override
  String conflictBannerMultiple(int count) {
    return 'Galmeeleen $count haaromfaman';
  }

  @override
  String get conflictBannerAction => 'Jijjiirama ilaali';

  @override
  String get conflictScreenTitle => 'Haaromsa';

  @override
  String get conflictYourVersion => 'Versiinkee';

  @override
  String get conflictCurrentVersion => 'Versii Ammaa';

  @override
  String get conflictServerApplied => 'Versii ammaa hojiirra ooleera';

  @override
  String get conflictGotIt => 'Hubadhe';

  @override
  String get conflictEmptyTitle => 'Hundumtuu Haaraa Dha';

  @override
  String get conflictEmptySubtitle => 'Haaromsi hin jiru';

  @override
  String conflictEntityDeleted(String entityType) {
    return '$entityType kun haquudhaan balleeffame';
  }

  @override
  String get conflictShowAllChanges => 'Jijjiirama hunda agarsiisi';

  @override
  String get fraudDuplicateListing =>
      'Tarreen walfakkaataan duraan jira. Maaloo tarree jiru haaromsi.';

  @override
  String fraudVelocityExceeded(int minutes) {
    return 'Tarreewwan baay\'ee uumteetta. Maaloo daqiiqaa $minutes booda irra deebi\'ii yaali.';
  }

  @override
  String get fraudAccountHeld =>
      'Herregni keessan ilaalamaa waan jiruuf, gochi kun yeroof dhaabbateera. Deeggarsa qunnamaa.';

  @override
  String get profileSaved => 'Profaayiliin haaromfame';

  @override
  String get noNotificationsYet => 'Hanga ammaatti beeksisni hin jiru';

  @override
  String get noNotificationsDescription =>
      'Akeekkachiisni keessan asitti mul\'ata';

  @override
  String get createDelivery => 'Ergaa Uumi';

  @override
  String get selectPaymentMethod => 'Mala kaffaltii filadhu';

  @override
  String get paymentMethodCbe => 'Baankii Daldala Itiyoophiyaa (CBE)';

  @override
  String get paymentMethodTelebirr => 'Telebirr';

  @override
  String get mockPaymentNotice =>
      'Haala agarsiisaa: kaffaltiiwwan fakkeenya. Dabarsi dhugaan hin taasifamu.';

  @override
  String get telebirrPayInstructions =>
      'Ajaja kanaaf kaffaltii Telebirr fakkeessuuf Kaffaltii Galchi tuqi.';

  @override
  String get transactionIdOptional => 'Lakkoofsa Daldala CBE (filannoo)';

  @override
  String get copy => 'Garagalchi';

  @override
  String get call => 'Bilbili';

  @override
  String get close => 'Cufi';

  @override
  String get farmerPhone => 'Bilbila Qonnaan Bulaa';

  @override
  String get phoneNotAvailable => 'Lakkoofsi bilbilaa hin argamu';

  @override
  String get rateFarmer => 'Qonnaan Bulaa Sadarkeessi';

  @override
  String get rateTrucker => 'Konkolaachisaa Sadarkeessi';

  @override
  String get submitRating => 'Sadarkaa Galchi';

  @override
  String get ratingCommentHint => 'Yaada dabaluu (filannoo)';

  @override
  String get ratingThankYou => 'Sadarkaa keessaniif galatoomaa!';

  @override
  String get alreadyRated => 'Sadarkeeffameera';

  @override
  String get noRatingsYet => 'Hanga ammaatti sadarkaan hin jiru';

  @override
  String get farmerRating => 'Sadarkaa Qonnaan Bulaa';

  @override
  String ratingsCount(int count) {
    return 'sadarkaa $count';
  }

  @override
  String get contactFarmer => 'Qonnaan Bulaa Quunnamuu';

  @override
  String get detailQuantity => 'Hamma';

  @override
  String get detailPrice => 'Gatii';

  @override
  String get detailCreated => 'Kan Uumame';

  @override
  String get filterMin => 'Xiqqaa';

  @override
  String get filterMax => 'Guddaa';

  @override
  String get chooseTripHint => 'Imala filadhaa';

  @override
  String get noOpenTrips => 'Imalii banaa hin jiru. Dursa imala uumaa.';

  @override
  String get deliveryCreatedSuccess => 'Ergaan milkaa\'inaan uumame';

  @override
  String get farmerContactInfo => 'Odeeffannoo Qonnaan Bulaa';

  @override
  String get copiedToClipboard => 'Garagalchamee';

  @override
  String ratingStarsOf(int count, int max) {
    return 'Urjii $max keessaa $count';
  }

  @override
  String get forgotPasswordContactSupport =>
      'Jecha darbii keessan haaromsuuf gargaarsa +251-111-234567 irratti quunnamaa.';

  @override
  String resendOtpIn(int seconds) {
    return 'Sekondii $seconds keessatti irra deebi\'ii ergi';
  }

  @override
  String get otpResent => 'OTP milkaa\'inaan ergameera';

  @override
  String get ok => 'Tole';

  @override
  String get tutorialComingSoon =>
      'Karuuzeliin barnoota dhiyootti ni dhufa. Herrega uumuudhaan appicha sakatta\'uu dandeessu!';

  @override
  String get escrowDescInitiated => 'Mirkaneessa Telebirr eegaa jira';

  @override
  String get escrowDescEscrowed =>
      'Maallaqni hanga geejjibsiifamutti nagaan qabameera';

  @override
  String get escrowDescReleased => 'Maallaqni qonnaan bultaatti ergameera';

  @override
  String get escrowDescCompleted => 'Daldalli xumurameera';

  @override
  String get escrowDescCancelled => 'Kaffaltiin haqameera';

  @override
  String get escrowDescDisputed => 'Mana maree platformiin ilaalamaa jira';

  @override
  String get escrowDescRefunded => 'Maallaqni bitaadhaaf deebi\'eera';

  @override
  String get escrowDescHeld =>
      'Hanga waltajjiin ilaalutti kaffaltiin dhaabbateera. Maallaqni nagaan jira.';

  @override
  String get escrowDescUnknown =>
      'Haala kaffaltii kanaa isa dhiyoo ilaaluuf appii haaromsaa.';

  @override
  String escrowPayoutExpectedOn(String date) {
    return 'Maallaqni keessan $date isin ga\'a jedhamee eegama';
  }

  @override
  String get escrowStatusRefundPending => 'Deebii Eegamaa Jira';

  @override
  String get escrowDescRefundPending =>
      'Ajajni haqameera. Maallaqni gara bitaatti deebi\'aa jira';

  @override
  String escrowOrderShort(String id) {
    return 'Ajaja #$id';
  }

  @override
  String get conflictFieldCropType => 'Gosa Midhaan';

  @override
  String get conflictFieldQuantity => 'Hamma';

  @override
  String get conflictFieldPricePerKg => 'Gatii/kg';

  @override
  String get conflictFieldStatus => 'Haala';

  @override
  String get conflictFieldRoute => 'Karaa';

  @override
  String get conflictFieldCapacity => 'Dandeettii';

  @override
  String get conflictFieldTrip => 'Imala';

  @override
  String get escrowPayButton => 'Kaffalii';

  @override
  String escrowDisputeReasonPrefix(String reason) {
    return 'Sababaa: $reason';
  }

  @override
  String escrowDeliveryNumber(String id) {
    return 'Geejjibsiisa #$id';
  }

  @override
  String escrowPaymentTo(String name) {
    return 'Gara: $name';
  }

  @override
  String escrowPaymentAmount(String amount) {
    return 'Kaffaltii: Birrii $amount';
  }

  @override
  String escrowDeliveryShort(String id) {
    return 'Geej. #$id';
  }

  @override
  String get escrowQueuedStatus => 'Tarree irra';

  @override
  String get escrowIntentFailedStatus => 'Hin milkoofne';

  @override
  String get genericError => 'Rakkoon uumameera. Maaloo irra deebi\'ii yaali.';

  @override
  String get authErrorRegistrationFailed =>
      'Galmeen hin milkoofne. Maaloo irra deebi\'ii yaali.';

  @override
  String get authErrorOtpFailed =>
      'Mirkaneessuu OTP hin milkoofne. Maaloo irra deebi\'ii yaali.';

  @override
  String get authErrorResendOtpFailed =>
      'OTP irra deebi\'ii erguu hin milkoofne. Maaloo irra deebi\'ii yaali.';

  @override
  String get authErrorLoginFailed =>
      'Seenuu hin milkoofne. Maaloo irra deebi\'ii yaali.';

  @override
  String get authErrorOfflineLoginFailed =>
      'Neetworkii malee seenuun hin milkoofne. Maaloo dursa interneetiin seeni.';

  @override
  String get authErrorSecureStorage =>
      'Kuusaa nageenya qaqqabuu irratti dogoggora. Maaloo appii irra deebi\'ii jalqabi.';

  @override
  String get authErrorDatabase =>
      'Dogoggora kuusaa deetaa. Maaloo appii irra deebi\'ii jalqabi.';

  @override
  String get authErrorUserNotConfirmed =>
      'Maaloo dursa lakkoofsa bilbilaa keessan mirkaneessaa.';

  @override
  String get authErrorTokenExpired =>
      'Yeroon sesshinii darbe. Maaloo irra deebi\'ii seeni.';

  @override
  String get deliveryErrorInvalidId => 'Eenyummaa geejjibsiisa sirrii miti';

  @override
  String get deliveryErrorStatusInvalid =>
      'Haalli geejjibsiisa gocha kanaaf sirrii miti';

  @override
  String get deliveryErrorUnauthorized => 'Gocha kanaaf mirga hin qabdan';

  @override
  String get deliveryErrorDisputeExpired => 'Yeroon komii darbe';

  @override
  String get deliveryErrorDisputeReasonRequired => 'Maaloo sababaa ibsaa';

  @override
  String get deliveryErrorGpsInvalid => 'Qindeessaa GPS sirrii miti';

  @override
  String get deliveryErrorGeneric => 'Hojiin geejjibsiisa hin milkoofne';

  @override
  String get deliveryErrorNotFound => 'Geejjibsiisni hin argamne';

  @override
  String get deliveryErrorQrPending =>
      'Koodiin QR qonnaan bulaa hanga ammaatti nu hin geenye. Qonnaan bulaan interneetii irratti koodii QR akka banu gaafadhaa, achiis irra deebi\'aa yaalaa.';

  @override
  String get deliveryErrorCancelNotAllowed =>
      'Midhaan waan fudhatameef geejjibni kun amma haqamuu hin danda\'u. Rakkoon yoo jiraate deeggarsa qunnamaa.';

  @override
  String get deliveryErrorDisputeRefused =>
      'Komiin kun amma banamuu hin danda\'u. Deeggarsa qunnamaa.';

  @override
  String get deliveryQrTooLarge => 'QR koodiin baay\'ee guddaadha';

  @override
  String get deliveryQrIncomplete => 'Daataan QR guutuu miti';

  @override
  String get deliveryQrInvalidData => 'Daataan QR sirrii miti';

  @override
  String get deliveryQrWrongDelivery =>
      'QR koodiin geejjibsiisa kana waliin hin malu';

  @override
  String get deliveryQrInvalidFormat => 'Bifa QR koodii sirrii miti';

  @override
  String get deliveryQrProcessFailed => 'QR koodii adeemsisuu hin danda\'amne';

  @override
  String get escrowPaymentNotFound => 'Kaffaltiin hin argamne';

  @override
  String get escrowPaymentNotFoundForDelivery =>
      'Geejjibsiisa kanaaf kaffaltiin hin argamne';

  @override
  String get pleaseWait => 'Maaloo eegaa...';

  @override
  String get greeting => 'Nagaa';

  @override
  String get homeSubtitle => 'Har\'a maal gochuu barbaaddu?';

  @override
  String get bannerHeadline => 'DALLAALAAN HIN BARBAACHISU';

  @override
  String get bannerSubtitle => 'Qonnaan bultoota\'f gatii haqa qabu kallattiin';

  @override
  String get quickActions => 'Tarkaanfiiwwan Ariifataa';

  @override
  String get overview => 'Waliigala';

  @override
  String get atAGlance => 'Ilaalcha Gabaabaa';

  @override
  String get recentActivity => 'Dhiyoo';

  @override
  String get noRecentActivity => 'Sochiin dhiyoo hin jiru';

  @override
  String get sell => 'Gurguri';

  @override
  String get buy => 'Biti';

  @override
  String get truckers => 'Konkolaachiftoonni';

  @override
  String get escrow => 'Eeskiroo';

  @override
  String get availableLoads => 'Fe\'annoo';

  @override
  String get activeFarmers => 'Qonnaan Bultoota';

  @override
  String get inTransit => 'Geejjibamaa jira';

  @override
  String get matchedLoads => 'Walsimatan';

  @override
  String get farmersBrowsed => 'Midhaan Jiran';

  @override
  String get marketplace => 'Gabaa';

  @override
  String get browseVerifiedFarmers => 'Qonnaan bultoota mirkanaa\'an ilaali';

  @override
  String get manageYourListings => 'Tarreeffama kee bulchi';

  @override
  String get searchListings => 'Midhaan, qonnaan bultoota barbaadi...';

  @override
  String get noListingsMatchFilters =>
      'Tarreen barbaacha kee wajjin walsimu hin jiru';

  @override
  String get noListingsMatchFiltersHint =>
      'Midhaan, qonnaan bulaa ykn bakka biraa yaali, ykn calleessitoota haqi';

  @override
  String get clearFilters => 'Calleessitoota haqi';

  @override
  String get trackTradesEscrow => 'Daldalaa fi eeskiroo hordofi';

  @override
  String get active => 'Hojjatamaa';

  @override
  String get done => 'Xumurameera';

  @override
  String get all => 'Hundaa';

  @override
  String get noOrders => 'Ajajni hin jiru';

  @override
  String get ordersWillAppear => 'Daldalaan kee as ni mul\'ata';

  @override
  String get trades => 'Daldalaa';

  @override
  String get rating => 'Sadarkaa';

  @override
  String get inEscrowEtb => 'Eeskiroo Keessaa (Birrii)';

  @override
  String get wallet => 'Waaleetii';

  @override
  String get escrowHistory => 'Seenaa Eeskiroo';

  @override
  String get ratings => 'Sadarkaalee';

  @override
  String get documents => 'Sanadoota';

  @override
  String get idAndCerts => 'Eenyummaa, Ragaalee';

  @override
  String get languageAndAlerts => 'Afaan, Beeksisa';

  @override
  String get help => 'Gargaarsa';

  @override
  String get faqAndSupport => 'Gaaffilee, Deeggarsa';

  @override
  String get continueButton => 'Itti fufi';

  @override
  String get selectRoleDescription =>
      'WeredaConnect akkamitti fayyadamtu filadhu';

  @override
  String get farmerDescription =>
      'Midhaan gabaa\'f tarreessi konkolaachiftoota argadhu';

  @override
  String get truckerDescription => 'Geejjiba dhiyeessi meeshaalee geejjibsi';

  @override
  String get buyerDescription =>
      'Qonnaan bultoota irraa midhaan ilaali bitadhu';

  @override
  String get faydaIdVerification => 'Mirkaneessa Eenyummaa Faayidaa';

  @override
  String get faydaIdInstructions =>
      'Kaardii eenyummaa Faayidaa kee iskaani ykn lakkoofsa galchi';

  @override
  String get scanFront => 'Fuuldura Iskaani';

  @override
  String get scanBack => 'Duuba Iskaani';

  @override
  String get enterManually => 'Lakkoofsa eenyummaa galchi';

  @override
  String get faydaIdNumber => 'Lakkoofsa Eenyummaa Faayidaa';

  @override
  String get drivingLicense => 'Hayyama Konkolaachisaa';

  @override
  String get drivingLicenseInstructions =>
      'Eenyummaa kee mirkaneessuuf hayyama konkolaachisaa iskaani';

  @override
  String get drivingLicenseRequired =>
      'Akka konkolaachisaatti galmaa\'uuf suuraan hayyama konkolaachisaa barbaachisaadha.';

  @override
  String get buyerType => 'Gosa Bitaa';

  @override
  String get buyerTypeDescription =>
      'Akka dhuunfaa ykn dhaabbataatti ni bitattu?';

  @override
  String get privateBuyer => 'Bitaa Dhuunfaa';

  @override
  String get companyBuyer => 'Dhaabbata';

  @override
  String get companyName => 'Maqaa Dhaabbataa';

  @override
  String get companyNameRequired =>
      'Itti fufuuf maqaa dhaabbata keessanii galchaa.';

  @override
  String get personalInfo => 'Odeeffannoo Dhuunfaa';

  @override
  String get personalInfoDescription => 'Herrega uumuuf odeeffannoo kee galchi';

  @override
  String get verified => 'Mirkanaa\'e';

  @override
  String get scanLicense => 'Hayyama Iskaani';

  @override
  String get statusFunded => 'Maallaqni Galee';

  @override
  String get statusPlaced => 'Ajajamame';

  @override
  String get statusAssigned => 'Ramadame';

  @override
  String get statusTransit => 'Daandii Irra';

  @override
  String get statusDisputed => 'Falmiirra Jira';

  @override
  String deliveryTitle(int id) {
    return 'Geejjiba #$id';
  }

  @override
  String paymentTitle(int id) {
    return 'Kaffaltii #$id';
  }

  @override
  String listingCreatedActivity(String cropType) {
    return '$cropType tarreeffamni uumame';
  }

  @override
  String deliveryStatusActivity(String status) {
    return 'Geejjiba $status';
  }

  @override
  String minutesAgo(int count) {
    return 'Daqiiqaa $count dura';
  }

  @override
  String hoursAgo(int count) {
    return 'Sa\'aatii $count dura';
  }

  @override
  String daysAgo(int count) {
    return 'Guyyaa $count dura';
  }

  @override
  String get fieldRequired => 'Dirreen kun dirqama';

  @override
  String get back => 'Deebi\'i';

  @override
  String get clearAll => 'Hunda haqi';

  @override
  String get myDeliveries => 'Geejjiba Koo';

  @override
  String get myPayments => 'Kaffaltii Koo';

  @override
  String get trackDeliveries => 'Geejjiba midhaanii kee hordofi';

  @override
  String get trackPayments => 'Galii fi eeskiroo kee hordofi';

  @override
  String get trackBuyerPayments => 'Kaffaltii fi eeskiroo kee hordofi';

  @override
  String get listsPaymentsNote =>
      'Sararri tokkoon tokkoon eeskiroo tokko. Seenaa isaa ilaaluuf tuqi.';

  @override
  String get noDeliveries => 'Hanga ammaatti geejjibni hin jiru';

  @override
  String get noPayments => 'Hanga ammaatti kaffaltiin hin jiru';

  @override
  String get postTrip => 'Imala Galmeessi';

  @override
  String get browseMarket => 'Ilaali';

  @override
  String get yourCropListings => 'Tarree midhaanii kee';

  @override
  String get payments => 'Kaffaltiilee';

  @override
  String get trackDelivery => 'Geejjiba Hordofi';

  @override
  String get checkBalance => 'Herrega Ilaali';

  @override
  String get manageOrders => 'Ajaja dhufu bulchi';

  @override
  String get trackYourOrders => 'Ajaja kee hordofi';

  @override
  String get orderPending => 'Eeggachaa';

  @override
  String get orderAccepted => 'Fudhatame';

  @override
  String get orderRejected => 'Didame';

  @override
  String get acceptOrder => 'Fudhuu';

  @override
  String get rejectOrder => 'Diduu';

  @override
  String get splashHeadline =>
      'Oomishtuu. Geejjibsiistuu.\nBituu. Xumurameera.';

  @override
  String get splashSubtitle =>
      'Waltajjii tokko qonnaan bultootaa, konkolaachiftootaa fi bitootaaf, eeskiroo nageenya qabuun.';

  @override
  String get orderFunded => 'Kaffaltii';

  @override
  String get orderCancelled => 'Haqame';

  @override
  String get orderCompleted => 'Xumurameera';

  @override
  String get faydaVerifyTitle => 'Eenyummaa Faayidaan Mirkaneessuu';

  @override
  String get faydaVerifyDescription =>
      'Eenyummaa keessan waraqaa eenyummaa Faayidaa dijitaalaa fayyadamuun mirkaneessaa. Gara portaalii Faayidaatti ni geeffamtu.';

  @override
  String get verifyWithFayda => 'Faayidaan Mirkaneessuu';

  @override
  String get faydaVerifying => 'Faayidaan mirkaneessaa jira...';

  @override
  String get faydaVerifiedSuccess => 'Eenyummaan Mirkanaa\'eera';

  @override
  String get faydaVerificationFailed =>
      'Mirkaneessuu Faayidaa hin milkoofne. Irra deebi\'aatii yaalaa.';

  @override
  String get faydaRequired =>
      'Herrega uumuuf eenyummaan Faayidaa mirkanaa\'e barbaachisaadha. Daqiiqaa tokko qofa fudhata.';

  @override
  String get faydaUnavailable =>
      'Tajaajilli Faayidaa yeroo ammaa hin argamu. Booda irra deebi\'aatii yaalaa.';

  @override
  String get faydaAlreadyLinked =>
      'Waraqaan eenyummaa Faayidaa kun herrega biraatti walqabatee jira.';

  @override
  String get placeOrder => 'Ajaja Galmeessi';

  @override
  String get viewDetails => 'Bal\'ina Ilaali';

  @override
  String get cropCost => 'Gatii Midhaanii';

  @override
  String get transportCost => 'Baasii Geejjibaa';

  @override
  String get orderTotal => 'Waliigala';

  @override
  String get payNow => 'Amma Kaffalii';

  @override
  String get payLater => 'Booda Kaffalii';

  @override
  String get cbePaymentInstructions =>
      'Gara herrega Baankii Daldalaa Itoophiyaa armaan gadiitti dabarsi. Kaffaltii kee walsimsiisuuf lakkoofsa wabii fayyadami.';

  @override
  String get enterTransactionId => 'Lakkoofsa Daldala CBE Galchi';

  @override
  String get submitPayment => 'Kaffaltii Galmeessi';

  @override
  String get statusCreated => 'Uumame';

  @override
  String get statusPendingPayment => 'Kaffaltii Eeggataa';

  @override
  String get statusPaymentSubmitted => 'Kaffaltiin Galmeeffame';

  @override
  String get statusPickupConfirmed => 'Fudhannaan Mirkanaa\'e';

  @override
  String get statusInTransit => 'Geejjibarra Jira';

  @override
  String get statusDelivered => 'Ga\'eera';

  @override
  String get statusDisbursing => 'Raabsamaa Jira';

  @override
  String get statusSettled => 'Xumurameera';

  @override
  String get statusPaymentFailed => 'Kaffaltiin Hin Milkoofne';

  @override
  String get statusDisputeResolved => 'Falmiin Furameera';

  @override
  String get statusCreatedInfo =>
      'Bitataan ajaja kana galcheera. Hanga ammaatti maallaqni hin kaffalamne.';

  @override
  String get statusPendingPaymentInfo =>
      'Bitataan kaffaltii akka jalqabu eegamaa jira. Ajajni hin kaffalamin sa\'aatii 24 booda ofumaan haqama.';

  @override
  String get statusPaymentSubmittedInfo =>
      'Bitataan kaffaltii ergeera; mirkanaa\'aa jira. Maallaqni ammallee eeskiroo keessatti hin mirkanoofne.';

  @override
  String get statusFundedInfo =>
      'Kaffaltiin mirkanaa\'ee eeskiroo keessatti nagaan qabameera. Hangi ajajame tarree qonnaan bulaa irraa qabameera.';

  @override
  String get orderAcceptedInfo =>
      'Qonnaan bulaan ajaja fudhatee midhaan fuudhamuuf qopheessa.';

  @override
  String get statusPickupConfirmedInfo =>
      'Qonnaan bulaa irraa fuudhuun iskaanii koodii QR tiin mirkanaa\'eera.';

  @override
  String get statusInTransitInfo => 'Midhaan gara bitataatti imalaa jira.';

  @override
  String get statusDeliveredInfo =>
      'Ga\'umsi bitataadhaan mirkanaa\'eera. Eeskiroon kaffaltii qonnaan bulaaf gadhiisa.';

  @override
  String get statusDisbursingInfo =>
      'Maallaqni eeskiroo irraa ba\'aa jira: qonnaan bulaa fi, yoo jiraate, konkolaataa fe\'aatiif kaffalamaa jira.';

  @override
  String get statusSettledInfo =>
      'Hundi kaffalameera: qonnaan bulaa fi, yoo jiraate, konkolaataa fe\'aa. Ajajni xumurameera.';

  @override
  String get orderCancelledInfo =>
      'Ajajni haqameera. Maallaqni eeskiroo keessatti qabame yoo jiraate bitataaf deebi\'a.';

  @override
  String get orderRejectedInfo =>
      'Qonnaan bulaan ajaja kana hin fudhanne. Maallaqni eeskiroo keessatti qabame bitataaf deebi\'a.';

  @override
  String get statusPaymentFailedInfo =>
      'Kaffaltiin mirkaneessuun hin dandeenye. Bitataan irra deebi\'ee kaffaluu ni danda\'a.';

  @override
  String get statusDisputedInfo =>
      'Falmiin dhiyaateera. Hanga falmiin furamutti maallaqni eeskiroo keessatti qabamee tura.';

  @override
  String get statusDisputeResolvedInfo =>
      'Falmiin furameera; maallaqni gara garee mo\'ateetti darbeera.';

  @override
  String get cancelOrder => 'Ajaja Haquu';

  @override
  String get cancelReason => 'Sababa haquuf';

  @override
  String get orderDetails => 'Ibsa Ajajaa';

  @override
  String get priceBreakdown => 'Caccabsaa Gatii';

  @override
  String get cbeAccountNumber => 'Lakk. Herrega CBE';

  @override
  String get cbeAccountValue => '1000XXXXXXXXXX';

  @override
  String get transferReference => 'Wabii';

  @override
  String get paymentAmount => 'Hamma';

  @override
  String get quantity => 'Hamma (kg)';

  @override
  String get listingSummary => 'Cuunfaa Tarree';

  @override
  String get orderPlacedSuccess => 'Ajajni milkaa\'inaan galmeeffame!';

  @override
  String get paymentSubmittedSuccess => 'Kaffaltiin milkaa\'inaan galmeeffame!';

  @override
  String get orderCancelledSuccess => 'Ajajni haqameera.';

  @override
  String get bankName => 'Baankii Daldalaa Itoophiyaa';

  @override
  String get paymentInstructions => 'Qajeelfama Kaffaltii';

  @override
  String get transactionIdRequired => 'Lakkoofsi daldala barbaachisaadha';

  @override
  String get orderTimeline => 'Sarara Yeroo Ajajaa';

  @override
  String get orderTimelineStepDone => 'Xumurameera';

  @override
  String get orderTimelineStepNow => 'Amma';

  @override
  String get orderTimelineStepLater => 'Ammallee miti';

  @override
  String etbCurrency(String amount) {
    return 'Birrii $amount';
  }

  @override
  String quantityKg(String amount) {
    return '$amount kg';
  }

  @override
  String get pendingOrders => 'Ajaja Eeggataa';

  @override
  String get activeOrders => 'Ajaja Hojii Irra Jiran';

  @override
  String get listingNotFound => 'Tarreen hin argamne';

  @override
  String get unauthorizedAccess => 'Ajaja kana ilaaluuf hayyamni hin jiru.';

  @override
  String get whatDoYouNeed => 'Maal barbaaddu?';

  @override
  String get whatDoYouNeedSubtitle =>
      'Waan barbaaddan nutti himaa waan walsimatu isiniif barbaanna';

  @override
  String get findMatches => 'Walsimatu Barbaadi';

  @override
  String get quantityNeeded => 'Hamma barbaadamu (kuntaala)';

  @override
  String get maxPrice => 'Gatii ol\'aanaa (Birrii/kg)';

  @override
  String get deliverTo => 'Bakka geejjibaa';

  @override
  String matchesFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count walsimatu argame',
      one: '1 walsimatu argame',
      zero: 'Walsimatu hin argamne',
    );
    return '$_temp0';
  }

  @override
  String restMatchesFor(String crop) {
    return 'Walsimatoota $crop';
  }

  @override
  String get noMatchesYet => 'Hanga ammaatti walsimatu hin jiru';

  @override
  String newMatchesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count haaraa',
      one: '1 haaraa',
    );
    return '$_temp0';
  }

  @override
  String get suggestedTransport => 'Geejjiba Yaadame';

  @override
  String get selectThisTrip => 'Imala Kana Fili';

  @override
  String get estimatedTotal => 'Tilmaama Waliigalaa';

  @override
  String tripsAvailable(int count) {
    return '$count imala ni jira';
  }

  @override
  String get noTripsYet => 'Hanga ammaatti imala hin jiru';

  @override
  String get placeOrderWithTransport => 'Ajaja + Geejjiba';

  @override
  String get placeOrderNoTransport => 'Ajaja (geejjiba malee)';

  @override
  String get activeBuyingIntents => 'Fedhii Bittaa Hojii Irra Jiru';

  @override
  String get newBuyingIntent => 'Fedhii Bittaa Haaraa';

  @override
  String get cropCostLabel => 'Gatii Midhaan';

  @override
  String get transportCostLabel => 'Gatii Geejjibaa';

  @override
  String syncedAgo(String time) {
    return '$time dura haaromfame';
  }

  @override
  String get browseAllListings => 'Tarree Hunda Ilaali';

  @override
  String get browseAllTrips => 'Imala Hunda Ilaali';

  @override
  String get intentSaved =>
      'Kuufame! Yoo walsimatu haaraan jiraate isin beeksifna';

  @override
  String get intentSaveHint =>
      'Gaaffii kana olkaa\'uun yommuu walsimannaan haaraan dhufu si beeksifna';

  @override
  String get selectCropTypeError => 'Gosa midhaanii filadhu';

  @override
  String get enterQuantityError => 'Hamma barbaaddu galchi';

  @override
  String get enterValidPriceError =>
      'Gatii sirrii galchi yookiin duwwaa dhiisi';

  @override
  String get enterDeliveryWoredaError => 'Aanaa itti geeffamu galchi';

  @override
  String get maxPriceOptionalHint =>
      'Filannoo — gatii hunda arguuf duwwaa dhiisi';

  @override
  String get anyPrice => 'Gatii kamiyyuu';

  @override
  String get similarCrop => 'Midhaan walfakkaatu';

  @override
  String get withinBudget => 'Baajata keessa';

  @override
  String get slightlyOverBudget => 'Baajataa xiqqoo ol';

  @override
  String get coversFullQuantity => 'Hamma guutuu ni uwwisa';

  @override
  String get partialQuantity => 'Hamma gartokkee';

  @override
  String get nearYou => 'Sitti dhiyoo';

  @override
  String get deleteRequest => 'Gaaffii Haqi';

  @override
  String get deleteRequestConfirm =>
      'Gaaffii bittaa kana haquu? Beeksisa walsimannaa isaaf hin argattu.';

  @override
  String get requestDeleted => 'Gaaffiin haqameera';

  @override
  String get markFulfilled => 'Akka guutametti mallatteessi';

  @override
  String get requestFulfilled => 'Gaaffiin akka guutametti mallatteeffameera';

  @override
  String quintalEquivalent(String count) {
    return '= kuntaala $count';
  }

  @override
  String quintalsInParens(String count) {
    return '(kuntaala $count)';
  }

  @override
  String get oneQuintalInParens => '(kuntaala 1)';

  @override
  String orderQuantityExceedsStock(String available) {
    return 'Kan jiru kg $available qofa. Baay\'ina xiqqaa galchi.';
  }

  @override
  String orderQuantityAvailable(String available) {
    return 'kg $available ni jira';
  }

  @override
  String get cropFormPriceHighWarning =>
      'Gatiin kun kan kg 1 ti, baay\'ee ol\'aanaa fakkaata. Gatii kuntaala tokkoo yoo galchite, 100n hiri.';

  @override
  String get myCropsSegmentEmpty => 'Tarreen as hin jiru';

  @override
  String get myCropsSegmentEmptyHint =>
      'Tarreewwan haala kanaan jiran as irratti mul\'atu.';

  @override
  String get neededByDate => 'Guyyaa barbaachisu (filannoo)';

  @override
  String get neededByDateHint =>
      'Geejjiba yeroodhaan geessuu danda\'u ni filanna';

  @override
  String get selectDate => 'Guyyaa filadhu';

  @override
  String get clearDate => 'Haqi';

  @override
  String get newMatchesAvailable => 'Walsimatu haaraa argameera!';

  @override
  String get findCrops => 'Midhaan Barbaadi';

  @override
  String get findTrips => 'Imala Barbaadi';

  @override
  String get totalLabel => 'Waliigala';

  @override
  String get startTrip => 'Imala Jalqabii';

  @override
  String get startTripConfirmation =>
      'Imala kana jalqabdaa? Fe\'annoo fudhachuu mirkaneessita.';

  @override
  String get tripStartedSuccess => 'Imalaan jalqabame! Nagaan oofii.';

  @override
  String get markDelivered => 'Geessuu Mirkaneessi';

  @override
  String get markDeliveredConfirmation =>
      'Akka geeffameetti mallatteessi? Meeshaaleen buufamuu mirkaneessi.';

  @override
  String get tripDeliveredSuccess => 'Geessuu mirkanaa\'e!';

  @override
  String get waitingForMatch => 'Walsimatu eegamaa jira...';

  @override
  String headingTo(String destination) {
    return 'Gara $destination deemaa jira';
  }

  @override
  String get postNextTrip => 'Imala Itti Aanuu Maxxansi';

  @override
  String get recentRoutes => 'Karaalee Dhiyoo';

  @override
  String get noActiveTrip => 'Imalli hojjatamaa jiru hin jiru';

  @override
  String get postATrip => 'Imala Maxxansi';

  @override
  String get repeatLastTrip => 'Imala Darbe Irra Deebi\'i';

  @override
  String get quickFill => 'Guuttaa Ariifataa';

  @override
  String get somethingWentWrong => 'Wanti tokko dogoggora ta\'e';

  @override
  String get checkConnectionRetry =>
      'Maaloo walqunnamtii keessan mirkaneessaa irra deebi\'aa yaalaatii.';

  @override
  String get sellCrops => 'Midhaan Gurguri';

  @override
  String get sellYourHarvest => 'OOMISHA KEESSAN GURGURAA';

  @override
  String get tapToListCrops =>
      'Midhaan keessan galmeessaa bittoota kallattiin argadhaa';

  @override
  String get synced => 'Hundi ergameera';

  @override
  String get offline => 'Neetworkiin hin jiru';

  @override
  String syncFailureCount(int count) {
    return '$count ergamuu hin dandeenye';
  }

  @override
  String syncPendingCount(int count) {
    return '$count ergamuuf eegaa jiru';
  }

  @override
  String cropFormTotalLine(String total, String perQuintal) {
    return 'Waliigala: Birrii $total (kuntaala tokkoof Birrii $perQuintal)';
  }

  @override
  String logoutUnsentChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Jijjiiramni $count bilbila kana irra jiran ammallee hin ergamne. Yoo baatan ni haqamu.',
      one:
          'Jijjiiramni 1 bilbila kana irra jiru ammallee hin ergamne. Yoo baatan ni haqama.',
    );
    return '$_temp0';
  }

  @override
  String logoutUnpaidPayments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Kaffaltiiwwan $count erguuf eeggatan ni haqamu.',
      one: 'Kaffaltiin 1 erguuf eeggatu ni haqama.',
    );
    return '$_temp0';
  }

  @override
  String get logoutOfflineNeedsInternet =>
      'Neetworkiin hin jiru. Irra deebitanii seenuuf interneetiin barbaachisa.';

  @override
  String get logoutAnyway => 'Haa ta\'u malee ba\'i';

  @override
  String get savedOnPhoneWillSend =>
      'Bilbila keessan irratti olkaa\'ameera. Yeroo neetworkiin jiru ni ergama.';

  @override
  String syncStillWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Jijjiiramni $count ammallee eegaa jiru. Ofumaan irra deebi\'anii ni ergamu.',
      one:
          'Jijjiiramni 1 ammallee eegaa jira. Ofumaan irra deebi\'ee ni ergama.',
    );
    return '$_temp0';
  }

  @override
  String get listingNotSentYet => 'Ammallee hin ergamne';

  @override
  String get listingNotSentYetNote =>
      'Bilbila kana irratti qofa olkaa\'ameera. Erga ergamee booda bitoonni ni argu.';

  @override
  String get myCropsNotSentNote =>
      'Tarreewwan \"Ammallee hin ergamne\" jedhan bilbila kana irratti qofa olkaa\'amaniiru. Erga ergamanii booda bitoonni ni argu.';

  @override
  String get myTripsNotSentNote =>
      'Imala \"Ammallee hin ergamne\" jedhan bilbila kana irratti qofa olkaa\'amaniiru. Erga ergamanii booda bitoonni ni argu.';

  @override
  String get myTripsChangeNotSentNote =>
      'Jijjiiramoonni \"Ammallee hin ergamne\" jedhan bilbila kana irratti olkaa\'amaniiru. Yeroo bilbilli neetworkii argatu ni ergamu.';

  @override
  String get listingNotAccepted => 'Hin fudhatamne';

  @override
  String get listingNotAcceptedNote =>
      'Tarreen kun hin fudhatamne, kanaaf bitoonni hin argan. Haqaatii irra deebi\'aa galchaa.';

  @override
  String get tripNotAcceptedNote =>
      'Imalli kun hin fudhatamne, kanaaf bitoonni hin argan. Haqaatii irra deebi\'aa galchaa.';

  @override
  String get myCropsNotAcceptedNote =>
      'Bitoonni tarreewwan \"Hin fudhatamne\" jedhan hin argan. Tarree akkasii haqaatii irra deebi\'aa galchaa.';

  @override
  String get myTripsNotAcceptedNote =>
      'Bitoonni imala \"Hin fudhatamne\" jedhan hin argan. Imala akkasii haqaatii irra deebi\'aa galchaa.';

  @override
  String get authNetworkTooSlow =>
      'Neetworkiin amma baay\'ee suuta jira. Bakka neetworkiin gaarii jirutti deemaatii irra deebi\'aa yaalaa.';

  @override
  String get orderAcceptedSent => 'Ajajicha fudhattaniittu.';

  @override
  String get orderRejectedSent =>
      'Ajajicha diddaniittu. Maallaqni bitataaf ni deebi\'a.';

  @override
  String get homeTilesLoadFailed => 'Lakkoofsonni kun fe\'amuu hin dandeenye.';

  @override
  String get homeActionNeededLoadFailed =>
      'Ajajoota isin eeggatan mirkaneessuun hin danda\'amne.';

  @override
  String get deliveriesLoadFailed =>
      'Geejjibaleen keessan fe\'amuu hin dandeenye.';

  @override
  String paymentStatusTitle(String status) {
    return 'Kaffaltii $status';
  }

  @override
  String get myCrops => 'Midhaan Koo';

  @override
  String get browseAll => 'Barbaadi';

  @override
  String get myRequests => 'Gaaffii Koo';

  @override
  String get enterPhoneForReset =>
      'Koodii mirkaneessaa argachuuf lakkoofsa bilbilaa keessan galchaa';

  @override
  String get sendResetCode => 'Koodii Jijjiirraa Ergi';

  @override
  String get resetCodeSent =>
      'Koodiin mirkaneessaa gara bilbila keessaniitti ergameera';

  @override
  String get enterResetCode =>
      'Koodii mirkaneessaa gara bilbila keessaniitti ergame galchaa';

  @override
  String get verificationCode => 'Koodii Mirkaneessaa';

  @override
  String get newPassword => 'Jecha Darbii Haaraa';

  @override
  String get confirmNewPassword => 'Jecha Darbii Haaraa Mirkaneessi';

  @override
  String get resetPassword => 'Jecha Darbii Jijjiiri';

  @override
  String get passwordResetSuccess =>
      'Jecha darbii milkaa\'inaan jijjiirameera! Amma seenuu dandeessu.';

  @override
  String get codeRequired => 'Koodiin mirkaneessaa barbaachisaadha';

  @override
  String get passwordTooShort => 'Jecha darbii xiqqaatu qubee 8 qabaachuu qaba';

  @override
  String get placeSearchHint => 'Aanaa ykn magaalaa barbaadi';

  @override
  String get placeNoResults =>
      'Wal-fakkaataan hin jirne — waan barreessite fayyadamuu dandeessa';

  @override
  String get placeResultsLabel => 'Bu\'aawwan iddoo';

  @override
  String get messages => 'Ergaawwan';

  @override
  String get noConversationsYet => 'Hanga ammaatti ergaan hin jiru';

  @override
  String get noConversationsHint =>
      'Marii qonnaan bultoota, konkolaachiftootaa fi bittootaa wajjin gootan asitti mul\'ata.';

  @override
  String get noMessagesInThread =>
      'Hanga ammaatti ergaan hin jiru. Gaditti marii jalqabi.';

  @override
  String get typeAMessage => 'Ergaa barreessi…';

  @override
  String get send => 'Ergi';

  @override
  String get sendMessage => 'Ergaa ergi';

  @override
  String get messageContact => 'Ergaa';

  @override
  String get messageFarmer => 'Qonnaan bulaaf ergaa ergi';

  @override
  String get messageTrucker => 'Konkolaachisaaf ergaa ergi';

  @override
  String get messageBuyer => 'Bittaaf ergaa ergi';

  @override
  String get contact => 'Quunnamtii';

  @override
  String get contactAfterEscrowNote =>
      'Quunnamtiin kan banamu erga kaffaltiin Eeskiroo keessatti qabamee booda.';

  @override
  String get contactAfterAcceptNote =>
      'Quunnamtiin kan banamu erga qonnaan bulaan ajaja fudhatee booda.';

  @override
  String get contactBuyer => 'Bitaa Quunnamuu';

  @override
  String get contactTrucker => 'Konkolaachisaa Quunnamuu';

  @override
  String get contactClosedNote => 'Quunnamtiin haasaa kanaaf cufameera.';

  @override
  String get newMessage => 'Ergaa haaraa';

  @override
  String newMessagesCount(int count) {
    return 'Ergaawwan haaraa $count';
  }

  @override
  String get messageContextCrop => 'Midhaan';

  @override
  String get messageContextTrip => 'Imala';

  @override
  String get messageContextOrder => 'Ajaja';

  @override
  String get messageContextDelivery => 'Geejjiba';

  @override
  String get contextUnavailable => 'Bal\'inaaleen amma hin argaman';

  @override
  String get stepUpRequiredMessage =>
      'Nageenya keessaniif, kaffaltii kana dura isin ta\'uu keessan mirkaneessaa.';

  @override
  String get kycRequiredFaydaMessage =>
      'Kaffaltiin Birrii 10,000 ol ta\'e ID Faayidaa mirkanaa\'e barbaada. Faayidaan mirkaneessaa, kaffaltiin keessan battaluma sanatti ni ergama.';

  @override
  String get kycRequiredPhoneMessage =>
      'Lakkoofsi bilbila keessanii ammallee hin mirkanoofne, kanaaf kaffaltiin kun hin ergamne. Faayidaan mirkaneessaa, kaffaltiin keessan battaluma sanatti ni ergama.';

  @override
  String get kycRequiredTitle => 'Mirkaneessuun barbaachisa';

  @override
  String authRateLimitRetryIn(int seconds) {
    return 'Yaaliin baay\'ee ta\'eera. Sekondii $seconds booda irra deebi\'aa yaalaa.';
  }

  @override
  String get otpInvalidOrExpired =>
      'Koodiin kun dogoggora ykn yeroon isaa darbeera. SMS ilaalaa ykn koodii haaraa gaafadhaa.';

  @override
  String get otpVerificationTitle => 'Bilbila keessan mirkaneessaa';

  @override
  String otpSentTo(String phone) {
    return 'Koodii lakkoofsa 6 qabu SMS\'n gara $phone ergineerra.';
  }

  @override
  String get otpCodeHint => 'Koodii lakkoofsa 6';

  @override
  String otpExpiresAt(String time) {
    return 'Koodiin sa\'aatii $time irratti dhumata.';
  }

  @override
  String get stepUpDisputeMessage =>
      'Nageenya keessaniif, komiin kun ergamuu isaa dura isin ta\'uu keessan mirkaneessaa.';

  @override
  String get faydaStepUpDisputeMessage =>
      'Komii kana erguuf isin ta\'uu keessan Faayidaadhaan mirkaneessaa. Jecha iccitii keessanis gaafatamuu dandeessu.';

  @override
  String get faydaStepUpMessage =>
      'Kaffaltii kana itti fufuuf isin ta\'uu keessan Faayidaadhaan mirkaneessaa. Jecha iccitii keessanis gaafatamuu dandeessu.';

  @override
  String get stepUpTitle => 'Isin ta\'uu keessan mirkaneessaa';

  @override
  String stepUpPhoneLabel(String phone) {
    return 'Bilbila: $phone';
  }

  @override
  String get stepUpConfirm => 'Mirkaneessi';

  @override
  String get stepUpOfflineError =>
      'Mirkaneessuuf interneetii barbaaddu. Walqunnamaa irra deebi\'aa yaalaa.';

  @override
  String get stepUpDone =>
      'Mirkanaa\'eera. Kaffaltii keessan irra deebi\'amaa jira.';

  @override
  String get stepUpOtherMessage =>
      'Nageenya keessaniif, itti fufuu keessan dura isin ta\'uu keessan mirkaneessaa.';

  @override
  String get faydaStepUpOtherMessage =>
      'Itti fufuuf isin ta\'uu keessan Faayidaadhaan mirkaneessaa. Jecha iccitii keessanis gaafatamuu dandeessu.';

  @override
  String get stepUpDoneRetrying => 'Mirkanaa\'eera. Irra deebi\'amaa jira.';

  @override
  String get faydaStateMismatch =>
      'Yeroon Faayidaa darbeera. Maaloo mirkaneessa irra deebi\'aa jalqabaa.';

  @override
  String get faydaStillWaiting =>
      'Ammallee Faayidaa eeggachaa jira. Brawuzara keessatti xumuraa, achii as deebifamtu.';

  @override
  String get faydaLinkSuccess =>
      'ID Faayidaa keessan amma herrega keessan waliin walqabateera.';

  @override
  String get faydaNotVerifiedSubtitle =>
      'Kaffaltii Birrii 10,000 ol ta\'eef barbaachisa';

  @override
  String get appLockTitle => 'Cufaa appii';

  @override
  String get appLockSubtitle =>
      'Yeroo appii bantan quba ykn PIN bilbilaa gaafadhu';

  @override
  String get appLockLockedTitle => 'WeredaConnect cufameera';

  @override
  String get appLockUnlock => 'Bani';

  @override
  String get appLockReason => 'WeredaConnect bani';

  @override
  String get qrConfirmAuthReason =>
      'Geejjiba kana fudhachuuf isin ta\'uu keessan mirkaneessaa';

  @override
  String get qrConfirmAuthFailed =>
      'Isin ta\'uu keessan mirkaneessuun hin danda\'amne. Geejjibni hin mirkanoofne.';

  @override
  String get faydaRegistrationUnavailable =>
      'Yeroo hedduu yaallus Faayidaa argachuu hin dandeenye. Walqunnamtii interneetii keessanii ilaalaatii daqiiqaa muraasa booda irra deebi\'aa yaalaa.';

  @override
  String get faydaUnavailableOnWeb =>
      'Mirkaneessi Faayidaa ammaaf baraabsaa (browser) irratti hin argamu. Maaloo appii moobaayilaa WeredaConnect fayyadamaa.';

  @override
  String get faydaCouldNotOpen =>
      'Fuula Faayidaa banuu hin dandeenye. Maaloo irra deebi\'aa yaalaa.';

  @override
  String get faydaRequiredToRegister =>
      'Mirkaneessi Faayidaa keessan hin jiru ykn yeroon isaa darbeera. Herrega keessan xumuruuf maaloo Faayidaan irra deebi\'aa mirkaneessaa.';

  @override
  String faydaRetrying(int attempt, int total) {
    return 'Ammas Faayidaa argachuuf yaalaa jirra ($attempt/$total)...';
  }

  @override
  String get kycFarmerPhoneMessage =>
      'Lakkoofsi bilbila qonnaan bulaa ammallee hin mirkanoofne, kanaaf kaffaltiin kun hin ergamne. Erga qonnaan bulaan mirkaneessee booda kaffaluu dandeessu.';

  @override
  String get kycFarmerFaydaMessage =>
      'Kaffaltiin Birrii 10,000 ol ta\'e qonnaan bulaanis ID Faayidaa mirkanaa\'e akka qabaatu barbaada, kanaaf kaffaltiin kun hin ergamne. Erga qonnaan bulaan mirkaneessee booda kaffaluu dandeessu.';

  @override
  String get kycFarmerNotVerifiedMessage =>
      'Eenyummaan qonnaan bulaa ammallee hin mirkanoofne, kanaaf kaffaltiin kun hin ergamne. Erga qonnaan bulaan mirkaneessee booda kaffaluu dandeessu.';

  @override
  String get kycUnknownReasonMessage =>
      'Mirkaneessi eenyummaa ammallee waan hafeef kaffaltiin kun hin ergamne. Maal akka barbaachisu ilaaluuf appii haaromsaa ykn deeggarsa qunnamaa.';

  @override
  String get kycUnavailableMessage =>
      'Amma mirkaneessa eenyummaa ilaaluu hin dandeenye, kanaaf kaffaltiin kun hin ergamne. Maaloo booda irra deebi\'aa yaalaa.';

  @override
  String get kycPaymentNotSent =>
      'Kaffaltiin hin ergamne. Eenyummaan keessan hin mirkanoofne.';

  @override
  String get kycPaymentResubmitted =>
      'Eenyummaan keessan mirkanaa\'eera. Kaffaltiin keessan irra deebi\'ee ni ergama.';

  @override
  String get kycVerifiedPayAgain =>
      'Eenyummaan keessan mirkanaa\'eera. Ajaja banaa kaffaltii irra deebi\'aa galchaa.';

  @override
  String get faydaPaymentPrompt =>
      'Isin ta\'uu keessan Faayidaan mirkaneessaa. ID Faayidaa herrega kanaa fayyadamaa, kaffaltiin keessan battaluma sanatti itti fufa.';

  @override
  String get faydaLinkPrompt =>
      'ID Faayidaa keessan herrega kana waliin walqabsiisaa. ID Faayidaa keessan fayyadamaa: lakkoofsa bilbila herrega kanaa waliin wal simuu qaba.';

  @override
  String get faydaPaymentContinues =>
      'Eenyummaan keessan mirkanaa\'eera. Kaffaltii keessan itti fufaa jirra...';

  @override
  String get faydaIdMismatch =>
      'ID Faayidaa kun kan herrega keessan irra jiru waliin wal hin simu. ID Faayidaa keessaniin mirkaneessaa.';

  @override
  String get faydaPhoneMismatch =>
      'Lakkoofsi bilbila ID Faayidaa kana irra jiru herrega keessan waliin wal hin simu. ID Faayidaa keessaniin mirkaneessaa.';

  @override
  String get faydaIdentityUnconfirmed =>
      'ID Faayidaa kun kan herrega keessanii ta\'uu isaa mirkaneessuu hin dandeenye. ID Faayidaa lakkoofsa bilbila keessaniin galmaa\'een mirkaneessaa.';

  @override
  String get kycPhoneNotProven =>
      'ID Faayidaa keessan mirkanaa\'eera, garuu Faayidaan lakkoofsa bilbila herrega kanaa hin qabu, kanaaf bilbilli keessan ammallee hin mirkanoofne. Kaffaltiin hin ergamne.';

  @override
  String get payWithTelebirr => 'Telebirr\'n kaffalaa';

  @override
  String telebirrLivePayInstructions(String amount) {
    return '$amount Telebirr\'n ni kaffaltu. Yeroo xumurtan gara appii kanaatti deebi\'aa. Kaffaltiin ofumaan ni mirkanaa\'a.';
  }

  @override
  String get orderCheckoutTitle => 'Kaffaltii Telebirr';

  @override
  String get orderCheckoutWaitingToSend =>
      'Kaffaltiin keessan ergamuuf eegaa jira. Yeroo ergamu Telebirr ni banama.';

  @override
  String orderCheckoutOpenUntil(String time) {
    return 'Kaffaltii kana Telebirr keessatti hanga $time tti xumuruu dandeessu.';
  }

  @override
  String get orderCheckoutWindowClosed =>
      'Fuulli kaffaltii Telebirr kun cufameera. Kaffaluuf haaraa jalqabaa.';

  @override
  String get orderCheckoutStartNew => 'Kaffaltii Telebirr haaraa jalqabaa';

  @override
  String get orderCheckoutCheckAgain => 'Haala kaffaltii ilaalaa';

  @override
  String get orderCheckoutStillWaiting =>
      'Hanga ammaatti kaffaltii hin arganne. Yoo kaffaltan, Haala kaffaltii ilaalaa tuqaa.';

  @override
  String get orderCheckoutTimeRanOut =>
      'Yeroon ajaja kanaaf kaffaluu darbeera. Ajajni kun akka hin milkoofnetti ni mallattaa\'a, achiis irra deebitanii kaffaluu dandeessu.';

  @override
  String get orderCheckoutNotWaiting =>
      'Ajajni kun kana booda kaffaltii hin eeggatu.';

  @override
  String get orderCheckoutNotPayableOnline =>
      'Ajajni kun toora interneetiin kaffalamuu hin danda\'u. Deeggarsa qunnamaa.';

  @override
  String get orderCheckoutConfirmedAutomatically =>
      'Asitti kaffaltiin ofumaan mirkanaa\'a. Ajaja keessan ilaalaa jirra...';

  @override
  String get orderCheckoutAlreadyOpen =>
      'Kaffaltiin Telebirr ajaja kanaa qophaa\'aa jira ykn addaan citeera. Yoo duraan kaffaltan, asitti ni mirkanaa\'a. Yoo hin taane, booda irra deebi\'aa yaalaa (hanga sa\'aatii 2 fudhachuu danda\'a).';

  @override
  String get orderCheckoutGatewayProblem =>
      'Telebirr kaffaltii jalqabuu hin dandeenye. Yoo duraan kaffaltan, asitti ni mirkanaa\'a. Yoo hin taane, irra deebi\'aa yaalaa.';

  @override
  String get orderCheckoutOrderMissing =>
      'Ajajni kun ammallee hin ergamne. Erga ergamee booda irra deebi\'aa yaalaa.';

  @override
  String get orderCheckoutPaymentFailed =>
      'Kaffaltiin kun yeroon mirkanaa\'uu hin dandeenye. Irra deebitanii kaffaluu dandeessu.';

  @override
  String get orderCheckoutNotSent =>
      'Kaffaltiin keessan hin ergamne. Yoo eenyummaa keessan akka mirkaneessitan gaafatamtan, erga mirkaneessitanii booda irra deebi\'ee ni ergama; yoo hin taane, irra deebitanii kaffaluuf ajaja banaa.';

  @override
  String get orderCheckoutCheckingPayment =>
      'Kaffaltii keessan ilaalaa jirra...';

  @override
  String get paymentTotalOutOfRange =>
      'Telebirr kaffaltii tokkoon Birrii 100 hanga Birrii 500,000 fudhata. Waliigalli ajaja kanaa kanaan ala waan ta\'eef, Telebirr\'n kaffalamuu hin danda\'u.';

  @override
  String get paymentMethodUnavailable =>
      'Malli kaffaltii kun ammaaf hin jiru. Telebirr\'n kaffalaa.';

  @override
  String get continuePayment => 'Kaffaltii itti fufaa';

  @override
  String get payAgain => 'Irra deebi\'aa kaffalaa';

  @override
  String get orderPickupDeadline => 'Guyyaa dhumaa fudhannaa';

  @override
  String get orderTransportFailedBuyerHint =>
      'Midhaan yeroodhaan hin fudhatamne. Ajaja kana haqxanii maallaqa kaffaltan hunda deebifachuu dandeessu.';

  @override
  String get orderTransportFailedPartyHint =>
      'Midhaan yeroodhaan hin fudhatamne. Bitataan amma ajaja kana haquu danda\'a.';

  @override
  String get cancelOrderTransportFailedBody =>
      'Kan kaffaltan hundi, baasii geejjibaa fi komishinii waltajjii dabalatee, isinii deebi\'a.';

  @override
  String get errorOrderCancelPaymentBusy =>
      'Kaffaltiin isaa komii irra waan jiruuf ykn xumuramaa waan jiruuf ajajni kun amma haqamuu hin danda\'u. Bu\'aa isaa eegaa ykn deeggarsa qunnamaa.';

  @override
  String get errorOrderCancelPaymentHeld =>
      'Kaffaltiin ajaja kanaa gareen keenyaan sakatta\'amaa waan jiruuf ajajni kun amma haqamuu hin danda\'u. Hanga sakatta\'iinsi xumuramutti eegaa ykn deeggarsa qunnamaa.';

  @override
  String get errorOrderCancelNotAllowed =>
      'Ajajni kun amma haqamuu hin danda\'u. Kan haqamu midhaan yeroodhaan yoo hin fudhatamin fi wanti tokkollee yoo hin fudhatamin qofa.';

  @override
  String get errorDeadlinePassed =>
      'Yeroon darbeera. Yeroon tarkaanfii kanaa xumurameera.';

  @override
  String get errorTripNotEligible =>
      'Konkolaataan fe\'aa sun amma hin argamu. Irra deebi\'aa filadhaa.';

  @override
  String get errorTransportAttemptsExceeded =>
      'Ajaja kanaaf konkolaataan fe\'aa biraa yaalamuu hin danda\'u. Midhaan ofiin fudhadhaa, yookiin ajaja haqxanii maallaqa kaffaltan hunda deebifadhaa.';

  @override
  String get errorTripCapacityExceeded =>
      'Konkolaataan fe\'aa kun ajaja kanaaf iddoo hin qabu. Konkolaataa fe\'aa biraa filadhaa.';

  @override
  String get errorReputationRestricted =>
      'Herregni keessan yeroo ammaaf kana gochuu hin danda\'u, kanaaf jijjiiramni kun hin olkaa\'amne. Ajajni keessan kan amma jiran itti fufu.';

  @override
  String get errorCounterpartyRestricted =>
      'Qonnaan bultaan yookiin konkolaataan fe\'aa kun amma ajaja haaraa fudhachuu hin danda\'u, kanaaf ajajni hin galmoofne. Maaloo kan biraa filadhaa.';

  @override
  String get errorTripHasBookings =>
      'Imalli kun ajajoota qabame waan qabuuf, jijjiiramni kun hin danda\'amu.';

  @override
  String get errorDuplicateTrip =>
      'Karaa kana irratti guyyaa sana imala duraan qabdu, kanaaf imalli kun hin maxxanfamne. Imala sana sirreessaa. Kun konkolaataa lammaffaa yoo ta\'e, lakkoofsa gabatee isaa itti dabalaa.';

  @override
  String get errorCropHasActiveOrders =>
      'Tarreen kun ajajoota banaa qaba. Dura isaan xumuraa.';

  @override
  String get errorAppUpdateRequired =>
      'Itti fufuuf maaloo appii haaromsaa. Jijjiiramni kun hin olkaa\'amne.';

  @override
  String get errorAppUpdateRequiredKept =>
      'Maaloo appii haaromsaa. Jijjiiramni kun bilbila keessan irratti kuufameera, haaromsa booda ni ergama.';

  @override
  String get appUpdateBannerMessage =>
      'Ajaja galmeessuuf ykn jijjiiruuf maaloo appii haaromsaa. Wantoonni biroo hundi akkuma duraatti hojjetu.';

  @override
  String get appUpdateBannerUpdate => 'Haaromsaa';

  @override
  String get appUpdateBannerReload => 'Fuula irra deebi\'aa fe\'aa';

  @override
  String get appUpdateBannerStoreHint =>
      'Haaromsi WeredaConnect isa haaraa marsariitii WeredaConnect irraa buufata. Fayilii buufame banaatii fe\'aa.';

  @override
  String get appUpdateReloadFailed =>
      'Gosa haaraa argachuu hin dandeenye. Walitti dhufeenya keessan mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get errorContactInText =>
      'Lakkoofsi bilbilaa asitti hin hayyamamu. Lakkoofsa kana haqi; quunnamtiin kan banamu erga kaffaltiin Eeskiroo keessatti qabamee booda.';

  @override
  String get authProfileContactInText =>
      'Lakkoofsa bilbilaa maqaa keessan, aanaa ykn maqaa dhaabbataa keessaa haqi. Quunnamtiin kan banamu erga kaffaltiin Eeskiroo keessatti qabamee booda.';

  @override
  String get deleteAccount => 'Herrega haqi';

  @override
  String get deleteAccountSubtitle =>
      'Herrega fi odeeffannoo dhuunfaa keessan haqaa';

  @override
  String get deleteAccountWarning =>
      'Herrega haquun yeroo hundaafi. Deebisuun hin danda\'amu.';

  @override
  String get deleteAccountDeletedHeading => 'Kan haqamu';

  @override
  String get deleteAccountDeletedProfile =>
      'Ibsa, maqaa fi lakkoofsa bilbilaa keessan';

  @override
  String get deleteAccountDeletedFayda =>
      'Walitti hidhamiinsa eenyummaa Faayidaa keessanii';

  @override
  String get deleteAccountDeletedListings =>
      'Tarreewwan midhaan, imala fi fedhii bittaa keessan';

  @override
  String get deleteAccountDeletedMessages => 'Ergaawwan keessan';

  @override
  String get deleteAccountDeletedNotifications =>
      'Beeksisa gara bilbila keessanii ergamu';

  @override
  String get deleteAccountKeptHeading => 'Kan kuufamu, maqaa keessan malee';

  @override
  String get deleteAccountKeptRecords =>
      'Galmee ajajaa, geejjibaa fi kaffaltii';

  @override
  String get deleteAccountKeptReason =>
      'Galmeen maallaqaa kuufamuu qaba. Maqaan keessan isaan irratti jiru Fayyadamaa haqame jedhamee bakka bu\'a.';

  @override
  String get deleteAccountNeedsInternet =>
      'Kanaaf interneetii barbaaddu. Jecha icciitii keessan akka galchitan isin gaafatamuu danda\'a.';

  @override
  String get deleteAccountButton => 'Herrega koo haqi';

  @override
  String get deleteAccountConfirmTitle => 'Herregni keessan haa haqamu?';

  @override
  String get deleteAccountConfirmBody =>
      'Kana deebisuun hin danda\'amu. Ibsi, tarreewwanii fi ergaawwan keessan ni haqamu.';

  @override
  String get deleteAccountDeleting => 'Herregni keessan haqamaa jira...';

  @override
  String get deleteAccountFinishing => 'Haquun xumuramaa jira...';

  @override
  String get deleteAccountDone => 'Herregni keessan haqameera.';

  @override
  String get deleteAccountOffline =>
      'Interneetii hin qabdan. Herrega keessan haquuf interneetiin walqunnamaa.';

  @override
  String get deleteAccountNetworkError =>
      'Wal qunnamuu hin dandeenye, kanaaf herregni keessan haqamuu isaa beekuu hin dandeenyu. Walqunnamtii keessan mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get deleteAccountIncomplete =>
      'Haquun jalqabameera garuu ammallee hin xumuramne. Yeroo muraasa booda irra deebi\'aa yaalaa.';

  @override
  String get deleteAccountSuspended =>
      'Herregni kun dhorkameera, kanaaf asitti haqamuu hin danda\'u. Deeggarsa qunnamaa.';

  @override
  String get deleteAccountFailed =>
      'Herregni keessan haqamuu hin dandeenye. Booda irra deebi\'aa yaalaa.';

  @override
  String get deleteAccountOtherAccount =>
      'Asitti amma herregni biraa seeneera, kanaaf homtuu hin haqamne. Fuula irra deebi\'aa fe\'aa ykn appii irra deebi\'aa banaa, achiis irra deebi\'aa yaalaa.';

  @override
  String get deleteAccountBlockedTitle =>
      'Herrega keessan ammallee haquu hin dandeessan';

  @override
  String get deleteAccountBlockedIntro => 'Dura kanneen xumuraa ykn haqaa:';

  @override
  String deleteAccountBlockerOrder(int count) {
    return 'Ajajoota hojii irra jiran: $count';
  }

  @override
  String deleteAccountBlockerEscrow(int count) {
    return 'Kaffaltiiwwan Eeskiroo keessatti qabaman: $count';
  }

  @override
  String deleteAccountBlockerDelivery(int count) {
    return 'Geejjiboota hin xumuramne: $count';
  }

  @override
  String deleteAccountBlockerDispute(int count) {
    return 'Komiiwwan hin furamne: $count';
  }

  @override
  String deleteAccountBlockerPaymentReview(int count) {
    return 'Kaffaltiiwwan deebii eeggatan: $count. Deebii xumuruuf deeggarsa qunnamaa.';
  }

  @override
  String deleteAccountBlockerOther(int count) {
    return 'Wantoota biroo hojii irra jiran: $count';
  }

  @override
  String deleteAccountBlockersMore(int count) {
    return 'Fi $count dabalataa.';
  }

  @override
  String get finishDeletingTitle => 'Haquun herrega keessanii haa xumuramu?';

  @override
  String get finishDeletingBody =>
      'Herrega kana haquu jalqabdaniittu, garuu haquun ammallee hin xumuramne. Hanga xumuramutti, appiin jijjiirama keessan olkaa\'uu hin danda\'u.';

  @override
  String get finishDeletingButton => 'Haquu xumuri';

  @override
  String get finishDeletingLater => 'Amma miti';

  @override
  String get deletedUser => 'Fayyadamaa haqame';

  @override
  String get unnamedUser => 'Fayyadamaa';

  @override
  String get statusAwaitingTransport => 'Geejjibni hin argamne';

  @override
  String get statusAwaitingTransportInfo =>
      'Konkolaataan fe\'aa ajaja kana fe\'uu hin danda\'u. Maallaqni nageenyaan qabamee tura. Bitataan haquun maallaqa guutuu deebifachuu danda\'a; yeroodhaan yoo hin murteessine ajajni ni haqama, maallaqni ni deebi\'a.';

  @override
  String get orderStatusUpdating => 'Haaromfamaa jira';

  @override
  String get orderStatusUpdatingInfo =>
      'Ajajni kun haala appiin kun ammaaf agarsiisuu hin dandeenyeen jijjiirameera. Maaloo appii haaromsaa.';

  @override
  String get commitmentTitle => 'Eenyutu waliigale';

  @override
  String get commitmentAccepted => 'Fudhateera';

  @override
  String commitmentWaitingUntil(String time) {
    return 'Eegamaa jira, deebiin hanga $time';
  }

  @override
  String get commitmentWaiting => 'Deebii eegaa jira';

  @override
  String get commitmentDeclined => 'Dideera';

  @override
  String get commitmentExpired => 'Yeroodhaan hin deebisne';

  @override
  String get commitmentNotAskedYet =>
      'Erga qonnaan bulaan fudhatee booda gaafatama';

  @override
  String get commitmentTripCancelled => 'Imalli haqameera';

  @override
  String get commitmentTripFull => 'Imalli guutameera';

  @override
  String get commitmentDroppedOut => 'Addaan kute';

  @override
  String commitmentAnswerBy(String time) {
    return 'Maaloo hanga $time tti deebisaa.';
  }

  @override
  String get commitmentBuyerWaitingNote =>
      'Maallaqni keessan nageenyaan qabameera. Jalqaba qonnaan bulaan, achi booda konkolaataan fe\'aa gaafatama. Yeroo isaan murteessan ajaja kaffalame haquun hin danda\'amu.';

  @override
  String get commitmentTruckerNotAskedNote =>
      'Qonnaan bulaan ammallee hin fudhanne. Yeroo inni fudhatu isin gaafatamtu.';

  @override
  String get truckerAcceptRequest => 'Geejjiba fudhadhu';

  @override
  String get truckerDeclineRequest => 'Didi';

  @override
  String get declineReasonTitle => 'Maaliif diddu?';

  @override
  String get declineReasonDate => 'Guyyaan naaf hin mijatu';

  @override
  String get declineReasonCapacity => 'Bakki gahaan hin jiru';

  @override
  String get declineReasonPrice => 'Gatiin naaf hin mijatu';

  @override
  String get declineReasonRoute => 'Karaan naaf hin mijatu';

  @override
  String get declineReasonCropNotReady => 'Midhaan qophaa\'aa miti';

  @override
  String get declineReasonOther => 'Sababa biraa';

  @override
  String get truckerDropOut => 'Geejjiba kana hin danda\'u';

  @override
  String get truckerDropOutWarning =>
      'Bitataaf ni himama, haquun maallaqa guutuu deebifachuu danda\'a. Erga fudhattanii booda addaan kutuun isin irratti lakkaa\'ama. Irra deebi\'uun akka seentan ni gaafatamtu.';

  @override
  String get farmerCancelWithoutPenalty => 'Adabbii malee haqi';

  @override
  String get farmerCancelCommittedWarning =>
      'Erga fudhattanii booda haquun isin irratti lakkaa\'ama, bitataanis maallaqa guutuu deebifata. Irra deebi\'uun akka seentan ni gaafatamtu.';

  @override
  String get farmerCancelAwaitingTransportBody =>
      'Geejjibni waan hin argamneef haquun isin irratti hin lakkaa\'amu. Bitataan maallaqa guutuu deebifata.';

  @override
  String transportFailedBuyerBody(String deadline) {
    return 'Konkolaataan fe\'aa ajaja kana fe\'uu hin danda\'u. Hanga $deadline tti haqaatii maallaqa guutuu deebifadhaa. Hanga sanatti yoo hin murteessine ajajni ni haqama, maallaqni keessan ni deebi\'a.';
  }

  @override
  String get transportFailedBuyerBodyNoDeadline =>
      'Konkolaataan fe\'aa ajaja kana fe\'uu hin danda\'u. Haquun maallaqa guutuu deebifachuu dandeessu.';

  @override
  String get transportFailedFarmerBody =>
      'Geejjibni ajaja kanaa hin argamne. Hanga bitataan murteessutti maaloo midhaan qabadhaa.';

  @override
  String get cancelOrderAwaitingTransportBody =>
      'Maallaqni ajaja kanaaf qabame guutummaatti isiniif deebi\'a.';

  @override
  String get errorResponseNotPending =>
      'Gaaffiin kun isiniif banaa miti: qonnaan bulaan ammallee hin fudhanne, ykn duraan deebii argateera.';

  @override
  String get transportFailureTruckerDeclined => 'Konkolaataan fe\'aa dideera';

  @override
  String get transportFailureTruckerExpired =>
      'Konkolaataan fe\'aa yeroodhaan hin deebisne';

  @override
  String get transportFailureTruckerCancelled =>
      'Konkolaataan fe\'aa addaan kuteera';

  @override
  String get transportFailureTripCancelled => 'Imalli haqameera';

  @override
  String get transportFailureTripFull => 'Imalli guutameera';

  @override
  String get actionNeededTitle => 'Tarkaanfiin barbaachisa';

  @override
  String get actionAnswerOrder => 'Ajaja haaraaf deebii kennaa';

  @override
  String get actionAnswerTransport => 'Gaaffii geejjibaaf deebii kennaa';

  @override
  String get actionKeepCrops => 'Midhaan qabadhaa: bitataan murteessaa jira';

  @override
  String get actionSetUpDelivery => 'Geejjiba qopheessaa';

  @override
  String get actionPay => 'Ajajaaf kaffalaa';

  @override
  String get actionPayAgain =>
      'Kaffaltiin hin milkoofne: irra deebi\'aa kaffalaa';

  @override
  String get actionDecideTransport => 'Geejjibni hin argamne: murteessaa';

  @override
  String get actionCheckDelivery => 'Wanta ga\'e mirkaneessaa';

  @override
  String get actionCheckInAtFarm => 'Yeroo maasii geessu mirkaneessaa';

  @override
  String get actionCropsReady => 'Yeroo midhaan qophaa\'u mirkaneessaa';

  @override
  String get actionCheckInAtDropoff => 'Yeroo bakka buusuu geessu mirkaneessaa';

  @override
  String get actionConfirmDelivery => 'Geejjiba mirkaneessaa';

  @override
  String actionDueBy(String time) {
    return 'Hanga $time';
  }

  @override
  String get tripBookings => 'Ajajoota qabaman';

  @override
  String get tripNoBookings => 'Ammallee ajajni qabame hin jiru';

  @override
  String get chooseTrip => 'Konkolaataa filadhaa';

  @override
  String get notifGenericTitle => 'Haalli ajajaa jijjiirameera';

  @override
  String get notifGenericBody => 'Maal akka jijjiirame ilaaluuf ajaja banaa.';

  @override
  String get notifPaymentConfirmedTitle => 'Kaffaltiin gaheera';

  @override
  String get notifPaymentConfirmedBody =>
      'Kaffaltiin keessan nageenyaan qabameera. Yeroo qonnaan bulaan deebii kennu isinitti himna.';

  @override
  String get notifOrderRequestTitle => 'Ajaja haaraa';

  @override
  String notifOrderRequestBody(String buyer) {
    return '$buyer kaffaleera; maallaqni hanga geejjibni xumuramutti nageenyaan qabama. Maaloo fudhadhaa ykn didaa.';
  }

  @override
  String get notifFarmerAcceptedTitle => 'Qonnaan bulaan fudhateera';

  @override
  String notifFarmerAcceptedBody(String farmer) {
    return '$farmer ajaja keessan fudhateera. Amma konkolaataa fe\'aa gaafachaa jirra.';
  }

  @override
  String get notifTransportRequestTitle => 'Gaaffii geejjibaa';

  @override
  String notifTransportRequestBody(String farmer) {
    return '$farmer ajaja imala keessanii fudhateera. Maaloo geejjiba fudhadhaa ykn didaa.';
  }

  @override
  String get notifOrderConfirmedTitle => 'Ajajni mirkanaa\'eera';

  @override
  String get notifOrderConfirmedBody =>
      'Qaamoleen hundi ajaja irratti waliigalaniiru.';

  @override
  String get notifOrderRejectedTitle => 'Ajajni didameera';

  @override
  String notifOrderRejectedBody(String farmer) {
    return '$farmer ajaja keessan hin fudhanne. Maallaqni keessan isiniif deebi\'a.';
  }

  @override
  String get notifTransportFailedTitle => 'Geejjibni hin argamne';

  @override
  String get notifTransportFailedBody =>
      'Konkolaataan fe\'aa ajaja keessan fe\'uu hin danda\'u. Maaloo murteessaa: haquun maallaqa guutuu deebifachuu dandeessu.';

  @override
  String get notifTransportFailedKeepCropsTitle => 'Geejjibni addaan citeera';

  @override
  String get notifTransportFailedKeepCropsBody =>
      'Konkolaataan fe\'aa ajaja kanaa dhiiseera. Hanga bitataan murteessutti maaloo midhaan qabadhaa.';

  @override
  String get notifRequestExpiredTitle => 'Gaaffiin cufameera';

  @override
  String get notifRequestExpiredBody =>
      'Yeroon deebii waan darbeef gaaffiin cufameera.';

  @override
  String get notifRequestOnHoldTitle => 'Gaaffiin yeroof dhaabateera';

  @override
  String get notifRequestOnHoldBody =>
      'Ajaja kanaaf geejjibni hin argamne. Bitataan murteessaa waan jiruuf amma deebii kennuun isin hin barbaachisu.';

  @override
  String get notifOrderCancelledTitle => 'Ajajni haqameera';

  @override
  String get notifOrderCancelledBody =>
      'Ajajni haqameera. Maallaqni qabame yoo jiraate bitataaf deebi\'a.';

  @override
  String get notifOrderExpiredUnpaidTitle => 'Ajajni cufameera';

  @override
  String get notifOrderExpiredUnpaidBody =>
      'Ajajni keessan yeroodhaan waan hin kaffalamneef cufameera. Ajaja haaraa galchuu dandeessu.';

  @override
  String get notifCommissionChangedTitle =>
      'Waliigalli gatii ajajaa jijjiirameera';

  @override
  String notifCommissionChangedBody(String rate, String total) {
    return 'Komishiiniin waltajjii ajaja kanaa amma $rate dha. Waliigala haaraa: $total. Hanga ammaatti homtuu hin kaffalamne.';
  }

  @override
  String get notifCommissionChangedBodyNoTotal =>
      'Komishiiniin waltajjii ajaja kanaa jijjiirameera. Osoo hin kaffalin dura waliigala haaraa ilaaluuf ajaja bani.';

  @override
  String get notifPaymentFailedTitle => 'Kaffaltiin hin milkoofne';

  @override
  String get notifPaymentFailedBody =>
      'Kaffaltiin keessan hin milkoofne. Maaloo irra deebi\'aa yaalaa.';

  @override
  String get notifRequestReminderTitle => 'Deebiin keessan barbaachisa';

  @override
  String get notifRequestReminderBody =>
      'Ajajni kun deebii keessan eegaa jira.';

  @override
  String get notifPickupOverdueTitle => 'Midhaan yeroodhaan hin fudhatamne';

  @override
  String get notifPickupOverdueBody =>
      'Ajajni keessan yeroodhaan hin fudhatamne. Filannoowwan keessan, maallaqa guutuu deebifachuu dabalatee, ilaaluuf banaa.';

  @override
  String get notifPickupMissedTitle => 'Fudhannaan darbeera';

  @override
  String get notifPickupMissedBody =>
      'Ajajni yeroodhaan hin fudhatamne. Bitataan amma haquun maallaqa deebifachuu danda\'a.';

  @override
  String get notifDeliveryScheduledTitle => 'Geejjibni qophaa\'eera';

  @override
  String notifDeliveryScheduledBody(String trucker) {
    return '$trucker ajaja ni geessa.';
  }

  @override
  String get notifBuyerCollectingTitle => 'Bitataan dhufaa jira';

  @override
  String notifBuyerCollectingBody(String buyer) {
    return '$buyer ajaja isin biraa ni fudhata. Maaloo midhaan qopheessaa.';
  }

  @override
  String get notifPickedUpTitle => 'Midhaan fudhatameera';

  @override
  String get notifPickedUpBody =>
      'Ajajni keessan qonnaan bulaa biraa fudhatameera.';

  @override
  String get notifHandoffRecordedTitle => 'Kenniinsi galmeeffameera';

  @override
  String get notifHandoffRecordedBody =>
      'Kenniinsi galmeeffameera. Erga bitataan midhaan fudhatee booda isiniif ni kaffalama.';

  @override
  String get notifInTransitTitle => 'Daandii irra jira';

  @override
  String get notifInTransitBody =>
      'Ajajni keessan gara keessan daandii irra jira.';

  @override
  String get notifTruckNearbyTitle => 'Konkolaataan dhihaateera';

  @override
  String notifTruckNearbyBody(String trucker) {
    return '$trucker isin irraa km 5 gadi fagaata. Midhaan fudhachuuf qophaa\'aa.';
  }

  @override
  String get notifDeliveredTitle => 'Ajajni ga\'eera';

  @override
  String get notifDeliveredBody =>
      'Ajajni keessan ga\'eera. Rakkoon yoo jiraate yeroon osoo hin darbin gabaasaa; yoo hin jiraanne qonnaan bulaaf ni kaffalama.';

  @override
  String get notifDeliveredPayoutPendingTitle =>
      'Ga\'eera, kaffaltiin ni dhufa';

  @override
  String get notifDeliveredPayoutPendingBody =>
      'Ajajni ga\'eera. Mirkaneessa bitataa sa\'aatii 48 booda kaffaltiin keessan ni ergama.';

  @override
  String get notifOrderSettledTitle => 'Ajajni xumurameera';

  @override
  String get notifOrderSettledBody =>
      'Ajajni xumurameera; hundi kaffalameera. Galatoomaa.';

  @override
  String get notifRefundSentTitle => 'Maallaqni deebi\'eera';

  @override
  String get notifRefundSentBody => 'Maallaqni keessan isiniif deebi\'eera.';

  @override
  String get notifPayoutSentTitle => 'Kaffaltiin ergameera';

  @override
  String get notifPayoutSentBody =>
      'Kaffaltiin keessan isiniif ergameera. Galatoomaa.';

  @override
  String get notifPayoutBlockedTitle => 'Kaffaltiin dhaabateera';

  @override
  String notifPayoutBlockedBody(String hint) {
    return 'Kaffaltiin keessan eegaa jira. $hint';
  }

  @override
  String get notifPayoutProcessingTitle => 'Kaffaltiin hojjetamaa jira';

  @override
  String get notifPayoutProcessingBody =>
      'Gareen keenya kaffaltii keessan harkaan ergaa jira. Guyyoota muraasa fudhachuu danda\'a.';

  @override
  String get notifDisputeOpenedTitle => 'Rakkoon gabaafameera';

  @override
  String get notifDisputeOpenedBody =>
      'Ajaja keessan irratti rakkoon gabaafameera. Hanga gareen keenya murteessutti maallaqni qabamee tura.';

  @override
  String get notifDisputeReceivedTitle => 'Gabaasni keessan nu gaheera';

  @override
  String get notifDisputeReceivedBody =>
      'Gabaasni keessan nu gaheera. Hanga gareen keenya murteessutti maallaqni qabamee tura.';

  @override
  String get notifDisputeResolvedTitle => 'Murteen kennameera';

  @override
  String get notifUnderReviewTitle => 'Kaffaltiin sakatta\'amaa jira';

  @override
  String get notifUnderReviewBody =>
      'Kaffaltiin ajaja keessanii gareen keenyaan sakatta\'amaa jira. Yeroo xumuramu isinitti himna.';

  @override
  String get notifDisputeResolvedFarmerWins =>
      'Gareen keenya murteesseera: maallaqni qonnaan bulaaf kaffalama.';

  @override
  String get notifDisputeResolvedBuyerWins =>
      'Gareen keenya murteesseera: maallaqni bitataaf deebi\'a.';

  @override
  String get notifDisputeResolvedBody =>
      'Gareen keenya rakkoo gabaafame irratti murteesseera. Bal\'ina isaa ilaaluuf ajaja banaa.';

  @override
  String get notifPayoutHintFayda =>
      'Maaloo appii keessatti Fayda ID keessan mirkaneessaa.';

  @override
  String get notifPayoutHintPhone =>
      'Maaloo appii keessatti lakkoofsa bilbilaa keessan mirkaneessaa.';

  @override
  String get notifPayoutHintProfile =>
      'Maaloo appii keessatti odeeffannoo keessan guutaa.';

  @override
  String get notifPayoutHintOther =>
      'Maal akka barbaachisu ilaaluuf appii banaa.';

  @override
  String get clockSetting => 'Sa\'aatii';

  @override
  String get clockAuto => 'Ofumaan';

  @override
  String get clockAutoHint => 'Afaan appii hordofa';

  @override
  String get clockEthiopian => 'Kan Itoophiyaa';

  @override
  String get clockInternational => 'Idil-addunyaa (sa\'aatii 24)';

  @override
  String clockNight(String time) {
    return '$time halkan';
  }

  @override
  String clockMorning(String time) {
    return '$time ganama';
  }

  @override
  String clockDay(String time) {
    return '$time waaree booda';
  }

  @override
  String clockEvening(String time) {
    return '$time galgala';
  }

  @override
  String get liveTripNotificationTitle => 'Bakki konkolaataa qoodamaa jira';

  @override
  String get liveTripNotificationText =>
      'Bitoonni fi qonnaan bultoonni imala kanaa bakka konkolaataan jiru ni argu. Qooduun erga geejjibni dhumaa xumuramee booda ni dhaabata.';

  @override
  String get liveTripNotificationChannel => 'Bakka imalaa';

  @override
  String get liveTripConsentTitle => 'Bakki konkolaataan jiru haa qoodamu?';

  @override
  String get liveTripConsentLede =>
      'Bitoonni fi qonnaan bultoonni konkolaataa arguu danda\'an yaaddoon isaanii ni hir\'ata, yeroo konkolaachiftanis xiqqoo isin bilbilu.';

  @override
  String get liveTripConsentWhoTitle => 'Eenyutu arga';

  @override
  String get liveTripConsentWhoText =>
      'Bitaa fi qonnaan bulaa ajaja imala kanaa tokkoon tokkoo, tokkoon isaanii ajaja ofii qofaaf. Konkolaachiftoonni biroo fi bitoonni imaltoota ilaalan gonkumaa hin argan.';

  @override
  String get liveTripConsentOftenTitle => 'Irra deddeebii';

  @override
  String get liveTripConsentOftenText =>
      'Sa\'aatii tokkotti al tokko gara, akkasumas iskaanii QR hundatti. Yeroo bakka buusaatti dhihaattan daqiiqaa 15 hundaa.';

  @override
  String get liveTripConsentStopsTitle => 'Yoom dhaabata';

  @override
  String get liveTripConsentStopsText =>
      'Yeroo geejjibni dhumaa imala kanaa xumuramu ofumaan dhaabata. Yeroo barbaaddanitti yeroof dhaabuu dandeessu.';

  @override
  String get liveTripConsentDataTitle => 'Deetaa';

  @override
  String get liveTripConsentDataText =>
      'Guyyaatti gara KB 170. Neetworkiin yoo hin jiraanne, gabaasni bakkaa bilbila irra eegee booda ergama.';

  @override
  String get liveTripConsentAndroidNote =>
      'Yeroo qooduun banaa ta\'etti Android beeksisa ni agarsiisa.';

  @override
  String get liveTripConsentWebNote =>
      'Weebii irratti, gabaasni bakkaa kan ergamu yeroo fuulli kun banaa ta\'e qofa.';

  @override
  String get liveTripConsentShare => 'Bakka imalaa qoodi';

  @override
  String get liveTripConsentDecline => 'Amma miti, iskaanii qofa';

  @override
  String get liveTripSharingStarted =>
      'Bakki konkolaataa imala kanaaf qoodamaa jira.';

  @override
  String get liveTripScansOnlyChosen =>
      'Imala kanaaf iskaanii qofa. Ammas fuula haala imalaa irraa qooduu dandeessu.';

  @override
  String get tripModeTitle => 'Haala imalaa';

  @override
  String get tripModeOpen => 'Imala bani';

  @override
  String tripModeOrders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ajajoota $count',
      one: 'ajaja 1',
    );
    return '$_temp0';
  }

  @override
  String get tripModeSharingLive => 'Bakki keessan qoodamaa jira';

  @override
  String tripModeLastCheckIn(String time) {
    return 'Gabaasa dhumaa $time';
  }

  @override
  String get tripModeNoCheckInYet => 'Hanga ammaatti gabaasni hin jiru';

  @override
  String tripModeNextBy(String time) {
    return 'kan itti aanu $time';
  }

  @override
  String get tripModePrivacy =>
      'Bitaan fi qonnaan bulaan tokkoon tokkoon isaanii kutaa ajaja ofii qofa argu.';

  @override
  String get tripModePause => 'Yeroof dhaabi';

  @override
  String get tripModeCheckInNow => 'Amma gabaasi';

  @override
  String get tripModePausedTitle => 'Qooduun yeroof dhaabateera';

  @override
  String tripModePausedUntil(String time) {
    return '$time ofumaan deebi\'a';
  }

  @override
  String get tripModeResume => 'Amma itti fufi';

  @override
  String get tripModeScansOnlyTitle => 'Iskaanii qofa';

  @override
  String get tripModeScansOnlyText =>
      'Bakki keessan hin qoodamu. Iskaaniin QR ammas fudhachuu fi geessuu ni galmeessa.';

  @override
  String get tripModeEndedTitle => 'Qooduun xumurameera';

  @override
  String get tripModeEndedText =>
      'Geejjibni imala kanaa hundi waan xumurameef qooduun dhaabateera.';

  @override
  String get tripModeNoTrip =>
      'Imalli karaa irra jiru hin jiru. Haalli imalaa iskaanii fudhachuu jalqabaatiin jalqaba.';

  @override
  String get tripModeNextPickup => 'Dhaabbii itti aanu: fudhachuu';

  @override
  String get tripModeNextDropoff => 'Dhaabbii itti aanu: buusuu';

  @override
  String get tripModeArrived => 'Ga\'eera';

  @override
  String get tripModeStops => 'Dhaabbiiwwan';

  @override
  String tripModeStopPickup(String name) {
    return 'Fudhachuu: $name';
  }

  @override
  String tripModeStopDropoff(String name) {
    return 'Buusuu: $name';
  }

  @override
  String tripModeScannedAt(String time) {
    return '$time iskaan godhame';
  }

  @override
  String tripModeDeliveredAt(String time) {
    return '$time ga\'e';
  }

  @override
  String get tripModeNextLabel => 'Itti aanu';

  @override
  String get tripModePayTitle => 'Kaffaltii keessan imala kanaaf';

  @override
  String get tripModePayNote => 'Buusii hundaa booda sa\'aatii 48tti kaffalama';

  @override
  String get tripModeCheckInSaved => 'Gabaasni olkaa\'ameera.';

  @override
  String get tripModeNoFix =>
      'Amma bakka argachuun hin danda\'amne. Tajaajilli bakkaa banaa ta\'uu mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get tripModeLocationOff =>
      'Tajaajilli bakkaa cufameera. Banaatii irra deebi\'aa yaalaa.';

  @override
  String get tripModeLocationNotAllowed =>
      'Hayyamni bakkaa hin kennamne. Irra deebi\'aa yaalaatii hayyamaa.';

  @override
  String get tripModeLocationBlocked =>
      'Appii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina appii keessatti hayyamaa, sana booda irra deebi\'aa yaalaa.';

  @override
  String get tripModeLocationBlockedWeb =>
      'Marsariitii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina marsariitii brawuzarii keessatti hayyamaa, sana booda irra deebi\'aa yaalaa.';

  @override
  String get tripModeNotSharing => 'Imalli kun bakka isaa hin qoodu.';

  @override
  String get tripBookingsLoadFailed =>
      'Qabannaa imala kanaa fe\'uun hin danda\'amne.';

  @override
  String get tripModeLoadFailed =>
      'Dhaabbiiwwan imala kanaa fe\'uun hin danda\'amne.';

  @override
  String get tripModeOfflineTitle => 'Asitti neetworkiin hin jiru';

  @override
  String tripModeOfflineWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Gabaasni $count bilbila kana irra eegaa jira. Yeroo neetworkiin deebi\'u ofumaan ergamu.',
      one:
          'Gabaasni 1 bilbila kana irra eegaa jira. Yeroo neetworkiin deebi\'u ofumaan ergama.',
      zero:
          'Gabaasni bilbila kana irra eegee yeroo neetworkiin deebi\'u ofumaan ergama.',
    );
    return '$_temp0';
  }

  @override
  String get tripModeCardTitle => 'Imala karaa irra jiru';

  @override
  String get pauseSheetTitle => 'Qooduu yeroof dhaabuu?';

  @override
  String get pauseSheetText =>
      'Boqonnaaf ykn halkaniif. Bitoonni fi qonnaan bultoonni akka qooduun dhaabate fi yoom akka deebi\'u ni argu.';

  @override
  String get pauseSheetFor => 'Yeroo hammamiif';

  @override
  String get pauseSheet15 => 'Daqiiqaa 15';

  @override
  String get pauseSheet30 => 'Daqiiqaa 30';

  @override
  String get pauseSheet60 => 'Sa\'aatii 1';

  @override
  String pauseSheetOvernight(String time) {
    return 'Halkan guutuu, hanga $time';
  }

  @override
  String pauseSheetBackAt(String time) {
    return '$time deebi\'a';
  }

  @override
  String get pauseSheetNote =>
      'Qooduun ofumaan deebi\'a. Iskaaniin QR ammas bakka isaa ni galmeessa.';

  @override
  String get pauseSheetConfirm => 'Qooduu yeroof dhaabi';

  @override
  String get pauseSheetKeep => 'Qooduu itti fufi';

  @override
  String get sharingDefaultSetting => 'Bakka imalaa';

  @override
  String get sharingDefaultHint =>
      'Iskaanii fudhachuu jalqabaa imalaa irratti kan ta\'u. Bitaan fi qonnaan bulaan ajaja tokkoon tokkoo hanga geejjiba isaaniitti konkolaataa ni argu.';

  @override
  String get sharingDefaultAsk => 'Imala hundatti na gaafadhu';

  @override
  String get sharingDefaultShare => 'Yeroo hunda qoodi';

  @override
  String get sharingDefaultScansOnly => 'Gonkumaa hin qoodin (iskaanii qofa)';

  @override
  String get liveTripTitle => 'Imala kallattii';

  @override
  String get liveTripOnTheRoadNow => 'Amma karaa irra';

  @override
  String get liveTripWaitingForPickup => 'Fe\'umsa eeggachaa';

  @override
  String get liveTripMapStartsAtPickup =>
      'Yeroo konkolaachisaan QR qonnaan bulaa iskaan godhu kaartaan ni mul\'ata.';

  @override
  String liveTripDurationMinutes(int minutes) {
    return 'daqiiqaa $minutes';
  }

  @override
  String liveTripDurationHours(int hours, int minutes) {
    return 'sa\'aatii $hours daqiiqaa $minutes';
  }

  @override
  String liveTripAgo(String duration) {
    return '$duration dura';
  }

  @override
  String get liveTripJustNow => 'Amma';

  @override
  String liveTripCheckedInAgo(String duration) {
    return '$duration dura gabaase';
  }

  @override
  String get liveTripCheckedInJustNow => 'Amma gabaase';

  @override
  String liveTripNoCheckInFor(String duration) {
    return 'Yeroo $duration gabaasni hin jiru';
  }

  @override
  String get liveTripPaused => 'Dhaabbateera';

  @override
  String liveTripUntil(String time) {
    return 'hanga $time';
  }

  @override
  String get liveTripScansOnly => 'Iskaanii qofa';

  @override
  String get liveTripScansOnlyChip => 'Bakki hin qoodamne';

  @override
  String get liveTripSharingEnded => 'Qooduun yeroo geejjibaatti dhaabbate';

  @override
  String get liveTripStatusOnTheRoad => 'Geejjibarra Jira';

  @override
  String get liveTripStatusArriving => 'Ga\'aa jira';

  @override
  String liveTripArrivingAt(String place) {
    return 'Yeroo $place ga\'u';
  }

  @override
  String get liveTripArrivalWindow => 'Yeroo ga\'u';

  @override
  String liveTripKmToGo(String km) {
    return 'Gara km $km hafe, gabaasa dhumaa irraa';
  }

  @override
  String get liveTripWholeRoute => 'Karaa guutuu agarsiisi';

  @override
  String get liveTripNearTruck => 'Naannoo konkolaataa';

  @override
  String get liveTripZoomIn => 'Guddisi';

  @override
  String get liveTripZoomOut => 'Xiqqeessi';

  @override
  String get liveTripViewPhoto => 'Suuraa ilaali';

  @override
  String get liveTripLegendLabel => 'Hiika kaartaa';

  @override
  String get liveTripLegendDriven => 'Kan deemame';

  @override
  String get liveTripLegendAhead => 'Karaa hafe';

  @override
  String get liveTripLegendTruck => 'Konkolaataan naannoo kana jira';

  @override
  String get liveTripCall => 'Bilbili';

  @override
  String liveTripNothingToDoWindow(String time) {
    return 'Wanti isin irraa eegamu hin jiru. Yoo rakkoo hin gabaasin, kaffaltiin yeroo mirkaneessaa xumuramu, $time, ni gadhiifama.';
  }

  @override
  String liveTripFarmerNothingToDo(String buyer) {
    return 'Amma wanti isin irraa eegamu hin jiru. $buyer geessuu mirkaneessuu qaba. Sana booda yeroon mirkaneessaa sa\'aatii 48 ni darba, maallaqichis isiniif kaffalama.';
  }

  @override
  String liveTripFarmerNothingToDoWindow(String time) {
    return 'Wanti isin irraa eegamu hin jiru. Yoo bitaan rakkoo hin gabaasin, yeroo mirkaneessaa xumuramu, $time, isiniif kaffalama.';
  }

  @override
  String liveTripNextScanAt(String place) {
    return 'Itti aansee: ${place}tti QR konkolaachisaa iskaan gootu.';
  }

  @override
  String get liveTripNextScan =>
      'Itti aansee: yeroo konkolaataan ga\'u QR konkolaachisaa iskaan gootu.';

  @override
  String liveTripQuintalsCount(String count) {
    return 'kuntaala $count';
  }

  @override
  String get delivOpenMap => 'Kaartaa bani';

  @override
  String get delivOpen => 'Bani';

  @override
  String delivNothingToDoReleased(String time) {
    return 'Wanti isin irraa eegamu hin jiru. Yoo rakkoo hin gabaasin, kaffaltiin $time booda ni gadhiifama.';
  }

  @override
  String delivNothingToDoPaid(String time) {
    return 'Wanti isin irraa eegamu hin jiru. Yoo bitaan rakkoo hin gabaasin, $time booda isiniif kaffalama.';
  }

  @override
  String get delivEmptyTitle => 'Hanga ammaatti wanti karaa irra jiru hin jiru';

  @override
  String get delivEmptyBodyBuyer =>
      'Yeroo konkolaachisaan ajaja keessan keessaa tokko fe\'u, konkolaataa sana asitti hordofuu dandeessu.';

  @override
  String get delivEmptyBodyFarmer =>
      'Yeroo konkolaachisaan midhaan keessan keessaa tokko fe\'u, konkolaataa sana asitti hordofuu dandeessu.';

  @override
  String get delivEmptyBodyTrucker =>
      'Yeroo fe\'umsa fuutan, geessiin isaa asitti mul\'ata.';

  @override
  String get delivEmptyFindCrops => 'Midhaan barbaadi';

  @override
  String get delivEmptySeeOrders => 'Ajaja koo ilaali';

  @override
  String get delivEmptySeeTrips => 'Imala koo ilaali';

  @override
  String get liveTripWiderWindow =>
      'Yeroon bal\'ateera: yeroo muraasaaf gabaasni hin dhufne';

  @override
  String get liveTripNoEta => 'Tilmaamni yeroo ga\'umsaa ammallee hin jiru';

  @override
  String get liveTripStepAgreed => 'Waliigalan';

  @override
  String get liveTripStepPickedUp => 'Fe\'ame';

  @override
  String liveTripEscrowNote(String amount) {
    return '$amount keessan hanga QR konkolaachisaa iskaan gootanitti Eeskiroo keessa tursiifama.';
  }

  @override
  String get liveTripEscrowNoteNoAmount =>
      'Maallaqni keessan hanga QR konkolaachisaa iskaan gootanitti Eeskiroo keessa tursiifama.';

  @override
  String liveTripLateNote(String trucker) {
    return 'Daandii kana irratti neetworkiin hin jiru ta\'a. Gabaasni bilbila $trucker irratti kuufame yeroo walqunnamu ni mul\'ata.';
  }

  @override
  String liveTripPausedNote(String trucker, String time) {
    return '$trucker boqonnaaf qooduu dhaabaniiru. $time irratti ofumaan deebi\'ee ni jalqaba.';
  }

  @override
  String liveTripScansOnlyNote(String trucker) {
    return '$trucker bakka konkolaataa qooduu dhiisuu filataniiru. Iskaaniin QR ammallee fe\'umsaa fi geejjiba ni galmeessa.';
  }

  @override
  String liveTripOfflineNote(String time) {
    return 'Toora ala jirtu. Kun kaartaa $time ti, yeroo walqunnamtan ni haaromfama.';
  }

  @override
  String get liveTripOfflineNoMap =>
      'Toora ala jirtu. Kaartaan yeroo walqunnamtan ni mul\'ata.';

  @override
  String get liveTripUnavailable => 'Kaartaan amma haaromfamuu hin dandeenye.';

  @override
  String get liveTripNotFound => 'Imalli kun hin argamne.';

  @override
  String get liveTripTripLogLink => 'Galmee imalaa fi ajaja';

  @override
  String liveTripCheckIns(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'gabaasa $count',
    );
    return '$_temp0';
  }

  @override
  String get liveTripTripLogTitle => 'Galmee imalaa';

  @override
  String liveTripKm(String km) {
    return 'km $km';
  }

  @override
  String get liveTripStatDone => 'deemame';

  @override
  String get liveTripStatToGo => 'hafe';

  @override
  String get liveTripStatOnTheRoad => 'imala irra';

  @override
  String get liveTripStatDriven => 'oofame';

  @override
  String get liveTripStatCheckIns => 'gabaasa';

  @override
  String get liveTripCheckInCadence => 'Gabaasni gara sa\'aatii hundaa';

  @override
  String get liveTripLogPickup => 'Fe\'ame, QR qonnaan bulaa iskaan godhame';

  @override
  String get liveTripLogHourly => 'Gabaasa sa\'aatii';

  @override
  String get liveTripLogNearStop => 'Gabaasa bakka dhaabbii bira';

  @override
  String get liveTripLogManual => 'Konkolaachisaan gabaase';

  @override
  String get liveTripLogArrived => 'Konkolaachisaan bakka dhaabbii ga\'e';

  @override
  String get liveTripLogStart => 'Qooduun jalqabe';

  @override
  String get liveTripLogOtherStop => 'Dhaabbii biraa konkolaataa kanaa';

  @override
  String get liveTripLogCheckIn => 'Gabaasa';

  @override
  String get liveTripLogPaused => 'Qooduun dhaabbateera';

  @override
  String get liveTripLogLatest => 'isa dhumaa';

  @override
  String get liveTripCheckInsTitle => 'Gabaasota';

  @override
  String get liveTripAboutEveryHour => 'gara sa\'aatii hundaa';

  @override
  String get liveTripLogNext => 'itti aanu';

  @override
  String get liveTripLogThen => 'ergasii';

  @override
  String liveTripLogSentLateUntil(String time) {
    return 'Booda ergame, hanga $time neetworkiin hin turre';
  }

  @override
  String get liveTripExpectedToday => 'har\'a eegama';

  @override
  String get liveTripLogSentLate => 'Booda ergame, neetworkiin hin turre';

  @override
  String get liveTripLogPassed => 'darbe';

  @override
  String get liveTripLogAhead => 'Fuuldura';

  @override
  String get liveTripLogYourDropoff =>
      'Bakka itti fudhattan: asitti QR konkolaachisaa iskaan gootu';

  @override
  String get liveTripPickupProof => 'Ragaa fe\'umsaa';

  @override
  String get liveTripDropoffProof => 'Ragaa geejjibaa';

  @override
  String liveTripQrScannedAt(String time) {
    return 'QR kan iskaan godhame $time';
  }

  @override
  String get liveTripGpsRecorded => 'GPS galmaa\'eera';

  @override
  String get liveTripInEscrow => 'Eeskiroo keessa';

  @override
  String liveTripPayoutNote(String farmer, String farmerAmount, String trucker,
      String truckerAmount) {
    return 'Erga geejjiba mirkaneessitanii sa\'aatii 48 booda ni kaffalama: $farmer $farmerAmount, $trucker $truckerAmount.';
  }

  @override
  String liveTripPayoutNoteFarmerOnly(String farmer, String amount) {
    return 'Erga geejjiba mirkaneessitanii sa\'aatii 48 booda $farmer $amount ni kaffalamu.';
  }

  @override
  String get liveTripHelpTitle => 'Karaa irratti rakkoon jiraa?';

  @override
  String liveTripHelpBody(String trucker, String farmer) {
    return 'Ajajni fe\'ame kana booda haqamuu hin danda\'u. Amma $trucker ykn $farmer haasofsiisaa. Erga geejjibamee booda rakkoo gabaasuuf sa\'aatii 48 qabdu, maallaqnis hanga dhimmichi furamutti eeggata.';
  }

  @override
  String liveTripMessageParty(String name) {
    return '${name}f ergaa ergi';
  }

  @override
  String liveTripPrivacyNote(String farmer) {
    return 'Konkolaataan kun eessa akka jiru kan argitan isinii fi $farmer qofa, fe\'umsa irraa hanga geejjiba keessaniitti. Dhaabbiiwwan biroo gonkumaa hin moggaafaman.';
  }

  @override
  String get liveTripGreyRingsNote =>
      'Geengoon daalachaa dhaabbiiwwan biroo konkolaataa kanaati. Gonkumaa hin moggaafaman.';

  @override
  String get liveTripArrivingTitle => 'Konkolaataan ga\'aa jira';

  @override
  String liveTripArrivingMinutes(String trucker, int minutes) {
    return '$trucker gara daqiiqaa $minutes fagaatu';
  }

  @override
  String liveTripArrivingNear(String trucker) {
    return '$trucker km 5 gadi fagaatu';
  }

  @override
  String liveTripKmFromDropoff(String km) {
    return 'bakka geejjibaa irraa km $km';
  }

  @override
  String get liveTripBeforeYouScan => 'Osoo iskaan hin godhiin dura';

  @override
  String get liveTripCheckCount =>
      'Kuusaawwan lakkaa\'aa, ulfaatina waliigalaa mirkaneeffadhaa';

  @override
  String get liveTripCheckQuality =>
      'Midhaan gogaa fi qulqulluu ta\'uu mirkaneeffadhaa';

  @override
  String get liveTripCheckWeigh => 'Yoo dandeessan kuusaa muraasa madaalaa';

  @override
  String liveTripScanConfirmsNote(String farmer, String trucker) {
    return 'Iskaan gochuun geejjiba mirkaneessa. Yoo rakkoo hin gabaasne, $farmer fi $trucker yeroo mirkaneessaa sa\'aatii 48 booda ni kaffalamu.';
  }

  @override
  String get liveTripScanDriversQr => 'QR konkolaachisaa iskaan godhaa';

  @override
  String liveTripDeliveredAt(String time) {
    return '$time geejjibame';
  }

  @override
  String get liveTripEnded => 'Imalli kun xumurameera';

  @override
  String liveTripReportProblemUntil(String time) {
    return 'Hanga $time rakkoo gabaasaa';
  }

  @override
  String get liveTripHowDidItGo => 'Akkam ture?';

  @override
  String liveTripFarmerTitle(String crop) {
    return '${crop}n keessan karaa irra jira';
  }

  @override
  String get liveTripFarmerTitleNoCrop => 'Ajajni keessan karaa irra jira';

  @override
  String liveTripFarmerTo(String quantity, String buyer) {
    return '$quantity gara $buyer';
  }

  @override
  String liveTripArrives(String time) {
    return 'Yeroo ga\'u $time';
  }

  @override
  String get liveTripYourPayment => 'Kaffaltii keessan';

  @override
  String get liveTripPayStepPaid => 'Bitaan kaffaleera, Eeskiroo keessa qabame';

  @override
  String get liveTripPayStepHandedOver => 'Dabarsitaniittu, QR iskaan godhame';

  @override
  String get liveTripPayStepBuyerConfirms => 'Bitaan geejjiba mirkaneessa';

  @override
  String get liveTripPayStepPaidOut =>
      'Yeroo mirkaneessaa sa\'aatii 48, sana booda ni kaffalama';

  @override
  String get liveTripOrderDetailsLink => 'Ibsa ajajaa, gatii fi sarara yeroo';

  @override
  String get liveTripAfterPickupHint =>
      'Erga fe\'amee booda konkolaataa kaartaa irratti Geejjibaalee keessatti ni argitu.';

  @override
  String orderTripOn(String day) {
    return 'Imala $day';
  }

  @override
  String liveTripFrom(String name) {
    return '$name irraa';
  }

  @override
  String liveTripMapSemantics(String place) {
    return 'Kaartaa imalaa. Konkolaataan dhuma irratti $place bira ture.';
  }

  @override
  String get liveTripMapSemanticsNoPlace => 'Kaartaa imalaa';

  @override
  String get liveTripYou => 'Isin';

  @override
  String get liveTripDropoff => 'Bakka geejjibaa';

  @override
  String get liveTripPickup => 'Bakka fe\'umsaa';

  @override
  String liveTripOnTheRoadSince(String time) {
    return '$time irraa kaasee karaa irra';
  }

  @override
  String get loginEscrowFooter =>
      'Kaffaltiin Eeskiroo keessatti nageenyaan qabama';

  @override
  String get loginNoAccountRegister => 'Akkaawuntii hin qabduu? Galmaa\'i';

  @override
  String get otpFaydaNumberNote =>
      'Kana kan gaafannu yoo lakkoofsi galmee Fayda keessanii irraa adda ta\'e qofa.';

  @override
  String get faydaDigitalIdLabel => 'Eenyummeessaa Dijitaalaa';

  @override
  String get faydaVerifiedWith => 'Fayda\'n mirkanaa\'e';

  @override
  String get faydaLegalNameNote =>
      'Maqaan seeraa keessan Fayda irraa dhufa. Namni kamiyyuu maqaa keessaniin galmaa\'uu hin danda\'u.';

  @override
  String registrationStepOf(int current, int total) {
    return 'Tarkaanfii $current kan $total';
  }

  @override
  String get registrationRoleNextNote =>
      'Itti aansuun Fayda\'n mirkaneessitu, achiis odeeffannoo keessan galchitu. Qonnaan bultoonni tarkaanfii odeeffannoo gahee ni darbu.';

  @override
  String get joinFaydaNeedsInternet =>
      'Tarkaanfii kanaaf interneetiin barbaachisa.';

  @override
  String get joinWeredaHelper =>
      'Bakkeewwanii fi magaalota barbaadi, interneetii malee hojjeta';

  @override
  String get fromFayda => 'Fayda irraa';

  @override
  String get placeLicenseHere => 'Hayyama konkolaachisaa asitti kaa\'aa';

  @override
  String get retakeLicensePhoto => 'Suuraa hayyamaa irra deebi\'ii kaasi';

  @override
  String get removeLicensePhoto => 'Suuraa hayyamaa haqi';

  @override
  String get totalListingValue => 'Gatii Waliigalaa Tarree';

  @override
  String get checkoutHeldInEscrowNote =>
      'Hanga geessuu mirkaneessitanitti Eeskiroo keessatti qabama';

  @override
  String get placeOrderEscrowNote =>
      'Maallaqni keessan nageenyaan qabama. Duraan qonnaan bulaan, itti aansee konkolaachisaan ni gaafatama.';

  @override
  String get deliveriesSearchHint =>
      'Midhaan, qonnaan bulaa ykn konkolaachisaa';

  @override
  String get delivSegmentActive => 'Ka\'aa Jiru';

  @override
  String delivPickupOn(String date) {
    return 'fe\'umsa $date';
  }

  @override
  String delivDeliveredOn(String date) {
    return '$date geejjibame';
  }

  @override
  String delivSummaryOnTheRoad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count karaa irra',
      one: '1 karaa irra',
    );
    return '$_temp0';
  }

  @override
  String delivSummaryWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fe\'umsa eeggachaa',
      one: '1 fe\'umsa eeggachaa',
    );
    return '$_temp0';
  }

  @override
  String delivSummaryCheckWindow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count yeroo mirkaneessaa keessa',
      one: '1 yeroo mirkaneessaa keessa',
    );
    return '$_temp0';
  }

  @override
  String get delivArrivingCaption => 'ga\'aa jira';

  @override
  String delivWaitingForPickupOn(String date) {
    return 'Fe\'umsa eeggachaa $date';
  }

  @override
  String get delivMapStartsAtPickup => 'kaartaan fe\'umsa irraa jalqaba';

  @override
  String delivReportProblemUntil(String time) {
    return 'hanga $time rakkoo gabaasaa';
  }

  @override
  String get savedOnPhoneFirstNote =>
      'Duraan bilbila keessan irratti olkaa\'ama, yeroo neetworkiin jiru ni ergama.';

  @override
  String get myCropsPrivacyNote =>
      'Tarree keessan asitti kan argitu isin qofa. Bitoonni Midhaan Barbaadi keessatti argu.';

  @override
  String get homeToday => 'Har\'a';

  @override
  String homeDueToday(String time) {
    return 'Hanga har\'a $time';
  }

  @override
  String homeActionMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dabalataa',
      one: '1 dabalataa',
    );
    return '$_temp0';
  }

  @override
  String homeNextDropoffAbout(String place, String time) {
    return 'Itti aanee: buusuu $place keessatti, gara $time';
  }

  @override
  String homeNextDropoffIn(String place) {
    return 'Itti aanee: buusuu $place keessatti';
  }

  @override
  String homeNextPickupIn(String place) {
    return 'Itti aanee: fe\'umsa $place keessatti';
  }

  @override
  String homeNextPickup(String name) {
    return 'Itti aanee: fe\'umsa $name biratti';
  }

  @override
  String homeNextDropoff(String name) {
    return 'Itti aanee: buusuu $name biratti';
  }

  @override
  String get homeTripNoneHint =>
      'Imala maxxansaa, bitoonni bakka irratti qabachuu danda\'u.';

  @override
  String get homeTripMatchedLine =>
      'Bakka fe\'umsaatti QR qonnaan bulaa hundaa iskaanii godhaa';

  @override
  String homeTileActiveReserved(int active, int reserved) {
    return '$active hojiirra, $reserved qabame';
  }

  @override
  String get homeTileWaitingForYou => 'isin eegaa jira';

  @override
  String get ordersFilterWaitingForYou => 'Isin kan eegan';

  @override
  String get homeTileHeldInEscrow => 'eeskiroo keessa qabamee jira';

  @override
  String get homeTileInTransit => 'geejjibamaa jira';

  @override
  String get homeTileInProgress => 'adeemsa irra';

  @override
  String get homeTileAvailableNow => 'amma ni argama';

  @override
  String get homeTileBrowseAllTrips => 'konkolaattota ka\'an hunda';

  @override
  String homeRecentLine(String event) {
    return 'Dhiyoo: $event';
  }

  @override
  String tripPricePerQuintalValue(String price) {
    return 'Kuntaala tokkoof Birrii $price';
  }

  @override
  String createTripRouteDistance(int km) {
    return 'Sarara qajeelaan gara km $km, bilbila keessan irratti kan kaafame';
  }

  @override
  String createTripRoutePreviewLabel(String from, String to) {
    return 'Agarsiisa karaa $from irraa gara $to';
  }

  @override
  String get createTripSwapRoute => 'Ka\'umsaa fi bakka gahumsaa wal jijjiiri';

  @override
  String get createTripDriverHint =>
      'Maqaa fi bilbila keessan piroofaayilii irraa guutuu hin dandeenye. Maaloo galchaa.';

  @override
  String get tripSpaceTitle => 'Bakka imala kanarra jiru';

  @override
  String get invalidCapacityKg =>
      'Dandeettiin kg 10 hanga 100,000 gidduu ta\'uu qaba';

  @override
  String get capacityKg => 'Dandeettii (kg)';

  @override
  String get pricePer100Kg => 'Gatii kg 100 (Birrii)';

  @override
  String get perQuintalInParens => '(kuntaala tokkoof)';

  @override
  String get quintalInParens => '(kuntaala)';

  @override
  String tripPricePer100KgValue(String price) {
    return 'kg 100f Birrii $price';
  }

  @override
  String get etbPer100KgShort => 'Birrii/kg 100';

  @override
  String tripKgOfKg(String amount, String capacity) {
    return 'kg $capacity keessaa $amount';
  }

  @override
  String tripKgLeft(String left) {
    return 'kg $left hafe';
  }

  @override
  String tripKgBooked(String booked, String capacity) {
    return 'kg $capacity keessaa $booked qabameera';
  }

  @override
  String tripKgFree(String kg) {
    return 'kg $kg duwwaa';
  }

  @override
  String get tripYourTurnNote =>
      'Deebii kennuuf dabareen kan keeti. Erga fudhattee booda quunnamtiin ni banama.';

  @override
  String get tripOpenLink => 'Bani';

  @override
  String get tripModeCheckInSends => 'Bakka amma jirtu erga.';

  @override
  String tripModeNextDueBy(String time) {
    return 'Gabaasni itti aanu hanga $time tti ergamuu qaba.';
  }

  @override
  String tripModeAboutTime(String time) {
    return 'naannoo $time';
  }

  @override
  String tripModeAboutKm(String km) {
    return 'gara km $km';
  }

  @override
  String get qrFailedTitle => 'Iskaaniin hin hojjenne';

  @override
  String get qrFailedNothingLost => 'Wanti bade hin jiru.';

  @override
  String get qrFailedBackToTrip => 'Gara imalaatti deebi\'i';

  @override
  String get qrFailedOfflineNote =>
      'Iskaan gochuun neetworkii malees ni hojjata.';

  @override
  String get qrFailedPickupScan => 'Iskaanii fudhachuu';

  @override
  String get qrFailedDeliveryScan => 'Iskaanii geejjibaa';

  @override
  String get tripBookedTermsNote =>
      'Imalli qabaman guyyaa, gatii fi karaa isaanii hin jijjiiran.';

  @override
  String get tripScanAtPickupNote =>
      'Guyyaa imalaa, bakka fe\'umsaatti QR qonnaan bulaa hundaa iskaanii godhaa. Imalli kallattii iskaanii jalqabaatiin jalqaba.';

  @override
  String get tripCancelBookedNote =>
      'Haquun ajajawwan qabaman gara bitoota isaaniitti deebisa; isaanis maallaqa guutuu deebifachuuf haquu danda\'u.';

  @override
  String get tripFindCrops => 'Midhaan karaa kana irratti barbaadi';

  @override
  String tripFindCropsNote(String from) {
    return 'Midhaan $from keessatti galmaa\'e. Tokko konkolaataa fe\'aa kanaan ajajaa.';
  }

  @override
  String tripCropsTitle(String from) {
    return 'Midhaan $from keessa jiru';
  }

  @override
  String tripCropsEmpty(String from) {
    return 'Amma $from keessatti midhaan galmaa\'e hin jiru';
  }

  @override
  String get tripCropsEmptyHint =>
      'Qonnaan bultoonni midhaan haaraa yeroo galmeessan asitti mul\'ata.';

  @override
  String tripCropsFootnote(String from) {
    return 'Midhaan $from keessatti galmaa\'e, bakka konkolaataan fe\'aa kun itti ka\'u. Konkolaataa kana qabachuuf tokko geejjibaan ajajaa.';
  }

  @override
  String get tripLeftChooseAnother =>
      'Konkolaataan fe\'aa kun duraan ka\'eera. Konkolaataa fe\'aa biraa filadhaa.';

  @override
  String get tripStatusDatePassed => 'Guyyaan darbeera';

  @override
  String get orderYouReceive => 'Kan isinii gahu';

  @override
  String get orderYourTransportPay => 'Kaffaltii geejjibaa keessan';

  @override
  String get deliveriesNoSearchMatch =>
      'Geessituun maqaa sanaan walsimu hin jiru.';

  @override
  String get farmerRejectRefundNote => 'Bitaan maallaqa guutuu deebifata.';

  @override
  String get farmerAnswerNote =>
      'Quunnamtiin bitaa wajjin yeroo fudhattan bana. Diduun sababa gaafata, bitaanis maallaqa deebifata.';

  @override
  String get checkoutConfirmItsYouNote =>
      'Kaffaltiin Birrii 10,000 ol Fayda barbaada. Kanneen xixiqqoon jecha icciitii keessan gaafatu.';

  @override
  String get checkoutConfirmedWithFayda => 'Faydaan mirkanaa\'eera';

  @override
  String get checkoutConfirmedWithPassword =>
      'Jecha icciitii keessaniin mirkanaa\'eera';

  @override
  String myCropsOrderedOf(String ordered, String total) {
    return 'Kuntaala $total keessaa $ordered ajajameera';
  }

  @override
  String myCropsNoOrdersYet(String quantity) {
    return 'Kuntaala $quantity, hanga ammaatti ajajni hin jiru';
  }

  @override
  String get homeWelcomeBack => 'Baga nagaan dhuftan,';

  @override
  String get homeOpen => 'Bani';

  @override
  String get homeTileHeldUntilConfirmed =>
      'hanga bitaan ga\'uu isaa mirkaneessutti isiniif qabamee jira';

  @override
  String homeTripLoadedKg(String loaded, String capacity) {
    return 'kg $capacity keessaa $loaded fe\'ameera';
  }

  @override
  String quintalsOfInParens(String part, String total) {
    return '(kuntaala $total keessaa $part)';
  }

  @override
  String homePaymentsInEscrow(String amount) {
    return 'Birrii $amount eeskiroo keessa';
  }

  @override
  String myCropsOrderedOfKg(String ordered, String total) {
    return 'kg $total keessaa $ordered ajajameera';
  }

  @override
  String get myCropsNoOrdersShort => 'hanga ammaatti ajajni hin jiru';

  @override
  String get myCropsEmptyTitle => 'Midhaan tarreeffame hin jiru';

  @override
  String get myCropsEmptyBody =>
      'Bitoonni akka argataniifi ajaja akka isiniif erganiif midhaan keessan isa jalqabaa tarreessaa.';

  @override
  String get myCropsEmptyAction => 'Midhaan tarreessi';

  @override
  String get quantityInKg => 'Hamma (kg)';

  @override
  String get kgUnit => 'kg';

  @override
  String quintalsShortInParens(String count) {
    return '(kunt. $count)';
  }

  @override
  String get quantityKgTooSmall => 'Yoo xiqqaate kg 1 galchi.';

  @override
  String get quantityKgTooLarge => 'kg 1,000,000 ol hin galchin.';

  @override
  String get createTripBookingCutoffNote =>
      'Bitoonni hanga sa\'aatii 24 osoo hin ka\'iin dura qabachuu danda\'u.';

  @override
  String myCropsListedOn(String date) {
    return '$date tarreeffame';
  }

  @override
  String get cropsListedToday => 'har\'a galmaa\'e';

  @override
  String get cropsDrafts => 'Qophiiwwan';

  @override
  String get detailYourPay => 'kaffaltii keessan';

  @override
  String get detailBookingWaitingFarmer => 'Qonnaan bulaa eegaa jira';

  @override
  String get detailBookingAskedNext => 'itti aansee isin gaafatamtu';

  @override
  String get detailBookingAcceptedContactOpen => 'quunnamtiin banaa dha';

  @override
  String detailBookedOf(String booked, String capacity) {
    return 'kuntaala $capacity keessaa $booked';
  }

  @override
  String detailLeft(String left) {
    return '$left hafe';
  }

  @override
  String get detailCropHere => 'midhaan asitti';

  @override
  String detailFarmerAcceptedAnswerBy(String time) {
    return 'Qonnaan bulaan fudhateera. Maaloo hanga $time deebisaa.';
  }

  @override
  String get detailBooked => 'Qabame';

  @override
  String detailQuintalsLeft(String quintals) {
    return 'kuntaala $quintals hafe';
  }

  @override
  String detailKmToYou(int km) {
    return 'Gara km $km hanga isinitti';
  }

  @override
  String detailForQuantity(String quantity) {
    return '$quantity tiif';
  }

  @override
  String get detailEtbPerQuintalShort => 'Birrii/kuntaala';

  @override
  String detailFitsTrip(String quintals) {
    return 'imala kana keessa gala (kuntaala $quintals hafe)';
  }

  @override
  String detailExceedsTrip(String quintals) {
    return 'iddoo imalli kun qabuu ol (kuntaala $quintals hafe)';
  }

  @override
  String get detailChange => 'Jijjiiri';

  @override
  String get detailLess => 'Hir\'isi';

  @override
  String get detailMore => 'Dabali';

  @override
  String get detailGpsPickFromList =>
      'GPS hin jiru? Bakka isaa aanaa keessan tarree irraa filadhaa.';

  @override
  String get detailNoPhoneNumbersNote =>
      'Lakkoofsa bilbilaa hin jiru: kaffaltiin erga qabamee booda quunnamtiin banama.';

  @override
  String get detailYourFarm => 'Qonna keessan';

  @override
  String get detailNewOrderTitle => 'Ajaja haaraa';

  @override
  String detailFromYourListing(String what) {
    return '$what tarree keessan irraa';
  }

  @override
  String get detailPaidIntoEscrow => 'Qabannoo keessatti kaffalame';

  @override
  String get detailPickupLabel => 'Fe\'umsa';

  @override
  String detailTruckOf(String name) {
    return 'konkolaataa $name';
  }

  @override
  String get detailBuyerCollects => 'Bitaan ofii fudhata';

  @override
  String get detailHeldInEscrow => 'Qabannoo keessa jira';

  @override
  String detailPartyPaid(String party) {
    return '$party kaffale';
  }

  @override
  String detailPartyRole(String name, String role) {
    return '$name, $role';
  }

  @override
  String get detailYou => 'Isin';

  @override
  String detailTimelineThen(String steps) {
    return 'Ergasii $steps. Hiika isaa dubbisuuf tarkaanfii tuqi.';
  }

  @override
  String get detailTimelineTapStep => 'Hiika isaa dubbisuuf tarkaanfii tuqi.';

  @override
  String detailListAnd(String head, String last) {
    return '$head fi $last';
  }

  @override
  String get detailContactOpensWhenTruckerAccepts =>
      'Konkolaachisaan yeroo fudhatu quunnamtiin banama';

  @override
  String detailMessageParty(String name) {
    return '${name}f ergaa ergi';
  }

  @override
  String detailCallParty(String name) {
    return '${name}f bilbili';
  }

  @override
  String liveTripLogStopAhead(int minutes) {
    return 'Gara daqiiqaa $minutes, achiis gara keessanitti';
  }

  @override
  String marketQuintalsRoom(String quintals) {
    return 'bakka kuntaala $quintals';
  }

  @override
  String detailQuintalsRoom(String quintals) {
    return 'bakka kuntaala $quintals';
  }

  @override
  String marketTransportOn(String day) {
    return 'Geejjiba $day';
  }

  @override
  String marketTripsThisWeek(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Torban kana imala $count',
      one: 'Torban kana imala 1',
    );
    return '$_temp0';
  }

  @override
  String get marketNoTripYet => 'Hanga ammaatti imalli hin jiru';

  @override
  String marketFootnote(String place) {
    return 'Tarree qonnaan bultoota hundaa, walsimannaa ${place}f hunda caaluun tartiibeffame.';
  }

  @override
  String get marketFootnoteNoPlace =>
      'Tarree qonnaan bultoota hundaa, walsimannaa geejjibaa hunda caaluun tartiibeffame.';

  @override
  String liteMarketFootnote(String place) {
    return 'Tarree qonnaan bultoota hundaa, kan ${place}tti dhihaatu dursa.';
  }

  @override
  String get liteMarketFootnoteNoPlace =>
      'Tarree qonnaan bultoota hundaa, kan haaraa dursa.';

  @override
  String marketQuintalsLeft(String quantity) {
    return 'kuntaala $quantity hafe';
  }

  @override
  String get actionOpen => 'Bani';

  @override
  String commitmentAnswerDue(String time) {
    return 'Deebiin hanga $time';
  }

  @override
  String get commitmentTheFarmer => 'qonnaan bulaa';

  @override
  String get commitmentTheTrucker => 'konkolaachisaa';

  @override
  String commitmentWhoFarmer(String name) {
    return '$name, qonnaan bulaa,';
  }

  @override
  String commitmentWhoTrucker(String name) {
    return '$name, konkolaachisaa,';
  }

  @override
  String commitmentBuyerWaitingOnBy(String who, String time) {
    return 'Amma $who hanga $time akka deebisu eegamaa jira. Ati homaa gochuu hin qabdu.';
  }

  @override
  String commitmentBuyerWaitingOn(String who) {
    return 'Amma $who akka deebisu eegamaa jira. Ati homaa gochuu hin qabdu.';
  }

  @override
  String get commitmentThenTruckerAsked =>
      'Yeroo qonnaan bulaan fudhatu, itti aansee konkolaachisaan gaafatama.';

  @override
  String get commitmentContactOpensOnTruckerAccept =>
      'Yeroo konkolaachisaan fudhatu, quunnamtiin asitti banama.';

  @override
  String commitmentYourTurnBy(String time) {
    return 'Dabareen kan kee ti: hanga $time fudhadhu yookaan didi.';
  }

  @override
  String get commitmentYourTurn =>
      'Dabareen kan kee ti: fudhadhu yookaan didi.';

  @override
  String get commitmentFarmerAcceptThenTrucker =>
      'Yeroo fudhattu, itti aansee konkolaachisaan gaafatama, kaffaltiin bitaas eeskiroo keessa tura.';

  @override
  String get commitmentFarmerAcceptEscrowStays =>
      'Yeroo fudhattu, kaffaltiin bitaa eeskiroo keessa tura.';

  @override
  String get rejectConfirmTitle => 'Ajaja kana ni diddaa?';

  @override
  String get rejectConfirmBody =>
      'Bitaan ajaja kana guutuu akka hin dandeenye itti himama, kaffaltiin isaas eeskiroo irraa deebi\'aaf.';

  @override
  String rejectConfirmReason(String reason) {
    return 'Sababa: $reason';
  }

  @override
  String get rejectConfirmYes => 'Eeyyee, ajaja didi';

  @override
  String get rejectConfirmKeep => 'Ajaja tursi';

  @override
  String get contactMessageLabel => 'Ergaa';

  @override
  String placeOrderFitsTripKg(String quantity) {
    return 'imala kana keessa gala, $quantity hafe';
  }

  @override
  String placeOrderExceedsTripKg(String quantity) {
    return 'iddoo imalli kun qabuu ol, $quantity hafe';
  }

  @override
  String pricePerQuintalInParens(String price) {
    return '($price/kuntaala)';
  }

  @override
  String transportPricePerKgAndQuintal(String perKg, String perQuintal) {
    return 'kg tokkoof Birrii $perKg (kuntaala tokkoof $perQuintal)';
  }

  @override
  String get quantityNeededKg => 'Baay\'ina barbaadamu (kg)';

  @override
  String marketKgLeft(String quantity) {
    return '$quantity hafe';
  }

  @override
  String marketKgRoom(String quantity) {
    return 'bakka $quantity';
  }

  @override
  String get marketSearchToggle => 'Barbaacha fi gingilchaa gatii';

  @override
  String liveTripEscrowAmount(String amount) {
    return '$amount Eeskiroo keessa';
  }

  @override
  String get liveTripReleasePending => 'Kaffaltiin ammallee hin gadhiifamne';

  @override
  String get liveTripYouConfirmedDelivery => 'Geejjiba mirkaneessitaniittu';

  @override
  String get liveTripCheckWindowEnds => 'Yeroon mirkaneessaa xumurama';

  @override
  String liveTripPartyGets(String name, String amount) {
    return '$name $amount argata';
  }

  @override
  String get cropPhotosTitle => 'Suuraa midhaan keessanii';

  @override
  String get cropPhotosHint =>
      'Suuraa ifa ta\'an 2 hanga 4 ifa guyyaatiin dabalaa: tuullaa guutuu fi suuraa midhaanii dhihoo.';

  @override
  String cropPhotosCount(int count, int max) {
    return '$max keessaa $count';
  }

  @override
  String get cropPhotosTake => 'Suuraa kaasi';

  @override
  String get cropPhotosGallery => 'Gaalarii irraa';

  @override
  String get cropPhotosRemove => 'Suuraa haqi';

  @override
  String cropPhotosRequired(int min) {
    return 'Yoo xiqqaate suuraa midhaan keessanii $min dabalaa.';
  }

  @override
  String cropPhotosLimitReached(int max) {
    return 'Hanga suuraa $max dabaluu dandeessu.';
  }

  @override
  String get cropPhotosUnsupported =>
      'Faayilli kun suuraa itti fayyadamuu dandeenyu miti. Suuraa JPEG, PNG ykn WebP filadhaa.';

  @override
  String get cropPhotosTooLarge =>
      'Suuraan sun baay\'ee guddaa dha. Kan xiqqaa filadhaa.';

  @override
  String get cropPhotosPickFailed =>
      'Kaameraa ykn gaalarii banuun hin danda\'amne. Hayyama appichaa mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get cropPhotosUploadFailed =>
      'Suuraaleen hin olkaa\'amne. Walqunnamtii keessan mirkaneessaatii irra deebi\'aa olkaa\'aa.';

  @override
  String get cropPhotoCover => 'Fuula duraa';

  @override
  String cropPhotoPosition(int index, int count) {
    return 'Suuraa $count keessaa ${index}ffaa';
  }

  @override
  String cropPhotosCountLabel(int count) {
    return 'Suuraa $count';
  }

  @override
  String get cropPhotoUnavailable => 'Suuraan ammaaf hin argamu';

  @override
  String get cropPhotoPrevious => 'Suuraa duraa';

  @override
  String get cropPhotoNext => 'Suuraa itti aanu';

  @override
  String get qrTypeCodeInstead => 'Bakka isaa koodii barreessi';

  @override
  String get qrTypeCodeTitle => 'Koodii barreessi';

  @override
  String get qrTypeCodePickupHint =>
      'Qonnaan bulaan fuula QR isaa irratti \"Kaameeraan hin hojjetuu?\" akka tuqu gaafadhu, achiis lakkoofsota 9 achitti mul\'atan barreessi.';

  @override
  String get qrTypeCodeDropoffHint =>
      'Konkolaachisaan QR buusuu banee \"Kaameeraan hin hojjetuu?\" akka tuqu gaafadhu, achiis lakkoofsota 9 achitti mul\'atan barreessi. Yoo midhaan fuula kee dura jiraate qofa barreessi.';

  @override
  String get qrTypeCodeSelfPickupHint =>
      'Qonnaan bulaan fuula QR isaa irratti \"Kaameeraan hin hojjetuu?\" akka tuqu gaafadhu, achiis lakkoofsota 9 achitti mul\'atan barreessi. Yoo midhaan fuula kee dura jiraate qofa barreessi.';

  @override
  String get qrTypeCodeLabel => 'Koodii lakkoofsa 9';

  @override
  String get qrTypeCodeCheck => 'Koodii mirkaneessi';

  @override
  String get qrTypeCodeTypo =>
      'Koodiin kun dogoggora barreeffamaa qaba. Lakkoofsa tokkoon tokkoon mirkaneessiitii irra deebi\'ii barreessi.';

  @override
  String get qrTypeCodeIncomplete => 'Lakkoofsota 9 hunda barreessi.';

  @override
  String get deliveryQrReadCheckedOnline =>
      'Koodiin QR dubbifameera. Yeroo bilbilli kee interneetii irra jiru ni mirkanaa\'a.';

  @override
  String get deliveryCodeTypedCheckedOnline =>
      'Koodiin barreeffameera. Yeroo bilbilli kee interneetii irra jiru ni mirkanaa\'a.';

  @override
  String get qrTypedCodeNeedsGps => 'Koodiin barreeffame bakka kee barbaada.';

  @override
  String get qrRetryLocation => 'Bakka irra deebi\'ii yaali';

  @override
  String get qrSelfPickupNeedsGps =>
      'Fudhachuu maasii irratti mirkaneessuuf bakki kee barbaachisa.';

  @override
  String get qrLocationNoSignal =>
      'Ammaaf mallattoon bakkaa hin argamne. Tajaajilli bakkaa banaa ta\'uu mirkaneessi, bakka banaa alaatti bahi, achiis \"Bakka irra deebi\'ii yaali\" tuqi.';

  @override
  String get qrLocationOptionalMissing =>
      'Bakki hin dabalamne. Bakka malee illee mirkaneessuu dandeessa.';

  @override
  String get qrPickupSavedCheckOnline =>
      'Fudhachuun olkaa\'ameera. Yeroo bilbilli kee interneetii irra jiru koodiin ni mirkanaa\'a.';

  @override
  String get qrDeliverySavedCheckOnline =>
      'Geejjibni olkaa\'ameera. Yeroo bilbilli kee interneetii irra jiru koodiin ni mirkanaa\'a.';

  @override
  String get qrCameraDeniedTitle => 'Kaameeraan hin hayyamamne';

  @override
  String get qrCameraDeniedText =>
      'Qindaa\'ina bilbila keetii keessatti WeredaConnect dhaaf kaameeraa hayyami, achiis \"Irra Deebi\'i Yaali\" tuqi.';

  @override
  String get qrCameraDeniedTextWeb =>
      'Qindaa\'ina browser keetii keessatti marsariitii kanaaf kaameeraa hayyami, achiis \"Irra Deebi\'i Yaali\" tuqi.';

  @override
  String get qrCameraUnavailableTitle => 'Kaameeraan hin hojjetu';

  @override
  String get qrCameraUnavailableText =>
      'Appiiwwan biroo kaameeraa fayyadaman cufi, achiis \"Irra Deebi\'i Yaali\" tuqi. Bakka isaa koodii barreessuus ni dandeessa.';

  @override
  String get qrCameraOpenSettings => 'Qindaa\'ina bani';

  @override
  String get qrCameraNotWorking => 'Kaameeraan hin hojjetuu?';

  @override
  String get qrShowCodeTitle => 'Koodii iskaanii godhuu bakka barreeffamu';

  @override
  String get qrShowCodeWarning =>
      'Koodii kana nama fuula kee dura jiru qofaaf agarsiisi. Gonkumaa bilbilaan hin dubbisin, ergaadhaanis hin ergin.';

  @override
  String get deliveryShowDropoffQr => 'QR buusuu agarsiisi';

  @override
  String get deliveryDropoffQrTitle => 'QR buusuu';

  @override
  String get deliveryDropoffQrInstruction =>
      'Yeroo midhaan dabarsitu koodii QR kana bitaaf agarsiisi';

  @override
  String get deliveryDropoffQrNote =>
      'Iskaanii fudhachuu keetii irraa bilbila kana irratti kuufame. Interneetii malee hojjata, iskaaniin bitaa immoo geejjiba ni mirkaneessa.';

  @override
  String get deliveryDropoffCodeOnly =>
      'Fudhachuu koodii barreeffameen waan mirkaneessiteef QR agarsiifamu hin jiru. Bitaan bakka isaa koodii kana barreessa.';

  @override
  String get deliveryErrorCodeMismatch =>
      'Koodiin barreeffame geejjiba kana waliin wal hin simu, kanaaf hin mirkanoofne. Koodii mirkaneessiitii irra deebi\'ii yaali.';

  @override
  String get deliveryErrorCodeLocked =>
      'Geejjiba kanaaf koodiiwwan dogoggoraa baay\'een waan galaniif koodiiwwan barreeffaman cufamaniiru. Bakka isaa koodii QR iskaanii godhi, yookaan namni koodii agarsiisu koodii haaraa akka hojjetu gaafadhu.';

  @override
  String get deliveryDisputeNotConfirmed =>
      'Komiin hin ergamne. Erguuf isin ta\'uu keessan mirkaneessaa.';

  @override
  String get deliveryErrorCodeGpsRequired =>
      'Koodiin barreeffame bakka kee barbaada. Tajaajila bakkaa banitii irra deebi\'ii yaali.';

  @override
  String get tripModeStopSharing => 'Qooduu dhaabi';

  @override
  String get tripModeStopSharingTitle => 'Imala kanaaf qooduun haa dhaabatu?';

  @override
  String get tripModeStopSharingBody =>
      'Bitaan bakka konkolaataa yeroo ammaa ni dhaba, galmeen ofumaan karaa irratti taasifamus ni dhaabata. Iskaaniin QR ammallee fudhachuu fi geejjiba ni mirkaneessa. Imala kanaaf qooduu irra deebi\'anii banuun hin danda\'amu.';

  @override
  String get tripModeStoppedTitle => 'Qooduun dhaabateera';

  @override
  String get tripModeStoppedText =>
      'Imala kanaaf qooduu dhaabdeetta. Iskaaniin QR ammallee fudhachuu fi geejjiba ni mirkaneessa.';

  @override
  String get tripModeNotSharingYet =>
      'Bakki kee imala kanaaf ammaaf hin qoodamne. Iskaanii fudhachuu jalqabaa keetiin murteessama.';

  @override
  String get homeTripLoadFailed =>
      'Imala kee fe\'uun hin danda\'amne. Walqunnamtii kee mirkaneessiitii irra deebi\'ii yaali.';

  @override
  String tripScanPickupQrFor(String name) {
    return 'QR fudhachuu iskaan: $name';
  }

  @override
  String get deliveryErrorCodeLockedDropoff =>
      'Buusuu kanaaf koodiiwwan dogoggoraa baay\'een waan galaniif koodiiwwan barreeffaman cufamaniiru. Konkolaachisaan QR buusuu yoo qabaate iskaanii godhi. Yoo hin qabne, deeggarsa qunnami: isaan si fi konkolaachisaa waliin dabarsuu ni mirkaneessu.';

  @override
  String get deliveryDropoffQrOwnNote =>
      'Geejjiba kanaaf bilbila kana irratti hojjetame. Interneetii malee hojjata, iskaaniin ykn koodiin barreeffame bitaa geejjiba ni mirkaneessa. Yoo bade ykn cufame, koodii haaraa hojjedhu.';

  @override
  String get deliveryDropoffNewCode => 'Koodii buusuu haaraa';

  @override
  String get deliveryDropoffQrNotSent =>
      'Ammaaf hin ergamne. Yeroo QR kana interneetii irratti banattu hundaa irra deebi\'ee ergama, mirkaneessi bitaas hanga inni ga\'utti eeggata.';

  @override
  String get deliveryErrorDropoffQrPending =>
      'Koodiin buusuu konkolaachisaa hanga ammaatti nu hin geenye. Konkolaachisaan interneetii irratti QR buusuu akka banu gaafadhaa, achiis irra deebi\'aa yaalaa.';

  @override
  String get deliveryErrorDropoffCodeLocked =>
      'Buusuu kanaaf koodiiwwan dogoggoraa baay\'een waan galaniif koodiiwwan barreeffaman cufamaniiru. Bakka isaa QR buusuu konkolaachisaa iskaanii godhi, yookaan konkolaachisaan koodii haaraa akka hojjetu gaafadhu.';

  @override
  String get deliveryDropoffNoCodeHere =>
      'Bilbilli kun geejjiba kanaaf koodii buusuu hin qabu. Yoo bilbila ykn browser biraa irratti hojjette, sana agarsiisi. Yookaan asitti koodii haaraa hojjedhu.';

  @override
  String get deliveryDropoffQrSuperseded =>
      'Koodiin buusuu haaraan bilbila ykn browser biraa irratti waan hojjetameef, kun hin hojjetu. Sana agarsiisi, yookaan asitti koodii haaraa hojjedhu.';

  @override
  String get deliveryDropoffNewCodeConfirmTitle =>
      'Koodii buusuu haaraa haa hojjetamu?';

  @override
  String get deliveryDropoffNewCodeConfirmBody =>
      'Koodiin buusuu kamiyyuu kan duraan bilbila kana ykn kan biraa irratti agarsiifame hojii ni dhaaba. Bitaaf kan haaraa qofa agarsiisi.';

  @override
  String get deliveryQrAlreadyPickedUp =>
      'Geejjibni kun duraan fudhatameera, kanaaf koodiin QR haaraan hin uumamu. Konkolaachisaan amma koodii buusuu kan mataa isaa bitaaf agarsiisa.';

  @override
  String get dropoffNoteLabel => 'Mallattoo bakka buusii (dirqama miti)';

  @override
  String get dropoffNoteHint => 'Fkn. Merkato, Masgiida Anwar bira';

  @override
  String get dropoffNoteHelper =>
      'Akka konkolaachisaan isin argatu gargaara. Qonnaan bulaa fi konkolaachisaan ni argu. Hanga fe\'amutti jijjiiruu dandeessu.';

  @override
  String get dropoffNoteTitle => 'Mallattoo bakka buusii';

  @override
  String get dropoffNoteEmpty =>
      'Akka konkolaachisaan isin argatuuf mallattoo dabalaa.';

  @override
  String get dropoffNoteAdd => 'Dabali';

  @override
  String get dropoffNoteSaved => 'Mallattoon bakka buusii olkaa\'ameera.';

  @override
  String get errorDropoffNoteLocked =>
      'Meeshaan waan fe\'ameef mallattoo bakka buusii jijjiiruun hin danda\'amu.';

  @override
  String get reportListing => 'Tarree kana gabaasi';

  @override
  String get reportListingTitle => 'Tarree kana irratti rakkoon maali?';

  @override
  String get reportListingPrivacyNote =>
      'Abbaan tarree kanaa eenyu akka gabaase hin argu. Gareen keenya gabaasa hunda ni ilaala.';

  @override
  String get reportReasonContactInfo =>
      'Lakkoofsa bilbilaa ykn quunnamtii biraa qooda';

  @override
  String get reportReasonMisleading =>
      'Odeeffannoo dogoggoraa ykn kan nama dogoggorsu';

  @override
  String get reportReasonScam => 'Shira fakkaata';

  @override
  String get reportReasonOffensive => 'Kan nama arrabsu ykn kan hin malle';

  @override
  String get reportReasonOther => 'Waan biraa';

  @override
  String get reportListingSend => 'Gabaasa ergi';

  @override
  String get reportListingSent =>
      'Galatoomaa. Gareen keenya tarree kana ni ilaala.';

  @override
  String get reportListingAlreadySent => 'Tarree kana duraan gabaaftee jirta.';

  @override
  String get errorReportNotSent => 'Gabaasni kee ergamuu hin dandeenye.';

  @override
  String errorReportLimitReached(int count) {
    return 'Guyyaatti hanga gabaasa $count erguu dandeessa. Boru irra deebi\'ii yaali.';
  }

  @override
  String get deliveryPlaceLabel => 'Bakka buusii';

  @override
  String get deliveryPlaceHelper =>
      'Bakka konkolaataan meeshaa itti fidu. Qonnaan bulaa fi konkolaachisaan ni argu. Hanga fe\'amutti jijjiiruu dandeessu.';

  @override
  String get deliveryPlaceNone => 'Bakka konkolaataan gahu';

  @override
  String get deliveryPlaceChange => 'Jijjiiri';

  @override
  String get deliveryPlacePickFromList => 'Tarree keessaa bakka filadhu.';

  @override
  String get deliveryPlaceSaved => 'Bakki buusii olkaa\'ameera.';

  @override
  String get errorDeliveryLocationLocked =>
      'Meeshaan waan fe\'ameef bakka buusii jijjiiruun hin danda\'amu.';

  @override
  String get reputationLowTag => 'Amanamummaa gadi aanaa';

  @override
  String get reputationLowInfo =>
      'Dhiheenya kana ajajoota kaffalaman hedduu haqeera yookiin hin raawwanne.';

  @override
  String reputationReliability(String pct) {
    return 'Ajajoota keessaa $pct% xumurameera';
  }

  @override
  String reputationAsOf(String date) {
    return 'Odeeffannoo hanga ${date}tti';
  }

  @override
  String get reputationLowOrderTitle => 'Ta\'us ajajuu barbaadduu?';

  @override
  String get reputationLowOrderFarmer =>
      'Qonnaan bulaan kun mallattoo amanamummaa gadi aanaa qaba. Dhiheenya kana ajajoota kaffalaman hedduu haqeera yookiin hin raawwanne. Ammas ajajuu ni dandeessu.';

  @override
  String get reputationLowOrderTrucker =>
      'Konkolaachisaan kun mallattoo amanamummaa gadi aanaa qaba. Dhiheenya kana ajajoota kaffalaman hedduu haqeera yookiin hin raawwanne. Ammas ajajuu ni dandeessu.';

  @override
  String get reputationLowOrderBoth =>
      'Qonnaan bulaan kunii fi konkolaachisaan kun lamaanuu mallattoo amanamummaa gadi aanaa qabu. Dhiheenya kana ajajoota kaffalaman hedduu haqaniiru yookiin hin raawwanne. Ammas ajajuu ni dandeessu.';

  @override
  String get reputationLowOrderContinue => 'Ta\'us ajaji';

  @override
  String errorReputationRestrictedUntil(String date) {
    return 'Herregni keessan hanga ${date}tti ajaja, tarree yookiin imala haaraa fudhachuu hin danda\'u, kanaaf jijjiiramni kun hin olkaa\'amne. Ajajni keessan kan amma jiran itti fufu.';
  }

  @override
  String get reputationMyTitle => 'Amanamummaa koo';

  @override
  String get reputationMySubtitle => 'Sadarkaa, qabxii adabbii fi ol\'iyyannoo';

  @override
  String get reputationTierGood => 'Haala gaarii';

  @override
  String get reputationTierGoodBody =>
      'Wanti godhamu hin jiru. Ajajoota keessan xumuruu itti fufaa.';

  @override
  String get reputationTierWarning => 'Maaloo of eeggadhaa';

  @override
  String reputationWarning(int threshold) {
    return 'Qabxii $threshold irratti bitattoonni mallattoo amanamummaa gadi aanaa ni argu.';
  }

  @override
  String get reputationTierLowBody =>
      'Bitattoonni tarree fi imala keessan irratti mallattoo amanamummaa gadi aanaa ni argu, ajajuu isaanii dura akka mirkaneessan ni gaafatamu.';

  @override
  String get reputationTierRestricted => 'Ajajni haaraan yeroof dhaabateera';

  @override
  String reputationRestrictedUntil(String date) {
    return 'Hanga ${date}tti ajaja haaraa fudhachuu hin dandeessan. Ajajni keessan kan amma jiran itti fufu.';
  }

  @override
  String get reputationRestrictedReview =>
      'Hanga gareen keenya geejjiba ture sakatta\'utti ajaja haaraa fudhachuu hin dandeessan. Ajajni keessan kan amma jiran itti fufu.';

  @override
  String reputationMyPoints(int points) {
    String _temp0 = intl.Intl.pluralLogic(
      points,
      locale: localeName,
      other: 'Qabxii adabbii $points',
      one: 'Qabxii adabbii 1',
      zero: 'Qabxiin adabbii hin jiru',
    );
    return '$_temp0';
  }

  @override
  String reputationRestrictAt(int threshold) {
    return 'Qabxii $threshold irratti ajajni haaraan yeroof ni dhaabata.';
  }

  @override
  String reputationNextExpiry(String date) {
    return 'Qabxiin keessan inni durii $date irratti ni haqama.';
  }

  @override
  String get reputationRecoverHint =>
      'Qabxiin yeroo booda ni haqama, ajajni xumurames qabxii tokko haquu danda\'a.';

  @override
  String reputationRatingBreakdown(String stars, String deduction) {
    return '$stars bitattoota irraa, $deduction sababa haqiinsaatiin hir\'ifameera';
  }

  @override
  String reputationRatingFromBuyers(String stars) {
    return '$stars bitattoota irraa';
  }

  @override
  String reputationShownToBuyers(String stars) {
    return 'Bitattoonni $stars argu';
  }

  @override
  String reputationCompletedOrders(int completed, int total) {
    return 'Guyyoota 90 darban keessatti ajajoota $total keessaa $completed xumurameera';
  }

  @override
  String reputationOverrideLow(String date) {
    return 'Gareen keenya mallattoo amanamummaa gadi aanaa hanga ${date}tti dabaleera.';
  }

  @override
  String reputationOverrideClear(String date) {
    return 'Gareen keenya mallattoo amanamummaa gadi aanaa hanga ${date}tti kaaseera.';
  }

  @override
  String get reputationEventsTitle => 'Seenaa';

  @override
  String get reputationEventsEmpty => 'Wanti galmaa\'e hin jiru.';

  @override
  String get reputationEventDeclined => 'Ajaja kaffalame hin fudhanne';

  @override
  String get reputationEventExpired => 'Yeroon deebii hin kennine';

  @override
  String get reputationEventCancelled => 'Erga fudhattanii booda haqxan';

  @override
  String get reputationEventLateCancel =>
      'Fuudhuu dura guyyaa tokkoo gaditti haqxan';

  @override
  String get reputationEventTripCancelled =>
      'Imala ajajoota qabame qabu haqxan';

  @override
  String get reputationEventNoShow => 'Bakka fuudhaa hin argamne';

  @override
  String get reputationEventOverdue => 'Geejjibni tureera';

  @override
  String get reputationEventTransportFailedCancel =>
      'Erga geejjibni hin milkaa\'in booda haqxan';

  @override
  String get reputationEventCompleted =>
      'Ajaja xumurtan, qabxiin tokko haqameera';

  @override
  String get reputationEventOther => 'Taatee ajajaa';

  @override
  String reputationEventPoints(int points) {
    String _temp0 = intl.Intl.pluralLogic(
      points,
      locale: localeName,
      other: 'Qabxii $points',
      one: 'Qabxii 1',
    );
    return '$_temp0';
  }

  @override
  String get reputationEventNoPoints => 'Qabxiin hin lakkaa\'amne';

  @override
  String reputationEventRemaining(int points) {
    return '$points ammas ni lakkaa\'ama';
  }

  @override
  String reputationPointExpires(String date) {
    return '$date irratti ni haqama';
  }

  @override
  String get reputationEventStatusExpired => 'Yeroon isaa darbeera';

  @override
  String get reputationEventStatusExcused => 'Dhiifama argateera';

  @override
  String get reputationAppeal => 'Ol\'iyyannoo';

  @override
  String reputationAppealBy(String date) {
    return 'Hanga ${date}tti ol\'iyyachuu dandeessu.';
  }

  @override
  String get reputationAppealPending =>
      'Ol\'iyyannoon ergameera. Gareen keenya ni sakatta\'a.';

  @override
  String get reputationAppealReview => 'Gareen keenya kana sakatta\'aa jira.';

  @override
  String get reputationAppealAccepted =>
      'Ol\'iyyannoon fudhatameera. Qabxiin haqameera.';

  @override
  String get reputationAppealUpheld =>
      'Ol\'iyyannoon sakatta\'ameera. Qabxiin ni tura.';

  @override
  String reputationAppealNote(String note) {
    return 'Yaadannoo garee keenyaa: $note';
  }

  @override
  String get reputationAppealHint =>
      'Maaltu akka ta\'e ibsaa. Gareen keenya ni sakatta\'a. Galmee tokkoof al tokko qofa ol\'iyyachuu dandeessu.';

  @override
  String get reputationAppealTextLabel => 'Maaltu ta\'e';

  @override
  String get reputationAppealAddPhoto => 'Suuraa dabali (filannoo)';

  @override
  String get reputationAppealPhotoAdded => 'Suuraan dabalameera';

  @override
  String get reputationAppealRemovePhoto => 'Suuraa haqi';

  @override
  String get reputationAppealNeedsConnection =>
      'Ol\'iyyannoo erguuf walitti dhufeenyi interneetii ni barbaachisa. Barreeffamni keessan hanga ergitanitti meeshaa kana irratti ni olkaa\'ama.';

  @override
  String get reputationAppealSend => 'Ol\'iyyannoo ergi';

  @override
  String get reputationAppealSent => 'Ol\'iyyannoon ergameera.';

  @override
  String get reputationAppealFailed =>
      'Ol\'iyyannoon hin ergamne. Walitti dhufeenya keessan mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get reputationAppealClosed =>
      'Kanaaf kana booda ol\'iyyachuun hin danda\'amu.';

  @override
  String get reputationAppealExists => 'Kanaaf ol\'iyyannoon duraan ergameera.';

  @override
  String get reputationAppealPhotoProblem =>
      'Suuraan kun baay\'ee guddaa dha yookiin fayyadamuun hin danda\'amu. Kan biraa yaalaa, yookiin suuraa malee ergaa.';

  @override
  String get reputationAppealUnavailable => 'Ol\'iyyannoon amma hin argamu.';

  @override
  String get reputationOfflineNoCopy =>
      'Amanamummaa keessan ilaaluuf interneetiitti walqunnamaa.';

  @override
  String reputationShowingSaved(String date) {
    return 'Neetworkiin hin jiru. Kan $date olkaa\'ame agarsiifamaa jira.';
  }

  @override
  String get reputationLoadMore => 'Dabalata agarsiisi';

  @override
  String get reputationHistoryNeedsConnection =>
      'Seenaa keessan ilaaluuf interneetiitti walqunnamaa.';

  @override
  String get profileRatingNone => 'Hin jiru';

  @override
  String get notifPenaltyRecordedTitle => 'Qabxiin adabbii dabalameera';

  @override
  String notifPenaltyRecordedBody(String reason, String points) {
    return '$reason. Qabxii dabalame: $points. Bal\'ina ilaaluuf yookiin ol\'iyyachuuf \"Amanamummaa koo\" banaa.';
  }

  @override
  String get notifTierChangedTitle => 'Amanamummaan keessan jijjiirameera';

  @override
  String get notifTierGoodBody => 'Gara haala gaariitti deebitaniittu.';

  @override
  String get notifTierWarningBody =>
      'Qabxii adabbii qabdu. Bitattoonni hanga ammaatti homaa hin argan. Bal\'inaaf \"Amanamummaa koo\" banaa.';

  @override
  String get notifAppealExcusedTitle => 'Qabxiin adabbii haqameera';

  @override
  String notifAppealExcusedBody(String event) {
    return '$event. Gareen keenya qabxii haqeera.';
  }

  @override
  String get notifAppealUpheldTitle => 'Qabxiin adabbii ni tura';

  @override
  String notifAppealUpheldBody(String event) {
    return '$event. Gareen keenya sakatta\'ee qabxii tursiiseera.';
  }

  @override
  String get notifAppealDecidedTitle => 'Galmeen keessan sakatta\'ameera';

  @override
  String notifAppealDecidedBody(String event) {
    return '$event. Murtii garee keenyaa ilaaluuf \"Amanamummaa koo\" banaa.';
  }

  @override
  String get notifPickupReminderTitle => 'Fudhannaaf mirkaneessaa';

  @override
  String get notifPickupReminderBody =>
      'Mirkaneessi fudhannaa dhiyootti cufama. Maaloo ajaja banaatii mirkaneessaa.';

  @override
  String get notifTruckerArrivedTitle => 'Konkolaataan fe\'aa ga\'eera';

  @override
  String notifTruckerArrivedBody(String trucker) {
    return '$trucker ajaja fudhachuuf ga\'eera. Maaloo midhaan fi koodii QR keessan qopheessaa.';
  }

  @override
  String get notifBuyerArrivedTitle => 'Bitataan ga\'eera';

  @override
  String notifBuyerArrivedBody(String buyer) {
    return '$buyer ajaja fudhachuuf ga\'eera. Maaloo midhaan fi koodii QR keessan qopheessaa.';
  }

  @override
  String get notifCropsReadyTitle => 'Midhaan qophaa\'eera';

  @override
  String notifCropsReadyBody(String farmer) {
    return '$farmer midhaan fe\'uuf qophaa\'uu isaa beeksiseera.';
  }

  @override
  String get notifDeliveryArrivedTitle => 'Konkolaataan ga\'eera';

  @override
  String notifDeliveryArrivedBody(String trucker) {
    return '$trucker bakka buusuu ga\'uu isaa mirkaneesseera. Maaloo geejjiba mirkaneessaa ykn rakkoo gabaasaa. Hanga yeroo armaan gadii lamaan yoo hin goone, isiniif mirkanaa\'uu danda\'a.';
  }

  @override
  String get notifDeliveryConfirmReminderTitle => 'Geejjiba mirkaneessaa';

  @override
  String get notifDeliveryConfirmReminderBody =>
      'Maaloo geejjiba mirkaneessaa ykn rakkoo gabaasaa. Hanga yeroo armaan gadii lamaan yoo hin goone, isiniif mirkanaa\'uu danda\'a.';

  @override
  String get notifRateReminderTitle => 'Ajaja keessan sadarkeessaa';

  @override
  String get notifRateReminderBody =>
      'Ajajni keessan akkam akka ture warra kaaniif himaa.';

  @override
  String get notifPickupReopenedTitle => 'Fudhannaan irra deebi\'ee baname';

  @override
  String get notifPickupReopenedBody =>
      'Gareen keenya fudhannaa yeroo dhumaa haaraa wajjin irra deebi\'ee baneera; yeroon isaa armaan gaditti mul\'ata. Maal akka gootan ilaaluuf ajaja banaa.';

  @override
  String get notifPickupReopenedInfoTitle => 'Fudhannaan irra deebi\'ee baname';

  @override
  String get notifPickupReopenedInfoBody =>
      'Gareen keenya fudhannaa konkolaataa fe\'aa fi qonnaan bulaaf irra deebi\'ee baneera. Isin homaa gochuu hin qabdan.';

  @override
  String get notifDeliveryCancelledTitle => 'Geejjibni haqameera';

  @override
  String get notifDeliveryCancelledBody =>
      'Gareen keenya geejjiba kana erga fe\'amee booda haqeera. Maallaqni isaa duraan murteeffameera. Bal\'ina isaa ilaaluuf ajaja banaa.';

  @override
  String get notifTruckerNoShowTitle => 'Konkolaataan hin mirkaneessine';

  @override
  String get notifTruckerNoShowBuyerBody =>
      'Konkolaataan hanga yeroo dhumaatti maasiitti ga\'uu hin mirkaneessine. Maaloo murteessaa: haquun maallaqa guutuu deebifachuu dandeessu.';

  @override
  String get notifTruckerNoShowFarmerBody =>
      'Konkolaataan hanga yeroo dhumaatti maasii keessanitti ga\'uu hin mirkaneessine. Hanga bitataan murteessutti maaloo midhaan qabadhaa.';

  @override
  String get notifPickupCheckInMissedTitle =>
      'Mirkaneessi ga\'umsaa hin dhufne';

  @override
  String get notifPickupCheckInMissedBody =>
      'Hanga yeroo dhumaatti mirkaneessi ga\'umsaa nu hin geenye. Amma bitataan murteessa. Achi turtan yoo ta\'e deeggarsa quunnamaa.';

  @override
  String get notifFarmerNoShowBody =>
      'Ajajni haqameera: hanga yeroo dhumaatti qophaa\'uun midhaanii hin mirkanoofne. Maallaqni bitataaf deebi\'a.';

  @override
  String get notifBuyerNoShowBody =>
      'Ajajni hanga yeroo dhumaatti waan hin fudhatamneef haqameera. Maallaqni bitataaf deebi\'a.';

  @override
  String get notifPickupReviewTitle => 'Fudhannaan sakatta\'amaa jira';

  @override
  String get notifPickupReviewBody =>
      'Fudhannaan koodii QR\'n hin mirkanoofne. Gareen keenya ni qorata; maallaqni qabamee tura.';

  @override
  String get notifAutoConfirmedTitle => 'Geejjibni isiniif mirkanaa\'eera';

  @override
  String get notifAutoConfirmedBuyerBody =>
      'Deebiin waan hin jirreef ajajni keessan ga\'uun isaa mirkanaa\'eera. Rakkoon yoo jiraate yeroon osoo hin darbin gabaasaa.';

  @override
  String get notifAutoConfirmedPayeeBody =>
      'Bitataan deebii waan hin kenninef geejjibni sirnaan mirkanaa\'eera. Mirkaneessa sa\'aatii 48 booda kaffaltiin keessan ni ergama.';

  @override
  String get notifDeliveryReviewTitle => 'Geejjibni ni sakatta\'ama';

  @override
  String get notifDeliveryOverdueBody =>
      'Geejjibni hanga yeroo isaatti hin galmoofne. Gareen keenya ni qorata; maallaqni qabamee tura.';

  @override
  String get notifSilentBuyerBody =>
      'Erga konkolaataan ga\'ee booda geejjibni hin mirkanoofne. Gareen keenya ni qorata; maallaqni qabamee tura.';

  @override
  String get notifDropoffOutOfRangeBody =>
      'Ga\'umsi konkolaataa bakka buusuu waliin wal hin simne. Gareen keenya ni qorata; maallaqni qabamee tura.';

  @override
  String get notifDeliveryQueuedBody =>
      'Gareen keenya geejjibicha qorachaa jira; itti aansee maal akka ta\'u ni murteessa.';

  @override
  String get profileEditTitle => 'Piroofaayilii gulaali';

  @override
  String get profileEditSubtitle => 'Maqaa fi aanaa';

  @override
  String get profileEditNote =>
      'Tarreeffamni, imalli fi ajajni amma booda uumtan maqaa fi aanaa keessan haaraa agarsiisu. Kanneen duraan uumtan odeeffannoo duraanii qabatu.';

  @override
  String get profileEditSaved => 'Piroofaayiliin olkaa\'ameera.';

  @override
  String get profileEditSavedQueued =>
      'Piroofaayiliin bilbila kana irratti olkaa\'ameera. Yeroo interneetiin jiru ni ergama.';

  @override
  String get profileEditFailed =>
      'Piroofaayilii keessan olkaa\'uun hin danda\'amne. Walqunnamtii keessan mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get profileEditTooLong => 'Arfiilee 100 ykn isaa gadi fayyadamaa.';

  @override
  String get profileEditNameUnavailable =>
      'Maqaan kun hin argamu. Kan biraa filadhaa.';

  @override
  String get profileEditRefused =>
      'Odeeffannoon kun hin fudhatamne. Dirree tokkoon tokkoon isaa mirkaneessaatii irra deebi\'aa yaalaa.';

  @override
  String get checkInTitle => 'Mirkaneessa ga\'umsaa';

  @override
  String get checkInPartyTrucker => 'Konkolaachisaan maasii irra';

  @override
  String get checkInPartyBuyer => 'Bitaan maasii irra';

  @override
  String get checkInPartyFarmer => 'Midhaan qophaa\'eera';

  @override
  String checkInReceived(String time) {
    return 'Kan ga\'e $time';
  }

  @override
  String checkInReceivedLate(String time) {
    return 'Barfatee kan ga\'e $time';
  }

  @override
  String checkInSavedOnPhone(String time) {
    return 'Bilbila kana irratti $time olkaa\'ame, ammallee hin ergamne';
  }

  @override
  String checkInSentFromPhone(String time) {
    return 'Kan ergame $time';
  }

  @override
  String get checkInNotYet => 'Ammallee miti';

  @override
  String checkInOpensAt(String time) {
    return '$time irraa eegaltee mirkaneessuu dandeessa.';
  }

  @override
  String get checkInPendingNote =>
      'Koodiin QR hanga yeroo dhumaa fudhannaatti yoo hin iskaanamne, mirkaneessonni kunneen waan ta\'u murteessu. Kan lakkaa\'amu yeroo tokkoon tokkoon isaanii nu bira ga\'u dha.';

  @override
  String get checkInDeadlinePassedNote =>
      'Yeroon dhumaa fudhannaa darbeera. Bu\'aan isaa dhiyootti ni beekama.';

  @override
  String get checkInArrivedButton => 'Ga\'eera';

  @override
  String get checkInCropsReadyButton => 'Midhaan qophaa\'eera';

  @override
  String get checkInLocating => 'Bakka kee barbaadaa jira';

  @override
  String get checkInNeedsLocation =>
      'Bakka kee argachuu hin dandeenye. Tajaajila bakkaa banii maasii irratti irra deebi\'ii yaali.';

  @override
  String get checkInSent => 'Mirkaneessi ergameera.';

  @override
  String get pickupJudgementScanned => 'Midhaan fudhatameera.';

  @override
  String get pickupJudgementTruckerNoShow =>
      'Hanga yeroo dhumaatti namni maasii irratti ga\'uu isaa mirkaneesse hin jiru. Amma bitaan waan ajaja kana irratti ta\'u ni filata.';

  @override
  String get pickupJudgementFarmerNoShow =>
      'Qonnaan bulaan hanga yeroo dhumaatti midhaan qophaa\'uu isaa hin beeksisne. Ajajni haqameera; bitaan maallaqa guutuu deebifata.';

  @override
  String get pickupJudgementBuyerNoShow =>
      'Bitaan hanga yeroo dhumaatti midhaan fudhachuuf hin dhufne. Ajajni haqameera; maallaqni bitaaf deebi\'a.';

  @override
  String get pickupJudgementBothPresent =>
      'Lamaanuu ga\'uu isaanii mirkaneessaniiru, garuu koodiin QR hin iskaanamne. Deeggarsi ni qorata; maallaqni qabamee tura.';

  @override
  String get pickupJudgementUnchecked =>
      'Ga\'umsi bakka maasii waliin mirkanaa\'uu hin dandeenye. Deeggarsi ni qorata; maallaqni qabamee tura.';

  @override
  String get pickupJudgementOther => 'Murtiin fudhannaa kennameera.';

  @override
  String get commitmentTruckerNoShow => 'Hin dhufne';

  @override
  String get commitmentFarmerNoShow => 'Midhaan hin qophoofne';

  @override
  String get transportFailureTruckerNoShow =>
      'Konkolaachisaan gara maasii hin dhufne';

  @override
  String get errorCheckInNotOpen =>
      'Ajaja kanaaf mirkaneessi hin banamne; kanaaf mirkaneessi kee hin olkaa\'amne.';

  @override
  String get errorCheckInNotParty =>
      'Midhaan qophaa\'uu kan dubbatu qonnaan bulaa ajajaa qofa; ga\'uu kan dubbatu immoo konkolaachisaa (ykn bitaa ofii fudhatu) qofa. Mirkaneessi kee hin olkaa\'amne.';

  @override
  String get errorCheckInTooEarly =>
      'Ammallee dafee jira: mirkaneessi guyyaa fudhannaa sa\'aatii 24 dura banama. Mirkaneessi kee hin olkaa\'amne; yeroo sana irra deebi\'ii mirkaneessi.';

  @override
  String get errorCheckInTooFar =>
      'Mirkaneessi kee bakka fe\'umsaa tarree irratti galmaa\'e irraa km 5 ol fagaatee waan tureef hin olkaa\'amne. Bakka sanatti yeroo dhiyaattu irra deebi\'ii mirkaneessi.';

  @override
  String get errorCheckInTooLate =>
      'Mirkaneessi kee yeroo dhumaa fudhannaa booda nu bira waan ga\'eef hin lakkaa\'amu. Gamaaggamaaf olkaa\'ameera.';

  @override
  String get errorCheckInValidation =>
      'Mirkaneessi kee hin olkaa\'amne. Irra deebi\'ii yaali; yoo itti fufe appii haaromsi.';

  @override
  String get errorCheckInClosed =>
      'Yeroon dhumaa fudhannaa waan darbeef mirkaneessi cufameera. Mirkaneessi kee hin olkaa\'amne.';

  @override
  String get checkInLocationBlocked =>
      'Appii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina appii keessatti hayyami, sana booda maasii irratti irra deebi\'ii yaali.';

  @override
  String get checkInLocationBlockedWeb =>
      'Marsariitii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina marsariitii brawuzarii keessatti hayyami, sana booda maasii irratti irra deebi\'ii yaali.';

  @override
  String get checkInOpenSettings => 'Qindaa\'ina bani';

  @override
  String get checkInAlreadyGiven => 'Duraan mirkaneessiteetta.';

  @override
  String get deliveryPhotoArrival => 'Suuraa ga\'umsaa';

  @override
  String deliveryAutoConfirmedAt(String time) {
    return 'Konkolaachisaan bakka buusuu ga\'uu isaa erga mirkaneessee booda bitaan deebii waan hin kennineef, sirnichi $time mirkaneesseera.';
  }

  @override
  String get dropoffCheckInTitle => 'Bakka buusuu ga\'uu';

  @override
  String get dropoffCheckInPartyTrucker => 'Konkolaachisaan bakka buusuu irra';

  @override
  String get dropoffCheckInButton => 'Bakka buusuu ga\'eera';

  @override
  String get dropoffCheckInPhotoHint =>
      'Jalqaba bakka buusuu irratti suuraa meeshaa kaasi; sana booda bakki kee ni dubbifama.';

  @override
  String dropoffCheckInTruckerNote(String time) {
    return 'Yeroo bakka buusuu geessu, hanga $time mirkaneessi. Hanga sanatti yoo hin mirkaneessin, geejjibni akka barfatetti gara deeggarsaatti dabarfama.';
  }

  @override
  String dropoffCheckInWaitingNote(String time) {
    return 'Konkolaachisaan hanga $time bakka buusuu ga\'uu isaa ni mirkaneessa. Hanga sanatti yoo hin mirkaneessin, geejjibni akka barfatetti gara deeggarsaatti dabarfama.';
  }

  @override
  String dropoffCheckInBuyerConfirmBy(String time) {
    return 'Konkolaachisaan bakka buusuu ga\'uu isaa mirkaneesseera. Yeroo midhaan fudhattu geejjiba mirkaneessi. Hanga $time yoo hin mirkaneessin, geejjibni bakka kee bu\'ee mirkanaa\'uu danda\'a.';
  }

  @override
  String dropoffCheckInPartyConfirmBy(String time) {
    return 'Konkolaachisaan bakka buusuu ga\'uu isaa mirkaneesseera. Bitaan hanga $time yoo hin mirkaneessin, geejjibni bakka bitaa bu\'ee mirkanaa\'uu danda\'a.';
  }

  @override
  String get dropoffCheckInOutcomeSoon =>
      'Yeroon dhumaa darbeera. Bu\'aan isaa dhiyootti ni beekama.';

  @override
  String get dropoffCheckInNeedsLocation =>
      'Bakka kee argachuu hin dandeenye. Tajaajila bakkaa banii bakka buusuu irratti irra deebi\'ii yaali.';

  @override
  String get dropoffCheckInLocationBlocked =>
      'Appii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina appii keessatti hayyami, sana booda bakka buusuu irratti irra deebi\'ii yaali.';

  @override
  String get dropoffCheckInLocationBlockedWeb =>
      'Marsariitii kanaaf hayyamni bakkaa dhorkameera. Qindaa\'ina marsariitii brawuzarii keessatti hayyami, sana booda bakka buusuu irratti irra deebi\'ii yaali.';

  @override
  String get dropoffJudgementClosed =>
      'Geejjibni yeroo dhumaa dura mirkanaa\'eera ykn komiin irratti dhiyaateera.';

  @override
  String get dropoffJudgementAutoConfirmed =>
      'Sirnaan mirkanaa\'eera: konkolaachisaan bakka buusuu ga\'uu isaa erga mirkaneessee booda bitaan deebii hin kennine. Bitaan sa\'aatii 48 idilee keessatti ammallee rakkoo gabaasuu danda\'a.';

  @override
  String get dropoffJudgementSilentBuyer =>
      'Konkolaachisaan ga\'uu isaa erga mirkaneessee booda bitaan deebii hin kennine, geejjibnis ofumaan mirkanaa\'uu hin dandeenye. Deeggarsi ni qorata; maallaqni qabamee tura.';

  @override
  String get dropoffJudgementDeliveryOverdue =>
      'Hanga yeroo dhumaa geejjibaatti mirkaneessi bakka buusuu hin dhufne. Deeggarsi ni qorata; maallaqni qabamee tura.';

  @override
  String get dropoffJudgementOutOfRange =>
      'Mirkaneessi konkolaachisaa bakka buusuu ajajichaa irraa km 5 ol fagaatee ture. Deeggarsi ni qorata; maallaqni qabamee tura.';

  @override
  String get dropoffJudgementQueued =>
      'Deeggarsi geejjiba kana gamaaggamaa jira. Maallaqni qabamee tura.';

  @override
  String get dropoffJudgementOther => 'Murtiin geejjibaa kennameera.';

  @override
  String get errorCheckInPhotoRequired =>
      'Suuraan ga\'umsaa nu bira hin geenye. Jalqaba suuraa ga\'umsaa kaasi, sana booda bakka buusuu irratti irra deebi\'ii mirkaneessi.';

  @override
  String get errorDropoffCheckInNotOpen =>
      'Geejjiba kanaaf mirkaneessi bakka buusuu hin banamne; kanaaf mirkaneessi kee hin olkaa\'amne.';

  @override
  String get errorDropoffCheckInNotParty =>
      'Bakka buusuu ga\'uu kan mirkaneessu konkolaachisaa ajajaa qofa. Mirkaneessi kee hin olkaa\'amne.';

  @override
  String get errorDropoffCheckInTooFar =>
      'Mirkaneessi kee bakka buusuu ajajichaa irraa km 5 ol fagaatee waan tureef hin olkaa\'amne. Bakka sanatti yeroo dhiyaattu irra deebi\'ii mirkaneessi.';

  @override
  String get errorDropoffCheckInTooFarKept =>
      'Mirkaneessi kee bakka buusuu ajajichaa irraa km 5 ol fagaatee waan tureef hin olkaa\'amne, garuu yaaliin kun gamaaggamaaf olkaa\'ameera. Bakka sanatti yeroo dhiyaattu irra deebi\'ii mirkaneessi.';

  @override
  String get errorDropoffCheckInTooLate =>
      'Mirkaneessi kee yeroo dhumaa geejjibaa booda nu bira waan ga\'eef hin lakkaa\'amu. Gamaaggamaaf olkaa\'ameera.';

  @override
  String get errorDropoffCheckInClosed =>
      'Yeroon dhumaa geejjibaa waan darbeef mirkaneessi cufameera. Mirkaneessi kee hin olkaa\'amne.';

  @override
  String get deliveryErrorGpsPickupFar =>
      'Fudhachuun hin olkaa\'amne: iskaaniin bakka fe\'umsaa tarree irratti galmaa\'e irraa km 5 ol fagaatee ture. Meeshaa qabattee osoo hin deemin maasii irratti koodii QR qonnaan bulaa irra deebi\'ii iskaanii godhi. Amma maasii irra yoo jirta, deeggarsa qunnami.';

  @override
  String get deliveryErrorGpsSelfPickupNoFix =>
      'Fudhachuun hin mirkanoofne: bilbilli kee bakka hin ergine, qonnaan bulaanis hanga ammaatti hin kaffalamne. Tajaajila bakkaa banii maasii irratti koodii QR qonnaan bulaa irra deebi\'ii iskaanii godhi.';

  @override
  String get deliveryErrorGpsSelfPickupNoFarmPoint =>
      'Fudhachuun hin mirkanoofne: oomisha kanaaf bakki maasii galmaa\'e waan hin jirreef bakki kee hin mirkanoofne, qonnaan bulaanis hanga ammaatti hin kaffalamne. Deeggarsa qunnami.';

  @override
  String get deliveryErrorGpsSelfPickupFar =>
      'Fudhachuun hin mirkanoofne: iskaaniin bakka fe\'umsaa tarree irratti galmaa\'e irraa km 5 ol fagaatee ture, qonnaan bulaanis hanga ammaatti hin kaffalamne. Maasii irratti koodii QR qonnaan bulaa irra deebi\'ii iskaanii godhi. Amma maasii irra yoo jirta, deeggarsa qunnami.';

  @override
  String get deliveryErrorGpsDropoffFar =>
      'Geejjibni hin mirkanoofne: bakki kee bakka buusuu irraa km 5 ol fagaatee ture. Bakka meeshaa itti fudhattutti koodii QR konkolaachisaa irra deebi\'ii iskaanii godhi, yookaan deeggarsa qunnami.';

  @override
  String get helpIntro =>
      'WeredaConnect akkamitti akka fayyadamtan tarkaanfii tarkaanfiidhaan. Interneetii malee dubbisuu dandeessu.';

  @override
  String get helpYourGuide => 'Qajeelfama keessan';

  @override
  String get helpMoreChapters => 'Boqonnaalee dabalataa';

  @override
  String get helpEmpty =>
      'Qajeelfamni kun gosa appii kanaa keessa ammaaf hin jiru. Asitti dubbisuuf appii haaromsaa.';

  @override
  String get helpEnglishOnly =>
      'Qajeelfamni yeroof Afaan Ingiliffaa qofaan jira.';

  @override
  String get helpChapterUnavailable => 'Boqonnaan kun banamuu hin dandeenye.';

  @override
  String get errorProfileNameMissing =>
      'Ibsi keessan ammaaf maqaa hin qabu, kanaaf kun hin olkaa\'amne. Ibsa, Piroofaayilii gulaali keessatti maqaa keessan itti dabalaatii irra deebi\'aa yaalaa.';

  @override
  String get errorProfileNameMissingKept =>
      'Ammaaf hin ergamne: ibsi keessan maqaa hin qabu. Ibsa, Piroofaayilii gulaali keessatti maqaa keessan itti dabalaa. Jijjiiramni kun bilbila keessan irratti kuufameera, sana booda ni ergama.';

  @override
  String get deliveryErrorPartyNameMissing =>
      'Geejjibni hin uumamne: namni ajaja kana irra jiru tokko ibsa isaa irratti ammaaf maqaa hin qabu. Erga maqaan Ibsa, Piroofaayilii gulaali keessatti dabalamee booda irra deebi\'aa yaalaa.';

  @override
  String get errorDeliveryPartyNameMissingKept =>
      'Geejjibni ammaaf hin uumamne: namni ajaja kana irra jiru tokko ibsa isaa irratti maqaa hin qabu. Bilbila keessan irratti kuufameera. Erga maqaan Ibsa, Piroofaayilii gulaali keessatti dabalamee booda Irra Deebi\'ii Yaali tuqaa.';

  @override
  String get errorRatingInDispute =>
      'Ajajni kun falmii keessa jira, kanaaf sadarkeessuun hin danda\'amu. Sadarkeen keessan hin olkaa\'amne.';

  @override
  String get errorRatingNotDelivered =>
      'Sadarkeen hin olkaa\'amne: ajajni kun akka geejjibame hin galmoofne.';

  @override
  String get errorRatingRateLimited =>
      'Daangaa sadarkeessuu kan har\'aa irra geessaniittu. Sadarkeen keessan hin olkaa\'amne. Bor irra deebi\'aa yaalaa.';

  @override
  String get liteRequests => 'Gaaffiiwwan';

  @override
  String get liteRequest => 'Gaaffii';

  @override
  String get liteRequestCompleted => 'Xumurameera';

  @override
  String get liteRequestWaitingForFarmer => 'Qonnaan bulaa eegaa jira';

  @override
  String get liteRequestWaitingForYourAnswer => 'Deebii keessan eegaa jira';

  @override
  String get liteDeclineRequestNote => 'Akka diddan bitataatti ni himama.';

  @override
  String get liteHomeTileNewRequests => 'Gaaffiiwwan haaraa';

  @override
  String get liteHomeTileMyRequests => 'Gaaffiiwwan koo';

  @override
  String get liteLoginTaglineTrucker =>
      'Imala keessan maxxansaa, bitattoonni isin haa argatan';

  @override
  String get liteBrowseFarmers => 'Midhaan qonnaan bultootaa ilaali';

  @override
  String get liteDisclaimer =>
      'WeredaConnect namoota qofa wal quunnamsiisa. Maallaqa hin qabatu, eenyummaas hin mirkaneessu. Waliigalteen gootan kamiyyuu itti gaafatamummaa keessaniin.';

  @override
  String get liteSendRequest => 'Gaaffii ergi';

  @override
  String get liteSendRequestNote =>
      'Appii keessatti maallaqni hin socho\'u. Kaffaltii fi geejjiba isinii fi qonnaan bulaan walii galtu.';

  @override
  String get liteRequestSent =>
      'Gaaffiin ergameera. Qonnaan bulaan ni deebisa.';

  @override
  String get liteRequestSavedOffline =>
      'Gaaffiin bilbila keessan irratti kuufameera. Yeroo networkiin deebi\'u ni ergama.';

  @override
  String get liteEstimatedValue => 'Gatii tilmaamame';

  @override
  String get liteRequestCreatedBuyerNote =>
      'Qonnaan bulaan deebisuuf guyyaa 7 qaba. Amma bilbiluu ykn ergaa erguu dandeessu.';

  @override
  String get liteRequestCreatedFarmerNote =>
      'Bitataan tokko midhaan kana barbaada. Fudhadhaa ykn didaa. Dura ergaa erguu dandeessu. Erga fudhattanii booda bilbiluu dandeessu.';

  @override
  String get liteRequestAcceptedNote =>
      'Fudhatameera. Kaffaltii fi fudhannaa bilbilaan ykn ergaadhaan walii galaa, sana booda akka xumurametti mallatteessaa.';

  @override
  String get liteRequestRejectedNote => 'Qonnaan bulaan gaaffii kana dideera.';

  @override
  String get liteRequestCancelledNote => 'Gaaffiin kun haqameera.';

  @override
  String get liteRequestExpiredNote =>
      'Qonnaan bulaan guyyaa 7 keessatti waan hin deebisneef gaaffiin kun xumurameera.';

  @override
  String get liteRequestClosedUnconfirmedNote =>
      'Guyyaa 14 keessatti namni tokkollee akka xumurametti waan hin mallatteessineef gaaffiin kun cufameera.';

  @override
  String get liteRequestAccountDeletedNote =>
      'Namni kaan akkaawuntii isaa waan haqeef gaaffiin kun xumurameera.';

  @override
  String get liteRequestCompletedNote =>
      'Waliigalteen kun akka xumurametti galmaa\'eera. Wal sadarkeessuu dandeessu.';

  @override
  String get liteMarkCompleted => 'Akka xumurametti mallatteessi';

  @override
  String get liteMarkCompletedConfirmBody =>
      'Kana kan gootan erga isinii fi namni kaan waliigaltee xumurtanii booda. Appii keessatti maallaqni hin socho\'u.';

  @override
  String get liteRequestMarkedCompleted => 'Akka xumurametti galmaa\'eera';

  @override
  String get liteCancelRequest => 'Gaaffii haqi';

  @override
  String get liteCancelRequestConfirmBody =>
      'Nama kaanitti ni himama. Kun deebi\'uu hin danda\'u.';

  @override
  String get liteRequestCancelled => 'Gaaffiin haqameera';

  @override
  String get liteTimelineSent => 'Gaaffiin ergameera';

  @override
  String get liteTimelineAnswered => 'Qonnaan bulaan deebiseera';

  @override
  String get liteTimelineCompleted => 'Waliigalteen xumurameera';

  @override
  String get liteCallFarmer => 'Qonnaan bulaatti bilbili';

  @override
  String get liteCallTrucker => 'Konkolaachisaatti bilbili';

  @override
  String get liteContactListingNote =>
      'Gatii, kaffaltii fi fudhannaa irratti walii galuuf bilbilaa ykn ergaa ergaa.';

  @override
  String get liteShowNumber => 'Lakkoofsa agarsiisi';

  @override
  String get liteContactRevealTitle => 'Osoo hin bilbilin dura';

  @override
  String get liteContactOfflineFirst =>
      'Lakkoofsa kana yeroo jalqabaaf arguuf networkiin barbaachisa. Sana booda bilbila keessan irra tura.';

  @override
  String get liteContactRateLimited =>
      'Lakkoofsa bilbilaa har\'aaf hayyamame hunda argitaniirtu. Bor irra deebi\'aa yaalaa, ykn ergaa ergaa.';

  @override
  String get liteContactBlocked =>
      'Namni kun bilbila ykn ergaa isin irraa hin fudhatu.';

  @override
  String get liteContactNotFound => 'Tarreen kun amma hin jiru.';

  @override
  String get liteContactFailed =>
      'Lakkoofsa argachuun hin danda\'amne. Irra deebi\'aa yaalaa.';

  @override
  String get liteMessageRateLimited =>
      'Ergaa har\'aaf hayyamame hunda ergitaniirtu. Ergaan kun hin ergamne.';

  @override
  String get liteMessageBlocked =>
      'Namni kun ergaa isin irraa hin fudhatu. Ergaan kun hin ergamne.';

  @override
  String get liteChatOwnerRepliesOnly =>
      'Erga bitataan ergaa jalqabaa ergee booda asitti barreessuu dandeessu.';

  @override
  String get liteChatBuyersOnly =>
      'Waa\'ee tarree haasaa jalqabuu kan danda\'u bitataa qofa.';

  @override
  String get liteBlockUser => 'Fayyadamaa ugguri';

  @override
  String get liteUnblockUser => 'Uggura kaasi';

  @override
  String get liteBlockUserConfirmBody =>
      'Namni kun waa\'ee tarree keessanii isinitti bilbiluu ykn ergaa erguu hin danda\'u.';

  @override
  String get liteUserBlocked => 'Fayyadamaan uggurameera';

  @override
  String get liteUserUnblocked => 'Ugguri ka\'eera';

  @override
  String get liteReportUser => 'Fayyadamaa gabaasi';

  @override
  String get liteReportUserSent =>
      'Galatoomaa. Gareen keenya gabaasa kana ni ilaala.';

  @override
  String get liteDeleteAccountKeptRecords => 'Gaaffiiwwan keessan';

  @override
  String get liteDeleteAccountKeptReason =>
      'Gaaffiiwwan banaa ni haqamu. Gaaffiiwwan darban nama kaaniif ni turu, maqaan keessan isaan irratti jirus Fayyadamaa haqame jedhamee bakka bu\'a.';

  @override
  String get liteActionAnswerRequest => 'Gaaffii haaraa deebisaa';

  @override
  String get liteRateBuyer => 'Bitataa sadarkeessi';

  @override
  String get liteRequestAcceptedSent => 'Gaafficha fudhattaniittu.';

  @override
  String get liteRequestDeclinedSent => 'Gaafficha hin fudhanne.';

  @override
  String get liteKeepRequest => 'Gaafficha tursi';

  @override
  String get liteRequestDetails => 'Bal\'ina gaaffii';

  @override
  String get liteNotifRequestTitle => 'Gaaffii haaraa';

  @override
  String liteNotifRequestBody(String buyer) {
    return '$buyer midhaan keessan barbaada. Fudhadhaa ykn didaa.';
  }

  @override
  String get liteNotifAcceptedTitle => 'Gaaffiin fudhatameera';

  @override
  String liteNotifAcceptedBody(String farmer) {
    return '$farmer gaaffii keessan fudhateera. Kaffaltii fi fudhannaa walii galuuf bilbilaa ykn ergaa ergaa.';
  }

  @override
  String get liteNotifRejectedTitle => 'Gaaffiin didameera';

  @override
  String liteNotifRejectedBody(String farmer) {
    return '$farmer gaaffii keessan dideera.';
  }

  @override
  String get liteNotifCancelledTitle => 'Gaaffiin haqameera';

  @override
  String get liteNotifCancelledBody => 'Gaaffichi haqameera.';

  @override
  String get liteNotifCompletedTitle => 'Waliigalteen xumurameera';

  @override
  String get liteNotifCompletedBody =>
      'Gaaffichi akka xumurametti galmaa\'eera. Wal sadarkeessuu dandeessu.';

  @override
  String get liteOrderBlocked =>
      'Qonnaan bulaan kun gaaffii isin irraa hin fudhatu. Gaaffichi hin ergamne.';

  @override
  String get liteOrderRateLimited =>
      'Har\'a gaaffii 20 ergitaniittu, kan hayyamame hunda. Boru irra deebi\'aa yaalaa. Gaaffichi hin ergamne.';

  @override
  String get liteContactUnavailable =>
      'Lakkoofsi amma agarsiifamuu hin danda\'u. Yeroo muraasa booda irra deebi\'aa yaalaa.';

  @override
  String get liteContactBusy =>
      'Amma gaaffiin baay\'eetu jira. Daqiiqaa tokko eegaatii irra deebi\'aa yaalaa.';

  @override
  String get liteMessageListingGone =>
      'Tarreen kun amma hin jiru. Ergaan kun hin ergamne.';

  @override
  String get liteReportUserNoContact =>
      'Nama ergaa ykn gaaffii isiniif erge qofa gabaasuu dandeessu. Gabaasni hin ergamne.';

  @override
  String get liteMyWantedCrops => 'Midhaan Ani Barbaadu';

  @override
  String get liteDeleteWanted => 'Fedhii Haqi';

  @override
  String get liteDeleteWantedConfirm =>
      'Fedhii midhaanii kana haquu? Beeksisa walsimannaa isaaf hin argattu.';

  @override
  String get liteWantedDeleted => 'Fedhiin haqameera';

  @override
  String get liteWantedFulfilled => 'Akka argametti mallatteeffameera';

  @override
  String get liteWantedSaveHint =>
      'Kana olkaa\'uun yommuu walsimannaan haaraan dhufu si beeksifna';

  @override
  String get liteOlderOrder => 'Ajaja duraanii';

  @override
  String get liteOlderOrderNote =>
      'Kun ajaja duraaniiti. Gosa appii kanaa keessatti hin argamu.';

  @override
  String get liteTrackYourRequests => 'Gaaffiiwwan kee hordofi';

  @override
  String get liteManageRequests => 'Gaaffiiwwan dhufan deebisi';

  @override
  String get liteNoRequests => 'Hanga ammaatti gaaffiin hin jiru';

  @override
  String get liteRequestsWillAppear => 'Gaaffiiwwan kee asitti mul\'atu';

  @override
  String get liteTripsClosed => 'Cufame';

  @override
  String get liteYourArea => 'Naannoo kee';

  @override
  String get liteYourAreaLine => 'Naannoo kee:';

  @override
  String get liteNeededByDateHint =>
      'Midhaan guyyaa keetiin walsimu argachuuf itti fayyadamna';

  @override
  String get liteTruckerDescription =>
      'Bittoonni akka siif bilbilaniif imala kee galmeessi';

  @override
  String get liteFarmerDescription =>
      'Midhaan gurgurtaaf galmeessi, bittoonni si qunnamu';

  @override
  String liteMyCropsNoRequestsYet(String quantity) {
    return 'Kuntaala $quantity, hanga ammaatti gaaffiin hin jiru';
  }

  @override
  String get liteMyCropsNoRequestsShort => 'hanga ammaatti gaaffiin hin jiru';

  @override
  String get liteLoginTaglineFarmer =>
      'Oomisha kee galmeessi, bittoonni si qunnamu';

  @override
  String liteMyCropsRequestedOf(String ordered, String total) {
    return 'Kuntaala $total keessaa $ordered gaafatameera';
  }

  @override
  String liteMyCropsRequestedOfKg(String ordered, String total) {
    return 'kg $total keessaa $ordered gaafatameera';
  }

  @override
  String get liteBuyerDescription =>
      'Midhaanii fi imala argadhu, ergasii bilbili ykn ergaa ergi';

  @override
  String get liteReportUserPrivacyNote =>
      'Namni kun eenyu akka isa gabaase hin argu. Gareen keenya gabaasa hunda ni ilaala.';

  @override
  String get liteRateFarmer => 'Qonnaan bulaa sadarkeessi';

  @override
  String get liteEditListingChanged =>
      'Tarreen kun erga banattee jijjiirameera. Ilaaliitii irra deebi\'ii gulaali.';

  @override
  String get liteErrorCropHasOpenRequests =>
      'Tarreen kun gaaffiiwwan banaa qaba. Dura isaaniif deebii kenni.';

  @override
  String get liteActionNeededLoadFailed =>
      'Gaaffiiwwan isin eeggatan mirkaneessuun hin danda\'amne.';

  @override
  String get liteMyCropsEmptyBody =>
      'Bitoonni akka argataniifi gaaffii akka isiniif erganiif midhaan keessan isa jalqabaa tarreessaa.';

  @override
  String get liteProfileEditNote =>
      'Tarreeffamni, imalli fi gaaffiin amma booda uumtan maqaa fi aanaa keessan haaraa agarsiisu. Kanneen duraan uumtan odeeffannoo duraanii qabatu.';

  @override
  String liteDeleteAccountBlockerRequest(int count) {
    return 'Gaaffiiwwan banaa: $count';
  }

  @override
  String liteRequestShort(String id) {
    return 'Gaaffii #$id';
  }

  @override
  String get liteErrorRequestRefused =>
      'Kun gaaffii kana irratti amma hin hayyamamu, kanaaf wanti jijjiirame hin jiru.';

  @override
  String get liteErrorRequestNotSent =>
      'Gaaffiin kun ergamuu hin dandeenye, kanaaf haqameera. Maaloo irra deebi\'aa ergaa.';

  @override
  String get liteErrorRequestCancelNotAllowed =>
      'Gaaffiin kun amma haqamuu hin danda\'u.';

  @override
  String get liteErrorRatingNotCompleted =>
      'Sadarkeen hin olkaa\'amne: gaaffiin kun akka xumurametti hin galmoofne.';

  @override
  String get liteAppUpdateBannerMessage =>
      'Gaaffii erguuf ykn jijjiiruuf maaloo appii haaromsaa. Wantoonni biroo hundi akkuma duraatti hojjetu.';

  @override
  String get liteUnauthorizedRequest =>
      'Gaaffii kana ilaaluuf hayyamni hin jiru.';

  @override
  String liteReputationReliability(String pct) {
    return 'Gaaffiiwwan keessaa $pct% xumurameera';
  }

  @override
  String get liteNotifReminderBody => 'Gaaffiin kun deebii keessan eegaa jira.';

  @override
  String get liteNotifRateReminderTitle => 'Walii galtee keessan sadarkeessaa';

  @override
  String get liteNotifRateReminderBody =>
      'Akkam akka ture warra kaaniif himaa.';

  @override
  String get liteNotifGenericTitle => 'Haalli gaaffii jijjiirameera';

  @override
  String get liteNotifGenericBody =>
      'Maal akka jijjiirame ilaaluuf gaaffii banaa.';

  @override
  String get liteSplashSubtitle =>
      'Waltajjii tokko qonnaan bultoonni, konkolaachiftoonni fi bittoonni itti wal argatan.';

  @override
  String get liteOlderDeliveryNote =>
      'Kun geejjibsiisa duraaniiti. Gosa appii kanaa keessatti hin argamu.';
}
