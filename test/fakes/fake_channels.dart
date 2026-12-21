import 'package:buspilot_rider/src/data/channel_client.dart';
import 'package:buspilot_rider/src/data/models.dart';

/// Centrifugo connections the test drives: [FakeChannels.open] is the
/// [ChannelConnect] to give the app.
class FakeChannels {
  final conns = <FakeChannelConnection>[];

  FakeChannelConnection get last => conns.last;

  ChannelConnection open({
    required String url,
    required String token,
    required ChannelTokenSource getToken,
    required void Function(bool connected) onState,
    required void Function() onClosed,
  }) {
    final c = FakeChannelConnection(url, token, getToken, onState, onClosed);
    conns.add(c);
    return c;
  }
}

class FakeChannelConnection implements ChannelConnection {
  FakeChannelConnection(this.url, this.token, this.getToken, this.onState, this.onClosed);

  final String url;
  final String token;
  final ChannelTokenSource getToken;
  final void Function(bool connected) onState;

  /// The connection ended for good (no token, or refused).
  final void Function() onClosed;

  bool connected = false;
  bool closed = false;
  final subs = <FakeChannelSubscription>[];

  /// The subscriptions not cancelled, by channel.
  Map<String, FakeChannelSubscription> get open => {
    for (final s in subs)
      if (!s.cancelled) s.channel: s,
  };

  @override
  void connect() {}

  /// The client connected (or lost the connection).
  void up([bool value = true]) {
    connected = value;
    onState(value);
  }

  @override
  void close() => closed = true;

  @override
  ChannelSubscription subscribe(
    String channel, {
    required String token,
    required ChannelTokenSource getToken,
    required void Function(Json data) onData,
    required void Function() onUnsubscribed,
  }) {
    final s = FakeChannelSubscription(channel, token, getToken, onData, onUnsubscribed);
    subs.add(s);
    return s;
  }
}

class FakeChannelSubscription implements ChannelSubscription {
  FakeChannelSubscription(this.channel, this.token, this.getToken, this.onData, this.onUnsubscribed);

  @override
  final String channel;
  final String token;
  final ChannelTokenSource getToken;
  final void Function(Json data) onData;

  /// The server unsubscribed it.
  final void Function() onUnsubscribed;
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;
}
