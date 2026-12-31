// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Buspilot';

  @override
  String get languageTitle => 'Choose your language';

  @override
  String get languageFollowPhone => 'Phone setting';

  @override
  String get continueButton => 'Continue';

  @override
  String get joinTitle => 'Join a bus service';

  @override
  String get joinIntro =>
      'Enter the invite code from your school, club or hotel, or scan its QR code. No name, email or phone number needed.';

  @override
  String get inviteCodeLabel => 'Invite code';

  @override
  String get joinButton => 'Join';

  @override
  String get scanQrButton => 'Scan QR code';

  @override
  String get scanHint => 'Point the camera at the QR code.';

  @override
  String get scanNotInvite => 'This QR code is not for Buspilot.';

  @override
  String get cameraUnavailable =>
      'The camera is not available. Allow camera access in the phone settings, or type the code instead.';

  @override
  String joinJoined(String operator) {
    return 'Joined $operator';
  }

  @override
  String joinAlreadyMember(String operator) {
    return 'You already follow $operator';
  }

  @override
  String get joinInvalid => 'This code is not valid. Check it and try again.';

  @override
  String get joinRevoked =>
      'This operator\'s buses are no longer shown. To continue, ask the operator for a new invitation.';

  @override
  String get joinRateLimited =>
      'Too many attempts. Please try again in an hour.';

  @override
  String get joinNotACode =>
      'This does not look like an invite code. Check it and try again.';

  @override
  String get joinNotChecked =>
      'The code could not be checked. Please try again.';

  @override
  String get offlineError => 'No connection. Try again when you are online.';

  @override
  String get genericError => 'Something went wrong. Please try again.';

  @override
  String limitFollows(int max) {
    return 'This phone follows $max stops and buses, the most it can. Stop following one to add another.';
  }

  @override
  String limitRoutesPerFollow(int max) {
    return 'One follow can have at most $max routes. Choose fewer routes.';
  }

  @override
  String get limitTrigger =>
      'This alert would come too early. Choose one that comes later.';

  @override
  String get limitGeneric =>
      'This is more than Buspilot can save. Remove something you no longer need and try again.';

  @override
  String get myStops => 'My stops today';

  @override
  String get routesHeader => 'Routes';

  @override
  String get addService => 'Add service';

  @override
  String get homeEmptyTitle => 'No bus services yet';

  @override
  String get homeEmptyBody =>
      'Join with the invite code from your school, club or hotel to see when your bus comes.';

  @override
  String get homeNoStopsTitle => 'Follow your stop';

  @override
  String get homeNoStopsBody =>
      'Open a route below and tap your stop. Its next arrival then appears here.';

  @override
  String asOf(String time) {
    return 'As of $time';
  }

  @override
  String offlineAsOf(String time) {
    return 'Offline · as of $time';
  }

  @override
  String notUpdatedAsOf(String time) {
    return 'Not updated · as of $time';
  }

  @override
  String arrivalScheduled(String time) {
    return '$time · scheduled';
  }

  @override
  String arrivalInMinutes(int minutes, String time) {
    return '$time · in $minutes min';
  }

  @override
  String arrivalDue(String time) {
    return '$time · arriving soon';
  }

  @override
  String arrivalDueTimetable(String time) {
    return '$time · now by the timetable';
  }

  @override
  String arrivalDepartsScheduled(String time) {
    return 'Departs $time · scheduled';
  }

  @override
  String arrivalDepartsInMinutes(int minutes, String time) {
    return 'Departs $time · in $minutes min';
  }

  @override
  String arrivalDepartsSoon(String time) {
    return 'Departs $time · soon';
  }

  @override
  String arrivalDepartsNowTimetable(String time) {
    return 'Departs $time · now by the timetable';
  }

  @override
  String arrivalDelayed(int minutes, String time) {
    return 'About $minutes min late · $time';
  }

  @override
  String get arrivalAtStop => 'At your stop';

  @override
  String arrivalPassed(String time) {
    return 'Passed $time';
  }

  @override
  String arrivalCancelled(String time) {
    return 'Cancelled ($time)';
  }

  @override
  String get arrivalNoBusToday => 'No bus today';

  @override
  String delayedBy(int minutes) {
    return '~$minutes min late';
  }

  @override
  String get phaseNotStarted => 'Not started';

  @override
  String get phaseOnTheWay => 'On the way';

  @override
  String get phaseFinished => 'Finished';

  @override
  String get phaseCancelled => 'Cancelled';

  @override
  String tripAt(String time) {
    return '$time trip';
  }

  @override
  String get liveTrip => 'Extra trip';

  @override
  String positionUnknownSince(String time) {
    return 'We are checking where the bus is (since $time). Please wait a moment.';
  }

  @override
  String get routeGone => 'This route can no longer be shown. Please go back.';

  @override
  String routeOpen(String route) {
    return 'See route $route';
  }

  @override
  String get mapUnavailable =>
      'There is no map for this route. Arrival times are listed below.';

  @override
  String get mapFailed => 'The map could not be shown. Please try again.';

  @override
  String mapDelayBadge(int minutes) {
    return '+$minutes min';
  }

  @override
  String mapEtaLabel(int minutes) {
    return '$minutes min';
  }

  @override
  String get stopPassed => 'Passed';

  @override
  String get stopAtStop => 'Bus at stop';

  @override
  String get stopNext => 'Next';

  @override
  String get stopUpcoming => 'Upcoming';

  @override
  String get followStop => 'Follow this stop';

  @override
  String get followSaved => 'Stop followed';

  @override
  String alertSaved(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts saved',
      'other': 'Saved',
    });
    return '$_temp0';
  }

  @override
  String followWaitingNew(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'No alerts yet. They start once you open the app where there is signal.',
      'other': 'Not confirmed yet. It takes effect once you open the app where there is signal.',
    });
    return '$_temp0';
  }

  @override
  String get followWaitingChange =>
      'Not changed yet. It takes effect once you open the app where there is signal.';

  @override
  String followPaused(String operator, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Live times and alerts',
      'other': 'Live times',
    });
    return '$_temp0 are paused for now. When they start again, you don\'t need to do anything. To check whether your bus runs, please ask $operator.';
  }

  @override
  String followPausedNoName(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Live times and alerts',
      'other': 'Live times',
    });
    return '$_temp0 are paused for now. When they start again, you don\'t need to do anything. To check whether your bus runs, please ask the operator.';
  }

  @override
  String followStoppedWaiting(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'An alert may still arrive until you open the app where there is signal.',
      'other': 'It takes effect once you open the app where there is signal.',
    });
    return 'Stopped following. $_temp0';
  }

  @override
  String get followRefused =>
      'A change to a followed stop could not be saved. Please try again.';

  @override
  String alertSettings(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alert settings',
      'other': 'Follow settings',
    });
    return '$_temp0';
  }

  @override
  String get alertWhen => 'Tell me when the bus is …';

  @override
  String get alertByMinutes => 'Minutes away';

  @override
  String get alertByStops => 'Stops away';

  @override
  String alertMinutesAway(int count) {
    return '$count min away';
  }

  @override
  String alertStopsAway(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stops away',
      one: '1 stop away',
    );
    return '$_temp0';
  }

  @override
  String get alertNotifyPassed =>
      'Also tell me when the bus has passed my stop';

  @override
  String get alertPause => 'Pause alerts';

  @override
  String get alertPauseOff => 'Not paused';

  @override
  String get alertPauseToday => 'Today';

  @override
  String get alertPauseUntilDate => 'Until a date …';

  @override
  String alertPausedThrough(String date) {
    return 'Paused through $date';
  }

  @override
  String get pushNotReady =>
      'Push notifications come in a later version. Your alert settings are saved and will be used then.';

  @override
  String get pushAskTitle => 'Get alerts for this stop?';

  @override
  String get pushAskBody =>
      'Buspilot can tell you when the bus is a few minutes away, and about delays and cancellations. Your phone asks next whether Buspilot may send notifications.';

  @override
  String get notNow => 'Not now';

  @override
  String get save => 'Save';

  @override
  String get unfollow => 'Stop following';

  @override
  String get newsTitle => 'News';

  @override
  String get newsEmpty => 'No announcements';

  @override
  String get linksHeader => 'Links and contact';

  @override
  String get notInYourLanguage => 'Not available in your language.';

  @override
  String get calendarTitle => 'Calendar';

  @override
  String get calendarServiceDay => 'Bus runs';

  @override
  String get calendarNoService => 'No bus';

  @override
  String get calendarExtraDay => 'Extra service day';

  @override
  String get calendarChanges => 'Changes';

  @override
  String get calendarHolidaysNote =>
      'No bus on national holidays unless it is listed as an extra day.';

  @override
  String get previousMonth => 'Previous month';

  @override
  String get nextMonth => 'Next month';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsTheme => 'Screen colours';

  @override
  String get themeAuto => 'Auto';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeAutoHint => 'Auto follows this phone\'s setting.';

  @override
  String get settingsYourBuses => 'Your buses';

  @override
  String get leave => 'Leave';

  @override
  String leaveConfirmTitle(String operator) {
    return 'Leave $operator?';
  }

  @override
  String leaveConfirmBody(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'routes and alerts',
      'other': 'routes and followed stops',
    });
    return 'Its $_temp0 disappear from this phone. To join again you need an invite code.';
  }

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get settingsPrivacy => 'Privacy and data';

  @override
  String get privacyText =>
      'Buspilot needs no account. For this phone, the server stores an anonymous ID, its language, the type of phone (Android or iOS) and when you last used the app, a push token (once notifications are on), the stops and buses you follow (with your alert settings, such as weekdays), the bus services you joined, the routes you added from QR codes, links or search, and records of the anonymous sign-in (including the IP address). It keeps records of the notifications sent, notices that a follow ended or changed, and the stops you stopped following for 30 days, and failed invite code attempts for 1 day. It never stores your name, email, phone number or location.\n\nTo look for a bus in the timetables, the app keeps the timetables of the prefectures you use on this phone and searches here. Most of these downloads do not send the anonymous ID. Some bus companies\' timetables may only be shown in this app: the app sends the anonymous ID when it checks the list of these and when it downloads them. It also sends it when it loads the line of any route on the map, and to get the latest while you have open the page of a bus with live information (such as its position or delays), or the next buses at a stop with live information. The server sees which prefecture\'s timetables or which route\'s line is downloaded, of which route you open a bus, and of which stop you open the next buses. While you use the app, it also sends the anonymous ID to get the latest on the routes you saved and the buses you follow. What you type is never sent to the server. If you let Buspilot use your position to choose the prefecture and find stops near you, it is used on this phone only and never sent.\n\nIf you don\'t use Buspilot for 90 days, all of this is deleted from the server. Opening the app, or receiving an alert about an arrival, a delay or a cancellation, counts as use. If you follow a stop or have joined a bus service and notifications are on, you get one notification about a week before it is deleted.\n\nThe button below deletes all of it from the server and from this phone right away, together with the map data saved from the maps you looked at.';

  @override
  String get deleteData => 'Delete my data';

  @override
  String get deleteConfirmTitle => 'Delete your data?';

  @override
  String deleteConfirmBody(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'followed stops and alert settings',
      'other': 'and followed stops',
    });
    return 'This removes this phone\'s anonymous ID, your bus services, $_temp0 from the server and from this phone. You will need the invite codes again to rejoin.';
  }

  @override
  String get settingsAbout => 'About Buspilot';

  @override
  String get sourceCode => 'Source code (AGPL-3.0)';

  @override
  String get licenses => 'Open source licences';

  @override
  String get settingsNoBusesBody => 'Join with an invite code or a QR code.';

  @override
  String get settingsTimetableData => 'Timetable data and sources';

  @override
  String get privacyRowTitle => 'Privacy';

  @override
  String get privacyRowSubtitle => 'What is stored, and how to delete it';

  @override
  String get privacyPolicyLink => 'Full privacy policy (website)';

  @override
  String get websiteLink => 'Buspilot website';

  @override
  String get feedback => 'Send feedback';

  @override
  String get feedbackHint =>
      'Opens an email with only the app version and your phone\'s OS and version filled in.';

  @override
  String get feedbackSubject => 'Feedback on Buspilot';

  @override
  String feedbackBodyInfo(String version, String system) {
    return 'App version: $version\nPhone OS and version: $system';
  }

  @override
  String feedbackNoMailApp(String address) {
    return 'No email app found. Please write to $address.';
  }

  @override
  String get whatsNew => 'What\'s new in the app';

  @override
  String get whatsNewSubtitle => 'Changes in each version (website)';

  @override
  String get whatsNewNewerBuild => 'A new version is available';

  @override
  String get appVersion => 'App version';

  @override
  String get operatorAllNews => 'See all news';

  @override
  String get leaveService => 'Leave this bus service';

  @override
  String get startOfflineTitle => 'No connection';

  @override
  String get startOfflineBody =>
      'Buspilot needs a connection the first time it starts.';

  @override
  String get loading => 'Loading…';

  @override
  String get retry => 'Try again';

  @override
  String get updateRequiredTitle => 'Please update Buspilot';

  @override
  String get updateRequiredBody =>
      'This version of the app can no longer connect to Buspilot. Please update the app to keep using it.';

  @override
  String get updateRequiredButton => 'Update the app';

  @override
  String get updateNoticeText => 'A new version of Buspilot is available.';

  @override
  String get updateNoticeButton => 'Update';

  @override
  String get updateNoticeClose => 'Close';

  @override
  String get betaNoteTitle => 'Public beta';

  @override
  String get betaNoteBody =>
      'Buspilot is still being tested. You can already look up timetables of public bus lines. Is something wrong or missing? Please tell us.';

  @override
  String get betaNoteBodyNoSearch =>
      'Buspilot is still being tested. Is something wrong or missing? Please tell us.';

  @override
  String get channelArrivalAlerts => 'Arrival alerts';

  @override
  String get channelTripChanges => 'Delays and cancellations';

  @override
  String get channelNews => 'News';

  @override
  String get alertShow => 'Show';

  @override
  String get postCategoryCancellation => 'Cancellation';

  @override
  String get postCategoryDelay => 'Running late';

  @override
  String get postCategoryGeneral => 'General';

  @override
  String get postCategoryEvent => 'Event';

  @override
  String get newsCategories => 'Categories';

  @override
  String get newsCategoriesNote =>
      'Choose which announcements to show. This applies to the list on this phone only.';

  @override
  String newsHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count announcements hidden',
      one: '1 announcement hidden',
    );
    return '$_temp0';
  }

  @override
  String get calendarHolidaysHeader => 'National holidays';

  @override
  String get miniMapFollowHint =>
      'Stops you follow can show on a small map, at most two per bus service.';

  @override
  String get miniMapLimit =>
      'No map for this stop. A small map shows at most two stops you follow per bus service; a place stays taken for 30 days after you unfollow a stop.';

  @override
  String get liveTripsHeader => 'Extra trips';

  @override
  String liveTripVisibleUntil(String time) {
    return 'Shown until $time';
  }

  @override
  String liveTripNextStop(String stop) {
    return 'Next: $stop';
  }

  @override
  String get liveTripEnded => 'An extra trip you followed is no longer shown';

  @override
  String get liveTripGone => 'This trip is no longer shown.';

  @override
  String get statusOnTime => 'On time';

  @override
  String get statusDelayed => 'A little late';

  @override
  String get statusArriving => 'Arriving soon';

  @override
  String get statusAtStop => 'At the stop';

  @override
  String get statusUnknown => 'Position unknown';

  @override
  String get statusNotStarted => 'Not started';

  @override
  String etaInMinutes(int minutes) {
    return 'in $minutes min';
  }

  @override
  String get etaDue => 'Arriving now';

  @override
  String etaArrivesAt(String stop, String time) {
    return 'Arrives at $stop at $time';
  }

  @override
  String etaDepartsAt(String stop, String time) {
    return 'Departs from $stop at $time';
  }

  @override
  String get etaDepartDue => 'Departing now';

  @override
  String etaArrivesAround(String stop, String time, int minutes) {
    return 'Should reach $stop around $time (about $minutes min late)';
  }

  @override
  String arrivalDeparted(String time) {
    return 'Departed $time';
  }

  @override
  String get stopDeparted => 'Departed';

  @override
  String stopNextIn(int minutes, String time) {
    return 'In about $minutes min · $time';
  }

  @override
  String stopNextDue(String time) {
    return 'Arriving soon · $time';
  }

  @override
  String stopNextDepartIn(int minutes, String time) {
    return 'In about $minutes min · Departs $time';
  }

  @override
  String stopNextDepartSoon(String time) {
    return 'Departing soon · $time';
  }

  @override
  String stopNextNowTimetable(String time) {
    return 'Due now · $time';
  }

  @override
  String stopNextDepartNowTimetable(String time) {
    return 'Departing now · $time';
  }

  @override
  String stopNextTimetable(String time) {
    return '$time by the timetable';
  }

  @override
  String get routeStart => 'Start';

  @override
  String get routeDestination => 'Destination';

  @override
  String get routeStartAndDestination => 'Start and destination';

  @override
  String statusBetween(String from, String to) {
    return 'Between $from and $to';
  }

  @override
  String statusBusAtStop(String stop) {
    return 'At $stop';
  }

  @override
  String statusToFirst(String stop) {
    return 'On the way to $stop';
  }

  @override
  String statusEtaTo(String stop, int minutes) {
    return '$stop in about $minutes min';
  }

  @override
  String statusEtaDue(String stop) {
    return 'Arriving at $stop soon';
  }

  @override
  String statusEtaDepartIn(String stop, int minutes) {
    return 'Departs from $stop in about $minutes min';
  }

  @override
  String statusEtaDepartSoon(String stop) {
    return 'Departs from $stop soon';
  }

  @override
  String statusLate(int minutes) {
    return 'Running about $minutes min late';
  }

  @override
  String statusNoPosition(int minutes) {
    return 'Checking the bus position (no update for about $minutes min). Times may change.';
  }

  @override
  String statusBeforeStart(String time) {
    return 'Leaves at $time';
  }

  @override
  String get statusFinished => 'This trip has ended';

  @override
  String get statusCancelled => 'This trip is cancelled';

  @override
  String get mapHide => 'Hide map';

  @override
  String get mapShow => 'Show map';

  @override
  String get mapFullscreen => 'Full-screen map';

  @override
  String get mapExitFullscreen => 'Close full screen';

  @override
  String statusScheduledNoLive(String time) {
    return 'Scheduled to leave at $time. No live information yet.';
  }

  @override
  String statusLeftLast(String stop) {
    return 'Arrived at $stop';
  }

  @override
  String get mapFollowBus => 'Follow the bus';

  @override
  String get mapStopFollowing => 'Stop following the bus';

  @override
  String stopsHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '… $count more stops …',
      one: '… 1 more stop …',
    );
    return '$_temp0';
  }

  @override
  String get listAllStops => 'All stops';

  @override
  String get listNearBus => 'Near the bus only';

  @override
  String stopsHiddenShow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count more stops',
      one: 'Show 1 more stop',
    );
    return '$_temp0';
  }

  @override
  String get mapBackToBus => 'Back to the bus';

  @override
  String get stopArrived => 'Arrived';

  @override
  String arrivalArrived(String time) {
    return 'Arrived $time';
  }

  @override
  String tripNextOn(String day, String time) {
    return 'Next · $day $time';
  }

  @override
  String get dayTomorrow => 'tomorrow';

  @override
  String get publicOpening => 'Opening the bus times…';

  @override
  String get publicEndedTitle => 'This bus is not shown here any more';

  @override
  String get publicEndedBody =>
      'The code may be old, or the operator has stopped showing this bus. Please ask the operator for the current times.';

  @override
  String publicEndedContact(String operator) {
    return 'Contact $operator';
  }

  @override
  String get publicLimitReached =>
      'This phone already has many routes added. Remove one you no longer need in Settings, then scan again.';

  @override
  String get publicRateLimited =>
      'Many routes were added in the last hour. Please scan again in an hour.';

  @override
  String get publicNotChecked =>
      'The bus times could not be opened. Please try again.';

  @override
  String get backToHome => 'Back to home';

  @override
  String get scanAgainTitle => 'Scanned a code at a bus stop?';

  @override
  String get scanAgainBody =>
      'Scan it again here to see when the bus comes, now and next time.';

  @override
  String get scanAgainButton => 'Scan the code again';

  @override
  String get settingsPublicRoutes => 'Routes you added';

  @override
  String get removeRoute => 'Remove';

  @override
  String removeRouteConfirmTitle(String route) {
    return 'Remove $route?';
  }

  @override
  String removeRouteConfirmBody(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'stops and alerts disappear',
      'other': 'stops disappear',
    });
    return 'Its $_temp0 from this phone. To add it again, scan its QR code. If you found it by searching, search for it again.';
  }

  @override
  String get followMore => 'More options';

  @override
  String get followWhichBuses => 'Which buses';

  @override
  String followBusesRoute(String route) {
    return 'Buses of $route';
  }

  @override
  String get followBusesSeveral => 'Some routes at this stop';

  @override
  String get followBusesAny => 'Every bus at this stop';

  @override
  String get followBusesOne => 'Only one bus';

  @override
  String get followPickRoute => 'Choose at least one route.';

  @override
  String get followPickDeparture => 'Choose the bus.';

  @override
  String get followWhichDays => 'Which days';

  @override
  String get followDaysService => 'Every day the bus runs';

  @override
  String get followDaysWeekdays => 'Only on these days';

  @override
  String get followDaysOnce => 'Only once';

  @override
  String followDaysOnceOn(String date) {
    return 'Only on $date';
  }

  @override
  String get followPickWeekday => 'Choose at least one day.';

  @override
  String get followPickDate => 'Choose a date';

  @override
  String get followWhichTrips => 'Which trips';

  @override
  String get followThisTripOnly => 'Only this trip';

  @override
  String followTeamTrips(String team) {
    return 'Every trip of $team that stops here';
  }

  @override
  String followTeamNote(String team, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'You also get alerts for the next trips',
      'other': 'You also follow the next trips',
    });
    return '$_temp0 of $team, whenever they stop here.';
  }

  @override
  String followSumTeam(String team) {
    return 'Trips of $team';
  }

  @override
  String get followSomeStop => 'A stop you follow';

  @override
  String followTeamStop(String team) {
    return 'A stop of $team';
  }

  @override
  String noticeTeamEnded(String team, String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for its trips at $stop have stopped.',
      'other': 'You no longer follow its trips at $stop.',
    });
    return 'You are no longer in $team. $_temp0';
  }

  @override
  String get weekdayNames => 'Mon,Tue,Wed,Thu,Fri,Sat,Sun';

  @override
  String followAddAnother(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Add another alert for this stop',
      'other': 'Follow other buses at this stop',
    });
    return '$_temp0';
  }

  @override
  String get followSumSep => ' · ';

  @override
  String get followSumAny => 'Any bus';

  @override
  String followSumTrip(String time) {
    return 'Bus at $time';
  }

  @override
  String get followSumDaily => 'Every day';

  @override
  String get followSumWeekdays => 'Weekdays';

  @override
  String get followSumWeekend => 'Weekends';

  @override
  String followSumOnce(String date) {
    return '$date only';
  }

  @override
  String followSumMinutes(int count) {
    return '$count min before';
  }

  @override
  String followSumStops(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stops before',
      one: '1 stop before',
    );
    return '$_temp0';
  }

  @override
  String noticeStopRemoved(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return '$stop is no longer a bus stop. $_temp0';
  }

  @override
  String noticeRouteEnded(String route, String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return '$route no longer stops at $stop. $_temp0';
  }

  @override
  String noticeRouteNarrowed(String route, String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for your other routes go on.',
      'other': 'You still follow your other routes.',
    });
    return '$route no longer stops at $stop. $_temp0';
  }

  @override
  String noticeTripEnded(String stop, String time, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return 'The $time bus at $stop no longer runs. $_temp0';
  }

  @override
  String noticeTripEndedNoTime(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return 'Your bus at $stop no longer runs. $_temp0';
  }

  @override
  String noticeMoved(String stop, String from, String to, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Your alerts continue for the $to bus.',
      'other': 'You now follow the $to bus.',
    });
    return 'There is a new timetable. Your $from bus at $stop now comes at $to. $_temp0';
  }

  @override
  String noticeMovedSameTime(String stop, String time, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Your alerts for the $time bus at $stop continue as before.',
      'other': 'You still follow the $time bus at $stop.',
    });
    return 'There is a new timetable. $_temp0';
  }

  @override
  String noticeMovedNoTime(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Your alerts for $stop continue with the bus at the new time.',
      'other': 'At $stop you now follow the bus at the new time.',
    });
    return 'There is a new timetable. $_temp0';
  }

  @override
  String noticeNearby(String stop) {
    return 'Follow $stop nearby';
  }

  @override
  String get noticeClose => 'OK';

  @override
  String noticeRoutesEndedNoName(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return 'The routes you chose no longer stop at $stop. $_temp0';
  }

  @override
  String noticeRoutesNarrowedNoName(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for your other routes go on.',
      'other': 'You still follow your other routes.',
    });
    return 'Some routes you chose no longer stop at $stop. $_temp0';
  }

  @override
  String noticeTripSkips(String stop, String time, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return 'The bus leaving at $time no longer stops at $stop. $_temp0';
  }

  @override
  String noticeTripSkipsNoTime(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return 'Your bus no longer stops at $stop. $_temp0';
  }

  @override
  String noticeNoAccess(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Alerts for this stop have stopped.',
      'other': 'This entry was removed from your stops.',
    });
    return 'The route at $stop is no longer shown on this phone. $_temp0';
  }

  @override
  String get followTripGone =>
      'This bus is no longer on the timetable. Choose another one.';

  @override
  String get followNoBusThatDay => 'No bus comes on that day.';

  @override
  String get followNoTimetableYet => 'There is no timetable for that day yet.';

  @override
  String get followDepartureNight => 'night after';

  @override
  String followDepartureNext(String date) {
    return 'next: $date';
  }

  @override
  String get followDepartureSomeDays => 'Some days only';

  @override
  String followDepartureFrom(String date) {
    return 'from $date';
  }

  @override
  String stopServedFrom(String date) {
    return 'Buses stop here from $date';
  }

  @override
  String timetableFrom(String date) {
    return 'This timetable starts on $date';
  }

  @override
  String get noticeSomeStop => 'a stop you follow';

  @override
  String get findQuestion => 'Where do you want to go?';

  @override
  String get findField => 'Search a stop name';

  @override
  String get findPrivacy =>
      'The timetables of whole prefectures are kept on this phone and searched here. What you type and your position are not sent to Buspilot.';

  @override
  String get findDestinationTitle => 'Where to?';

  @override
  String get findStartTitle => 'Where do you get on?';

  @override
  String findStartIntro(String stop) {
    return 'Going to “$stop”: choose the stop where you get on';
  }

  @override
  String findFromIntro(String stop) {
    return 'Getting on at “$stop”: choose where you want to go';
  }

  @override
  String get findHint => 'Stop name in kanji, kana or romaji';

  @override
  String findNoMatch(String query) {
    return 'No stop matches “$query”.';
  }

  @override
  String get findInvitedNote =>
      'Buses you joined with an invite code are never shown in search.';

  @override
  String findPoles(int count) {
    return '$count poles';
  }

  @override
  String get findTimetableButton => 'Timetable';

  @override
  String get timetableBadge => 'Timetable';

  @override
  String timetableIn(int minutes) {
    return '$minutes min by the timetable';
  }

  @override
  String get timetableNow => 'Now by the timetable';

  @override
  String get timetableNote =>
      'No expected times have come in, so you see the planned times. A bus shown as a ring on the map is an estimate from the timetable; delays are not known.';

  @override
  String rideDepart(String time) {
    return '$time dep.';
  }

  @override
  String rideArrive(String time, String stop) {
    return '$time arr. $stop';
  }

  @override
  String rideFrom(String stop) {
    return 'from $stop';
  }

  @override
  String rideNextStop(String stop) {
    return 'Next stop: $stop';
  }

  @override
  String rideToward(String headsign) {
    return 'To $headsign';
  }

  @override
  String rideStopsBetween(int count, int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count stops in between',
      one: '1 stop in between',
      zero: 'No stops in between',
    );
    return '$_temp0 · $minutes min';
  }

  @override
  String fareAdult(String yen) {
    return 'Fare: ¥$yen (adult)';
  }

  @override
  String get fareFree => 'Fare: free';

  @override
  String get rideLater => 'Later';

  @override
  String get rideNoMoreToday => 'No more buses today.';

  @override
  String get rideTomorrow => 'Tomorrow';

  @override
  String get rideNone =>
      'No bus goes between these two stops in the next day, not even with one change.';

  @override
  String get rideReturn => 'Find the way back';

  @override
  String get rideBoard => 'Get on';

  @override
  String get rideAlight => 'Get off';

  @override
  String get rideDetailTitle => 'This bus';

  @override
  String get stopDepartures => 'Next buses';

  @override
  String get stopNoDepartures => 'No bus leaves here in the next day.';

  @override
  String get stopFindFromHere => 'Find a destination from here';

  @override
  String get dataTitle => 'Timetable data';

  @override
  String get dataIntro =>
      'Timetables of bus operators and towns. Where it says \"Timetable only\", live positions are not included.';

  @override
  String dataValid(String from, String to) {
    return 'Timetables for $from to $to';
  }

  @override
  String dataAsOf(String date) {
    return 'As of $date';
  }

  @override
  String get dataTimetableOnly => 'Timetable only';

  @override
  String dataLicence(String licence) {
    return 'Licence: $licence';
  }

  @override
  String dataChecked(String time) {
    return 'Checked for new timetables at $time';
  }

  @override
  String get dataNone => 'No timetable data on this phone yet.';

  @override
  String get openDataTitle => 'About the timetable data';

  @override
  String openDataPublisher(String publisher) {
    return 'Published by $publisher';
  }

  @override
  String openDataFeed(String name) {
    return 'Timetable data: $name';
  }

  @override
  String openDataAsOf(String date) {
    return 'Timetable as of $date';
  }

  @override
  String openDataObtained(String date) {
    return 'Fetched by Buspilot on $date';
  }

  @override
  String openDataSource(String provider) {
    return 'From the $provider';
  }

  @override
  String get openDataOdpt =>
      'This data is provided by the Public Transportation Open Data Center. It is based on the bus operator\'s data but may not be accurate or complete. Please don\'t ask the bus operator about it; use the contact below.';

  @override
  String get openDataNote =>
      'Timetables change. This one may contain mistakes or be out of date, and we can\'t guarantee that it is accurate.';

  @override
  String openDataContact(String address) {
    return 'Questions about this data: $address';
  }

  @override
  String attributionSource(String provider, String processedBy) {
    return 'From the $provider. $processedBy.';
  }

  @override
  String get homeInviteTitle => 'Have an invite code?';

  @override
  String get transferIntro => 'No bus goes directly. With one change:';

  @override
  String transferAt(String stop, int minutes) {
    return 'Change at $stop · wait $minutes min';
  }

  @override
  String get transferOtherPole =>
      'The next bus leaves from another pole with the same name.';

  @override
  String transferTotal(int minutes) {
    return '$minutes min in all';
  }

  @override
  String findFollow(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Remind me before this bus',
      'other': 'Add this bus to home',
    });
    return '$_temp0';
  }

  @override
  String findFollowThisBus(String time) {
    return 'Only this bus ($time dep.)';
  }

  @override
  String findFollowRoute(String route) {
    return 'Every bus of $route at this stop';
  }

  @override
  String get findFollowWhen => 'When to tell you';

  @override
  String get findFollowWeekdays => 'Monday to Friday';

  @override
  String get timetableNoteRide =>
      'Times are as planned. When the bus is on its way, you see here whether it is on time.';

  @override
  String get timetableNoteTap =>
      'Times are as planned. Some buses send their position: tap a bus to see whether it is on time.';

  @override
  String get rideNoSignal =>
      'We can\'t tell right now when the bus comes. Times are as planned.';

  @override
  String get rideTimesPlanned => 'The times below are as planned.';

  @override
  String get rideMap => 'See the bus on the map';

  @override
  String get foundRouteAdds =>
      'This adds the route to the app. You can remove it in Settings.';

  @override
  String get foundRouteEnded => 'This route is not shown in Buspilot any more.';

  @override
  String get foundRouteLimit =>
      'This phone already has many routes added. Remove one you no longer need in Settings, then try again.';

  @override
  String get foundRouteWait =>
      'Many routes were added in the last hour. Please try again in an hour.';

  @override
  String get findFollowLive =>
      'Alerts go by where the bus really is. If it is late, the alert comes later too.';

  @override
  String get dataOffice =>
      'The operator enters this timetable in Buspilot. You can also see where its buses are.';

  @override
  String get rideNoConnection =>
      'Whether the bus is on time can\'t be loaded right now. Times are as planned.';

  @override
  String get rideNoNews =>
      'Nothing has come from this bus yet. Times are as planned.';

  @override
  String get rideTimeOver =>
      'By the timetable, this bus\'s trip is over. Times are as planned.';

  @override
  String findFollowTimetable(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'This is a timetable without live data: you are told by the planned time, and delays are not known.',
      'other': 'This is a timetable without live data: delays are not known.',
    });
    return '$_temp0';
  }

  @override
  String findFollowPublisher(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'While the bus company sends live information, you are told by the expected time. Otherwise you are told by the planned time.',
      'other': 'While the bus company sends live information, delays are shown, too.',
    });
    return '$_temp0';
  }

  @override
  String get stopLiveNote =>
      'Times marked with the live sign come from the bus company and include delays. The other times are as planned.';

  @override
  String get publisherNotice => 'Notice from the bus company';

  @override
  String get publisherNoticeInJapanese =>
      'Notice from the bus company (in Japanese)';

  @override
  String get publisherNoticeSomeBuses =>
      'About some of the buses on this route';

  @override
  String get publisherNoticeMore => 'Read all';

  @override
  String get publisherNoticeLess => 'Show less';

  @override
  String publisherNoticeLink(String site) {
    return 'Read more on $site';
  }

  @override
  String get stopSkipped => 'Does not stop here';

  @override
  String arrivalSkipped(String time) {
    return 'Does not stop here ($time)';
  }

  @override
  String rideSkipped(String stop) {
    return 'This bus does not stop at $stop';
  }

  @override
  String findFollowSave(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Notify me',
      'other': 'Add to home',
    });
    return '$_temp0';
  }

  @override
  String get findFollowSaved => 'Added to home';

  @override
  String findFollowExisting(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'You already get alerts for this bus here.',
      'other': 'This bus is already on home.',
    });
    return '$_temp0';
  }

  @override
  String get nearbyTitle => 'Stops near you';

  @override
  String get nearbyUsePosition => 'Use my position';

  @override
  String get nearbyFinding => 'Finding your position…';

  @override
  String get nearbyNoFix =>
      'Your position could not be found just now. Pick a stop on the map, or search by name.';

  @override
  String get nearbyApproximate =>
      'Your position is approximate, so the distances may be off.';

  @override
  String get nearbyNoPosition =>
      'Your position is not known. Pick a stop on the map, or search by name. To use your position, allow location for Buspilot in the phone settings.';

  @override
  String get nearbyPickOnMap => 'Tap a stop on the map to see its next buses.';

  @override
  String nearbyDistance(int metres, int minutes) {
    return '$metres m · about $minutes min on foot';
  }

  @override
  String get nearbyNone => 'No stop within 2 km of you.';

  @override
  String findFollowTitle(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Bus alert',
      'other': 'Show on home',
    });
    return '$_temp0';
  }

  @override
  String findReminderSet(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Reminder set for this bus (change or remove)',
      'other': 'This bus is on home (change or remove)',
    });
    return '$_temp0';
  }

  @override
  String get findReminderPaused =>
      'Reminder for this bus is paused (change or remove)';

  @override
  String get statusDeparting => 'Departing soon';

  @override
  String etaDepartsAround(String stop, String time, int minutes) {
    return 'Should leave $stop around $time (about $minutes min late)';
  }

  @override
  String arrivalLastTimetable(String time) {
    return 'Last bus today: $time by the timetable';
  }

  @override
  String arrivalLastArrTimetable(String time) {
    return 'Last bus today: arr. $time by the timetable';
  }

  @override
  String stopNextInTimetable(int minutes, String time) {
    return 'In $minutes min · $time';
  }

  @override
  String stopNextDepartInTimetable(int minutes, String time) {
    return 'In $minutes min · Departs $time';
  }

  @override
  String statusTimetableOver(String time) {
    return 'Last stop: arr. $time';
  }

  @override
  String get timetableAbout => 'About the timetable';

  @override
  String statusTimetableBetween(String from, String to) {
    return 'Between $from and $to now (estimate)';
  }

  @override
  String statusTimetableAtStop(String stop) {
    return 'At $stop now (estimate)';
  }

  @override
  String statusTimetableEtaTo(String stop, int minutes) {
    return '$stop in $minutes min';
  }

  @override
  String statusTimetableDue(String stop) {
    return '$stop due now';
  }

  @override
  String statusTimetableDepartSoon(String stop) {
    return 'Departing $stop now';
  }

  @override
  String get mapEstimateLabel => 'Timetable position (estimate)';

  @override
  String tripLine(String state, String trip) {
    return '$state · $trip';
  }

  @override
  String tripOf(String time) {
    return '$time trip';
  }

  @override
  String tripStartsIn(int minutes) {
    return 'in $minutes min';
  }

  @override
  String get patternsTitle => 'Choose where the bus goes';

  @override
  String patternsOther(int count) {
    return 'Other ways this route runs ($count)';
  }

  @override
  String patternVia(String stop) {
    return 'Via $stop';
  }

  @override
  String patternNotVia(String stop) {
    return 'Does not stop at $stop';
  }

  @override
  String patternOrder(String first, String then) {
    return '$first first, then $then';
  }

  @override
  String patternTimes(String stop, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count times',
      two: 'twice',
      one: 'once',
    );
    return 'Stops at $stop $_temp0';
  }

  @override
  String patternNumber(int number) {
    return 'No. $number';
  }

  @override
  String get tripsToday => 'Today\'s trips';

  @override
  String tripsFinished(int count) {
    return 'Finished ($count)';
  }

  @override
  String get tripShown => 'Shown';

  @override
  String get otherTripsShort => 'Other trips';

  @override
  String get liveBadge => 'Live';

  @override
  String get liveAbout => 'About live times';

  @override
  String get liveNote =>
      'Shows where the bus is and its times as the bus sends them, delays included.';

  @override
  String stopFollowed(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'Followed stop, alerts on',
      'other': 'Followed stop',
    });
    return '$_temp0';
  }

  @override
  String get stopFollowedPaused => 'Followed stop, alerts paused';

  @override
  String get tripStateRunning => 'Running';

  @override
  String get captchaHint =>
      'Please tick the box so we know you are not a robot.';

  @override
  String get areaSetupTitle => 'Getting timetables';

  @override
  String get areaLocating => 'Finding the prefecture you are in…';

  @override
  String areaLoading(String names, String size) {
    return 'Getting the timetables of $names ($size)…';
  }

  @override
  String get areaSetupNote =>
      'To find buses, the timetables of the prefecture you are in are kept on this phone, and near a border those of the next one too. Your position is only used on this phone and is not sent to Buspilot.';

  @override
  String get areaPickMyself => 'Choose a prefecture myself';

  @override
  String get areaPickTitle => 'Choose prefectures';

  @override
  String get areaPickIntro =>
      'Choose the prefectures where you want to find buses. Their timetables are kept on this phone.';

  @override
  String get areaNoPosition =>
      'Your position is not known, so please choose from the list. The timetables are kept on this phone.';

  @override
  String get areaNoneNear =>
      'There are no timetables near you yet. You can choose other prefectures from the list.';

  @override
  String get areaBusy =>
      'The server is busy right now. The app tries again by itself in a little while.';

  @override
  String get areaFailed =>
      'The timetables could not be downloaded. Please try again where the signal is better.';

  @override
  String get areaOnPhone => 'On this phone';

  @override
  String get areaFollowed => 'Kept for the stops and routes you added';

  @override
  String get areaContinue => 'Find a bus';

  @override
  String get areaMore => 'Look in other prefectures too';

  @override
  String areaSize(String mb) {
    return '$mb MB';
  }

  @override
  String get listSeparator => ', ';

  @override
  String statusLeft(String stop) {
    return 'Left $stop';
  }

  @override
  String statusPassed(String stop) {
    return 'Passed $stop';
  }

  @override
  String get anyOrderHeader => 'In any order';

  @override
  String get anyOrderOpen => 'The order of the last stops is still open';

  @override
  String get anyOrderHint =>
      'The arrival time shows once the bus is on its way to this stop.';

  @override
  String anyOrderPlanned(String time) {
    return 'Planned $time';
  }

  @override
  String get arrivalNoTimeYet => 'Arrival time not known yet';
}
