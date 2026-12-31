// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appTitle => 'バスパイロット';

  @override
  String get languageTitle => '言語を選んでください';

  @override
  String get languageFollowPhone => '端末の設定に合わせる';

  @override
  String get continueButton => '次へ';

  @override
  String get joinTitle => 'バスサービスに参加';

  @override
  String get joinIntro =>
      '学校・クラブ・ホテルから受け取った招待コードを入力するか、QRコードを読み取ってください。名前・メールアドレス・電話番号は不要です。';

  @override
  String get inviteCodeLabel => '招待コード';

  @override
  String get joinButton => '参加する';

  @override
  String get scanQrButton => 'QRコードを読み取る';

  @override
  String get scanHint => 'QRコードにカメラを向けてください。';

  @override
  String get scanNotInvite => 'このQRコードはBuspilot用ではありません。';

  @override
  String get cameraUnavailable =>
      'カメラを使用できません。端末の設定でカメラへのアクセスを許可するか、コードを入力してください。';

  @override
  String joinJoined(String operator) {
    return '$operator に参加しました';
  }

  @override
  String joinAlreadyMember(String operator) {
    return '$operator にはすでに参加しています';
  }

  @override
  String get joinInvalid => 'このコードは無効です。確認してもう一度お試しください。';

  @override
  String get joinRevoked => 'この事業者のバスは表示されなくなりました。続けて使うには、事業者に新しい招待を依頼してください。';

  @override
  String get joinRateLimited => '試行回数が多すぎます。1時間後にもう一度お試しください。';

  @override
  String get joinNotACode => '招待コードの形式ではありません。確認してもう一度お試しください。';

  @override
  String get joinNotChecked => 'コードを確認できませんでした。もう一度お試しください。';

  @override
  String get offlineError => '接続できません。オンラインになってからもう一度お試しください。';

  @override
  String get genericError => 'うまくいきませんでした。もう一度お試しください。';

  @override
  String limitFollows(int max) {
    return 'この端末でフォローできる停留所とバスは、合わせて$max件までです。追加するには、どれかのフォローをやめてください。';
  }

  @override
  String limitRoutesPerFollow(int max) {
    return '1件のフォローに含められる路線は$max路線までです。路線を減らしてください。';
  }

  @override
  String get limitTrigger => 'この通知のタイミングは早すぎます。もっと遅いタイミングを選んでください。';

  @override
  String get limitGeneric =>
      'Buspilotに保存できる上限を超えています。不要なものを削除してから、もう一度お試しください。';

  @override
  String get myStops => '今日のマイ停留所';

  @override
  String get routesHeader => '路線';

  @override
  String get addService => 'サービスを追加';

  @override
  String get homeEmptyTitle => 'まだバスサービスがありません';

  @override
  String get homeEmptyBody => '学校・クラブ・ホテルの招待コードで参加すると、バスの到着時刻がわかります。';

  @override
  String get homeNoStopsTitle => '停留所をフォロー';

  @override
  String get homeNoStopsBody => '下の路線を開いて停留所をタップすると、次の到着がここに表示されます。';

  @override
  String asOf(String time) {
    return '$time 時点';
  }

  @override
  String offlineAsOf(String time) {
    return 'オフライン · $time 時点';
  }

  @override
  String notUpdatedAsOf(String time) {
    return '更新できません · $time 時点';
  }

  @override
  String arrivalScheduled(String time) {
    return '$time · 予定';
  }

  @override
  String arrivalInMinutes(int minutes, String time) {
    return '$time · あと$minutes分';
  }

  @override
  String arrivalDue(String time) {
    return '$time · まもなく';
  }

  @override
  String arrivalDueTimetable(String time) {
    return '$time · 時刻表では まもなく';
  }

  @override
  String arrivalDepartsScheduled(String time) {
    return '$time 発 · 予定';
  }

  @override
  String arrivalDepartsInMinutes(int minutes, String time) {
    return '$time 発 · あと$minutes分';
  }

  @override
  String arrivalDepartsSoon(String time) {
    return '$time 発 · まもなく出発';
  }

  @override
  String arrivalDepartsNowTimetable(String time) {
    return '$time 発 · 時刻表では まもなく';
  }

  @override
  String arrivalDelayed(int minutes, String time) {
    return '約$minutes分遅れ · $time';
  }

  @override
  String get arrivalAtStop => '停留所に到着';

  @override
  String arrivalPassed(String time) {
    return '$time 通過';
  }

  @override
  String arrivalCancelled(String time) {
    return '運休（$time）';
  }

  @override
  String get arrivalNoBusToday => '本日の運行はありません';

  @override
  String delayedBy(int minutes) {
    return '約$minutes分遅れ';
  }

  @override
  String get phaseNotStarted => '運行前';

  @override
  String get phaseOnTheWay => '運行中';

  @override
  String get phaseFinished => '運行終了';

  @override
  String get phaseCancelled => '運休';

  @override
  String tripAt(String time) {
    return '$time 発の便';
  }

  @override
  String get liveTrip => '臨時便';

  @override
  String positionUnknownSince(String time) {
    return 'バスの位置を確認しています（$time から）。しばらくお待ちください。';
  }

  @override
  String get routeGone => 'この路線は表示できなくなりました。前の画面に戻ってください。';

  @override
  String routeOpen(String route) {
    return '$routeの路線を見る';
  }

  @override
  String get mapUnavailable => 'この路線の地図はありません。到着予定は下の一覧で確認できます。';

  @override
  String get mapFailed => '地図を表示できませんでした。もう一度お試しください。';

  @override
  String mapDelayBadge(int minutes) {
    return '+$minutes分';
  }

  @override
  String mapEtaLabel(int minutes) {
    return 'あと$minutes分';
  }

  @override
  String get stopPassed => '通過';

  @override
  String get stopAtStop => '停車中';

  @override
  String get stopNext => '次';

  @override
  String get stopUpcoming => 'これから';

  @override
  String get followStop => 'この停留所をフォロー';

  @override
  String get followSaved => '停留所をフォローしました';

  @override
  String alertSaved(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知設定を保存しました',
      'other': '保存しました',
    });
    return '$_temp0';
  }

  @override
  String followWaitingNew(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'まだ通知は届きません。電波のあるところでアプリを開くと、届くようになります。',
      'other': 'フォローはまだ反映されていません。電波のあるところでアプリを開くと、反映されます。',
    });
    return '$_temp0';
  }

  @override
  String get followWaitingChange => '変更はまだ反映されていません。電波のあるところでアプリを開くと、反映されます。';

  @override
  String followPaused(String operator, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'バスの現在地と到着のお知らせは',
      'other': 'バスの現在地の表示は',
    });
    return '$_temp0、いまお休みしています。再開すると自動で元に戻ります。バスの運行については$operatorにご確認ください。';
  }

  @override
  String followPausedNoName(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'バスの現在地と到着のお知らせは',
      'other': 'バスの現在地の表示は',
    });
    return '$_temp0、いまお休みしています。再開すると自動で元に戻ります。バスの運行については事業者にご確認ください。';
  }

  @override
  String followStoppedWaiting(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '電波のあるところでアプリを開くまでは、通知が届くことがあります。',
      'other': '電波のあるところでアプリを開くと、反映されます。',
    });
    return 'フォローをやめました。$_temp0';
  }

  @override
  String get followRefused => 'フォローの変更を保存できませんでした。もう一度お試しください。';

  @override
  String alertSettings(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知設定',
      'other': 'フォローの設定',
    });
    return '$_temp0';
  }

  @override
  String get alertWhen => 'バスが次の状態になったら知らせる';

  @override
  String get alertByMinutes => '到着の何分前';

  @override
  String get alertByStops => '何停留所前';

  @override
  String alertMinutesAway(int count) {
    return '$count分前';
  }

  @override
  String alertStopsAway(int count) {
    return '$count停留所前';
  }

  @override
  String get alertNotifyPassed => 'バスが停留所を通過したときも知らせる';

  @override
  String get alertPause => '通知を一時停止';

  @override
  String get alertPauseOff => '停止しない';

  @override
  String get alertPauseToday => '今日';

  @override
  String get alertPauseUntilDate => '日付を指定…';

  @override
  String alertPausedThrough(String date) {
    return '$date まで停止中';
  }

  @override
  String get pushNotReady => 'プッシュ通知は今後のバージョンで対応します。通知設定は保存され、そのときに使われます。';

  @override
  String get pushAskTitle => 'この停留所の通知を受け取りますか？';

  @override
  String get pushAskBody =>
      'バスがあと数分で到着するときや、遅れ・運休をお知らせします。このあと、通知の許可を端末が確認します。';

  @override
  String get notNow => '後で';

  @override
  String get save => '保存';

  @override
  String get unfollow => 'フォローをやめる';

  @override
  String get newsTitle => 'お知らせ';

  @override
  String get newsEmpty => 'お知らせはありません';

  @override
  String get linksHeader => 'リンク・連絡先';

  @override
  String get notInYourLanguage => '選択した言語では提供されていません。';

  @override
  String get calendarTitle => '運行カレンダー';

  @override
  String get calendarServiceDay => '運行日';

  @override
  String get calendarNoService => '運行なし';

  @override
  String get calendarExtraDay => '臨時運行日';

  @override
  String get calendarChanges => '変更';

  @override
  String get calendarHolidaysNote => '臨時運行日として表示されている日を除き、祝日はバスが運行しません。';

  @override
  String get previousMonth => '前の月';

  @override
  String get nextMonth => '次の月';

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsLanguage => '言語';

  @override
  String get settingsTheme => '画面の色';

  @override
  String get themeAuto => '自動';

  @override
  String get themeLight => 'ライト';

  @override
  String get themeDark => 'ダーク';

  @override
  String get themeAutoHint => '自動は端末の設定に合わせます。';

  @override
  String get settingsYourBuses => '利用中のバス';

  @override
  String get leave => '退出';

  @override
  String leaveConfirmTitle(String operator) {
    return '$operator から退出しますか？';
  }

  @override
  String leaveConfirmBody(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '路線と通知が',
      'other': '路線とフォロー中の停留所が',
    });
    return '$_temp0この端末から消えます。再度参加するには招待コードが必要です。';
  }

  @override
  String get cancel => 'キャンセル';

  @override
  String get delete => '削除';

  @override
  String get settingsPrivacy => 'プライバシーとデータ';

  @override
  String get privacyText =>
      'Buspilotにアカウントは必要ありません。サーバーには、この端末について次の情報を保存します：匿名ID、言語、端末の種類（AndroidかiOSか）と最後にアプリを使った日時、プッシュトークン（通知を有効にした場合）、フォローしている停留所と便（曜日などの通知設定を含む）、参加したバスサービス、QRコード・リンク・検索から追加した路線、匿名IDでサインインした記録（IPアドレスを含む）。送った通知の記録、フォローが終わったり変わったりしたことのお知らせ、フォローをやめた停留所は30日間、招待コードの入力に失敗した記録は1日だけ保存します。名前・メールアドレス・電話番号・位置情報は保存しません。\n\n時刻表からバスを探すときは、使う都道府県の時刻表を丸ごとこの端末に入れて、端末の中で探します。このダウンロードでは、ほとんどの場合、匿名IDを送りません。匿名IDを送るのは、このアプリの中だけで表示できるバス会社の時刻表の一覧を確認するとき、その時刻表をダウンロードするとき、地図に出す路線の線をダウンロードするときです。また、バスの現在地や遅れなどの運行状況が分かる路線では、バスのページを開いている間も、運行状況を受け取るために匿名IDを送ります。運行状況が分かる停留所で次のバスを表示している間も同じです。このときサーバーに分かるのは、どの都道府県の時刻表、どの路線の線をダウンロードしたか、どの路線のバスを開いたか、どの停留所の次のバスを表示したかだけです。保存した路線やフォローしているバスの運行状況も、アプリを使っている間、匿名IDを送って受け取ります。入力した文字はサーバーに送りません。都道府県を選んだり近くの停留所を探したりするためにスマホの現在地を使うことを許可した場合も、その位置はこの端末の中だけで使い、送りません。\n\nBuspilotを90日間使わないと、これらはすべてサーバーから削除されます。アプリを開いたときや、到着・遅れ・運休のお知らせが届いたときは、使ったことになります。停留所をフォローしているか、バスサービスに参加していて、通知を有効にしている場合は、削除の約1週間前に一度お知らせします。\n\n下のボタンで、これらすべてをサーバーとこの端末からすぐに削除できます。これまでに表示した地図のデータも消えます。';

  @override
  String get deleteData => 'データを削除';

  @override
  String get deleteConfirmTitle => 'データを削除しますか？';

  @override
  String deleteConfirmBody(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'バスサービス、フォロー中の停留所、通知設定を',
      'other': 'バスサービス、フォロー中の停留所を',
    });
    return 'この端末の匿名ID、$_temp0サーバーとこの端末から削除します。再度参加するには招待コードが必要です。';
  }

  @override
  String get settingsAbout => 'Buspilotについて';

  @override
  String get sourceCode => 'ソースコード（AGPL-3.0）';

  @override
  String get licenses => 'オープンソースライセンス';

  @override
  String get settingsNoBusesBody => '招待コードかQRコードで参加できます。';

  @override
  String get settingsTimetableData => '時刻表データと出典';

  @override
  String get privacyRowTitle => 'プライバシー';

  @override
  String get privacyRowSubtitle => '保存する情報と、データの削除';

  @override
  String get privacyPolicyLink => 'プライバシーポリシー全文（ウェブサイト）';

  @override
  String get websiteLink => 'Buspilotのウェブサイト';

  @override
  String get feedback => 'ご意見・ご感想を送る';

  @override
  String get feedbackHint => 'メールを作成します。入るのはアプリのバージョンと、端末のOSとバージョンだけです。';

  @override
  String get feedbackSubject => 'Buspilotへのご意見';

  @override
  String feedbackBodyInfo(String version, String system) {
    return 'アプリのバージョン: $version\n端末のOSとバージョン: $system';
  }

  @override
  String feedbackNoMailApp(String address) {
    return 'メールアプリが見つかりません。$address までメールでお送りください。';
  }

  @override
  String get whatsNew => 'アプリの更新情報';

  @override
  String get whatsNewSubtitle => 'バージョンごとの変更点（ウェブサイト）';

  @override
  String get whatsNewNewerBuild => '新しいバージョンがあります';

  @override
  String get appVersion => 'アプリのバージョン';

  @override
  String get operatorAllNews => 'お知らせをすべて見る';

  @override
  String get leaveService => 'このバスサービスから退出';

  @override
  String get startOfflineTitle => '接続できません';

  @override
  String get startOfflineBody => '初回起動時にはインターネット接続が必要です。';

  @override
  String get loading => '読み込み中…';

  @override
  String get retry => '再試行';

  @override
  String get updateRequiredTitle => 'Buspilotを更新してください';

  @override
  String get updateRequiredBody =>
      'このバージョンのアプリは、Buspilotにつながらなくなりました。引き続き使うには、アプリを最新版に更新してください。';

  @override
  String get updateRequiredButton => 'アプリを更新する';

  @override
  String get updateNoticeText => 'Buspilotの新しいバージョンがあります。';

  @override
  String get updateNoticeButton => '更新する';

  @override
  String get updateNoticeClose => '閉じる';

  @override
  String get betaNoteTitle => 'ベータ版（テスト公開中）';

  @override
  String get betaNoteBody =>
      'Buspilotは現在テスト中です。路線バスの時刻表は、すでに調べられます。おかしな点や足りないものがあれば、お知らせください。';

  @override
  String get betaNoteBodyNoSearch =>
      'Buspilotは現在テスト中です。おかしな点や足りないものがあれば、お知らせください。';

  @override
  String get channelArrivalAlerts => '到着のお知らせ';

  @override
  String get channelTripChanges => '遅れ・運休のお知らせ';

  @override
  String get channelNews => 'お知らせ';

  @override
  String get alertShow => '表示';

  @override
  String get postCategoryCancellation => '運休';

  @override
  String get postCategoryDelay => '遅れ';

  @override
  String get postCategoryGeneral => 'お知らせ';

  @override
  String get postCategoryEvent => '行事';

  @override
  String get newsCategories => 'カテゴリ';

  @override
  String get newsCategoriesNote => '表示するお知らせを選びます。この端末の一覧にのみ反映されます。';

  @override
  String newsHidden(int count) {
    return '$count件のお知らせを非表示中';
  }

  @override
  String get calendarHolidaysHeader => '祝日';

  @override
  String get miniMapFollowHint => 'フォローした停留所は小さな地図に表示されます（バスサービスごとに2つまで）。';

  @override
  String get miniMapLimit =>
      'この停留所の地図はありません。地図に表示されるのは、バスサービスごとにフォローした停留所2つまでです。フォローを解除しても、その枠は30日間使われたままになります。';

  @override
  String get liveTripsHeader => '臨時便';

  @override
  String liveTripVisibleUntil(String time) {
    return '$timeまで表示';
  }

  @override
  String liveTripNextStop(String stop) {
    return '次: $stop';
  }

  @override
  String get liveTripEnded => 'フォローしていた臨時便は表示されなくなりました';

  @override
  String get liveTripGone => 'この便の表示は終了しました。';

  @override
  String get statusOnTime => '時刻どおり';

  @override
  String get statusDelayed => '少し遅れています';

  @override
  String get statusArriving => 'まもなく到着';

  @override
  String get statusAtStop => '停留所にいます';

  @override
  String get statusUnknown => '位置不明';

  @override
  String get statusNotStarted => '運行前';

  @override
  String etaInMinutes(int minutes) {
    return 'あと $minutes分';
  }

  @override
  String get etaDue => 'まもなく到着します';

  @override
  String etaArrivesAt(String stop, String time) {
    return '「$stop」に $time 到着予定';
  }

  @override
  String etaDepartsAt(String stop, String time) {
    return '「$stop」を $time 出発予定';
  }

  @override
  String get etaDepartDue => 'まもなく出発します';

  @override
  String etaArrivesAround(String stop, String time, int minutes) {
    return '「$stop」に $time ごろ到着予定（約$minutes分遅れ）';
  }

  @override
  String arrivalDeparted(String time) {
    return '$time 出発済み';
  }

  @override
  String get stopDeparted => '出発済み';

  @override
  String stopNextIn(int minutes, String time) {
    return 'あと約$minutes分 · $time';
  }

  @override
  String stopNextDue(String time) {
    return 'まもなく到着 · $time';
  }

  @override
  String stopNextDepartIn(int minutes, String time) {
    return 'あと約$minutes分 · $time 発';
  }

  @override
  String stopNextDepartSoon(String time) {
    return 'まもなく出発 · $time';
  }

  @override
  String stopNextNowTimetable(String time) {
    return 'まもなく · $time';
  }

  @override
  String stopNextDepartNowTimetable(String time) {
    return 'まもなく出発 · $time';
  }

  @override
  String stopNextTimetable(String time) {
    return '時刻表では $time';
  }

  @override
  String get routeStart => '始発';

  @override
  String get routeDestination => '終点';

  @override
  String get routeStartAndDestination => '始発・終点';

  @override
  String statusBetween(String from, String to) {
    return '$fromと$toの間を走行中';
  }

  @override
  String statusBusAtStop(String stop) {
    return '$stopに停車中';
  }

  @override
  String statusToFirst(String stop) {
    return '$stopに向かっています';
  }

  @override
  String statusEtaTo(String stop, int minutes) {
    return '$stopまで あと約$minutes分';
  }

  @override
  String statusEtaDue(String stop) {
    return 'まもなく$stopに到着します';
  }

  @override
  String statusEtaDepartIn(String stop, int minutes) {
    return '$stopを あと約$minutes分で出発します';
  }

  @override
  String statusEtaDepartSoon(String stop) {
    return 'まもなく$stopを出発します';
  }

  @override
  String statusLate(int minutes) {
    return '約$minutes分遅れています';
  }

  @override
  String statusNoPosition(int minutes) {
    return 'バスの位置を確認しています（約$minutes分前から）。時刻は変わることがあります。';
  }

  @override
  String statusBeforeStart(String time) {
    return '$timeに出発予定です';
  }

  @override
  String get statusFinished => 'この便の運行は終了しました';

  @override
  String get statusCancelled => 'この便は運休です';

  @override
  String get mapHide => '地図をたたむ';

  @override
  String get mapShow => '地図を表示';

  @override
  String get mapFullscreen => '地図を全画面で表示';

  @override
  String get mapExitFullscreen => '全画面を閉じる';

  @override
  String statusScheduledNoLive(String time) {
    return '時刻表では$time発です。運行の情報はまだありません。';
  }

  @override
  String statusLeftLast(String stop) {
    return '$stopに到着しました';
  }

  @override
  String get mapFollowBus => 'バスを追って表示';

  @override
  String get mapStopFollowing => 'バスを追うのをやめる';

  @override
  String stopsHidden(int count) {
    return '… 他$count停留所 …';
  }

  @override
  String get listAllStops => 'すべての停留所';

  @override
  String get listNearBus => 'バスの近くだけ';

  @override
  String stopsHiddenShow(int count) {
    return 'ほかの$count停留所を表示';
  }

  @override
  String get mapBackToBus => 'バスの位置に戻る';

  @override
  String get stopArrived => '到着';

  @override
  String arrivalArrived(String time) {
    return '$time 到着';
  }

  @override
  String tripNextOn(String day, String time) {
    return '次の便 · $day $time';
  }

  @override
  String get dayTomorrow => '明日';

  @override
  String get publicOpening => 'バスの時刻を開いています…';

  @override
  String get publicEndedTitle => 'このバスはここでは表示されなくなりました';

  @override
  String get publicEndedBody =>
      'コードが古いか、事業者がこのバスの表示をやめた可能性があります。いまの時刻は事業者にお問い合わせください。';

  @override
  String publicEndedContact(String operator) {
    return '$operator への連絡';
  }

  @override
  String get publicLimitReached =>
      '追加した路線がこの端末にたくさんあります。設定で不要な路線を削除してから、もう一度読み取ってください。';

  @override
  String get publicRateLimited => 'この1時間に多くの路線が追加されました。1時間後にもう一度読み取ってください。';

  @override
  String get publicNotChecked => 'バスの時刻を開けませんでした。もう一度お試しください。';

  @override
  String get backToHome => 'ホームに戻る';

  @override
  String get scanAgainTitle => 'バス停などでQRコードを読み取りましたか？';

  @override
  String get scanAgainBody => 'ここでもう一度読み取ると、バスがいつ来るかがわかります。次回からもすぐ開けます。';

  @override
  String get scanAgainButton => 'もう一度読み取る';

  @override
  String get settingsPublicRoutes => '追加した路線';

  @override
  String get removeRoute => '削除';

  @override
  String removeRouteConfirmTitle(String route) {
    return '$route を削除しますか？';
  }

  @override
  String removeRouteConfirmBody(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '停留所と通知が',
      'other': '停留所が',
    });
    return '$_temp0この端末から消えます。もう一度追加するには、QRコードを読み取ってください。検索で見つけた路線は、もう一度検索してください。';
  }

  @override
  String get followMore => '詳しく設定';

  @override
  String get followWhichBuses => 'どのバス';

  @override
  String followBusesRoute(String route) {
    return '$routeのバス';
  }

  @override
  String get followBusesSeveral => 'この停留所のいくつかの路線';

  @override
  String get followBusesAny => 'この停留所に来るすべてのバス';

  @override
  String get followBusesOne => '1本だけ';

  @override
  String get followPickRoute => '路線を1つ以上選んでください。';

  @override
  String get followPickDeparture => '便を選んでください。';

  @override
  String get followWhichDays => 'どの日';

  @override
  String get followDaysService => 'バスが走る日は毎日';

  @override
  String get followDaysWeekdays => '選んだ曜日だけ';

  @override
  String get followDaysOnce => '1回だけ';

  @override
  String followDaysOnceOn(String date) {
    return '$dateの1回だけ';
  }

  @override
  String get followPickWeekday => '曜日を1つ以上選んでください。';

  @override
  String get followPickDate => '日付を選ぶ';

  @override
  String get followWhichTrips => 'どの便';

  @override
  String get followThisTripOnly => 'この便だけ';

  @override
  String followTeamTrips(String team) {
    return 'ここに止まる$teamの便すべて';
  }

  @override
  String followTeamNote(String team, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '次回からも、$teamの便がここに止まるときにお知らせします。',
      'other': '次回以降も、ここに止まる$teamの便をホームに表示します。',
    });
    return '$_temp0';
  }

  @override
  String followSumTeam(String team) {
    return '$teamの便';
  }

  @override
  String get followSomeStop => 'フォローしている停留所';

  @override
  String followTeamStop(String team) {
    return '$teamの停留所';
  }

  @override
  String noticeTeamEnded(String team, String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '便の通知を止めました。',
      'other': '便のフォローを終了しました。',
    });
    return '$teamのメンバーではなくなりました。「$stop」に止まる$teamの$_temp0';
  }

  @override
  String get weekdayNames => '月,火,水,木,金,土,日';

  @override
  String followAddAnother(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'この停留所に別の通知を追加',
      'other': 'この停留所のほかのバスもフォロー',
    });
    return '$_temp0';
  }

  @override
  String get followSumSep => '・';

  @override
  String get followSumAny => 'すべてのバス';

  @override
  String followSumTrip(String time) {
    return '$timeに来る便';
  }

  @override
  String get followSumDaily => '毎日';

  @override
  String get followSumWeekdays => '平日';

  @override
  String get followSumWeekend => '土日';

  @override
  String followSumOnce(String date) {
    return '$dateのみ';
  }

  @override
  String followSumMinutes(int count) {
    return '$count分前';
  }

  @override
  String followSumStops(int count) {
    return '$count停留所前';
  }

  @override
  String noticeStopRemoved(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '停留所「$stop」はなくなりました。$_temp0';
  }

  @override
  String noticeRouteEnded(String route, String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '$routeは「$stop」に止まらなくなりました。$_temp0';
  }

  @override
  String noticeRouteNarrowed(String route, String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'ほかの路線の通知は続きます。',
      'other': 'ほかの路線のフォローは続きます。',
    });
    return '$routeは「$stop」に止まらなくなりました。$_temp0';
  }

  @override
  String noticeTripEnded(String stop, String time, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '「$stop」の$timeの便はなくなりました。$_temp0';
  }

  @override
  String noticeTripEndedNoTime(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '「$stop」のフォローしていた便はなくなりました。$_temp0';
  }

  @override
  String noticeMoved(String stop, String from, String to, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'お知らせは$toのバスで続きます。',
      'other': 'フォローは$toのバスで続きます。',
    });
    return '時刻表が新しくなりました。「$stop」の$fromのバスは$toになりました。$_temp0';
  }

  @override
  String noticeMovedSameTime(String stop, String time, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '「$stop」の$timeのバスのお知らせは、これまでどおり届きます。',
      'other': '引き続き、「$stop」の$timeのバスをフォローします。',
    });
    return '時刻表が新しくなりました。$_temp0';
  }

  @override
  String noticeMovedNoTime(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'のお知らせは、',
      'other': 'のフォローは、',
    });
    return '時刻表が新しくなりました。「$stop」$_temp0新しい時刻のバスで続きます。';
  }

  @override
  String noticeNearby(String stop) {
    return '近くの「$stop」をフォローする';
  }

  @override
  String get noticeClose => 'OK';

  @override
  String noticeRoutesEndedNoName(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '選んだ路線は「$stop」に止まらなくなりました。$_temp0';
  }

  @override
  String noticeRoutesNarrowedNoName(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'ほかの路線の通知は続きます。',
      'other': 'ほかの路線のフォローは続きます。',
    });
    return '「$stop」に止まらなくなった路線があります。$_temp0';
  }

  @override
  String noticeTripSkips(String stop, String time, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '$time発の便は「$stop」に止まらなくなりました。$_temp0';
  }

  @override
  String noticeTripSkipsNoTime(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return 'フォローしていた便は「$stop」に止まらなくなりました。$_temp0';
  }

  @override
  String noticeNoAccess(String stop, String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を止めました。',
      'other': 'フォローを終了しました。',
    });
    return '「$stop」の路線は、この端末では表示できなくなりました。$_temp0';
  }

  @override
  String get followTripGone => 'この便は時刻表からなくなりました。ほかの便を選んでください。';

  @override
  String get followNoBusThatDay => 'この日に来る便はありません。';

  @override
  String get followNoTimetableYet => 'この日の時刻表はまだありません。';

  @override
  String get followDepartureNight => '深夜便';

  @override
  String followDepartureNext(String date) {
    return '次は$date';
  }

  @override
  String get followDepartureSomeDays => '決まった日だけ';

  @override
  String followDepartureFrom(String date) {
    return '$dateから';
  }

  @override
  String stopServedFrom(String date) {
    return 'この停留所には$dateから停まります';
  }

  @override
  String timetableFrom(String date) {
    return '$dateからの時刻表です';
  }

  @override
  String get noticeSomeStop => 'フォローしていた停留所';

  @override
  String get findQuestion => 'どこへ行きますか？';

  @override
  String get findField => '停留所の名前で探す';

  @override
  String get findPrivacy =>
      '都道府県の時刻表を丸ごとこの端末に入れて、端末の中で探します。入力した文字や現在地は、Buspilotに送りません。';

  @override
  String get findDestinationTitle => '行き先';

  @override
  String get findStartTitle => 'どこから乗りますか？';

  @override
  String findStartIntro(String stop) {
    return '行き先は「$stop」。乗る停留所を選んでください。';
  }

  @override
  String findFromIntro(String stop) {
    return '「$stop」から乗ります。行き先を選んでください。';
  }

  @override
  String get findHint => '停留所の名前（漢字・かな・ローマ字）';

  @override
  String findNoMatch(String query) {
    return '「$query」に合う停留所はありません。';
  }

  @override
  String get findInvitedNote => '招待コードで参加したバスは、検索には出ません。';

  @override
  String findPoles(int count) {
    return 'のりば $countか所';
  }

  @override
  String get findTimetableButton => '時刻表';

  @override
  String get timetableBadge => '時刻表';

  @override
  String timetableIn(int minutes) {
    return '時刻表では あと$minutes分';
  }

  @override
  String get timetableNow => '時刻表では まもなく';

  @override
  String get timetableNote =>
      '到着時刻の予想が届いていないため、予定の時刻を表示しています。地図に輪の形で出るバスは、時刻表から計算した位置の目安です。遅れは分かりません。';

  @override
  String rideDepart(String time) {
    return '$time 発';
  }

  @override
  String rideArrive(String time, String stop) {
    return '$time 着 $stop';
  }

  @override
  String rideFrom(String stop) {
    return '$stop から乗る';
  }

  @override
  String rideNextStop(String stop) {
    return '次は「$stop」';
  }

  @override
  String rideToward(String headsign) {
    return '$headsign 行き';
  }

  @override
  String rideStopsBetween(int count, int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '途中 $count停留所',
      zero: '途中の停留所なし',
    );
    return '$_temp0・$minutes分';
  }

  @override
  String fareAdult(String yen) {
    return '運賃 $yen円（大人）';
  }

  @override
  String get fareFree => '運賃 無料';

  @override
  String get rideLater => 'その後';

  @override
  String get rideNoMoreToday => '今日はもうありません。';

  @override
  String get rideTomorrow => '明日';

  @override
  String get rideNone => 'この2つの停留所の間は、この先1日、乗り換え1回でも行けるバスがありません。';

  @override
  String get rideReturn => '帰りを探す';

  @override
  String get rideBoard => '乗る';

  @override
  String get rideAlight => '降りる';

  @override
  String get rideDetailTitle => 'このバス';

  @override
  String get stopDepartures => '次のバス';

  @override
  String get stopNoDepartures => 'この先1日、ここから出るバスはありません。';

  @override
  String get stopFindFromHere => 'ここから行き先を探す';

  @override
  String get dataTitle => '時刻表データ';

  @override
  String get dataIntro => 'バス事業者や自治体の時刻表です。「時刻表のみ」とあるものには、バスの現在地は含まれません。';

  @override
  String dataValid(String from, String to) {
    return '$from〜$to の時刻表';
  }

  @override
  String dataAsOf(String date) {
    return '$date時点';
  }

  @override
  String get dataTimetableOnly => '時刻表のみ';

  @override
  String dataLicence(String licence) {
    return 'ライセンス: $licence';
  }

  @override
  String dataChecked(String time) {
    return '新しい時刻表を $time に確認しました';
  }

  @override
  String get dataNone => 'この端末には、まだ時刻表データがありません。';

  @override
  String get openDataTitle => '時刻表データについて';

  @override
  String openDataPublisher(String publisher) {
    return '公開元: $publisher';
  }

  @override
  String openDataFeed(String name) {
    return '時刻表データ: $name';
  }

  @override
  String openDataAsOf(String date) {
    return '$date時点の時刻表';
  }

  @override
  String openDataObtained(String date) {
    return 'Buspilotが$dateに取得';
  }

  @override
  String openDataSource(String provider) {
    return '$providerから入手';
  }

  @override
  String get openDataOdpt =>
      'このデータは公共交通オープンデータセンターが提供しています。バス事業者のデータを元にしていますが、正確で完全とは限りません。内容についてはバス事業者ではなく、下の連絡先にお問い合わせください。';

  @override
  String get openDataNote => '時刻表は変わることがあります。誤りや古い内容が含まれることもあり、正確さは保証できません。';

  @override
  String openDataContact(String address) {
    return 'このデータについてのお問い合わせ: $address';
  }

  @override
  String attributionSource(String provider, String processedBy) {
    return '$providerより、$processedBy。';
  }

  @override
  String get homeInviteTitle => '招待コードをお持ちですか？';

  @override
  String get transferIntro => '直通のバスはありません。1回乗り換えで行けます。';

  @override
  String transferAt(String stop, int minutes) {
    return '「$stop」で乗り換え・待ち$minutes分';
  }

  @override
  String get transferOtherPole => '次のバスは、同じ名前の別ののりばから出ます。';

  @override
  String transferTotal(int minutes) {
    return '全体で$minutes分';
  }

  @override
  String findFollow(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'このバスの時刻の前に知らせる',
      'other': 'このバスをホームに追加',
    });
    return '$_temp0';
  }

  @override
  String findFollowThisBus(String time) {
    return 'このバスだけ（$time 発）';
  }

  @override
  String findFollowRoute(String route) {
    return 'この停留所の$routeすべて';
  }

  @override
  String get findFollowWhen => 'いつ知らせるか';

  @override
  String get findFollowWeekdays => '月〜金';

  @override
  String get timetableNoteRide => '時刻は予定の時刻です。バスが走り始めると、時刻どおりかどうかがここに表示されます。';

  @override
  String get timetableNoteTap =>
      '時刻は予定の時刻です。現在地が分かるバスもあります。バスをタップすると、時刻どおりかどうかを見られます。';

  @override
  String get rideNoSignal => 'バスがいつ来るか、今は分かりません。時刻は予定の時刻です。';

  @override
  String get rideTimesPlanned => '下の時刻は予定の時刻です。';

  @override
  String get rideMap => 'バスを地図で見る';

  @override
  String get foundRouteAdds => 'この路線がアプリに追加されます。設定からいつでも削除できます。';

  @override
  String get foundRouteEnded => 'この路線はBuspilotでは表示されなくなりました。';

  @override
  String get foundRouteLimit =>
      '追加した路線がこの端末にたくさんあります。設定で不要な路線を削除してから、もう一度お試しください。';

  @override
  String get foundRouteWait => 'この1時間に多くの路線が追加されました。1時間後にもう一度お試しください。';

  @override
  String get findFollowLive => 'バスの実際の位置に合わせてお知らせします。バスが遅れているときは、お知らせも遅れて届きます。';

  @override
  String get dataOffice => '事業者がBuspilotに登録している時刻表です。バスの現在地も見られます。';

  @override
  String get rideNoConnection => '時刻どおりかどうかを、今は確認できません。時刻は予定の時刻です。';

  @override
  String get rideNoNews => 'このバスの運行状況はまだ届いていません。時刻は予定の時刻です。';

  @override
  String get rideTimeOver => '時刻表では、この便はもう終点に着いている時間です。下の時刻は予定の時刻です。';

  @override
  String findFollowTimetable(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '時刻表だけのデータです。通知は予定の時刻をもとに届きます。遅れは分かりません。',
      'other': '時刻表だけのデータです。遅れは分かりません。',
    });
    return '$_temp0';
  }

  @override
  String findFollowPublisher(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'バス会社の運行情報が届いているときは予想の時刻をもとに、届いていないときは予定の時刻をもとにお知らせします。',
      'other': 'バス会社の運行情報が届いているときは、遅れも表示します。',
    });
    return '$_temp0';
  }

  @override
  String get stopLiveNote =>
      'ライブの印がある時刻は、バス会社の運行情報による予想で、遅れも含みます。ほかの時刻は予定の時刻です。';

  @override
  String get publisherNotice => 'バス会社からのお知らせ';

  @override
  String get publisherNoticeInJapanese => 'バス会社からのお知らせ（日本語）';

  @override
  String get publisherNoticeSomeBuses => 'この路線の一部の便についてのお知らせです';

  @override
  String get publisherNoticeMore => '全文を読む';

  @override
  String get publisherNoticeLess => '短く表示';

  @override
  String publisherNoticeLink(String site) {
    return 'くわしくは $site へ';
  }

  @override
  String get stopSkipped => '停まりません';

  @override
  String arrivalSkipped(String time) {
    return 'この停留所には停まりません（$timeの便）';
  }

  @override
  String rideSkipped(String stop) {
    return 'この便は「$stop」に停まりません';
  }

  @override
  String findFollowSave(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '知らせる',
      'other': 'ホームに追加',
    });
    return '$_temp0';
  }

  @override
  String get findFollowSaved => 'ホームに追加しました';

  @override
  String findFollowExisting(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'この停留所のこのバスは、もう通知を受け取る設定になっています。',
      'other': 'このバスは、もうホームに追加してあります。',
    });
    return '$_temp0';
  }

  @override
  String get nearbyTitle => '近くの停留所';

  @override
  String get nearbyUsePosition => '現在地を使う';

  @override
  String get nearbyFinding => '現在地を調べています…';

  @override
  String get nearbyNoFix => 'いまは現在地が分かりませんでした。地図で停留所を選ぶか、名前で探してください。';

  @override
  String get nearbyApproximate => '現在地はおおよそなので、距離がずれることがあります。';

  @override
  String get nearbyNoPosition =>
      '現在地が分かりません。地図で停留所を選ぶか、名前で探してください。現在地を使うには、端末の設定でBuspilotに位置情報を許可してください。';

  @override
  String get nearbyPickOnMap => '地図の停留所をタップすると、次のバスが出ます。';

  @override
  String nearbyDistance(int metres, int minutes) {
    return '${metres}m・徒歩 約$minutes分';
  }

  @override
  String get nearbyNone => '2km以内に停留所はありません。';

  @override
  String findFollowTitle(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'バスの通知',
      'other': 'ホームに表示',
    });
    return '$_temp0';
  }

  @override
  String findReminderSet(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': 'このバスの通知は設定してあります（変更・解除）',
      'other': 'このバスはホームに追加してあります（変更・解除）',
    });
    return '$_temp0';
  }

  @override
  String get findReminderPaused => 'このバスの通知は一時停止中です（変更・解除）';

  @override
  String get statusDeparting => 'まもなく出発';

  @override
  String etaDepartsAround(String stop, String time, int minutes) {
    return '「$stop」を $time ごろ出発予定（約$minutes分遅れ）';
  }

  @override
  String arrivalLastTimetable(String time) {
    return '今日の最終: 時刻表では $time 発';
  }

  @override
  String arrivalLastArrTimetable(String time) {
    return '今日の最終: 時刻表では $time 着';
  }

  @override
  String stopNextInTimetable(int minutes, String time) {
    return 'あと$minutes分 · $time';
  }

  @override
  String stopNextDepartInTimetable(int minutes, String time) {
    return 'あと$minutes分 · $time 発';
  }

  @override
  String statusTimetableOver(String time) {
    return '終点 $time 着';
  }

  @override
  String get timetableAbout => '時刻表について';

  @override
  String statusTimetableBetween(String from, String to) {
    return 'いま$fromと$toの間（目安）';
  }

  @override
  String statusTimetableAtStop(String stop) {
    return 'いま$stopに停車中（目安）';
  }

  @override
  String statusTimetableEtaTo(String stop, int minutes) {
    return '$stopまで あと$minutes分';
  }

  @override
  String statusTimetableDue(String stop) {
    return 'まもなく$stop';
  }

  @override
  String statusTimetableDepartSoon(String stop) {
    return 'まもなく$stopを出発';
  }

  @override
  String get mapEstimateLabel => '時刻表での位置（目安）';

  @override
  String tripLine(String state, String trip) {
    return '$state · $trip';
  }

  @override
  String tripOf(String time) {
    return '$timeの便';
  }

  @override
  String tripStartsIn(int minutes) {
    return 'あと$minutes分';
  }

  @override
  String get patternsTitle => '行き先・通る停留所を選ぶ';

  @override
  String patternsOther(int count) {
    return 'ほかの行き先・通り方（$count）';
  }

  @override
  String patternVia(String stop) {
    return '$stop 経由';
  }

  @override
  String patternNotVia(String stop) {
    return '$stopには停まりません';
  }

  @override
  String patternOrder(String first, String then) {
    return '$first → $then の順';
  }

  @override
  String patternTimes(String stop, int count) {
    return '$stopに$count回停まります';
  }

  @override
  String patternNumber(int number) {
    return 'その$number';
  }

  @override
  String get tripsToday => '今日の便';

  @override
  String tripsFinished(int count) {
    return '終わった便（$count）';
  }

  @override
  String get tripShown => '表示中';

  @override
  String get otherTripsShort => 'ほかの便';

  @override
  String get liveBadge => 'ライブ';

  @override
  String get liveAbout => 'ライブについて';

  @override
  String get liveNote => 'バスから届いた位置と時刻を表示しています。遅れも分かります。';

  @override
  String stopFollowed(String alerts) {
    String _temp0 = intl.Intl.selectLogic(alerts, {
      'on': '通知を受け取る停留所',
      'other': 'フォロー中の停留所',
    });
    return '$_temp0';
  }

  @override
  String get stopFollowedPaused => '通知を一時停止中の停留所';

  @override
  String get tripStateRunning => '運行中';

  @override
  String get captchaHint => 'ロボットではないことを確かめるため、チェックを入れてください。';

  @override
  String get areaSetupTitle => '時刻表の準備';

  @override
  String get areaLocating => '現在地の都道府県を調べています…';

  @override
  String areaLoading(String names, String size) {
    return '$namesの時刻表を入れています（$size）…';
  }

  @override
  String get areaSetupNote =>
      'バスを探すために、いまいる都道府県の時刻表をこの端末に入れます。県境の近くでは、となりの県の分も入れます。現在地はこの端末の中だけで使い、Buspilotには送りません。';

  @override
  String get areaPickMyself => '都道府県を自分で選ぶ';

  @override
  String get areaPickTitle => '都道府県を選ぶ';

  @override
  String get areaPickIntro => 'バスを探したい都道府県を選んでください。その時刻表をこの端末に入れます。';

  @override
  String get areaNoPosition => '現在地が分からないため、一覧から選んでください。その時刻表をこの端末に入れます。';

  @override
  String get areaNoneNear => '現在地の近くの時刻表は、まだありません。ほかの都道府県を一覧から選べます。';

  @override
  String get areaBusy => 'いま混み合っています。しばらくすると、アプリが自動でもう一度試します。';

  @override
  String get areaFailed => '時刻表を入れられませんでした。電波のよいところで、もう一度お試しください。';

  @override
  String get areaOnPhone => 'この端末に入っています';

  @override
  String get areaFollowed => '追加した停留所や路線があるため、入れてあります';

  @override
  String get areaContinue => 'バスを探す';

  @override
  String get areaMore => 'ほかの都道府県の停留所も探す';

  @override
  String areaSize(String mb) {
    return '${mb}MB';
  }

  @override
  String get listSeparator => '・';

  @override
  String statusLeft(String stop) {
    return '$stopを出発しました';
  }

  @override
  String statusPassed(String stop) {
    return '$stopを通過しました';
  }

  @override
  String get anyOrderHeader => '順番は決まっていません';

  @override
  String get anyOrderOpen => '最後の停留所を回る順番はまだ決まっていません';

  @override
  String get anyOrderHint => 'バスがこの停留所に向かい始めると、到着予定の時刻が表示されます。';

  @override
  String anyOrderPlanned(String time) {
    return '予定 $time';
  }

  @override
  String get arrivalNoTimeYet => '到着時刻はまだ分かりません';
}
