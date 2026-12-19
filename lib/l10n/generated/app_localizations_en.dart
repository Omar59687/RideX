// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'RideX';

  @override
  String get splashTagline => 'Every journey matters.';

  @override
  String get skip => 'Skip';

  @override
  String get next => 'Next';

  @override
  String get continueAction => 'Continue';

  @override
  String get back => 'Back';

  @override
  String get done => 'Done';

  @override
  String get retry => 'Retry';

  @override
  String get signOut => 'Sign out';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageArabic => 'العربية';

  @override
  String get onboardingSlide1Title => 'Book rides in seconds';

  @override
  String get onboardingSlide1Body =>
      'Plan your trip with confident pricing, clear steps, and a calm map-first experience.';

  @override
  String get onboardingSlide2Title => 'Track every moment';

  @override
  String get onboardingSlide2Body =>
      'Follow your driver, ETA, and live ride status through one polished trip flow.';

  @override
  String get onboardingSlide3Title => 'Built for reliable demos';

  @override
  String get onboardingSlide3Body =>
      'Role-based rider and driver journeys stay deterministic, smooth, and easy to present.';

  @override
  String get welcomeHeadline => 'Welcome.';

  @override
  String get welcomeSubtitle => 'Let\'s get you moving.';

  @override
  String get signIn => 'Sign in';

  @override
  String get createAccount => 'Create account';

  @override
  String get signInTitle => 'Welcome back';

  @override
  String get signInSubtitle => 'Good to have you back.';

  @override
  String get emailLabel => 'Email';

  @override
  String get emailHint => 'name@example.com';

  @override
  String get passwordLabel => 'Password';

  @override
  String get passwordHint => 'Enter your password';

  @override
  String get confirmPasswordLabel => 'Confirm password';

  @override
  String get confirmPasswordHint => 'Re-enter your password';

  @override
  String get forgotPasswordLink => 'Forgot password?';

  @override
  String get newHerePrompt => 'New here?';

  @override
  String get continueAsDemoRider => 'Continue as Demo Rider';

  @override
  String get phoneTab => 'Phone';

  @override
  String get phoneUnavailableBanner =>
      'Phone sign-in is not available with the production backend yet. Use your email and password.';

  @override
  String get continueWithPhone => 'Continue with phone';

  @override
  String get registerStep1Overline => 'STEP 1 OF 2';

  @override
  String get registerStep2Overline => 'STEP 2 OF 2';

  @override
  String get registerStep1Title => 'About you';

  @override
  String get registerStep1Subtitle =>
      'Public signup creates a Rider account for RideX journeys across Jordan.';

  @override
  String get registerStep2Title => 'Secure your account';

  @override
  String get registerStep2Subtitle => 'Choose a strong password.';

  @override
  String get fullNameLabel => 'Full name';

  @override
  String get fullNameHint => 'Enter your full name';

  @override
  String get alreadyRegisteredPrompt => 'Already registered?';

  @override
  String get backToSignIn => 'Back to sign in';

  @override
  String get passwordMinHint => 'Minimum 6 characters';

  @override
  String get passwordWeak => 'Weak password';

  @override
  String get passwordFair => 'Fair password';

  @override
  String get passwordStrong => 'Strong password';

  @override
  String get passwordsDoNotMatch => 'Passwords do not match.';

  @override
  String get resetPasswordTitle => 'Reset password';

  @override
  String get resetPasswordSubtitle => 'Enter your registered email.';

  @override
  String get sendResetLink => 'Send reset link';

  @override
  String get resetLinkSentTitle => 'Check your email';

  @override
  String get resetLinkSentBody =>
      'If an account exists for that email, a password reset link has been sent.';

  @override
  String get resetMockNotice =>
      'Demo mode: password reset is simulated locally.';

  @override
  String get resetDemoSent => 'A demo reset link has been sent.';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get verifyOtpTitle => 'Verify your number';

  @override
  String get verifyOtpSubtitle =>
      'Enter the 6-digit verification code sent to your mobile number.';

  @override
  String get verifyAndContinue => 'Verify and continue';

  @override
  String get accountBlockedTitle => 'Account restricted';

  @override
  String get accountBlockedSubtitle =>
      'Your RideX account is currently blocked from accessing rides.';

  @override
  String get accountBlockedBody =>
      'Contact RideX support if you believe this restriction is a mistake.';

  @override
  String get profileErrorTitle => 'Profile unavailable';

  @override
  String get profileErrorSubtitle => 'We could not load your RideX profile.';

  @override
  String get retryProfileLoad => 'Try again';

  @override
  String get switchLanguageTooltip => 'Switch language';

  @override
  String get navHome => 'Home';

  @override
  String get navActivity => 'Activity';

  @override
  String get navSaved => 'Saved';

  @override
  String get navAccount => 'Account';

  @override
  String get navHistory => 'History';

  @override
  String get navProfile => 'Profile';

  @override
  String get navSettings => 'Settings';

  @override
  String goodMorning(String name) {
    return 'Good morning, $name';
  }

  @override
  String get whereTo => 'Where to?';

  @override
  String get change => 'Change';

  @override
  String get yourPlaces => 'Your places';

  @override
  String get recentDestinations => 'Recent destinations';

  @override
  String get viewAll => 'See all';

  @override
  String get aroundYou => 'Around you';

  @override
  String get expandMap => 'Expand map';

  @override
  String get collapseMap => 'Collapse map';

  @override
  String get yourArea => 'Your area';

  @override
  String get placeHome => 'Home';

  @override
  String get placeWork => 'Work';

  @override
  String get pickupNotSelected => 'Pickup not selected';

  @override
  String get chooseDestination => 'Choose destination';

  @override
  String get planYourRide => 'Plan your ride';

  @override
  String get planYourRideSubtitle => 'Choose your destination and any stops.';

  @override
  String get addStop => 'Add a stop';

  @override
  String get intermediateStops => 'Intermediate stops';

  @override
  String get noStopsYet => 'No stops yet. Add up to 3 places along your route.';

  @override
  String get clearStops => 'Clear stops';

  @override
  String get chooseOnMap => 'Choose on map';

  @override
  String get choosePickup => 'Choose pickup';

  @override
  String get resolvingDestination => 'Resolving destination...';

  @override
  String get pickupLocation => 'Pickup location';

  @override
  String get confirmPickupPoint => 'Confirm pickup point';

  @override
  String get resolvingPickup => 'Resolving pickup...';

  @override
  String get calculatingRoute => 'Calculating route...';

  @override
  String get chooseYourRide => 'Choose your ride';

  @override
  String get routeVehicleSelectionTitle => 'Route & Vehicle Selection';

  @override
  String get routeAndVehicleTitle => 'Route & Vehicle Selection';

  @override
  String get paymentLabel => 'Payment';

  @override
  String get cashLabel => 'Cash';

  @override
  String get cardLabel => 'Card';

  @override
  String get promoLabel => 'Promo';

  @override
  String get noSurgeNote => 'No surge. Demo prices stay fixed.';

  @override
  String get reviewBooking => 'Review booking';

  @override
  String get confirmAndFindDriver => 'Confirm & find a driver';

  @override
  String get findingYourDriver => 'Finding your best match';

  @override
  String get searchingNearPickup => 'Matching you with a nearby driver';

  @override
  String get cancelRide => 'Cancel';

  @override
  String get noDriverAvailable => 'No driver available';

  @override
  String get returnHome => 'Return home';

  @override
  String get meetAtPickup => 'Meet at your pickup';

  @override
  String get arrivingIn => 'Arriving in';

  @override
  String get driverArrived => 'Driver has arrived';

  @override
  String get onTheWayToDestination => 'On the way to destination';

  @override
  String get timeLeft => 'Time left';

  @override
  String get callDriver => 'Call';

  @override
  String get messageDriver => 'Message';

  @override
  String howWasYourRide(String name) {
    return 'How was your ride with $name?';
  }

  @override
  String get tagProfessional => 'Professional';

  @override
  String get tagOnTime => 'On time';

  @override
  String get tagCleanCar => 'Clean car';

  @override
  String get tagFriendly => 'Friendly';

  @override
  String get cashToDriver => 'Cash (to driver)';

  @override
  String get finalFare => 'Final fare';

  @override
  String get viewTripReceipt => 'View trip receipt';

  @override
  String get tripDetailsTitle => 'Trip details';

  @override
  String get yourJourney => 'Your journey';

  @override
  String get durationLabel => 'Duration';

  @override
  String get distanceLabel => 'Distance';

  @override
  String get rideTypeLabel => 'Ride type';

  @override
  String get cashPaymentLabel => 'Cash payment';

  @override
  String get viewFareBreakdown => 'View fare breakdown';

  @override
  String get downloadReceipt => 'Download receipt';

  @override
  String get getHelpWithTrip => 'Get help with this trip';

  @override
  String get activitySubtitle => 'Your previous rides.';

  @override
  String get filterAll => 'All';

  @override
  String get filterCompleted => 'Completed';

  @override
  String get filterCancelled => 'Cancelled';

  @override
  String get savedPlacesTitle => 'Saved places';

  @override
  String get savedPlacesSubtitle => 'Your favourite destinations.';

  @override
  String get rideHere => 'Ride here';

  @override
  String get addAPlace => 'Add a place';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get markAllRead => 'Mark all read';

  @override
  String get filterUnread => 'Unread';

  @override
  String get completedRidesLabel => 'Completed rides';

  @override
  String get memberSinceLabel => 'Member since';

  @override
  String get yourAccountSection => 'Your account';

  @override
  String get personalInformation => 'Personal information';

  @override
  String get paymentMethods => 'Payment methods';

  @override
  String get helpAndSupport => 'Help & support';

  @override
  String get aboutRideX => 'About RideX';

  @override
  String get settingsSubtitle => 'Make RideX work your way.';

  @override
  String get appearanceSection => 'Appearance';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeSystem => 'System';

  @override
  String get preferencesSection => 'Preferences';

  @override
  String get languageLabel => 'Language';

  @override
  String get becomeADriver => 'Become a driver';

  @override
  String get becomeADriverPhase5Note =>
      'Driver onboarding is coming in the next release.';

  @override
  String get privacyAndSecurity => 'Privacy & security';

  @override
  String get locationPermissions => 'Location permissions';

  @override
  String get changePassword => 'Change password';

  @override
  String get privacyPolicy => 'Privacy policy';

  @override
  String get howCanWeHelp => 'How can we help?';

  @override
  String get helpSubtitle => 'We\'re here for your journey.';

  @override
  String get searchForHelp => 'Search for help';

  @override
  String get yourLatestRide => 'Your latest ride';

  @override
  String get helpTopics => 'Help topics';

  @override
  String get topicTripIssues => 'Trip & ride issues';

  @override
  String get topicPaymentsFares => 'Payments & fares';

  @override
  String get topicAccountSecurity => 'Account & security';

  @override
  String get topicLostBelongings => 'Lost belongings';

  @override
  String get contactSupport => 'Contact support';

  @override
  String get viewSupportRequests => 'View my support requests';
}
