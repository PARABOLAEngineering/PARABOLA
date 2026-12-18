import 'package:flutter/foundation.dart';

import '../ffi_bridge.dart';

/// One suggestion for the suggestion spot (docs/PRIMAL_COMPUTING.md, F9).
@immutable
class Suggestion {
  final String node;
  final String title;
  final String? kbSlug;

  /// True when it reaches into a related topic rather than a direct neighbour.
  final bool wildcard;

  /// The shared topic's title ("Love & relationships"), if any.
  final String? topic;

  const Suggestion({
    required this.node,
    required this.title,
    this.kbSlug,
    this.wildcard = false,
    this.topic,
  });

  factory Suggestion.fromMap(Map<String, dynamic> m) => Suggestion(
        node: '${m['node']}',
        title: '${m['title']}',
        kbSlug: m['kbSlug'] as String?,
        wildcard: m['wildcard'] == true,
        topic: m['topic'] as String?,
      );

  @override
  bool operator ==(Object other) => other is Suggestion && other.node == node;

  @override
  int get hashCode => node.hashCode;
}

/// What the person is looking at, and the one next step it suggests.
///
/// Call [focus] whenever something comes into view on purpose: a tapped body,
/// sign, house or lot, an opened article. The suggestion spot listens and
/// shows [current]. When a suggestion is replaced without being followed it
/// counts as passed over, so the engine does not offer it again soon.
class SuggestionService extends ChangeNotifier {
  SuggestionService._();
  static final SuggestionService instance = SuggestionService._();

  /// Swappable for tests: (focus) → suggestion map, and (node, kind) → record.
  @visibleForTesting
  Map<String, dynamic>? Function(String focus) suggest =
      (f) => ParabolaBridge.isAvailable ? ParabolaBridge().suggestNext(f) : null;
  @visibleForTesting
  void Function(String node, String kind) record = (n, k) {
    if (ParabolaBridge.isAvailable) ParabolaBridge().recordInterest(n, k);
  };

  String? _focus;
  Suggestion? _current;
  bool _followed = false;

  String? get focusNode => _focus;
  Suggestion? get current => _current;

  /// Node ids: `body:venus`, `house:7`, `sign:libra`, `lot:eros_hermetic`,
  /// `aspect:trine`, or a `kb://` slug.
  static String bodyNode(String name) {
    final n = name.trim().toLowerCase();
    if (n.contains('node')) return 'body:nodes';
    return 'body:$n';
  }

  static String houseNode(int house) => 'house:$house';
  static String signNode(String sign) => 'sign:${sign.trim().toLowerCase()}';
  static String lotNode(String lotId) => 'lot:$lotId';

  void focus(String node) {
    if (node.isEmpty) return;
    try {
      record(node, 'focus');
      final prev = _current;
      final raw = suggest(node);
      final next = raw == null ? null : Suggestion.fromMap(raw);
      if (prev != null && !_followed && prev != next) record(prev.node, 'ignore');
      _focus = node;
      _followed = false;
      if (next != _current) {
        _current = next;
        notifyListeners();
      }
    } catch (_) {
      // A suggestion is a nicety: never let it break what the person is doing.
    }
  }

  /// The person followed [current]; the caller opens it.
  void markFollowed() {
    final s = _current;
    if (s == null) return;
    _followed = true;
    try {
      record(s.node, 'follow');
    } catch (_) {}
  }

  @visibleForTesting
  void reset() {
    _focus = null;
    _current = null;
    _followed = false;
  }
}
