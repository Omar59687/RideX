import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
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
    Locale('ar'),
    Locale('en')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'RideX'**
  String get appTitle;

  /// No description provided for @splashTagline.
  ///
  /// In en, this message translates to:
  /// **'Every journey matters.'**
  String get splashTagline;

  /// No description provided for @skip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get skip;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @continueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueAction;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageArabic.
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get languageArabic;

  /// No description provided for @onboardingSlide1Title.
  ///
  /// In en, this message translates to:
  /// **'Book rides in seconds'**
  String get onboardingSlide1Title;

  /// No description provided for @onboardingSlide1Body.
  ///
  /// In en, this message translates to:
  /// **'Plan your trip with confident pricing, clear steps, and a calm map-first experience.'**
  String get onboardingSlide1Body;

  /// No description provided for @onboardingSlide2Title.
  ///
  /// In en, this message translates to:
  /// **'Track every moment'**
  String get onboardingSlide2Title;

  /// No description provided for @onboardingSlide2Body.
  ///
  /// In en, this message translates to:
  /// **'Follow your driver, ETA, and live ride status through one polished trip flow.'**
  String get onboardingSlide2Body;

  /// No description provided for @onboardingSlide3Title.
  ///
  /// In en, this message translates to:
  /// **'Built for reliable demos'**
  String get onboardingSlide3Title;

  /// No description provided for @onboardingSlide3Body.
  ///
  /// In en, this message translates to:
  /// **'Role-based rider and driver journeys stay deterministic, smooth, and easy to present.'**
  String get onboardingSlide3Body;

  /// No description provided for @welcomeHeadline.
  ///
  /// In en, this message translates to:
  /// **'Welcome.'**
  String get welcomeHeadline;

  /// No description provided for @welcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Let\'s get you moving.'**
  String get welcomeSubtitle;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @createAccount.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get createAccount;

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get signInTitle;

  /// No description provided for @signInSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Good to have you back.'**
  String get signInSubtitle;

  /// No description provided for @emailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get emailLabel;

  /// No description provided for @emailHint.
  ///
  /// In en, this message translates to:
  /// **'name@example.com'**
  String get emailHint;

  /// No description provided for @passwordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordLabel;

  /// No description provided for @passwordHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get passwordHint;

  /// No description provided for @confirmPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get confirmPasswordLabel;

  /// No description provided for @confirmPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Re-enter your password'**
  String get confirmPasswordHint;

  /// No description provided for @forgotPasswordLink.
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get forgotPasswordLink;

  /// No description provided for @newHerePrompt.
  ///
  /// In en, this message translates to:
  /// **'New here?'**
  String get newHerePrompt;

  /// No description provided for @continueAsDemoRider.
  ///
  /// In en, this message translates to:
  /// **'Continue as Demo Rider'**
  String get continueAsDemoRider;

  /// No description provided for @phoneTab.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get phoneTab;

  /// No description provided for @phoneUnavailableBanner.
  ///
  /// In en, this message translates to:
  /// **'Phone sign-in is not available with the production backend yet. Use your email and password.'**
  String get phoneUnavailableBanner;

  /// No description provided for @continueWithPhone.
  ///
  /// In en, this message translates to:
  /// **'Continue with phone'**
  String get continueWithPhone;

  /// No description provided for @registerStep1Overline.
  ///
  /// In en, this message translates to:
  /// **'STEP 1 OF 2'**
  String get registerStep1Overline;

  /// No description provided for @registerStep2Overline.
  ///
  /// In en, this message translates to:
  /// **'STEP 2 OF 2'**
  String get registerStep2Overline;

  /// No description provided for @registerStep1Title.
  ///
  /// In en, this message translates to:
  /// **'About you'**
  String get registerStep1Title;

  /// No description provided for @registerStep1Subtitle.
  ///
  /// In en, this message translates to:
  /// **'Public signup creates a Rider account for RideX journeys across Jordan.'**
  String get registerStep1Subtitle;

  /// No description provided for @registerStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Secure your account'**
  String get registerStep2Title;

  /// No description provided for @registerStep2Subtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a strong password.'**
  String get registerStep2Subtitle;

  /// No description provided for @fullNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get fullNameLabel;

  /// No description provided for @fullNameHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your full name'**
  String get fullNameHint;

  /// No description provided for @alreadyRegisteredPrompt.
  ///
  /// In en, this message translates to:
  /// **'Already registered?'**
  String get alreadyRegisteredPrompt;

  /// No description provided for @backToSignIn.
  ///
  /// In en, this message translates to:
  /// **'Back to sign in'**
  String get backToSignIn;

  /// No description provided for @passwordMinHint.
  ///
  /// In en, this message translates to:
  /// **'Minimum 6 characters'**
  String get passwordMinHint;

  /// No description provided for @passwordWeak.
  ///
  /// In en, this message translates to:
  /// **'Weak password'**
  String get passwordWeak;

  /// No description provided for @passwordFair.
  ///
  /// In en, this message translates to:
  /// **'Fair password'**
  String get passwordFair;

  /// No description provided for @passwordStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong password'**
  String get passwordStrong;

  /// No description provided for @passwordsDoNotMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get passwordsDoNotMatch;

  /// No description provided for @resetPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get resetPasswordTitle;

  /// No description provided for @resetPasswordSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your registered email.'**
  String get resetPasswordSubtitle;

  /// No description provided for @sendResetLink.
  ///
  /// In en, this message translates to:
  /// **'Send reset link'**
  String get sendResetLink;

  /// No description provided for @resetLinkSentTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get resetLinkSentTitle;

  /// No description provided for @resetLinkSentBody.
  ///
  /// In en, this message translates to:
  /// **'If an account exists for that email, a password reset link has been sent.'**
  String get resetLinkSentBody;

  /// No description provided for @resetMockNotice.
  ///
  /// In en, this message translates to:
  /// **'Demo mode: password reset is simulated locally.'**
  String get resetMockNotice;

  /// No description provided for @resetDemoSent.
  ///
  /// In en, this message translates to:
  /// **'A demo reset link has been sent.'**
  String get resetDemoSent;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @verifyOtpTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your number'**
  String get verifyOtpTitle;

  /// No description provided for @verifyOtpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit verification code sent to your mobile number.'**
  String get verifyOtpSubtitle;

  /// No description provided for @verifyAndContinue.
  ///
  /// In en, this message translates to:
  /// **'Verify and continue'**
  String get verifyAndContinue;

  /// No description provided for @accountBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Account restricted'**
  String get accountBlockedTitle;

  /// No description provided for @accountBlockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your RideX account is currently blocked from accessing rides.'**
  String get accountBlockedSubtitle;

  /// No description provided for @accountBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'Contact RideX support if you believe this restriction is a mistake.'**
  String get accountBlockedBody;

  /// No description provided for @profileErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile unavailable'**
  String get profileErrorTitle;

  /// No description provided for @profileErrorSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We could not load your RideX profile.'**
  String get profileErrorSubtitle;

  /// No description provided for @retryProfileLoad.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retryProfileLoad;

  /// No description provided for @switchLanguageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch language'**
  String get switchLanguageTooltip;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navActivity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get navActivity;

  /// No description provided for @navSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get navSaved;

  /// No description provided for @navAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get navAccount;

  /// No description provided for @navHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get navHistory;

  /// No description provided for @navProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get navProfile;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @goodMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning, {name}'**
  String goodMorning(String name);

  /// No description provided for @whereTo.
  ///
  /// In en, this message translates to:
  /// **'Where to?'**
  String get whereTo;

  /// No description provided for @change.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get change;

  /// No description provided for @yourPlaces.
  ///
  /// In en, this message translates to:
  /// **'Your places'**
  String get yourPlaces;

  /// No description provided for @recentDestinations.
  ///
  /// In en, this message translates to:
  /// **'Recent destinations'**
  String get recentDestinations;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get viewAll;

  /// No description provided for @aroundYou.
  ///
  /// In en, this message translates to:
  /// **'Around you'**
  String get aroundYou;

  /// No description provided for @expandMap.
  ///
  /// In en, this message translates to:
  /// **'Expand map'**
  String get expandMap;

  /// No description provided for @collapseMap.
  ///
  /// In en, this message translates to:
  /// **'Collapse map'**
  String get collapseMap;

  /// No description provided for @yourArea.
  ///
  /// In en, this message translates to:
  /// **'Your area'**
  String get yourArea;

  /// No description provided for @placeHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get placeHome;

  /// No description provided for @placeWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get placeWork;

  /// No description provided for @pickupNotSelected.
  ///
  /// In en, this message translates to:
  /// **'Pickup not selected'**
  String get pickupNotSelected;

  /// No description provided for @chooseDestination.
  ///
  /// In en, this message translates to:
  /// **'Choose destination'**
  String get chooseDestination;

  /// No description provided for @planYourRide.
  ///
  /// In en, this message translates to:
  /// **'Plan your ride'**
  String get planYourRide;

  /// No description provided for @planYourRideSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your destination and any stops.'**
  String get planYourRideSubtitle;

  /// No description provided for @addStop.
  ///
  /// In en, this message translates to:
  /// **'Add a stop'**
  String get addStop;

  /// No description provided for @intermediateStops.
  ///
  /// In en, this message translates to:
  /// **'Intermediate stops'**
  String get intermediateStops;

  /// No description provided for @noStopsYet.
  ///
  /// In en, this message translates to:
  /// **'No stops yet. Add up to 3 places along your route.'**
  String get noStopsYet;

  /// No description provided for @clearStops.
  ///
  /// In en, this message translates to:
  /// **'Clear stops'**
  String get clearStops;

  /// No description provided for @chooseOnMap.
  ///
  /// In en, this message translates to:
  /// **'Choose on map'**
  String get chooseOnMap;

  /// No description provided for @choosePickup.
  ///
  /// In en, this message translates to:
  /// **'Choose pickup'**
  String get choosePickup;

  /// No description provided for @resolvingDestination.
  ///
  /// In en, this message translates to:
  /// **'Resolving destination...'**
  String get resolvingDestination;

  /// No description provided for @pickupLocation.
  ///
  /// In en, this message translates to:
  /// **'Pickup location'**
  String get pickupLocation;

  /// No description provided for @confirmPickupPoint.
  ///
  /// In en, this message translates to:
  /// **'Confirm pickup point'**
  String get confirmPickupPoint;

  /// No description provided for @resolvingPickup.
  ///
  /// In en, this message translates to:
  /// **'Resolving pickup...'**
  String get resolvingPickup;

  /// No description provided for @calculatingRoute.
  ///
  /// In en, this message translates to:
  /// **'Calculating route...'**
  String get calculatingRoute;

  /// No description provided for @chooseYourRide.
  ///
  /// In en, this message translates to:
  /// **'Choose your ride'**
  String get chooseYourRide;

  /// No description provided for @routeVehicleSelectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Route & Vehicle Selection'**
  String get routeVehicleSelectionTitle;

  /// No description provided for @routeAndVehicleTitle.
  ///
  /// In en, this message translates to:
  /// **'Route & Vehicle Selection'**
  String get routeAndVehicleTitle;

  /// No description provided for @paymentLabel.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get paymentLabel;

  /// No description provided for @cashLabel.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get cashLabel;

  /// No description provided for @cardLabel.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get cardLabel;

  /// No description provided for @promoLabel.
  ///
  /// In en, this message translates to:
  /// **'Promo'**
  String get promoLabel;

  /// No description provided for @noSurgeNote.
  ///
  /// In en, this message translates to:
  /// **'No surge. Demo prices stay fixed.'**
  String get noSurgeNote;

  /// No description provided for @reviewBooking.
  ///
  /// In en, this message translates to:
  /// **'Review booking'**
  String get reviewBooking;

  /// No description provided for @confirmAndFindDriver.
  ///
  /// In en, this message translates to:
  /// **'Confirm & find a driver'**
  String get confirmAndFindDriver;

  /// No description provided for @findingYourDriver.
  ///
  /// In en, this message translates to:
  /// **'Finding your best match'**
  String get findingYourDriver;

  /// No description provided for @searchingNearPickup.
  ///
  /// In en, this message translates to:
  /// **'Matching you with a nearby driver'**
  String get searchingNearPickup;

  /// No description provided for @cancelRide.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancelRide;

  /// No description provided for @noDriverAvailable.
  ///
  /// In en, this message translates to:
  /// **'No driver available'**
  String get noDriverAvailable;

  /// No description provided for @returnHome.
  ///
  /// In en, this message translates to:
  /// **'Return home'**
  String get returnHome;

  /// No description provided for @meetAtPickup.
  ///
  /// In en, this message translates to:
  /// **'Meet at your pickup'**
  String get meetAtPickup;

  /// No description provided for @arrivingIn.
  ///
  /// In en, this message translates to:
  /// **'Arriving in'**
  String get arrivingIn;

  /// No description provided for @driverArrived.
  ///
  /// In en, this message translates to:
  /// **'Driver has arrived'**
  String get driverArrived;

  /// No description provided for @onTheWayToDestination.
  ///
  /// In en, this message translates to:
  /// **'On the way to destination'**
  String get onTheWayToDestination;

  /// No description provided for @timeLeft.
  ///
  /// In en, this message translates to:
  /// **'Time left'**
  String get timeLeft;

  /// No description provided for @callDriver.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get callDriver;

  /// No description provided for @messageDriver.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get messageDriver;

  /// No description provided for @howWasYourRide.
  ///
  /// In en, this message translates to:
  /// **'How was your ride with {name}?'**
  String howWasYourRide(String name);

  /// No description provided for @tagProfessional.
  ///
  /// In en, this message translates to:
  /// **'Professional'**
  String get tagProfessional;

  /// No description provided for @tagOnTime.
  ///
  /// In en, this message translates to:
  /// **'On time'**
  String get tagOnTime;

  /// No description provided for @tagCleanCar.
  ///
  /// In en, this message translates to:
  /// **'Clean car'**
  String get tagCleanCar;

  /// No description provided for @tagFriendly.
  ///
  /// In en, this message translates to:
  /// **'Friendly'**
  String get tagFriendly;

  /// No description provided for @cashToDriver.
  ///
  /// In en, this message translates to:
  /// **'Cash (to driver)'**
  String get cashToDriver;

  /// No description provided for @finalFare.
  ///
  /// In en, this message translates to:
  /// **'Final fare'**
  String get finalFare;

  /// No description provided for @viewTripReceipt.
  ///
  /// In en, this message translates to:
  /// **'View trip receipt'**
  String get viewTripReceipt;

  /// No description provided for @tripDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Trip details'**
  String get tripDetailsTitle;

  /// No description provided for @yourJourney.
  ///
  /// In en, this message translates to:
  /// **'Your journey'**
  String get yourJourney;

  /// No description provided for @durationLabel.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get durationLabel;

  /// No description provided for @distanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get distanceLabel;

  /// No description provided for @rideTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Ride type'**
  String get rideTypeLabel;

  /// No description provided for @cashPaymentLabel.
  ///
  /// In en, this message translates to:
  /// **'Cash payment'**
  String get cashPaymentLabel;

  /// No description provided for @viewFareBreakdown.
  ///
  /// In en, this message translates to:
  /// **'View fare breakdown'**
  String get viewFareBreakdown;

  /// No description provided for @downloadReceipt.
  ///
  /// In en, this message translates to:
  /// **'Download receipt'**
  String get downloadReceipt;

  /// No description provided for @getHelpWithTrip.
  ///
  /// In en, this message translates to:
  /// **'Get help with this trip'**
  String get getHelpWithTrip;

  /// No description provided for @activitySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your previous rides.'**
  String get activitySubtitle;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get filterCompleted;

  /// No description provided for @filterCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get filterCancelled;

  /// No description provided for @savedPlacesTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved places'**
  String get savedPlacesTitle;

  /// No description provided for @savedPlacesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your favourite destinations.'**
  String get savedPlacesSubtitle;

  /// No description provided for @rideHere.
  ///
  /// In en, this message translates to:
  /// **'Ride here'**
  String get rideHere;

  /// No description provided for @addAPlace.
  ///
  /// In en, this message translates to:
  /// **'Add a place'**
  String get addAPlace;

  /// No description provided for @notificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsTitle;

  /// No description provided for @markAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get markAllRead;

  /// No description provided for @filterUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get filterUnread;

  /// No description provided for @completedRidesLabel.
  ///
  /// In en, this message translates to:
  /// **'Completed rides'**
  String get completedRidesLabel;

  /// No description provided for @memberSinceLabel.
  ///
  /// In en, this message translates to:
  /// **'Member since'**
  String get memberSinceLabel;

  /// No description provided for @yourAccountSection.
  ///
  /// In en, this message translates to:
  /// **'Your account'**
  String get yourAccountSection;

  /// No description provided for @personalInformation.
  ///
  /// In en, this message translates to:
  /// **'Personal information'**
  String get personalInformation;

  /// No description provided for @paymentMethods.
  ///
  /// In en, this message translates to:
  /// **'Payment methods'**
  String get paymentMethods;

  /// No description provided for @helpAndSupport.
  ///
  /// In en, this message translates to:
  /// **'Help & support'**
  String get helpAndSupport;

  /// No description provided for @aboutRideX.
  ///
  /// In en, this message translates to:
  /// **'About RideX'**
  String get aboutRideX;

  /// No description provided for @settingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Make RideX work your way.'**
  String get settingsSubtitle;

  /// No description provided for @appearanceSection.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearanceSection;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @preferencesSection.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get preferencesSection;

  /// No description provided for @languageLabel.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageLabel;

  /// No description provided for @becomeADriver.
  ///
  /// In en, this message translates to:
  /// **'Become a driver'**
  String get becomeADriver;

  /// No description provided for @becomeADriverPhase5Note.
  ///
  /// In en, this message translates to:
  /// **'Driver onboarding is coming in the next release.'**
  String get becomeADriverPhase5Note;

  /// No description provided for @privacyAndSecurity.
  ///
  /// In en, this message translates to:
  /// **'Privacy & security'**
  String get privacyAndSecurity;

  /// No description provided for @locationPermissions.
  ///
  /// In en, this message translates to:
  /// **'Location permissions'**
  String get locationPermissions;

  /// No description provided for @changePassword.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get changePassword;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get privacyPolicy;

  /// No description provided for @howCanWeHelp.
  ///
  /// In en, this message translates to:
  /// **'How can we help?'**
  String get howCanWeHelp;

  /// No description provided for @helpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We\'re here for your journey.'**
  String get helpSubtitle;

  /// No description provided for @searchForHelp.
  ///
  /// In en, this message translates to:
  /// **'Search for help'**
  String get searchForHelp;

  /// No description provided for @yourLatestRide.
  ///
  /// In en, this message translates to:
  /// **'Your latest ride'**
  String get yourLatestRide;

  /// No description provided for @helpTopics.
  ///
  /// In en, this message translates to:
  /// **'Help topics'**
  String get helpTopics;

  /// No description provided for @topicTripIssues.
  ///
  /// In en, this message translates to:
  /// **'Trip & ride issues'**
  String get topicTripIssues;

  /// No description provided for @topicPaymentsFares.
  ///
  /// In en, this message translates to:
  /// **'Payments & fares'**
  String get topicPaymentsFares;

  /// No description provided for @topicAccountSecurity.
  ///
  /// In en, this message translates to:
  /// **'Account & security'**
  String get topicAccountSecurity;

  /// No description provided for @topicLostBelongings.
  ///
  /// In en, this message translates to:
  /// **'Lost belongings'**
  String get topicLostBelongings;

  /// No description provided for @contactSupport.
  ///
  /// In en, this message translates to:
  /// **'Contact support'**
  String get contactSupport;

  /// No description provided for @viewSupportRequests.
  ///
  /// In en, this message translates to:
  /// **'View my support requests'**
  String get viewSupportRequests;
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
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
