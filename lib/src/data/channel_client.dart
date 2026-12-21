import 'dart:async';
import 'dart:convert';

import 'package:centrifuge/centrifuge.dart' as cf;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';

import 'models.dart';

/// Asks for a fresh token: the token, or null when the device may not have
/// one any more (the connection or subscription then ends for good). Throws
/// when the engine cannot be reached (the client tries again later).
typedef ChannelTokenSource = Future<String?> Function();

/// One connection to Centrifugo for route channels (server#312), as
/// `RouteChannels` uses it: the official Dart client in the app
/// ([CentrifugeConnection]), a fake in tests.
abstract class ChannelConnection {
  /// Connects; the client reconnects by itself until [close].
  void connect();

  /// Closes the connection and every subscription for good.
  void close();

  /// Subscribes to [channel] with [token]. [onData]: each publication
  /// (the first is the channel's last one, from Centrifugo's cache).
  /// [onUnsubscribed]: the subscription ended without [ChannelSubscription.cancel]
  /// (the server unsubscribed it, or no new token was given).
  ChannelSubscription subscribe(
    String channel, {
    required String token,
    required ChannelTokenSource getToken,
    required void Function(Json data) onData,
    required void Function() onUnsubscribed,
  });
}

/// A subscription of a [ChannelConnection].
abstract class ChannelSubscription {
  String get channel;
  void cancel();
}

/// Opens a [ChannelConnection] to [url] with [token]. [onState]: connected
/// (true) or not (false, also while reconnecting). [onClosed]: the
/// connection ended for good (no new token was given, or the server
/// refused it).
typedef ChannelConnect = ChannelConnection Function({
  required String url,
  required String token,
  required ChannelTokenSource getToken,
  required void Function(bool connected) onState,
  required void Function() onClosed,
});

// The client's code (its `codes.dart`, not exported) for an unsubscribe
// by `unsubscribe()`.
const _unsubscribeCalled = 0;

/// [ChannelConnection] over the `centrifuge` package (WebSocket, Protobuf).
class CentrifugeConnection implements ChannelConnection {
  CentrifugeConnection({
    required String url,
    required String token,
    required ChannelTokenSource getToken,
    required void Function(bool connected) onState,
    required void Function() onClosed,
  }) : _client = cf.createClient(
         url,
         cf.ClientConfig(
           token: token,
           getToken: (_) async => await getToken() ?? (throw cf.UnauthorizedException('no token')),
           name: 'buspilot-rider',
         ),
       ) {
    _listeners.addAll([
      _client.connected.listen((_) => onState(true)),
      _client.connecting.listen((_) => onState(false)),
      // Temporary losses go to `connecting`; `disconnected` is final (no
      // token, or the server refused the connection for good).
      _client.disconnected.listen((e) {
        onState(false);
        if (!_closed) onClosed();
      }),
      _client.error.listen((e) => debugPrint('Centrifugo: ${e.error}')),
    ]);
  }

  /// Opens a [CentrifugeConnection] (a [ChannelConnect]).
  static ChannelConnection open({
    required String url,
    required String token,
    required ChannelTokenSource getToken,
    required void Function(bool connected) onState,
    required void Function() onClosed,
  }) => CentrifugeConnection(url: url, token: token, getToken: getToken, onState: onState, onClosed: onClosed);

  final cf.Client _client;
  final List<StreamSubscription<Object?>> _listeners = [];
  bool _closed = false;

  @override
  void connect() => unawaited(_client.connect().catchError((Object e) => debugPrint('Centrifugo: $e')));

  @override
  void close() {
    _closed = true;
    for (final l in _listeners) {
      unawaited(l.cancel());
    }
    unawaited(_client.close().catchError((Object e) => debugPrint('Centrifugo: $e')));
  }

  @override
  ChannelSubscription subscribe(
    String channel, {
    required String token,
    required ChannelTokenSource getToken,
    required void Function(Json data) onData,
    required void Function() onUnsubscribed,
  }) {
    // One subscription per channel in the client: an old one goes first.
    if (_client.getSubscription(channel) case final old?) unawaited(_client.removeSubscription(old));
    final sub = _client.newSubscription(
      channel,
      cf.SubscriptionConfig(
        token: token,
        getToken: (_) async => await getToken() ?? (throw cf.UnauthorizedException('no token')),
        delta: cf.DeltaType.fossil,
        // Recover from the start: Centrifugo's cache recovery hands over the
        // channel's last publication at once (README "Route channels").
        since: cf.StreamPosition(Int64.ZERO, ''),
      ),
    );
    final out = _CentrifugeSubscription(channel, _client, sub);
    out._listeners.addAll([
      sub.publication.listen((e) {
        final Object? json;
        try {
          json = jsonDecode(utf8.decode(e.data));
        } on FormatException {
          return;
        }
        if (json is Map) onData(json.cast<String, dynamic>());
      }),
      sub.unsubscribed.listen((e) {
        if (!out._cancelled && e.code != _unsubscribeCalled) onUnsubscribed();
      }),
    ]);
    unawaited(sub.subscribe().catchError((Object e) => debugPrint('Centrifugo: $e')));
    return out;
  }
}

class _CentrifugeSubscription implements ChannelSubscription {
  _CentrifugeSubscription(this.channel, this._client, this._sub);

  @override
  final String channel;
  final cf.Client _client;
  final cf.Subscription _sub;
  final List<StreamSubscription<Object?>> _listeners = [];
  bool _cancelled = false;

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in _listeners) {
      unawaited(l.cancel());
    }
    unawaited(_client.removeSubscription(_sub).catchError((Object e) => debugPrint('Centrifugo: $e')));
  }
}
