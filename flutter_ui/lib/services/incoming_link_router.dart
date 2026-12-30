import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'platform_service.dart';

/// App-lifetime router for platform intents (assistant links, share payloads,
/// notification taps, watch links, file opens).
///
/// `ParabolaPlatformService.incomingStream` is a broadcast stream, so a payload
/// that arrives while `DashboardScreen` is not mounted — vault locked, a
/// non-home startup route, or a full-screen replacement — used to vanish. This
/// service listens for the whole app lifetime, holds recent payloads while no
/// screen is listening, and drains them in order as soon as a handler attaches.
class IncomingLinkRouter {
  IncomingLinkRouter._();

  static final IncomingLinkRouter instance = IncomingLinkRouter._();

  /// A small bounded queue: enough to survive a lock screen or a deep-linked
  /// route without growing without limit if nothing ever returns home.
  static const int maxPending = 32;

  final List<IncomingPlatformPayload> _pending = [];
  StreamSubscription<IncomingPlatformPayload>? _sub;
  Future<void> Function(IncomingPlatformPayload)? _handler;
  bool _started = false;
  bool _draining = false;

  /// Starts listening for the lifetime of the app. Idempotent.
  void start() {
    if (_started) return;
    _started = true;
    _sub = ParabolaPlatformService.instance.incomingStream.listen(_onPayload);
    // An intent that launched the app arrives before any screen exists.
    unawaited(_consumeStartupPayload());
  }

  Future<void> _consumeStartupPayload() async {
    final initial =
        await ParabolaPlatformService.instance.consumeInitialIncoming();
    if (initial != null) _onPayload(initial);
  }

  /// Registers the active screen's handler and replays anything that arrived
  /// while no screen was mounted. Pass the same closure to [unregister].
  void register(Future<void> Function(IncomingPlatformPayload) handler) {
    _handler = handler;
    start();
    // Registered from initState, before this screen has an Overlay/Navigator.
    // Replay only once the first frame is in the tree.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_drain()));
  }

  void unregister(Future<void> Function(IncomingPlatformPayload) handler) {
    if (!identical(_handler, handler)) return;
    _handler = null;
  }

  void _onPayload(IncomingPlatformPayload payload) {
    if (_handler == null) {
      _enqueue(payload);
      return;
    }
    unawaited(_dispatch(payload));
  }

  void _enqueue(IncomingPlatformPayload payload) {
    if (_pending.length >= maxPending) _pending.removeAt(0);
    _pending.add(payload);
  }

  Future<void> _dispatch(IncomingPlatformPayload payload) async {
    final handler = _handler;
    if (handler == null) {
      // The handler went away while this payload was in flight.
      _enqueue(payload);
      return;
    }
    try {
      await handler(payload);
    } catch (_) {
      // A malformed or stale link must never kill the app-lifetime listener.
    }
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_handler != null && _pending.isNotEmpty) {
        await _dispatch(_pending.removeAt(0));
      }
    } finally {
      _draining = false;
    }
  }

  @visibleForTesting
  int get pendingCount => _pending.length;

  /// Resets the singleton between widget tests.
  @visibleForTesting
  void resetForTest() {
    _sub?.cancel();
    _sub = null;
    _started = false;
    _handler = null;
    _pending.clear();
    _draining = false;
  }
}
