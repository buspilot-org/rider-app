import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';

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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
  ];

  /// App name: Buspilot, in Japanese バスパイロット (brand App board). Only here: Japanese sentences write the Latin Buspilot with no spaces around it (rider-app#189).
  ///
  /// In en, this message translates to:
  /// **'Buspilot'**
  String get appTitle;

  /// No description provided for @languageTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get languageTitle;

  /// No description provided for @languageFollowPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone setting'**
  String get languageFollowPhone;

  /// No description provided for @continueButton.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueButton;

  /// No description provided for @joinTitle.
  ///
  /// In en, this message translates to:
  /// **'Join a bus service'**
  String get joinTitle;

  /// No description provided for @joinIntro.
  ///
  /// In en, this message translates to:
  /// **'Enter the invite code from your school, club or hotel, or scan its QR code. No name, email or phone number needed.'**
  String get joinIntro;

  /// No description provided for @inviteCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Invite code'**
  String get inviteCodeLabel;

  /// No description provided for @joinButton.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get joinButton;

  /// No description provided for @scanQrButton.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get scanQrButton;

  /// No description provided for @scanHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR code.'**
  String get scanHint;

  /// No description provided for @scanNotInvite.
  ///
  /// In en, this message translates to:
  /// **'This QR code is not for Buspilot.'**
  String get scanNotInvite;

  /// No description provided for @cameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera is not available. Allow camera access in the phone settings, or type the code instead.'**
  String get cameraUnavailable;

  /// No description provided for @joinJoined.
  ///
  /// In en, this message translates to:
  /// **'Joined {operator}'**
  String joinJoined(String operator);

  /// No description provided for @joinAlreadyMember.
  ///
  /// In en, this message translates to:
  /// **'You already follow {operator}'**
  String joinAlreadyMember(String operator);

  /// No description provided for @joinInvalid.
  ///
  /// In en, this message translates to:
  /// **'This code is not valid. Check it and try again.'**
  String get joinInvalid;

  /// No description provided for @joinRevoked.
  ///
  /// In en, this message translates to:
  /// **'This operator\'s buses are no longer shown. To continue, ask the operator for a new invitation.'**
  String get joinRevoked;

  /// No description provided for @joinRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please try again in an hour.'**
  String get joinRateLimited;

  /// No description provided for @joinNotACode.
  ///
  /// In en, this message translates to:
  /// **'This does not look like an invite code. Check it and try again.'**
  String get joinNotACode;

  /// No description provided for @joinNotChecked.
  ///
  /// In en, this message translates to:
  /// **'The code could not be checked. Please try again.'**
  String get joinNotChecked;

  /// No description provided for @offlineError.
  ///
  /// In en, this message translates to:
  /// **'No connection. Try again when you are online.'**
  String get offlineError;

  /// No description provided for @genericError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get genericError;

  /// The server refused a new follow: the device has the most follows it may have (54000, hint limit:follows_per_device:100; rider-app#96).
  ///
  /// In en, this message translates to:
  /// **'This phone follows {max} stops and buses, the most it can. Stop following one to add another.'**
  String limitFollows(int max);

  /// The server refused a follow with too many routes (hint limit:routes_per_follow:50).
  ///
  /// In en, this message translates to:
  /// **'One follow can have at most {max} routes. Choose fewer routes.'**
  String limitRoutesPerFollow(int max);

  /// The server refused how early an alert comes (more than 120 minutes or 50 stops). The app's own choices are far below this.
  ///
  /// In en, this message translates to:
  /// **'This alert would come too early. Choose one that comes later.'**
  String get limitTrigger;

  /// The server refused a write over one of its limits that the app has no own message for.
  ///
  /// In en, this message translates to:
  /// **'This is more than Buspilot can save. Remove something you no longer need and try again.'**
  String get limitGeneric;

  /// No description provided for @myStops.
  ///
  /// In en, this message translates to:
  /// **'My stops today'**
  String get myStops;

  /// No description provided for @routesHeader.
  ///
  /// In en, this message translates to:
  /// **'Routes'**
  String get routesHeader;

  /// No description provided for @addService.
  ///
  /// In en, this message translates to:
  /// **'Add service'**
  String get addService;

  /// No description provided for @homeEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No bus services yet'**
  String get homeEmptyTitle;

  /// No description provided for @homeEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Join with the invite code from your school, club or hotel to see when your bus comes.'**
  String get homeEmptyBody;

  /// No description provided for @homeNoStopsTitle.
  ///
  /// In en, this message translates to:
  /// **'Follow your stop'**
  String get homeNoStopsTitle;

  /// No description provided for @homeNoStopsBody.
  ///
  /// In en, this message translates to:
  /// **'Open a route below and tap your stop. Its next arrival then appears here.'**
  String get homeNoStopsBody;

  /// No description provided for @asOf.
  ///
  /// In en, this message translates to:
  /// **'As of {time}'**
  String asOf(String time);

  /// No description provided for @offlineAsOf.
  ///
  /// In en, this message translates to:
  /// **'Offline · as of {time}'**
  String offlineAsOf(String time);

  /// No description provided for @notUpdatedAsOf.
  ///
  /// In en, this message translates to:
  /// **'Not updated · as of {time}'**
  String notUpdatedAsOf(String time);

  /// No description provided for @arrivalScheduled.
  ///
  /// In en, this message translates to:
  /// **'{time} · scheduled'**
  String arrivalScheduled(String time);

  /// No description provided for @arrivalInMinutes.
  ///
  /// In en, this message translates to:
  /// **'{time} · in {minutes} min'**
  String arrivalInMinutes(int minutes, String time);

  /// No description provided for @arrivalDue.
  ///
  /// In en, this message translates to:
  /// **'{time} · arriving soon'**
  String arrivalDue(String time);

  /// No description provided for @arrivalDueTimetable.
  ///
  /// In en, this message translates to:
  /// **'{time} · now by the timetable'**
  String arrivalDueTimetable(String time);

  /// No description provided for @arrivalDepartsScheduled.
  ///
  /// In en, this message translates to:
  /// **'Departs {time} · scheduled'**
  String arrivalDepartsScheduled(String time);

  /// No description provided for @arrivalDepartsInMinutes.
  ///
  /// In en, this message translates to:
  /// **'Departs {time} · in {minutes} min'**
  String arrivalDepartsInMinutes(int minutes, String time);

  /// No description provided for @arrivalDepartsSoon.
  ///
  /// In en, this message translates to:
  /// **'Departs {time} · soon'**
  String arrivalDepartsSoon(String time);

  /// No description provided for @arrivalDepartsNowTimetable.
  ///
  /// In en, this message translates to:
  /// **'Departs {time} · now by the timetable'**
  String arrivalDepartsNowTimetable(String time);

  /// No description provided for @arrivalDelayed.
  ///
  /// In en, this message translates to:
  /// **'About {minutes} min late · {time}'**
  String arrivalDelayed(int minutes, String time);

  /// No description provided for @arrivalAtStop.
  ///
  /// In en, this message translates to:
  /// **'At your stop'**
  String get arrivalAtStop;

  /// No description provided for @arrivalPassed.
  ///
  /// In en, this message translates to:
  /// **'Passed {time}'**
  String arrivalPassed(String time);

  /// No description provided for @arrivalCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled ({time})'**
  String arrivalCancelled(String time);

  /// No description provided for @arrivalNoBusToday.
  ///
  /// In en, this message translates to:
  /// **'No bus today'**
  String get arrivalNoBusToday;

  /// No description provided for @delayedBy.
  ///
  /// In en, this message translates to:
  /// **'~{minutes} min late'**
  String delayedBy(int minutes);

  /// No description provided for @phaseNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get phaseNotStarted;

  /// No description provided for @phaseOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get phaseOnTheWay;

  /// No description provided for @phaseFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get phaseFinished;

  /// No description provided for @phaseCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get phaseCancelled;

  /// No description provided for @tripAt.
  ///
  /// In en, this message translates to:
  /// **'{time} trip'**
  String tripAt(String time);

  /// No description provided for @liveTrip.
  ///
  /// In en, this message translates to:
  /// **'Extra trip'**
  String get liveTrip;

  /// No description provided for @positionUnknownSince.
  ///
  /// In en, this message translates to:
  /// **'We are checking where the bus is (since {time}). Please wait a moment.'**
  String positionUnknownSince(String time);

  /// No description provided for @routeGone.
  ///
  /// In en, this message translates to:
  /// **'This route can no longer be shown. Please go back.'**
  String get routeGone;

  /// Tooltip and screen reader label of a route chip that opens the route (#102)
  ///
  /// In en, this message translates to:
  /// **'See route {route}'**
  String routeOpen(String route);

  /// No description provided for @mapUnavailable.
  ///
  /// In en, this message translates to:
  /// **'There is no map for this route. Arrival times are listed below.'**
  String get mapUnavailable;

  /// No description provided for @mapFailed.
  ///
  /// In en, this message translates to:
  /// **'The map could not be shown. Please try again.'**
  String get mapFailed;

  /// Badge on the bus marker when the bus is late (brand Icons board: +5分).
  ///
  /// In en, this message translates to:
  /// **'+{minutes} min'**
  String mapDelayBadge(int minutes);

  /// Yamabuki label next to the bus on the map: minutes until it reaches the followed stop (brand App board: あと5分).
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String mapEtaLabel(int minutes);

  /// No description provided for @stopPassed.
  ///
  /// In en, this message translates to:
  /// **'Passed'**
  String get stopPassed;

  /// No description provided for @stopAtStop.
  ///
  /// In en, this message translates to:
  /// **'Bus at stop'**
  String get stopAtStop;

  /// No description provided for @stopNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get stopNext;

  /// No description provided for @stopUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get stopUpcoming;

  /// No description provided for @followStop.
  ///
  /// In en, this message translates to:
  /// **'Follow this stop'**
  String get followStop;

  /// No description provided for @followSaved.
  ///
  /// In en, this message translates to:
  /// **'Stop followed'**
  String get followSaved;

  /// No description provided for @alertSaved.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Alerts saved} other{Saved}}'**
  String alertSaved(String alerts);

  /// No description provided for @followWaitingNew.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{No alerts yet. They start once you open the app where there is signal.} other{Not confirmed yet. It takes effect once you open the app where there is signal.}}'**
  String followWaitingNew(String alerts);

  /// No description provided for @followWaitingChange.
  ///
  /// In en, this message translates to:
  /// **'Not changed yet. It takes effect once you open the app where there is signal.'**
  String get followWaitingChange;

  /// No description provided for @followPaused.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Live times and alerts} other{Live times}} are paused for now. When they start again, you don\'t need to do anything. To check whether your bus runs, please ask {operator}.'**
  String followPaused(String operator, String alerts);

  /// No description provided for @followPausedNoName.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Live times and alerts} other{Live times}} are paused for now. When they start again, you don\'t need to do anything. To check whether your bus runs, please ask the operator.'**
  String followPausedNoName(String alerts);

  /// No description provided for @followStoppedWaiting.
  ///
  /// In en, this message translates to:
  /// **'Stopped following. {alerts, select, on{An alert may still arrive until you open the app where there is signal.} other{It takes effect once you open the app where there is signal.}}'**
  String followStoppedWaiting(String alerts);

  /// No description provided for @followRefused.
  ///
  /// In en, this message translates to:
  /// **'A change to a followed stop could not be saved. Please try again.'**
  String get followRefused;

  /// No description provided for @alertSettings.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Alert settings} other{Follow settings}}'**
  String alertSettings(String alerts);

  /// No description provided for @alertWhen.
  ///
  /// In en, this message translates to:
  /// **'Tell me when the bus is …'**
  String get alertWhen;

  /// No description provided for @alertByMinutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes away'**
  String get alertByMinutes;

  /// No description provided for @alertByStops.
  ///
  /// In en, this message translates to:
  /// **'Stops away'**
  String get alertByStops;

  /// No description provided for @alertMinutesAway.
  ///
  /// In en, this message translates to:
  /// **'{count} min away'**
  String alertMinutesAway(int count);

  /// No description provided for @alertStopsAway.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 stop away} other{{count} stops away}}'**
  String alertStopsAway(int count);

  /// No description provided for @alertNotifyPassed.
  ///
  /// In en, this message translates to:
  /// **'Also tell me when the bus has passed my stop'**
  String get alertNotifyPassed;

  /// No description provided for @alertPause.
  ///
  /// In en, this message translates to:
  /// **'Pause alerts'**
  String get alertPause;

  /// No description provided for @alertPauseOff.
  ///
  /// In en, this message translates to:
  /// **'Not paused'**
  String get alertPauseOff;

  /// No description provided for @alertPauseToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get alertPauseToday;

  /// No description provided for @alertPauseUntilDate.
  ///
  /// In en, this message translates to:
  /// **'Until a date …'**
  String get alertPauseUntilDate;

  /// No description provided for @alertPausedThrough.
  ///
  /// In en, this message translates to:
  /// **'Paused through {date}'**
  String alertPausedThrough(String date);

  /// No description provided for @pushNotReady.
  ///
  /// In en, this message translates to:
  /// **'Push notifications come in a later version. Your alert settings are saved and will be used then.'**
  String get pushNotReady;

  /// No description provided for @pushAskTitle.
  ///
  /// In en, this message translates to:
  /// **'Get alerts for this stop?'**
  String get pushAskTitle;

  /// No description provided for @pushAskBody.
  ///
  /// In en, this message translates to:
  /// **'Buspilot can tell you when the bus is a few minutes away, and about delays and cancellations. Your phone asks next whether Buspilot may send notifications.'**
  String get pushAskBody;

  /// No description provided for @notNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get notNow;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @unfollow.
  ///
  /// In en, this message translates to:
  /// **'Stop following'**
  String get unfollow;

  /// No description provided for @newsTitle.
  ///
  /// In en, this message translates to:
  /// **'News'**
  String get newsTitle;

  /// No description provided for @newsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No announcements'**
  String get newsEmpty;

  /// No description provided for @linksHeader.
  ///
  /// In en, this message translates to:
  /// **'Links and contact'**
  String get linksHeader;

  /// No description provided for @notInYourLanguage.
  ///
  /// In en, this message translates to:
  /// **'Not available in your language.'**
  String get notInYourLanguage;

  /// No description provided for @calendarTitle.
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get calendarTitle;

  /// No description provided for @calendarServiceDay.
  ///
  /// In en, this message translates to:
  /// **'Bus runs'**
  String get calendarServiceDay;

  /// No description provided for @calendarNoService.
  ///
  /// In en, this message translates to:
  /// **'No bus'**
  String get calendarNoService;

  /// No description provided for @calendarExtraDay.
  ///
  /// In en, this message translates to:
  /// **'Extra service day'**
  String get calendarExtraDay;

  /// No description provided for @calendarChanges.
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get calendarChanges;

  /// No description provided for @calendarHolidaysNote.
  ///
  /// In en, this message translates to:
  /// **'No bus on national holidays unless it is listed as an extra day.'**
  String get calendarHolidaysNote;

  /// No description provided for @previousMonth.
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get previousMonth;

  /// No description provided for @nextMonth.
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get nextMonth;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Screen colours'**
  String get settingsTheme;

  /// Theme choice: follow the phone (light or dark). Same three labels in every Buspilot app and site.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get themeAuto;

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

  /// No description provided for @themeAutoHint.
  ///
  /// In en, this message translates to:
  /// **'Auto follows this phone\'s setting.'**
  String get themeAutoHint;

  /// Settings section: the joined bus services, routes from QR codes and timetable data (rider-app#103).
  ///
  /// In en, this message translates to:
  /// **'Your buses'**
  String get settingsYourBuses;

  /// No description provided for @leave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get leave;

  /// No description provided for @leaveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave {operator}?'**
  String leaveConfirmTitle(String operator);

  /// No description provided for @leaveConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Its {alerts, select, on{routes and alerts} other{routes and followed stops}} disappear from this phone. To join again you need an invite code.'**
  String leaveConfirmBody(String alerts);

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy and data'**
  String get settingsPrivacy;

  /// No description provided for @privacyText.
  ///
  /// In en, this message translates to:
  /// **'Buspilot needs no account. For this phone, the server stores an anonymous ID, its language, the type of phone (Android or iOS) and when you last used the app, a push token (once notifications are on), the stops and buses you follow (with your alert settings, such as weekdays), the bus services you joined, the routes you added from QR codes, links or search, and records of the anonymous sign-in (including the IP address). It keeps records of the notifications sent, notices that a follow ended or changed, and the stops you stopped following for 30 days, and failed invite code attempts for 1 day. It never stores your name, email, phone number or location.\n\nTo look for a bus in the timetables, the app keeps the timetables of the prefectures you use on this phone and searches here. Most of these downloads do not send the anonymous ID. Some bus companies\' timetables may only be shown in this app: the app sends the anonymous ID when it checks the list of these and when it downloads them. It also sends it when it loads the line of any route on the map, and to get the latest while you have open the page of a bus with live information (such as its position or delays), or the next buses at a stop with live information. The server sees which prefecture\'s timetables or which route\'s line is downloaded, of which route you open a bus, and of which stop you open the next buses. While you use the app, it also sends the anonymous ID to get the latest on the routes you saved and the buses you follow. What you type is never sent to the server. If you let Buspilot use your position to choose the prefecture and find stops near you, it is used on this phone only and never sent.\n\nIf you don\'t use Buspilot for 90 days, all of this is deleted from the server. Opening the app, or receiving an alert about an arrival, a delay or a cancellation, counts as use. If you follow a stop or have joined a bus service and notifications are on, you get one notification about a week before it is deleted.\n\nThe button below deletes all of it from the server and from this phone right away, together with the map data saved from the maps you looked at.'**
  String get privacyText;

  /// No description provided for @deleteData.
  ///
  /// In en, this message translates to:
  /// **'Delete my data'**
  String get deleteData;

  /// No description provided for @deleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your data?'**
  String get deleteConfirmTitle;

  /// No description provided for @deleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This removes this phone\'s anonymous ID, your bus services, {alerts, select, on{followed stops and alert settings} other{and followed stops}} from the server and from this phone. You will need the invite codes again to rejoin.'**
  String deleteConfirmBody(String alerts);

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About Buspilot'**
  String get settingsAbout;

  /// No description provided for @sourceCode.
  ///
  /// In en, this message translates to:
  /// **'Source code (AGPL-3.0)'**
  String get sourceCode;

  /// No description provided for @licenses.
  ///
  /// In en, this message translates to:
  /// **'Open source licences'**
  String get licenses;

  /// No description provided for @settingsNoBusesBody.
  ///
  /// In en, this message translates to:
  /// **'Join with an invite code or a QR code.'**
  String get settingsNoBusesBody;

  /// No description provided for @settingsTimetableData.
  ///
  /// In en, this message translates to:
  /// **'Timetable data and sources'**
  String get settingsTimetableData;

  /// No description provided for @privacyRowTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacyRowTitle;

  /// No description provided for @privacyRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What is stored, and how to delete it'**
  String get privacyRowSubtitle;

  /// No description provided for @privacyPolicyLink.
  ///
  /// In en, this message translates to:
  /// **'Full privacy policy (website)'**
  String get privacyPolicyLink;

  /// No description provided for @websiteLink.
  ///
  /// In en, this message translates to:
  /// **'Buspilot website'**
  String get websiteLink;

  /// No description provided for @feedback.
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get feedback;

  /// No description provided for @feedbackHint.
  ///
  /// In en, this message translates to:
  /// **'Opens an email with only the app version and your phone\'s OS and version filled in.'**
  String get feedbackHint;

  /// Subject of the feedback email to hello@buspilot.org (rider-app#103).
  ///
  /// In en, this message translates to:
  /// **'Feedback on Buspilot'**
  String get feedbackSubject;

  /// The only data in the feedback email, below the space for the rider's message.
  ///
  /// In en, this message translates to:
  /// **'App version: {version}\nPhone OS and version: {system}'**
  String feedbackBodyInfo(String version, String system);

  /// Send feedback when the phone has no email app (rider-app#103).
  ///
  /// In en, this message translates to:
  /// **'No email app found. Please write to {address}.'**
  String feedbackNoMailApp(String address);

  /// Settings, About Buspilot (rider-app#121): opens the rider app's release notes on the website. About the app itself, not operator news.
  ///
  /// In en, this message translates to:
  /// **'What\'s new in the app'**
  String get whatsNew;

  /// No description provided for @whatsNewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Changes in each version (website)'**
  String get whatsNewSubtitle;

  /// Read by screen readers with the dot on What's new and on the settings button when a newer build is in the store.
  ///
  /// In en, this message translates to:
  /// **'A new version is available'**
  String get whatsNewNewerBuild;

  /// No description provided for @appVersion.
  ///
  /// In en, this message translates to:
  /// **'App version'**
  String get appVersion;

  /// No description provided for @operatorAllNews.
  ///
  /// In en, this message translates to:
  /// **'See all news'**
  String get operatorAllNews;

  /// At the bottom of a bus service's page in settings (rider-app#103); asks before leaving.
  ///
  /// In en, this message translates to:
  /// **'Leave this bus service'**
  String get leaveService;

  /// No description provided for @startOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get startOfflineTitle;

  /// No description provided for @startOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'Buspilot needs a connection the first time it starts.'**
  String get startOfflineBody;

  /// Under the logo while the app starts, only when the phone asks for no animations (otherwise the moving logo says it).
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// Title of the start screen when this build cannot sign in any more (rider-app#97).
  ///
  /// In en, this message translates to:
  /// **'Please update Buspilot'**
  String get updateRequiredTitle;

  /// Start screen when this build cannot sign in any more (rider-app#97), e.g. an old build after the server started to require a captcha.
  ///
  /// In en, this message translates to:
  /// **'This version of the app can no longer connect to Buspilot. Please update the app to keep using it.'**
  String get updateRequiredBody;

  /// Opens the app's store page (Android) or the website.
  ///
  /// In en, this message translates to:
  /// **'Update the app'**
  String get updateRequiredButton;

  /// On the home screen when a newer build is in the store (rider-app#120); the app still works.
  ///
  /// In en, this message translates to:
  /// **'A new version of Buspilot is available.'**
  String get updateNoticeText;

  /// Opens the app's page in the Play Store (Android) or the website (iOS).
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateNoticeButton;

  /// Tooltip of the close button of the notices on the home screen.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get updateNoticeClose;

  /// Card at the top of the home screen while Buspilot is a public beta (rider-app#254).
  ///
  /// In en, this message translates to:
  /// **'Public beta'**
  String get betaNoteTitle;

  /// Below the title, with a Send feedback button.
  ///
  /// In en, this message translates to:
  /// **'Buspilot is still being tested. You can already look up timetables of public bus lines. Is something wrong or missing? Please tell us.'**
  String get betaNoteBody;

  /// The same while there are no timetables to search yet, for example at a first start without signal.
  ///
  /// In en, this message translates to:
  /// **'Buspilot is still being tested. Is something wrong or missing? Please tell us.'**
  String get betaNoteBodyNoSearch;

  /// No description provided for @channelArrivalAlerts.
  ///
  /// In en, this message translates to:
  /// **'Arrival alerts'**
  String get channelArrivalAlerts;

  /// No description provided for @channelTripChanges.
  ///
  /// In en, this message translates to:
  /// **'Delays and cancellations'**
  String get channelTripChanges;

  /// Android notification channel for announcements the operator sends as a notification (server#136). Shown in the phone's notification settings.
  ///
  /// In en, this message translates to:
  /// **'News'**
  String get channelNews;

  /// No description provided for @alertShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get alertShow;

  /// No description provided for @postCategoryCancellation.
  ///
  /// In en, this message translates to:
  /// **'Cancellation'**
  String get postCategoryCancellation;

  /// No description provided for @postCategoryDelay.
  ///
  /// In en, this message translates to:
  /// **'Running late'**
  String get postCategoryDelay;

  /// No description provided for @postCategoryGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get postCategoryGeneral;

  /// No description provided for @postCategoryEvent.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get postCategoryEvent;

  /// No description provided for @newsCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get newsCategories;

  /// No description provided for @newsCategoriesNote.
  ///
  /// In en, this message translates to:
  /// **'Choose which announcements to show. This applies to the list on this phone only.'**
  String get newsCategoriesNote;

  /// No description provided for @newsHidden.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 announcement hidden} other{{count} announcements hidden}}'**
  String newsHidden(int count);

  /// No description provided for @calendarHolidaysHeader.
  ///
  /// In en, this message translates to:
  /// **'National holidays'**
  String get calendarHolidaysHeader;

  /// No description provided for @miniMapFollowHint.
  ///
  /// In en, this message translates to:
  /// **'Stops you follow can show on a small map, at most two per bus service.'**
  String get miniMapFollowHint;

  /// No description provided for @miniMapLimit.
  ///
  /// In en, this message translates to:
  /// **'No map for this stop. A small map shows at most two stops you follow per bus service; a place stays taken for 30 days after you unfollow a stop.'**
  String get miniMapLimit;

  /// No description provided for @liveTripsHeader.
  ///
  /// In en, this message translates to:
  /// **'Extra trips'**
  String get liveTripsHeader;

  /// No description provided for @liveTripVisibleUntil.
  ///
  /// In en, this message translates to:
  /// **'Shown until {time}'**
  String liveTripVisibleUntil(String time);

  /// No description provided for @liveTripNextStop.
  ///
  /// In en, this message translates to:
  /// **'Next: {stop}'**
  String liveTripNextStop(String stop);

  /// No description provided for @liveTripEnded.
  ///
  /// In en, this message translates to:
  /// **'An extra trip you followed is no longer shown'**
  String get liveTripEnded;

  /// No description provided for @liveTripGone.
  ///
  /// In en, this message translates to:
  /// **'This trip is no longer shown.'**
  String get liveTripGone;

  /// No description provided for @statusOnTime.
  ///
  /// In en, this message translates to:
  /// **'On time'**
  String get statusOnTime;

  /// No description provided for @statusDelayed.
  ///
  /// In en, this message translates to:
  /// **'A little late'**
  String get statusDelayed;

  /// No description provided for @statusArriving.
  ///
  /// In en, this message translates to:
  /// **'Arriving soon'**
  String get statusArriving;

  /// No description provided for @statusAtStop.
  ///
  /// In en, this message translates to:
  /// **'At the stop'**
  String get statusAtStop;

  /// No description provided for @statusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Position unknown'**
  String get statusUnknown;

  /// No description provided for @statusNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get statusNotStarted;

  /// No description provided for @etaInMinutes.
  ///
  /// In en, this message translates to:
  /// **'in {minutes} min'**
  String etaInMinutes(int minutes);

  /// No description provided for @etaDue.
  ///
  /// In en, this message translates to:
  /// **'Arriving now'**
  String get etaDue;

  /// No description provided for @etaArrivesAt.
  ///
  /// In en, this message translates to:
  /// **'Arrives at {stop} at {time}'**
  String etaArrivesAt(String stop, String time);

  /// No description provided for @etaDepartsAt.
  ///
  /// In en, this message translates to:
  /// **'Departs from {stop} at {time}'**
  String etaDepartsAt(String stop, String time);

  /// No description provided for @etaDepartDue.
  ///
  /// In en, this message translates to:
  /// **'Departing now'**
  String get etaDepartDue;

  /// No description provided for @etaArrivesAround.
  ///
  /// In en, this message translates to:
  /// **'Should reach {stop} around {time} (about {minutes} min late)'**
  String etaArrivesAround(String stop, String time, int minutes);

  /// No description provided for @arrivalDeparted.
  ///
  /// In en, this message translates to:
  /// **'Departed {time}'**
  String arrivalDeparted(String time);

  /// No description provided for @stopDeparted.
  ///
  /// In en, this message translates to:
  /// **'Departed'**
  String get stopDeparted;

  /// No description provided for @stopNextIn.
  ///
  /// In en, this message translates to:
  /// **'In about {minutes} min · {time}'**
  String stopNextIn(int minutes, String time);

  /// No description provided for @stopNextDue.
  ///
  /// In en, this message translates to:
  /// **'Arriving soon · {time}'**
  String stopNextDue(String time);

  /// No description provided for @stopNextDepartIn.
  ///
  /// In en, this message translates to:
  /// **'In about {minutes} min · Departs {time}'**
  String stopNextDepartIn(int minutes, String time);

  /// No description provided for @stopNextDepartSoon.
  ///
  /// In en, this message translates to:
  /// **'Departing soon · {time}'**
  String stopNextDepartSoon(String time);

  /// No description provided for @stopNextNowTimetable.
  ///
  /// In en, this message translates to:
  /// **'Due now · {time}'**
  String stopNextNowTimetable(String time);

  /// No description provided for @stopNextDepartNowTimetable.
  ///
  /// In en, this message translates to:
  /// **'Departing now · {time}'**
  String stopNextDepartNowTimetable(String time);

  /// No description provided for @stopNextTimetable.
  ///
  /// In en, this message translates to:
  /// **'{time} by the timetable'**
  String stopNextTimetable(String time);

  /// No description provided for @routeStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get routeStart;

  /// No description provided for @routeDestination.
  ///
  /// In en, this message translates to:
  /// **'Destination'**
  String get routeDestination;

  /// No description provided for @routeStartAndDestination.
  ///
  /// In en, this message translates to:
  /// **'Start and destination'**
  String get routeStartAndDestination;

  /// No description provided for @statusBetween.
  ///
  /// In en, this message translates to:
  /// **'Between {from} and {to}'**
  String statusBetween(String from, String to);

  /// No description provided for @statusBusAtStop.
  ///
  /// In en, this message translates to:
  /// **'At {stop}'**
  String statusBusAtStop(String stop);

  /// No description provided for @statusToFirst.
  ///
  /// In en, this message translates to:
  /// **'On the way to {stop}'**
  String statusToFirst(String stop);

  /// No description provided for @statusEtaTo.
  ///
  /// In en, this message translates to:
  /// **'{stop} in about {minutes} min'**
  String statusEtaTo(String stop, int minutes);

  /// No description provided for @statusEtaDue.
  ///
  /// In en, this message translates to:
  /// **'Arriving at {stop} soon'**
  String statusEtaDue(String stop);

  /// No description provided for @statusEtaDepartIn.
  ///
  /// In en, this message translates to:
  /// **'Departs from {stop} in about {minutes} min'**
  String statusEtaDepartIn(String stop, int minutes);

  /// No description provided for @statusEtaDepartSoon.
  ///
  /// In en, this message translates to:
  /// **'Departs from {stop} soon'**
  String statusEtaDepartSoon(String stop);

  /// No description provided for @statusLate.
  ///
  /// In en, this message translates to:
  /// **'Running about {minutes} min late'**
  String statusLate(int minutes);

  /// No description provided for @statusNoPosition.
  ///
  /// In en, this message translates to:
  /// **'Checking the bus position (no update for about {minutes} min). Times may change.'**
  String statusNoPosition(int minutes);

  /// No description provided for @statusBeforeStart.
  ///
  /// In en, this message translates to:
  /// **'Leaves at {time}'**
  String statusBeforeStart(String time);

  /// No description provided for @statusFinished.
  ///
  /// In en, this message translates to:
  /// **'This trip has ended'**
  String get statusFinished;

  /// No description provided for @statusCancelled.
  ///
  /// In en, this message translates to:
  /// **'This trip is cancelled'**
  String get statusCancelled;

  /// No description provided for @mapHide.
  ///
  /// In en, this message translates to:
  /// **'Hide map'**
  String get mapHide;

  /// No description provided for @mapShow.
  ///
  /// In en, this message translates to:
  /// **'Show map'**
  String get mapShow;

  /// No description provided for @mapFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Full-screen map'**
  String get mapFullscreen;

  /// No description provided for @mapExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Close full screen'**
  String get mapExitFullscreen;

  /// No description provided for @statusScheduledNoLive.
  ///
  /// In en, this message translates to:
  /// **'Scheduled to leave at {time}. No live information yet.'**
  String statusScheduledNoLive(String time);

  /// No description provided for @statusLeftLast.
  ///
  /// In en, this message translates to:
  /// **'Arrived at {stop}'**
  String statusLeftLast(String stop);

  /// No description provided for @mapFollowBus.
  ///
  /// In en, this message translates to:
  /// **'Follow the bus'**
  String get mapFollowBus;

  /// No description provided for @mapStopFollowing.
  ///
  /// In en, this message translates to:
  /// **'Stop following the bus'**
  String get mapStopFollowing;

  /// No description provided for @stopsHidden.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{… 1 more stop …} other{… {count} more stops …}}'**
  String stopsHidden(int count);

  /// No description provided for @listAllStops.
  ///
  /// In en, this message translates to:
  /// **'All stops'**
  String get listAllStops;

  /// No description provided for @listNearBus.
  ///
  /// In en, this message translates to:
  /// **'Near the bus only'**
  String get listNearBus;

  /// No description provided for @stopsHiddenShow.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 more stop} other{Show {count} more stops}}'**
  String stopsHiddenShow(int count);

  /// No description provided for @mapBackToBus.
  ///
  /// In en, this message translates to:
  /// **'Back to the bus'**
  String get mapBackToBus;

  /// No description provided for @stopArrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get stopArrived;

  /// No description provided for @arrivalArrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived {time}'**
  String arrivalArrived(String time);

  /// No description provided for @tripNextOn.
  ///
  /// In en, this message translates to:
  /// **'Next · {day} {time}'**
  String tripNextOn(String day, String time);

  /// No description provided for @dayTomorrow.
  ///
  /// In en, this message translates to:
  /// **'tomorrow'**
  String get dayTomorrow;

  /// No description provided for @publicOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening the bus times…'**
  String get publicOpening;

  /// No description provided for @publicEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'This bus is not shown here any more'**
  String get publicEndedTitle;

  /// No description provided for @publicEndedBody.
  ///
  /// In en, this message translates to:
  /// **'The code may be old, or the operator has stopped showing this bus. Please ask the operator for the current times.'**
  String get publicEndedBody;

  /// No description provided for @publicEndedContact.
  ///
  /// In en, this message translates to:
  /// **'Contact {operator}'**
  String publicEndedContact(String operator);

  /// No description provided for @publicLimitReached.
  ///
  /// In en, this message translates to:
  /// **'This phone already has many routes added. Remove one you no longer need in Settings, then scan again.'**
  String get publicLimitReached;

  /// No description provided for @publicRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Many routes were added in the last hour. Please scan again in an hour.'**
  String get publicRateLimited;

  /// No description provided for @publicNotChecked.
  ///
  /// In en, this message translates to:
  /// **'The bus times could not be opened. Please try again.'**
  String get publicNotChecked;

  /// No description provided for @backToHome.
  ///
  /// In en, this message translates to:
  /// **'Back to home'**
  String get backToHome;

  /// No description provided for @scanAgainTitle.
  ///
  /// In en, this message translates to:
  /// **'Scanned a code at a bus stop?'**
  String get scanAgainTitle;

  /// No description provided for @scanAgainBody.
  ///
  /// In en, this message translates to:
  /// **'Scan it again here to see when the bus comes, now and next time.'**
  String get scanAgainBody;

  /// No description provided for @scanAgainButton.
  ///
  /// In en, this message translates to:
  /// **'Scan the code again'**
  String get scanAgainButton;

  /// No description provided for @settingsPublicRoutes.
  ///
  /// In en, this message translates to:
  /// **'Routes you added'**
  String get settingsPublicRoutes;

  /// No description provided for @removeRoute.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeRoute;

  /// No description provided for @removeRouteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {route}?'**
  String removeRouteConfirmTitle(String route);

  /// No description provided for @removeRouteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Its {alerts, select, on{stops and alerts disappear} other{stops disappear}} from this phone. To add it again, scan its QR code. If you found it by searching, search for it again.'**
  String removeRouteConfirmBody(String alerts);

  /// No description provided for @followMore.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get followMore;

  /// No description provided for @followWhichBuses.
  ///
  /// In en, this message translates to:
  /// **'Which buses'**
  String get followWhichBuses;

  /// No description provided for @followBusesRoute.
  ///
  /// In en, this message translates to:
  /// **'Buses of {route}'**
  String followBusesRoute(String route);

  /// No description provided for @followBusesSeveral.
  ///
  /// In en, this message translates to:
  /// **'Some routes at this stop'**
  String get followBusesSeveral;

  /// No description provided for @followBusesAny.
  ///
  /// In en, this message translates to:
  /// **'Every bus at this stop'**
  String get followBusesAny;

  /// No description provided for @followBusesOne.
  ///
  /// In en, this message translates to:
  /// **'Only one bus'**
  String get followBusesOne;

  /// No description provided for @followPickRoute.
  ///
  /// In en, this message translates to:
  /// **'Choose at least one route.'**
  String get followPickRoute;

  /// No description provided for @followPickDeparture.
  ///
  /// In en, this message translates to:
  /// **'Choose the bus.'**
  String get followPickDeparture;

  /// No description provided for @followWhichDays.
  ///
  /// In en, this message translates to:
  /// **'Which days'**
  String get followWhichDays;

  /// No description provided for @followDaysService.
  ///
  /// In en, this message translates to:
  /// **'Every day the bus runs'**
  String get followDaysService;

  /// No description provided for @followDaysWeekdays.
  ///
  /// In en, this message translates to:
  /// **'Only on these days'**
  String get followDaysWeekdays;

  /// No description provided for @followDaysOnce.
  ///
  /// In en, this message translates to:
  /// **'Only once'**
  String get followDaysOnce;

  /// No description provided for @followDaysOnceOn.
  ///
  /// In en, this message translates to:
  /// **'Only on {date}'**
  String followDaysOnceOn(String date);

  /// No description provided for @followPickWeekday.
  ///
  /// In en, this message translates to:
  /// **'Choose at least one day.'**
  String get followPickWeekday;

  /// No description provided for @followPickDate.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get followPickDate;

  /// No description provided for @followWhichTrips.
  ///
  /// In en, this message translates to:
  /// **'Which trips'**
  String get followWhichTrips;

  /// No description provided for @followThisTripOnly.
  ///
  /// In en, this message translates to:
  /// **'Only this trip'**
  String get followThisTripOnly;

  /// No description provided for @followTeamTrips.
  ///
  /// In en, this message translates to:
  /// **'Every trip of {team} that stops here'**
  String followTeamTrips(String team);

  /// No description provided for @followTeamNote.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{You also get alerts for the next trips} other{You also follow the next trips}} of {team}, whenever they stop here.'**
  String followTeamNote(String team, String alerts);

  /// No description provided for @followSumTeam.
  ///
  /// In en, this message translates to:
  /// **'Trips of {team}'**
  String followSumTeam(String team);

  /// No description provided for @followSomeStop.
  ///
  /// In en, this message translates to:
  /// **'A stop you follow'**
  String get followSomeStop;

  /// No description provided for @followTeamStop.
  ///
  /// In en, this message translates to:
  /// **'A stop of {team}'**
  String followTeamStop(String team);

  /// No description provided for @noticeTeamEnded.
  ///
  /// In en, this message translates to:
  /// **'You are no longer in {team}. {alerts, select, on{Alerts for its trips at {stop} have stopped.} other{You no longer follow its trips at {stop}.}}'**
  String noticeTeamEnded(String team, String stop, String alerts);

  /// No description provided for @weekdayNames.
  ///
  /// In en, this message translates to:
  /// **'Mon,Tue,Wed,Thu,Fri,Sat,Sun'**
  String get weekdayNames;

  /// No description provided for @followAddAnother.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Add another alert for this stop} other{Follow other buses at this stop}}'**
  String followAddAnother(String alerts);

  /// No description provided for @followSumSep.
  ///
  /// In en, this message translates to:
  /// **' · '**
  String get followSumSep;

  /// No description provided for @followSumAny.
  ///
  /// In en, this message translates to:
  /// **'Any bus'**
  String get followSumAny;

  /// No description provided for @followSumTrip.
  ///
  /// In en, this message translates to:
  /// **'Bus at {time}'**
  String followSumTrip(String time);

  /// No description provided for @followSumDaily.
  ///
  /// In en, this message translates to:
  /// **'Every day'**
  String get followSumDaily;

  /// No description provided for @followSumWeekdays.
  ///
  /// In en, this message translates to:
  /// **'Weekdays'**
  String get followSumWeekdays;

  /// No description provided for @followSumWeekend.
  ///
  /// In en, this message translates to:
  /// **'Weekends'**
  String get followSumWeekend;

  /// No description provided for @followSumOnce.
  ///
  /// In en, this message translates to:
  /// **'{date} only'**
  String followSumOnce(String date);

  /// No description provided for @followSumMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min before'**
  String followSumMinutes(int count);

  /// No description provided for @followSumStops.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 stop before} other{{count} stops before}}'**
  String followSumStops(int count);

  /// No description provided for @noticeStopRemoved.
  ///
  /// In en, this message translates to:
  /// **'{stop} is no longer a bus stop. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeStopRemoved(String stop, String alerts);

  /// No description provided for @noticeRouteEnded.
  ///
  /// In en, this message translates to:
  /// **'{route} no longer stops at {stop}. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeRouteEnded(String route, String stop, String alerts);

  /// No description provided for @noticeRouteNarrowed.
  ///
  /// In en, this message translates to:
  /// **'{route} no longer stops at {stop}. {alerts, select, on{Alerts for your other routes go on.} other{You still follow your other routes.}}'**
  String noticeRouteNarrowed(String route, String stop, String alerts);

  /// No description provided for @noticeTripEnded.
  ///
  /// In en, this message translates to:
  /// **'The {time} bus at {stop} no longer runs. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeTripEnded(String stop, String time, String alerts);

  /// No description provided for @noticeTripEndedNoTime.
  ///
  /// In en, this message translates to:
  /// **'Your bus at {stop} no longer runs. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeTripEndedNoTime(String stop, String alerts);

  /// No description provided for @noticeMoved.
  ///
  /// In en, this message translates to:
  /// **'There is a new timetable. Your {from} bus at {stop} now comes at {to}. {alerts, select, on{Your alerts continue for the {to} bus.} other{You now follow the {to} bus.}}'**
  String noticeMoved(String stop, String from, String to, String alerts);

  /// No description provided for @noticeMovedSameTime.
  ///
  /// In en, this message translates to:
  /// **'There is a new timetable. {alerts, select, on{Your alerts for the {time} bus at {stop} continue as before.} other{You still follow the {time} bus at {stop}.}}'**
  String noticeMovedSameTime(String stop, String time, String alerts);

  /// No description provided for @noticeMovedNoTime.
  ///
  /// In en, this message translates to:
  /// **'There is a new timetable. {alerts, select, on{Your alerts for {stop} continue with the bus at the new time.} other{At {stop} you now follow the bus at the new time.}}'**
  String noticeMovedNoTime(String stop, String alerts);

  /// No description provided for @noticeNearby.
  ///
  /// In en, this message translates to:
  /// **'Follow {stop} nearby'**
  String noticeNearby(String stop);

  /// No description provided for @noticeClose.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get noticeClose;

  /// No description provided for @noticeRoutesEndedNoName.
  ///
  /// In en, this message translates to:
  /// **'The routes you chose no longer stop at {stop}. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeRoutesEndedNoName(String stop, String alerts);

  /// No description provided for @noticeRoutesNarrowedNoName.
  ///
  /// In en, this message translates to:
  /// **'Some routes you chose no longer stop at {stop}. {alerts, select, on{Alerts for your other routes go on.} other{You still follow your other routes.}}'**
  String noticeRoutesNarrowedNoName(String stop, String alerts);

  /// No description provided for @noticeTripSkips.
  ///
  /// In en, this message translates to:
  /// **'The bus leaving at {time} no longer stops at {stop}. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeTripSkips(String stop, String time, String alerts);

  /// No description provided for @noticeTripSkipsNoTime.
  ///
  /// In en, this message translates to:
  /// **'Your bus no longer stops at {stop}. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeTripSkipsNoTime(String stop, String alerts);

  /// No description provided for @noticeNoAccess.
  ///
  /// In en, this message translates to:
  /// **'The route at {stop} is no longer shown on this phone. {alerts, select, on{Alerts for this stop have stopped.} other{This entry was removed from your stops.}}'**
  String noticeNoAccess(String stop, String alerts);

  /// No description provided for @followTripGone.
  ///
  /// In en, this message translates to:
  /// **'This bus is no longer on the timetable. Choose another one.'**
  String get followTripGone;

  /// No description provided for @followNoBusThatDay.
  ///
  /// In en, this message translates to:
  /// **'No bus comes on that day.'**
  String get followNoBusThatDay;

  /// No description provided for @followNoTimetableYet.
  ///
  /// In en, this message translates to:
  /// **'There is no timetable for that day yet.'**
  String get followNoTimetableYet;

  /// No description provided for @followDepartureNight.
  ///
  /// In en, this message translates to:
  /// **'night after'**
  String get followDepartureNight;

  /// No description provided for @followDepartureNext.
  ///
  /// In en, this message translates to:
  /// **'next: {date}'**
  String followDepartureNext(String date);

  /// No description provided for @followDepartureSomeDays.
  ///
  /// In en, this message translates to:
  /// **'Some days only'**
  String get followDepartureSomeDays;

  /// No description provided for @followDepartureFrom.
  ///
  /// In en, this message translates to:
  /// **'from {date}'**
  String followDepartureFrom(String date);

  /// No description provided for @stopServedFrom.
  ///
  /// In en, this message translates to:
  /// **'Buses stop here from {date}'**
  String stopServedFrom(String date);

  /// No description provided for @timetableFrom.
  ///
  /// In en, this message translates to:
  /// **'This timetable starts on {date}'**
  String timetableFrom(String date);

  /// No description provided for @noticeSomeStop.
  ///
  /// In en, this message translates to:
  /// **'a stop you follow'**
  String get noticeSomeStop;

  /// No description provided for @findQuestion.
  ///
  /// In en, this message translates to:
  /// **'Where do you want to go?'**
  String get findQuestion;

  /// No description provided for @findField.
  ///
  /// In en, this message translates to:
  /// **'Search a stop name'**
  String get findField;

  /// No description provided for @findPrivacy.
  ///
  /// In en, this message translates to:
  /// **'The timetables of whole prefectures are kept on this phone and searched here. What you type and your position are not sent to Buspilot.'**
  String get findPrivacy;

  /// No description provided for @findDestinationTitle.
  ///
  /// In en, this message translates to:
  /// **'Where to?'**
  String get findDestinationTitle;

  /// No description provided for @findStartTitle.
  ///
  /// In en, this message translates to:
  /// **'Where do you get on?'**
  String get findStartTitle;

  /// No description provided for @findStartIntro.
  ///
  /// In en, this message translates to:
  /// **'Going to “{stop}”: choose the stop where you get on'**
  String findStartIntro(String stop);

  /// No description provided for @findFromIntro.
  ///
  /// In en, this message translates to:
  /// **'Getting on at “{stop}”: choose where you want to go'**
  String findFromIntro(String stop);

  /// No description provided for @findHint.
  ///
  /// In en, this message translates to:
  /// **'Stop name in kanji, kana or romaji'**
  String get findHint;

  /// No description provided for @findNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No stop matches “{query}”.'**
  String findNoMatch(String query);

  /// No description provided for @findInvitedNote.
  ///
  /// In en, this message translates to:
  /// **'Buses you joined with an invite code are never shown in search.'**
  String get findInvitedNote;

  /// No description provided for @findPoles.
  ///
  /// In en, this message translates to:
  /// **'{count} poles'**
  String findPoles(int count);

  /// No description provided for @findTimetableButton.
  ///
  /// In en, this message translates to:
  /// **'Timetable'**
  String get findTimetableButton;

  /// No description provided for @timetableBadge.
  ///
  /// In en, this message translates to:
  /// **'Timetable'**
  String get timetableBadge;

  /// No description provided for @timetableIn.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min by the timetable'**
  String timetableIn(int minutes);

  /// No description provided for @timetableNow.
  ///
  /// In en, this message translates to:
  /// **'Now by the timetable'**
  String get timetableNow;

  /// No description provided for @timetableNote.
  ///
  /// In en, this message translates to:
  /// **'No expected times have come in, so you see the planned times. A bus shown as a ring on the map is an estimate from the timetable; delays are not known.'**
  String get timetableNote;

  /// No description provided for @rideDepart.
  ///
  /// In en, this message translates to:
  /// **'{time} dep.'**
  String rideDepart(String time);

  /// No description provided for @rideArrive.
  ///
  /// In en, this message translates to:
  /// **'{time} arr. {stop}'**
  String rideArrive(String time, String stop);

  /// No description provided for @rideFrom.
  ///
  /// In en, this message translates to:
  /// **'from {stop}'**
  String rideFrom(String stop);

  /// No description provided for @rideNextStop.
  ///
  /// In en, this message translates to:
  /// **'Next stop: {stop}'**
  String rideNextStop(String stop);

  /// No description provided for @rideToward.
  ///
  /// In en, this message translates to:
  /// **'To {headsign}'**
  String rideToward(String headsign);

  /// No description provided for @rideStopsBetween.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No stops in between} =1{1 stop in between} other{{count} stops in between}} · {minutes} min'**
  String rideStopsBetween(int count, int minutes);

  /// No description provided for @fareAdult.
  ///
  /// In en, this message translates to:
  /// **'Fare: ¥{yen} (adult)'**
  String fareAdult(String yen);

  /// No description provided for @fareFree.
  ///
  /// In en, this message translates to:
  /// **'Fare: free'**
  String get fareFree;

  /// No description provided for @rideLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get rideLater;

  /// No description provided for @rideNoMoreToday.
  ///
  /// In en, this message translates to:
  /// **'No more buses today.'**
  String get rideNoMoreToday;

  /// No description provided for @rideTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get rideTomorrow;

  /// No description provided for @rideNone.
  ///
  /// In en, this message translates to:
  /// **'No bus goes between these two stops in the next day, not even with one change.'**
  String get rideNone;

  /// No description provided for @rideReturn.
  ///
  /// In en, this message translates to:
  /// **'Find the way back'**
  String get rideReturn;

  /// No description provided for @rideBoard.
  ///
  /// In en, this message translates to:
  /// **'Get on'**
  String get rideBoard;

  /// No description provided for @rideAlight.
  ///
  /// In en, this message translates to:
  /// **'Get off'**
  String get rideAlight;

  /// No description provided for @rideDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'This bus'**
  String get rideDetailTitle;

  /// No description provided for @stopDepartures.
  ///
  /// In en, this message translates to:
  /// **'Next buses'**
  String get stopDepartures;

  /// No description provided for @stopNoDepartures.
  ///
  /// In en, this message translates to:
  /// **'No bus leaves here in the next day.'**
  String get stopNoDepartures;

  /// No description provided for @stopFindFromHere.
  ///
  /// In en, this message translates to:
  /// **'Find a destination from here'**
  String get stopFindFromHere;

  /// No description provided for @dataTitle.
  ///
  /// In en, this message translates to:
  /// **'Timetable data'**
  String get dataTitle;

  /// No description provided for @dataIntro.
  ///
  /// In en, this message translates to:
  /// **'Timetables of bus operators and towns. Where it says \"Timetable only\", live positions are not included.'**
  String get dataIntro;

  /// No description provided for @dataValid.
  ///
  /// In en, this message translates to:
  /// **'Timetables for {from} to {to}'**
  String dataValid(String from, String to);

  /// No description provided for @dataAsOf.
  ///
  /// In en, this message translates to:
  /// **'As of {date}'**
  String dataAsOf(String date);

  /// No description provided for @dataTimetableOnly.
  ///
  /// In en, this message translates to:
  /// **'Timetable only'**
  String get dataTimetableOnly;

  /// No description provided for @dataLicence.
  ///
  /// In en, this message translates to:
  /// **'Licence: {licence}'**
  String dataLicence(String licence);

  /// No description provided for @dataChecked.
  ///
  /// In en, this message translates to:
  /// **'Checked for new timetables at {time}'**
  String dataChecked(String time);

  /// No description provided for @dataNone.
  ///
  /// In en, this message translates to:
  /// **'No timetable data on this phone yet.'**
  String get dataNone;

  /// No description provided for @openDataTitle.
  ///
  /// In en, this message translates to:
  /// **'About the timetable data'**
  String get openDataTitle;

  /// No description provided for @openDataPublisher.
  ///
  /// In en, this message translates to:
  /// **'Published by {publisher}'**
  String openDataPublisher(String publisher);

  /// No description provided for @openDataFeed.
  ///
  /// In en, this message translates to:
  /// **'Timetable data: {name}'**
  String openDataFeed(String name);

  /// No description provided for @openDataAsOf.
  ///
  /// In en, this message translates to:
  /// **'Timetable as of {date}'**
  String openDataAsOf(String date);

  /// No description provided for @openDataObtained.
  ///
  /// In en, this message translates to:
  /// **'Fetched by Buspilot on {date}'**
  String openDataObtained(String date);

  /// No description provided for @openDataSource.
  ///
  /// In en, this message translates to:
  /// **'From the {provider}'**
  String openDataSource(String provider);

  /// No description provided for @openDataOdpt.
  ///
  /// In en, this message translates to:
  /// **'This data is provided by the Public Transportation Open Data Center. It is based on the bus operator\'s data but may not be accurate or complete. Please don\'t ask the bus operator about it; use the contact below.'**
  String get openDataOdpt;

  /// No description provided for @openDataNote.
  ///
  /// In en, this message translates to:
  /// **'Timetables change. This one may contain mistakes or be out of date, and we can\'t guarantee that it is accurate.'**
  String get openDataNote;

  /// No description provided for @openDataContact.
  ///
  /// In en, this message translates to:
  /// **'Questions about this data: {address}'**
  String openDataContact(String address);

  /// No description provided for @attributionSource.
  ///
  /// In en, this message translates to:
  /// **'From the {provider}. {processedBy}.'**
  String attributionSource(String provider, String processedBy);

  /// No description provided for @homeInviteTitle.
  ///
  /// In en, this message translates to:
  /// **'Have an invite code?'**
  String get homeInviteTitle;

  /// No description provided for @transferIntro.
  ///
  /// In en, this message translates to:
  /// **'No bus goes directly. With one change:'**
  String get transferIntro;

  /// No description provided for @transferAt.
  ///
  /// In en, this message translates to:
  /// **'Change at {stop} · wait {minutes} min'**
  String transferAt(String stop, int minutes);

  /// No description provided for @transferOtherPole.
  ///
  /// In en, this message translates to:
  /// **'The next bus leaves from another pole with the same name.'**
  String get transferOtherPole;

  /// No description provided for @transferTotal.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min in all'**
  String transferTotal(int minutes);

  /// No description provided for @findFollow.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Remind me before this bus} other{Add this bus to home}}'**
  String findFollow(String alerts);

  /// No description provided for @findFollowThisBus.
  ///
  /// In en, this message translates to:
  /// **'Only this bus ({time} dep.)'**
  String findFollowThisBus(String time);

  /// No description provided for @findFollowRoute.
  ///
  /// In en, this message translates to:
  /// **'Every bus of {route} at this stop'**
  String findFollowRoute(String route);

  /// No description provided for @findFollowWhen.
  ///
  /// In en, this message translates to:
  /// **'When to tell you'**
  String get findFollowWhen;

  /// No description provided for @findFollowWeekdays.
  ///
  /// In en, this message translates to:
  /// **'Monday to Friday'**
  String get findFollowWeekdays;

  /// No description provided for @timetableNoteRide.
  ///
  /// In en, this message translates to:
  /// **'Times are as planned. When the bus is on its way, you see here whether it is on time.'**
  String get timetableNoteRide;

  /// No description provided for @timetableNoteTap.
  ///
  /// In en, this message translates to:
  /// **'Times are as planned. Some buses send their position: tap a bus to see whether it is on time.'**
  String get timetableNoteTap;

  /// No description provided for @rideNoSignal.
  ///
  /// In en, this message translates to:
  /// **'We can\'t tell right now when the bus comes. Times are as planned.'**
  String get rideNoSignal;

  /// No description provided for @rideTimesPlanned.
  ///
  /// In en, this message translates to:
  /// **'The times below are as planned.'**
  String get rideTimesPlanned;

  /// No description provided for @rideMap.
  ///
  /// In en, this message translates to:
  /// **'See the bus on the map'**
  String get rideMap;

  /// No description provided for @foundRouteAdds.
  ///
  /// In en, this message translates to:
  /// **'This adds the route to the app. You can remove it in Settings.'**
  String get foundRouteAdds;

  /// No description provided for @foundRouteEnded.
  ///
  /// In en, this message translates to:
  /// **'This route is not shown in Buspilot any more.'**
  String get foundRouteEnded;

  /// No description provided for @foundRouteLimit.
  ///
  /// In en, this message translates to:
  /// **'This phone already has many routes added. Remove one you no longer need in Settings, then try again.'**
  String get foundRouteLimit;

  /// No description provided for @foundRouteWait.
  ///
  /// In en, this message translates to:
  /// **'Many routes were added in the last hour. Please try again in an hour.'**
  String get foundRouteWait;

  /// No description provided for @findFollowLive.
  ///
  /// In en, this message translates to:
  /// **'Alerts go by where the bus really is. If it is late, the alert comes later too.'**
  String get findFollowLive;

  /// No description provided for @dataOffice.
  ///
  /// In en, this message translates to:
  /// **'The operator enters this timetable in Buspilot. You can also see where its buses are.'**
  String get dataOffice;

  /// No description provided for @rideNoConnection.
  ///
  /// In en, this message translates to:
  /// **'Whether the bus is on time can\'t be loaded right now. Times are as planned.'**
  String get rideNoConnection;

  /// No description provided for @rideNoNews.
  ///
  /// In en, this message translates to:
  /// **'Nothing has come from this bus yet. Times are as planned.'**
  String get rideNoNews;

  /// No description provided for @rideTimeOver.
  ///
  /// In en, this message translates to:
  /// **'By the timetable, this bus\'s trip is over. Times are as planned.'**
  String get rideTimeOver;

  /// No description provided for @findFollowTimetable.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{This is a timetable without live data: you are told by the planned time, and delays are not known.} other{This is a timetable without live data: delays are not known.}}'**
  String findFollowTimetable(String alerts);

  /// No description provided for @findFollowPublisher.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{While the bus company sends live information, you are told by the expected time. Otherwise you are told by the planned time.} other{While the bus company sends live information, delays are shown, too.}}'**
  String findFollowPublisher(String alerts);

  /// No description provided for @stopLiveNote.
  ///
  /// In en, this message translates to:
  /// **'Times marked with the live sign come from the bus company and include delays. The other times are as planned.'**
  String get stopLiveNote;

  /// No description provided for @publisherNotice.
  ///
  /// In en, this message translates to:
  /// **'Notice from the bus company'**
  String get publisherNotice;

  /// No description provided for @publisherNoticeInJapanese.
  ///
  /// In en, this message translates to:
  /// **'Notice from the bus company (in Japanese)'**
  String get publisherNoticeInJapanese;

  /// No description provided for @publisherNoticeSomeBuses.
  ///
  /// In en, this message translates to:
  /// **'About some of the buses on this route'**
  String get publisherNoticeSomeBuses;

  /// No description provided for @publisherNoticeMore.
  ///
  /// In en, this message translates to:
  /// **'Read all'**
  String get publisherNoticeMore;

  /// No description provided for @publisherNoticeLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get publisherNoticeLess;

  /// No description provided for @publisherNoticeLink.
  ///
  /// In en, this message translates to:
  /// **'Read more on {site}'**
  String publisherNoticeLink(String site);

  /// No description provided for @stopSkipped.
  ///
  /// In en, this message translates to:
  /// **'Does not stop here'**
  String get stopSkipped;

  /// No description provided for @arrivalSkipped.
  ///
  /// In en, this message translates to:
  /// **'Does not stop here ({time})'**
  String arrivalSkipped(String time);

  /// No description provided for @rideSkipped.
  ///
  /// In en, this message translates to:
  /// **'This bus does not stop at {stop}'**
  String rideSkipped(String stop);

  /// No description provided for @findFollowSave.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Notify me} other{Add to home}}'**
  String findFollowSave(String alerts);

  /// No description provided for @findFollowSaved.
  ///
  /// In en, this message translates to:
  /// **'Added to home'**
  String get findFollowSaved;

  /// No description provided for @findFollowExisting.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{You already get alerts for this bus here.} other{This bus is already on home.}}'**
  String findFollowExisting(String alerts);

  /// No description provided for @nearbyTitle.
  ///
  /// In en, this message translates to:
  /// **'Stops near you'**
  String get nearbyTitle;

  /// No description provided for @nearbyUsePosition.
  ///
  /// In en, this message translates to:
  /// **'Use my position'**
  String get nearbyUsePosition;

  /// No description provided for @nearbyFinding.
  ///
  /// In en, this message translates to:
  /// **'Finding your position…'**
  String get nearbyFinding;

  /// No description provided for @nearbyNoFix.
  ///
  /// In en, this message translates to:
  /// **'Your position could not be found just now. Pick a stop on the map, or search by name.'**
  String get nearbyNoFix;

  /// No description provided for @nearbyApproximate.
  ///
  /// In en, this message translates to:
  /// **'Your position is approximate, so the distances may be off.'**
  String get nearbyApproximate;

  /// No description provided for @nearbyNoPosition.
  ///
  /// In en, this message translates to:
  /// **'Your position is not known. Pick a stop on the map, or search by name. To use your position, allow location for Buspilot in the phone settings.'**
  String get nearbyNoPosition;

  /// No description provided for @nearbyPickOnMap.
  ///
  /// In en, this message translates to:
  /// **'Tap a stop on the map to see its next buses.'**
  String get nearbyPickOnMap;

  /// No description provided for @nearbyDistance.
  ///
  /// In en, this message translates to:
  /// **'{metres} m · about {minutes} min on foot'**
  String nearbyDistance(int metres, int minutes);

  /// No description provided for @nearbyNone.
  ///
  /// In en, this message translates to:
  /// **'No stop within 2 km of you.'**
  String get nearbyNone;

  /// No description provided for @findFollowTitle.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Bus alert} other{Show on home}}'**
  String findFollowTitle(String alerts);

  /// No description provided for @findReminderSet.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Reminder set for this bus (change or remove)} other{This bus is on home (change or remove)}}'**
  String findReminderSet(String alerts);

  /// No description provided for @findReminderPaused.
  ///
  /// In en, this message translates to:
  /// **'Reminder for this bus is paused (change or remove)'**
  String get findReminderPaused;

  /// No description provided for @statusDeparting.
  ///
  /// In en, this message translates to:
  /// **'Departing soon'**
  String get statusDeparting;

  /// No description provided for @etaDepartsAround.
  ///
  /// In en, this message translates to:
  /// **'Should leave {stop} around {time} (about {minutes} min late)'**
  String etaDepartsAround(String stop, String time, int minutes);

  /// No description provided for @arrivalLastTimetable.
  ///
  /// In en, this message translates to:
  /// **'Last bus today: {time} by the timetable'**
  String arrivalLastTimetable(String time);

  /// No description provided for @arrivalLastArrTimetable.
  ///
  /// In en, this message translates to:
  /// **'Last bus today: arr. {time} by the timetable'**
  String arrivalLastArrTimetable(String time);

  /// No description provided for @stopNextInTimetable.
  ///
  /// In en, this message translates to:
  /// **'In {minutes} min · {time}'**
  String stopNextInTimetable(int minutes, String time);

  /// No description provided for @stopNextDepartInTimetable.
  ///
  /// In en, this message translates to:
  /// **'In {minutes} min · Departs {time}'**
  String stopNextDepartInTimetable(int minutes, String time);

  /// No description provided for @statusTimetableOver.
  ///
  /// In en, this message translates to:
  /// **'Last stop: arr. {time}'**
  String statusTimetableOver(String time);

  /// No description provided for @timetableAbout.
  ///
  /// In en, this message translates to:
  /// **'About the timetable'**
  String get timetableAbout;

  /// No description provided for @statusTimetableBetween.
  ///
  /// In en, this message translates to:
  /// **'Between {from} and {to} now (estimate)'**
  String statusTimetableBetween(String from, String to);

  /// No description provided for @statusTimetableAtStop.
  ///
  /// In en, this message translates to:
  /// **'At {stop} now (estimate)'**
  String statusTimetableAtStop(String stop);

  /// No description provided for @statusTimetableEtaTo.
  ///
  /// In en, this message translates to:
  /// **'{stop} in {minutes} min'**
  String statusTimetableEtaTo(String stop, int minutes);

  /// No description provided for @statusTimetableDue.
  ///
  /// In en, this message translates to:
  /// **'{stop} due now'**
  String statusTimetableDue(String stop);

  /// No description provided for @statusTimetableDepartSoon.
  ///
  /// In en, this message translates to:
  /// **'Departing {stop} now'**
  String statusTimetableDepartSoon(String stop);

  /// No description provided for @mapEstimateLabel.
  ///
  /// In en, this message translates to:
  /// **'Timetable position (estimate)'**
  String get mapEstimateLabel;

  /// No description provided for @tripLine.
  ///
  /// In en, this message translates to:
  /// **'{state} · {trip}'**
  String tripLine(String state, String trip);

  /// No description provided for @tripOf.
  ///
  /// In en, this message translates to:
  /// **'{time} trip'**
  String tripOf(String time);

  /// No description provided for @tripStartsIn.
  ///
  /// In en, this message translates to:
  /// **'in {minutes} min'**
  String tripStartsIn(int minutes);

  /// No description provided for @patternsTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose where the bus goes'**
  String get patternsTitle;

  /// Under the shown way of a route (first → last stop); opens the list of the others (rider-app#231).
  ///
  /// In en, this message translates to:
  /// **'Other ways this route runs ({count})'**
  String patternsOther(int count);

  /// No description provided for @patternVia.
  ///
  /// In en, this message translates to:
  /// **'Via {stop}'**
  String patternVia(String stop);

  /// No description provided for @patternNotVia.
  ///
  /// In en, this message translates to:
  /// **'Does not stop at {stop}'**
  String patternNotVia(String stop);

  /// Same stops in another order, e.g. a loop the other way round.
  ///
  /// In en, this message translates to:
  /// **'{first} first, then {then}'**
  String patternOrder(String first, String then);

  /// No description provided for @patternTimes.
  ///
  /// In en, this message translates to:
  /// **'Stops at {stop} {count, plural, =1{once} =2{twice} other{{count} times}}'**
  String patternTimes(String stop, int count);

  /// Last resort when no stop tells two ways of a route apart.
  ///
  /// In en, this message translates to:
  /// **'No. {number}'**
  String patternNumber(int number);

  /// No description provided for @tripsToday.
  ///
  /// In en, this message translates to:
  /// **'Today\'s trips'**
  String get tripsToday;

  /// No description provided for @tripsFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished ({count})'**
  String tripsFinished(int count);

  /// No description provided for @tripShown.
  ///
  /// In en, this message translates to:
  /// **'Shown'**
  String get tripShown;

  /// No description provided for @otherTripsShort.
  ///
  /// In en, this message translates to:
  /// **'Other trips'**
  String get otherTripsShort;

  /// No description provided for @liveBadge.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get liveBadge;

  /// No description provided for @liveAbout.
  ///
  /// In en, this message translates to:
  /// **'About live times'**
  String get liveAbout;

  /// No description provided for @liveNote.
  ///
  /// In en, this message translates to:
  /// **'Shows where the bus is and its times as the bus sends them, delays included.'**
  String get liveNote;

  /// No description provided for @stopFollowed.
  ///
  /// In en, this message translates to:
  /// **'{alerts, select, on{Followed stop, alerts on} other{Followed stop}}'**
  String stopFollowed(String alerts);

  /// No description provided for @stopFollowedPaused.
  ///
  /// In en, this message translates to:
  /// **'Followed stop, alerts paused'**
  String get stopFollowedPaused;

  /// No description provided for @tripStateRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get tripStateRunning;

  /// Above the Cloudflare Turnstile box on first start, shown only when Cloudflare asks the person to tick it (server#10).
  ///
  /// In en, this message translates to:
  /// **'Please tick the box so we know you are not a robot.'**
  String get captchaHint;

  /// No description provided for @areaSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Getting timetables'**
  String get areaSetupTitle;

  /// No description provided for @areaLocating.
  ///
  /// In en, this message translates to:
  /// **'Finding the prefecture you are in…'**
  String get areaLocating;

  /// No description provided for @areaLoading.
  ///
  /// In en, this message translates to:
  /// **'Getting the timetables of {names} ({size})…'**
  String areaLoading(String names, String size);

  /// No description provided for @areaSetupNote.
  ///
  /// In en, this message translates to:
  /// **'To find buses, the timetables of the prefecture you are in are kept on this phone, and near a border those of the next one too. Your position is only used on this phone and is not sent to Buspilot.'**
  String get areaSetupNote;

  /// No description provided for @areaPickMyself.
  ///
  /// In en, this message translates to:
  /// **'Choose a prefecture myself'**
  String get areaPickMyself;

  /// No description provided for @areaPickTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose prefectures'**
  String get areaPickTitle;

  /// No description provided for @areaPickIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose the prefectures where you want to find buses. Their timetables are kept on this phone.'**
  String get areaPickIntro;

  /// No description provided for @areaNoPosition.
  ///
  /// In en, this message translates to:
  /// **'Your position is not known, so please choose from the list. The timetables are kept on this phone.'**
  String get areaNoPosition;

  /// No description provided for @areaNoneNear.
  ///
  /// In en, this message translates to:
  /// **'There are no timetables near you yet. You can choose other prefectures from the list.'**
  String get areaNoneNear;

  /// No description provided for @areaBusy.
  ///
  /// In en, this message translates to:
  /// **'The server is busy right now. The app tries again by itself in a little while.'**
  String get areaBusy;

  /// No description provided for @areaFailed.
  ///
  /// In en, this message translates to:
  /// **'The timetables could not be downloaded. Please try again where the signal is better.'**
  String get areaFailed;

  /// No description provided for @areaOnPhone.
  ///
  /// In en, this message translates to:
  /// **'On this phone'**
  String get areaOnPhone;

  /// No description provided for @areaFollowed.
  ///
  /// In en, this message translates to:
  /// **'Kept for the stops and routes you added'**
  String get areaFollowed;

  /// No description provided for @areaContinue.
  ///
  /// In en, this message translates to:
  /// **'Find a bus'**
  String get areaContinue;

  /// No description provided for @areaMore.
  ///
  /// In en, this message translates to:
  /// **'Look in other prefectures too'**
  String get areaMore;

  /// No description provided for @areaSize.
  ///
  /// In en, this message translates to:
  /// **'{mb} MB'**
  String areaSize(String mb);

  /// Between names in a list, e.g. prefectures.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get listSeparator;

  /// No description provided for @statusLeft.
  ///
  /// In en, this message translates to:
  /// **'Left {stop}'**
  String statusLeft(String stop);

  /// No description provided for @statusPassed.
  ///
  /// In en, this message translates to:
  /// **'Passed {stop}'**
  String statusPassed(String stop);

  /// No description provided for @anyOrderHeader.
  ///
  /// In en, this message translates to:
  /// **'In any order'**
  String get anyOrderHeader;

  /// No description provided for @anyOrderOpen.
  ///
  /// In en, this message translates to:
  /// **'The order of the last stops is still open'**
  String get anyOrderOpen;

  /// No description provided for @anyOrderHint.
  ///
  /// In en, this message translates to:
  /// **'The arrival time shows once the bus is on its way to this stop.'**
  String get anyOrderHint;

  /// No description provided for @anyOrderPlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned {time}'**
  String anyOrderPlanned(String time);

  /// No description provided for @arrivalNoTimeYet.
  ///
  /// In en, this message translates to:
  /// **'Arrival time not known yet'**
  String get arrivalNoTimeYet;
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
      <String>['en', 'ja'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
