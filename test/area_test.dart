import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_search.dart';
import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/area/area_trips.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m, {int day = 23}) => DateTime.utc(2026, 11, day, h - 9, m);

AreaData _area() => AreaData.fromJson(areaFile(), version: 'v1');

StopGroup _group(AreaData a, String ja) => StopGroup.named(a, ja);

void main() {
  setUpAll(initTimeZones);

  group('area file', () {
    test('parses, ignoring unknown fields, and indexes poles and visits', () {
      final a = _area();
      expect(a.id, 'jp-16');
      expect(a.operators.single.attribution.licenceId, 'CC0 1.0');
      expect(a.operators.single.realtime, isFalse);
      expect(a.groups[0], [0, 1]);
      expect(a.visits[1], [(pattern: 0, position: 4), (pattern: 1, position: 0)]);
      expect(a.stops[6].name.reading, 'そうごうびょういんまえ');
    });

    test('refuses another format version', () {
      final json = areaFile()..['v'] = 2;
      expect(() => AreaData.fromJson(json, version: 'x'), throwsFormatException);
      expect(() => AreaData.fromJson({'v': 1, 'area': 3}, version: 'x'), throwsFormatException);
    });

    test('calendars: weekdays, date range, added and removed dates', () {
      final a = _area();
      final daily = a.calendars[0];
      final weekdays = a.calendars[1];
      expect(daily.runsOn(DateTime.utc(2026, 12, 28)), isTrue);
      expect(daily.runsOn(DateTime.utc(2026, 12, 31)), isFalse, reason: 'removed');
      expect(daily.runsOn(DateTime.utc(2027, 4, 1)), isFalse, reason: 'after end');
      expect(weekdays.runsOn(DateTime.utc(2026, 11, 23)), isTrue, reason: 'Monday');
      expect(weekdays.runsOn(DateTime.utc(2026, 11, 29)), isFalse, reason: 'Sunday');
      expect(weekdays.runsOn(DateTime.utc(2026, 11, 28)), isTrue, reason: 'added Saturday');
    });
  });

  group('search', () {
    test('romaji from readings, and one key for the ways people write it', () {
      expect(romajiOf('そうごうびょういんまえ'), 'sougoubyouinmae');
      expect(romajiOf('がっこう'), 'gakkou');
      expect(romajiOf('マッチャ'), 'matcha');
      final key = romajiKey('sogobyoin');
      expect(romajiKey('Sōgō Byōin'), key);
      expect(romajiKey('sougou-byouin'), key);
      expect(romajiKey('ＳＯＧＯ ＢＹＯＩＮ'), key);
      expect(romajiKey('shinbashi'), romajiKey('Shimbashi'));
      expect(romajiKey('tyou'), romajiKey('cho'));
    });

    test('romaji keys: macrons, long vowels and doubled vowels written any way', () {
      expect(romajiKey('Ōhashi'), 'ohasi');
      expect(romajiKey('Ohashi'), romajiKey('Ōhashi'));
      expect(romajiKey('Oohashi'), romajiKey('Ōhashi'));
      expect(romajiKey('Ôhashi'), romajiKey('Ōhashi'));
      expect(romajiKey('Kyōto Eki-mae'), romajiKey('kyoto ekimae'));
      expect(romajiKey('Tsukiji'), 'tukizi');
      expect(romajiKey('Matcha'), 'matta');
      expect(romajiKey('Shimbashi'), 'sinbasi');
      expect(romajiKey('Ohno'), 'ono', reason: '"oh" before a consonant is a long o');
      expect(romajiKey('Ohara'), 'ohara', reason: '"oh" before a vowel stays');
      expect(romajiKey('12-3'), '');
    });

    test('one kana key for the ways Japanese names are written (rider-app#177)', () {
      void same(String a, String b) => expect(kanaKey(a), kanaKey(b), reason: '$a = $b');
      void differ(String a, String b) => expect(kanaKey(a), isNot(kanaKey(b)), reason: '$a ≠ $b');
      // ヶ ヵ ケ が.
      same('自由ヶ丘', '自由が丘');
      same('自由ケ丘', '自由が丘');
      same('天ヵ須賀', '天が須賀');
      same('ひばりヶ丘', 'ひばりが丘');
      same('ひばりケ丘', 'ひばりが丘');
      same('自由ヶ', '自由が');
      same('夜明けの里', '夜明がの里');
      // ケ inside a katakana word stays.
      differ('スケート場', 'スがート場');
      expect(kanaKey('スケ'), 'すけ', reason: 'typing スケート');
      // の ノ 之 between kanji.
      same('竹ノ内', '竹の内');
      same('久之浜', '久の浜');
      same('一ノ瀬', '一之瀬');
      expect(kanaKey('みどりの丘'), 'みどりの丘');
      // Half-width katakana and separate voiced marks.
      same('ｾﾝﾀｰ', 'センター');
      same('ｱﾙｶﾃﾞｨｱ', 'アルカディア');
      same('ｱﾊﾟｰﾄ', 'アパート');
      same('か\u3099っこう', 'がっこう');
      same('ウ\u3099ィラ', 'ヴィラ');
      same('は゜ん', 'ぱん');
      // Dashes as the long vowel mark, dots, brackets, spaces.
      same('福祉センタ―前', '福祉センター前');
      same('福祉センタ－前', '福祉センター前');
      same('南行徳駅･市民ｾﾝﾀｰ', '南行徳駅市民センター');
      same('宮ノ下(いわき市鹿島町)', '宮の下いわき市鹿島町');
      same('横　堀', '横堀');
      // Old kanji forms and kanji numerals.
      same('相澤病院', '相沢病院');
      same('渡邉医院前', '渡辺医院前');
      same('宮﨑', '宮崎');
      same('髙稲場', '高稲場');
      same('天龍峡', '天竜峡');
      same('錦が丘１丁目', '錦が丘一丁目');
      same('錦ケ丘3丁目', '錦が丘三丁目');
      // Readings keep their Latin letters for romaji.
      expect(romajiOf('JAあんずてんまえ'), 'jaanzutenmae');
      expect(romajiOf('ｶﾞｯｺｳ'), 'gakkou');
    });

    test('every prefix the rider types keeps finding the stop', () {
      for (final name in [
        '夜明けの里',
        '夕焼け通り',
        '自由ヶ丘',
        '自由が丘',
        '桔梗ケ原',
        'ひばりヶ丘',
        '久之浜',
        '竹ノ内',
        '錦が丘１丁目',
        '一ノ瀬',
        '福祉センタ―前',
        '宮ノ下(いわき市)',
        '相澤病院',
      ]) {
        final full = kanaKey(name);
        final runes = name.runes.toList();
        for (var i = 1; i <= runes.length; i++) {
          final typed = kanaKey(String.fromCharCodes(runes.take(i)));
          expect(full.startsWith(typed), isTrue, reason: '$name: typed ${String.fromCharCodes(runes.take(i))}');
        }
      }
      // Kana before a kanji: ひばりケ is ひばりけ until 丘 comes; search
      // tries both.
      final json = areaFile();
      (json['stops'] as List).add({
        'id': 'hibari',
        'op': 0,
        'name': {'ja': 'ひばりケ丘'},
        'lon': 137.0,
        'lat': 36.0,
        'group': 50,
      });
      final index = StopIndex([AreaData.fromJson(json, version: 'v1')]);
      for (final q in ['ひばり', 'ひばりケ', 'ひばりけ', 'ひばりが', 'ひばりヶ丘', 'ひばりが丘']) {
        expect([for (final g in index.search(q)) g.name.ja], ['ひばりケ丘'], reason: q);
      }
    });

    test('a query still being converted by a Japanese keyboard', () {
      final index = StopIndex([_area()]);
      List<String> names(String q) => [for (final g in index.search(q)) g.name.ja];
      expect(names('とやm'), ['富山駅前']);
      expect(names('ｿｳｺﾞ'), ['総合病院前']);
      expect(names('そうごうびょういんまe'), ['総合病院前']);
      // Typed in romaji without a Japanese keyboard: romaji search as before.
      expect(names('toyam'), ['富山駅前']);
    });

    test('name keys are made with the area file, once per name', () {
      final a = _area();
      expect(a.stopKeys, hasLength(a.stops.length));
      // Both poles of 富山駅前 have the same name: one set of keys.
      expect(identical(a.stopKeys[0], a.stopKeys[1]), isTrue);
      final k = a.stopKeys[6];
      expect(k.ja, '総合病院前');
      expect(k.kana, 'そうごうびょういんまえ');
      expect(k.romaji, {romajiKey('sougoubyouinmae'), romajiKey('Sogo Byoin-mae')}.toList());
    });

    test('a short query that matches many stops: names starting with it first, shortest first, up to the limit', () {
      final json = areaFile();
      final stops = json['stops'] as List;
      // 60 stops whose reading starts with "あ", far apart (other places).
      for (var i = 0; i < 60; i++) {
        final name = 'あ${'い' * (i % 7)}$i';
        stops.add({
          'id': 'many-$i',
          'op': 0,
          'name': {'ja': name, 'ja-Hrkt': name},
          'lon': 137.0 + i * 0.1,
          'lat': 36.0,
          'group': 100 + i,
        });
      }
      final index = StopIndex([AreaData.fromJson(json, version: 'v1')]);
      final hits = [for (final g in index.search('あ', limit: 20)) g.name.ja];
      expect(hits, hasLength(20));
      final lengths = [for (final h in hits) h.length];
      expect(lengths, [...lengths]..sort());
      expect(
        hits.take(6),
        ['あ0', 'あ7', 'あ14', 'あ21', 'あ28', 'あ35']..sort((a, b) {
          final l = a.length.compareTo(b.length);
          return l != 0 ? l : a.compareTo(b);
        }),
      );
      // "い" is inside many names but starts none of them: those come
      // after the one name that starts with it, if any.
      final inside = [for (final g in index.search('い', limit: 100)) g.name.ja];
      expect(inside.first, 'あい1', reason: 'no name starts with い: shortest containing it');
      expect(inside, contains('総合病院前'), reason: 'found by its reading');
      expect(inside.indexOf('総合病院前'), greaterThan(inside.indexOf('あい1')), reason: 'longer name');
      // Prefix matches come before matches inside the name.
      final mixed = [for (final g in index.search('そう')) g.name.ja];
      expect(mixed, ['総曲輪', '総合病院前']);
    });

    test('search twice gives the same list; nothing to compare gives none', () {
      final index = StopIndex([_area()]);
      expect([for (final g in index.search('toyama')) g.key], [for (final g in index.search('toyama')) g.key]);
      expect(index.search('   '), isEmpty);
      expect(index.search('-'), isEmpty, reason: 'nothing left of the query to compare');
      expect(index.search('ー'), isEmpty);
    });

    test('finds stops by kanji, hiragana, katakana, romaji and English', () {
      final index = StopIndex([_area()]);
      List<String> names(String q) => [for (final g in index.search(q)) g.name.ja];
      expect(names('病院'), ['総合病院前']);
      expect(names('びょういん'), ['総合病院前']);
      expect(names('ビョウイン'), ['総合病院前']);
      expect(names('sogobyoin'), ['総合病院前']);
      expect(names('byouin'), ['総合病院前']);
      expect(names('grand'), ['グランドプラザ前']);
      expect(names('ぐらんど'), ['グランドプラザ前']);
      expect(names(''), isEmpty);
      expect(names('京都'), isEmpty);
    });

    test('lists two poles of one stop once, prefix matches first', () {
      final index = StopIndex([_area()]);
      final hits = index.search('toyama');
      expect(hits.first.name.ja, '富山駅前');
      expect(hits.first.stopIndexes, [0, 1]);
      expect(hits.where((g) => g.name.ja == '富山駅前'), hasLength(1));
      // "so" starts 総曲輪 and 総合病院前; the shorter name first.
      expect([for (final g in index.search('so')) g.name.ja], ['総曲輪', '総合病院前']);
    });
  });

  group('timetable', () {
    test('departures from a stop: soonest first, with the next stop, never at the last stop', () {
      final a = _area();
      final eki = _group(a, '富山駅前');
      final deps = departuresFrom(eki, toyama(9, 50));
      final first = deps.take(3).toList();
      expect([for (final d in first) d.time], [toyama(10, 0), toyama(10, 30), toyama(11, 0)]);
      expect(first.first.nextStop!.name.ja, '西町');
      // The west loop ends at pole 2 at 10:19: no departure there.
      expect(deps.any((d) => d.run.route.id == 'route-west' && d.position == 4), isFalse);
      // The weekday east trip left at 09:00, before now.
      expect(
        deps.any((d) => d.run.route.id == 'route-east' && d.run.serviceDate == DateTime.utc(2026, 11, 23)),
        isFalse,
      );
    });

    test('a trip after midnight belongs to the previous service date', () {
      final a = _area();
      final eki = _group(a, '富山駅前');
      // 00:05 on Tuesday: Monday's 24:10 trip is still to come.
      final deps = departuresFrom(eki, toyama(0, 5, day: 24));
      expect(deps.first.time, toyama(0, 10, day: 24));
      expect(deps.first.run.serviceDate, DateTime.utc(2026, 11, 23));
    });

    test('direct rides: next buses, arrival time, stops between', () {
      final a = _area();
      final rides = directRides(_group(a, '西町'), _group(a, '総曲輪'), toyama(10, 6));
      expect(rides.first.departure, toyama(10, 35));
      expect(rides.first.arrival, toyama(10, 40));
      expect(rides.first.stopsBetween, 1);
      expect(rides.first.nextStop.name.ja, 'グランドプラザ前');
      expect(rides.first.duration, const Duration(minutes: 5));
    });

    test('direct rides across the loop end, and none between unrelated stops', () {
      final a = _area();
      final eki = _group(a, '富山駅前');
      // 総曲輪 → 富山駅前 (pole 2) on the west loop.
      final back = directRides(_group(a, '総曲輪'), eki, toyama(10, 0));
      expect(back.first.toStop.id, toyamaRef('stop-eki-2'));
      expect(back.first.arrival, toyama(10, 19));
      // 総合病院前 is the east route's end: nothing leaves there.
      expect(directRides(_group(a, '総合病院前'), eki, toyama(8, 0)), isEmpty);
      // Same stop.
      expect(directRides(eki, eki, toyama(8, 0)), isEmpty);
      // The east route boards at pole 2 of 富山駅前.
      final east = directRides(eki, _group(a, '総合病院前'), toyama(8, 0));
      expect(east.first.departure, toyama(9, 0));
      expect(east.first.fromStop.id, toyamaRef('stop-eki-2'));
    });

    test('server#114: no boarding or alighting where the feed says so, headsign per stop', () {
      final json = areaFile();
      final loop = (json['patterns'] as List)[0] as Map;
      loop['noPickup'] = [1]; // 西町: get off only
      loop['noDropOff'] = [3]; // 総曲輪: get on only
      loop['headsigns'] = [
        {'ja': 'アピア方面', 'en': 'For Apia'},
        null,
        {'ja': '護国神社方面'},
        null,
        null,
      ];
      final a = AreaData.fromJson(json, version: 'v1');
      expect(directRides(_group(a, '西町'), _group(a, 'グランドプラザ前'), toyama(9, 0)), isEmpty);
      expect(directRides(_group(a, '富山駅前'), _group(a, '総曲輪'), toyama(9, 0)), isEmpty);
      final ride = directRides(_group(a, '富山駅前'), _group(a, 'グランドプラザ前'), toyama(9, 0)).first;
      expect(ride.headsign!.ja, 'アピア方面');
      final grand = departuresFrom(_group(a, 'グランドプラザ前'), toyama(9, 0)).first;
      expect(grand.headsign!.ja, '護国神社方面');
      expect(departuresFrom(_group(a, '西町'), toyama(9, 0)), isEmpty);
      // Without the fields: the trip's headsign.
      expect(directRides(_group(_area(), '富山駅前'), _group(_area(), '西町'), toyama(9, 0)).first.headsign!.ja, '富山駅前');
    });

    test('a stop of the same name served by two operators is one stop, with both their buses', () {
      // Plain JSON lists, as from the network.
      final json = jsonDecode(jsonEncode(areaFile())) as Map<String, dynamic>;
      final ops = json['operators'] as List;
      ops.add({
        ...(ops.first as Map),
        'id': 'op-other',
        'feedKey': null,
        'name': {'ja': '別の事業者', 'en': 'Other'},
      });
      (json['stops'] as List).addAll([
        {
          'id': 'other-eki',
          'op': 1,
          'name': {'ja': '富山駅前'},
          'lon': 137.21,
          'lat': 36.70,
          'group': 6,
        },
        {
          'id': 'other-hosp',
          'op': 1,
          'name': {'ja': '市民病院'},
          'lon': 137.22,
          'lat': 36.69,
          'group': 7,
        },
      ]);
      (json['routes'] as List).add({
        'id': 'route-other',
        'op': 1,
        'name': {'ja': '病院線'},
        'type': 3,
      });
      (json['patterns'] as List).add({
        'route': 2,
        'stops': [7, 8],
        'times': [0, 0, 600, 600],
      });
      (json['calendars'] as List).add({'op': 1, 'weekdays': 127, 'start': '2026-04-01', 'end': '2027-03-31'});
      (json['trips'] as List).add({'id': 'trip-other', 'pattern': 2, 'calendar': 2, 'start': 36600});
      final a = AreaData.fromJson(json, version: 'v1');
      final hits = StopIndex([a]).search('富山駅前');
      expect(hits, hasLength(1));
      expect(hits.single.poles, 3);
      expect([for (final o in hits.single.operators) o.id], [toyamaOp, 'op-other']);
      // The other operator's bus is the direct one.
      final rides = directRides(hits.single, StopIndex([a]).search('市民病院').single, toyama(10, 1));
      expect(rides.first.departure, toyama(10, 10));
      expect(rides.first.run.operator.id, 'op-other');
    });

    test('same name far apart is two stops; close poles of two operators are one', () {
      final json = jsonDecode(jsonEncode(areaFile())) as Map<String, dynamic>;
      final ops = json['operators'] as List;
      ops.add({
        ...(ops.first as Map),
        'id': 'op-kurobe',
        'feedKey': null,
        'name': {'ja': '黒部市', 'en': 'Kurobe City'},
      });
      (json['stops'] as List).addAll([
        // 西町 in Kurobe, about 25 km from Toyama's.
        {
          'id': 'kurobe-nishi',
          'op': 1,
          // As in 黒部市's feed (stop 38_01): read にしまち, Toyama's にしちょう.
          'name': {'ja': '西町', 'ja-Hrkt': 'にしまち', 'en': 'Nishimachi'},
          'lon': 137.4930,
          'lat': 36.8723,
          'group': 6,
        },
        // Another operator's pole of Toyama's 西町, across the road (about 30 m).
        {
          'id': 'chitetsu-nishi',
          'op': 1,
          // This operator writes the English name differently.
          'name': {'ja': '西町', 'en': 'Nishi-cho'},
          'lon': 137.2143,
          'lat': 36.6892,
          'group': 7,
        },
      ]);
      final a = AreaData.fromJson(json, version: 'v1');
      final hits = StopIndex([a]).search('西町');
      expect(hits, hasLength(2));
      final toyamaNishi = hits.firstWhere((g) => g.stopIndexes.contains(2));
      expect([for (final s in toyamaNishi.stopIndexes) a.stops[s].id], [toyamaRef('stop-nishicho'), 'chitetsu-nishi']);
      final kurobe = hits.firstWhere((g) => g != toyamaNishi);
      expect([for (final o in kurobe.operators) o.id], ['op-kurobe']);
      expect(kurobe.key, isNot(toyamaNishi.key));
      expect(samePlaceMetres, 400);
      // Both towns appear, each found by its own reading.
      List<String> ids(String q) => [
        for (final g in StopIndex([a]).search(q)) a.stops[g.stopIndexes.first].id,
      ];
      expect(ids('西町'), unorderedEquals([toyamaRef('stop-nishicho'), 'kurobe-nishi']));
      expect(ids('にしまち'), ['kurobe-nishi']);
      expect(ids('nishimachi'), ['kurobe-nishi']);
      expect(ids('nishicho'), [toyamaRef('stop-nishicho')]);
    });

    test('nothing runs on removed dates', () {
      final a = _area();
      final rides = directRides(_group(a, '西町'), _group(a, '総曲輪'), DateTime.utc(2026, 12, 31, 0));
      expect(rides, isEmpty);
    });
  });

  group('download and cache', () {
    test('first start downloads the catalogue and the file and keeps both', () async {
      final source = FakeAreaSource();
      final cache = MemoryAreaCache();
      final areas = fakeAreas(source, cache: cache);
      await areas.start();
      expect(areas.areas.single.version, 'v1');
      expect(source.catalogueRequests, [null]);
      expect(source.fileRequests, ['/v1/public/areas/jp-16/v1.json']);
      expect(cache.catalogue?.etag, '"cat-v1"');
      expect(cache.files.keys, ['jp-16@v1']);
      expect(areas.checkFailed, isFalse);
    });

    test('asks again only after five minutes, with If-None-Match; 304 downloads nothing', () async {
      final source = FakeAreaSource();
      var now = DateTime.utc(2026, 11, 23);
      final areas = fakeAreas(source, clock: () => now);
      await areas.start();
      await areas.sync();
      expect(source.catalogueRequests, hasLength(1));
      now = now.add(const Duration(minutes: 6));
      await areas.sync();
      expect(source.catalogueRequests.last, '"cat-v1"');
      expect(source.fileRequests, hasLength(1));
    });

    test('a new version is downloaded once and the old one deleted', () async {
      final source = FakeAreaSource();
      final cache = MemoryAreaCache();
      final areas = fakeAreas(source, cache: cache);
      await areas.start();
      source.version = 'v2';
      await areas.sync(force: true);
      expect(areas.areas.single.version, 'v2');
      expect(cache.files.keys, ['jp-16@v2']);
      expect(source.fileRequests, hasLength(2));
    });

    test('starts from the phone without network', () async {
      final cache = MemoryAreaCache();
      await fakeAreas(FakeAreaSource(), cache: cache).start();
      final offline = FakeAreaSource()..offline = true;
      final areas = fakeAreas(offline, cache: cache);
      await areas.start();
      expect(areas.areas.single.version, 'v1');
      expect(areas.checkFailed, isTrue);
      expect(offline.fileRequests, isEmpty);
    });

    test('a broken download is not kept; a gone file asks for the catalogue in full next time', () async {
      final source = FakeAreaSource()..broken.add('/v1/public/areas/jp-16/v1.json');
      final cache = MemoryAreaCache();
      final areas = fakeAreas(source, cache: cache);
      await areas.start();
      expect(areas.areas, isEmpty);
      expect(cache.files, isEmpty);
      expect(areas.checkFailed, isTrue);

      final source2 = FakeAreaSource()..gone.add('/v1/public/areas/jp-16/v1.json');
      final cache2 = MemoryAreaCache();
      final areas2 = fakeAreas(source2, cache: cache2);
      await areas2.start();
      expect(areas2.areas, isEmpty);
      expect(cache2.catalogue?.etag, isNull);
      expect(areas2.checkedAt, isNull);
    });

    group('as bytes (rider-app#209)', () {
      late Directory dir;
      setUp(() => dir = Directory.systemTemp.createTempSync('area_bytes'));
      tearDown(() => dir.deleteSync(recursive: true));
      const kept = '{"chosen":["jp-16"],"operators":null}';

      test('a file stored as text by an older version still loads, in the background step too', () async {
        final cache = FileAreaCache(() async => dir);
        await cache.writeKept(kept);
        await cache.writeCatalogue(jsonEncode(catalogue()), null);
        File('${dir.path}/areas/jp-16@v1.json').writeAsStringSync(jsonEncode(areaFile()));
        final source = FakeAreaSource()..offline = true;
        final areas = Areas(source: source, cache: cache);
        await areas.start();
        expect(areas.areas.single.stops[2].name.ja, '西町');
        expect(source.fileRequests, isEmpty);
      });

      test('a download is stored byte for byte', () async {
        // With a byte order mark: turning it into text and back would lose it.
        final sent = utf8.encode('\u{FEFF}${jsonEncode(areaFile())}');
        final cache = FileAreaCache(() async => dir);
        await cache.writeKept(kept);
        final areas = Areas(source: _Bytes(sent), cache: cache);
        await areas.start();
        expect(areas.areas, hasLength(1));
        expect(File('${dir.path}/areas/jp-16@v1.json').readAsBytesSync(), sent);
      });

      test('a file damaged on the phone is dropped and downloaded again', () async {
        final cache = FileAreaCache(() async => dir);
        await cache.writeKept(kept);
        await cache.writeCatalogue(jsonEncode(catalogue()), null);
        final file = File('${dir.path}/areas/jp-16@v1.json')..writeAsBytesSync([0x7B, 0xFF, 0x7D]);
        final source = FakeAreaSource();
        final areas = Areas(source: source, cache: cache);
        await areas.start();
        expect(areas.areas, isEmpty);
        expect(areas.checkFailed, isTrue);
        expect(file.existsSync(), isFalse);
        await areas.sync(force: true);
        expect(areas.areas.single.version, 'v1');
        expect(source.fileRequests, hasLength(1));
      });

      test('a leading byte order mark is skipped, as before', () async {
        final bytes = utf8.encode('\u{FEFF}${jsonEncode(areaFile())}');
        expect((await parseInIsolate(bytes, 'v1')).stops[2].name.ja, '西町');
      });

      test('bytes that are not UTF-8, or cut off, are refused', () async {
        final whole = utf8.encode(jsonEncode(areaFile()));
        final bad = Uint8List.fromList(whole)..[whole.indexOf(0xE5)] = 0xFF;
        await expectLater(parseInIsolate(bad, 'v1'), throwsFormatException);
        await expectLater(parseInIsolate(whole.sublist(0, whole.length ~/ 2), 'v1'), throwsFormatException);
      });
    });

    test('an update cut off half-way: the phone still starts offline with the previous area', () async {
      final source = FakeAreaSource();
      final cache = MemoryAreaCache();
      final areas = fakeAreas(source, cache: cache);
      await areas.start();
      // A new version is published; its download fails.
      source
        ..version = 'v2'
        ..broken.add('/v1/public/areas/jp-16/v2.json');
      await areas.sync(force: true);
      expect(areas.areas.single.version, 'v1');
      expect(areas.checkFailed, isTrue);
      // What is stored names the version on the phone, and asks in full next.
      expect(cache.catalogue?.etag, isNull);
      expect(cache.files.keys, ['jp-16@v1']);
      // Restart without network.
      final offline = fakeAreas(FakeAreaSource()..offline = true, cache: cache);
      await offline.start();
      expect(offline.areas.single.version, 'v1');
      // Later the download works: the next check asks in full and updates.
      source.broken.clear();
      await areas.sync(force: true);
      expect(areas.areas.single.version, 'v2');
      expect(cache.files.keys, ['jp-16@v2']);
      expect(cache.catalogue?.etag, '"cat-v2"');
    });

    test('clear drops a running sync instead of waiting for it', () async {
      final source = FakeAreaSource();
      final cache = MemoryAreaCache();
      final areas = fakeAreas(source, cache: cache);
      final starting = areas.start();
      await areas.clear();
      await starting;
      expect(areas.areas, isEmpty);
      expect(cache.files, isEmpty);
      expect(cache.catalogue, isNull);
    });

    test('the catalogue is public data: no rider data in any request', () async {
      final source = FakeAreaSource();
      await fakeAreas(source).start();
      // Only the catalogue (with at most an ETag) and a file address.
      expect(source.fileRequests.single, matches(RegExp(r'^/v1/public/areas/[a-z0-9-]+/[A-Za-z0-9]+\.json$')));
      expect(jsonEncode(source.catalogueRequests), '[null]');
    });

    test('catalogue parses operators and validity', () {
      final c = AreaCatalogue.fromJson(catalogue());
      expect(c.areas.single.validFrom, DateTime.utc(2026, 4, 1));
      expect(c.areas.single.operators.single.attribution.publisherName, '富山市');
      expect(c.credit.providerName.resolve('en'), 'GTFS data repository');
      expect(() => AreaCatalogue.fromJson(<String, dynamic>{'v': 9}), throwsFormatException);
      expect(parseDate('2026-04-01'), c.areas.single.validFrom);
    });
  });
}

/// Answers with these bytes for every area file.
class _Bytes extends FakeAreaSource {
  _Bytes(this.bytes);
  final Uint8List bytes;

  @override
  Future<Uint8List> fetchAreaFile(String url) async => bytes;
}
