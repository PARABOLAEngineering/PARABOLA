import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../theme.dart';
import '../utils/astro_symbols.dart';
import '../utils/midpoints.dart';

/// Points a midpoint can be built from: planets, nodes, Chiron, the angles
/// and the Lots of Fortune and Spirit.
const List<int> kMidpointComponentIds = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, kSouthNodeId, 15, //
  kAscId, kMcId, kVertexId, kEastPointId, kFortuneId, kSpiritId,
];

/// The core names midpoints "Sun/Moon", "Sun/Ascendant" and so on.
String midpointLabel(int id) => ParabolaBridge().bodyName(id);

/// Asks for two bodies and returns their midpoint's virtual-body ID, or null.
Future<int?> showMidpointPicker(BuildContext context, {Set<int> exclude = const {}}) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppTheme.surface,
    builder: (_) => _MidpointPickerSheet(exclude: exclude),
  );
}

class _MidpointPickerSheet extends StatefulWidget {
  final Set<int> exclude;
  const _MidpointPickerSheet({required this.exclude});

  @override
  State<_MidpointPickerSheet> createState() => _MidpointPickerSheetState();
}

class _MidpointPickerSheetState extends State<_MidpointPickerSheet> {
  int? _a;

  @override
  Widget build(BuildContext context) {
    final bridge = ParabolaBridge();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _a == null
                  ? 'Midpoint: pick the first body'
                  : 'Midpoint of ${bridge.bodyName(_a!)} and…',
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'A midpoint is the zodiac degree halfway between two bodies '
              '(the nearer arc). It then works like a body of its own.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in kMidpointComponentIds)
                  if (id != _a)
                    Builder(builder: (context) {
                      final mid = _a == null ? null : midpointId(_a!, id);
                      final taken = mid != null && widget.exclude.contains(mid);
                      final name = bridge.bodyName(id);
                      return ActionChip(
                        key: Key('midpoint_pick_$id'),
                        label: Text(
                          '${bodyGlyph(name)} $name',
                          style: TextStyle(
                            fontFamily: 'AstroSymbols',
                            color: taken ? AppTheme.textMuted : AppTheme.text,
                          ),
                        ),
                        onPressed: taken
                            ? null
                            : () {
                                if (_a == null) {
                                  setState(() => _a = id);
                                } else {
                                  Navigator.pop(context, mid);
                                }
                              },
                      );
                    }),
              ],
            ),
            if (_a != null)
              TextButton(
                onPressed: () => setState(() => _a = null),
                child: const Text('Start over'),
              ),
          ],
        ),
      ),
    );
  }
}
