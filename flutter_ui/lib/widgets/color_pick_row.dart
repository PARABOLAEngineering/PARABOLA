import 'package:flutter/material.dart';

import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import 'button_ink_well.dart';

const List<Color> kCuratedSwatches = [
  Color(0xFF0B0C0F),
  Color(0xFF1C1C1E),
  Color(0xFF2C2C2E),
  Color(0xFFF2F2F7),
  Color(0xFFFFFFFF),
  Color(0xFFE5E5EA),
  Color(0xFF0A84FF),
  Color(0xFF007AFF),
  Color(0xFF64D2FF),
  Color(0xFF56B4E9),
  Color(0xFFF0E442),
  Color(0xFFFFD60A),
  Color(0xFFE69F00),
  Color(0xFFD55E00),
  Color(0xFFFF453A),
  Color(0xFF30D158),
  Color(0xFFCC79A7),
  Color(0xFFBF5AF2),
  Color(0xFFF5F5F7),
  Color(0xFF1D1D1F),
  Color(0xFFA1A1AA),
  Color(0xFF5C5C62),
];

/// A labelled colour with its hex code; tapping it opens a picker of curated
/// swatches and a hex field.
class ColorPickRow extends StatelessWidget {
  final String label;
  final Color current;
  final ValueChanged<Color> onPick;
  const ColorPickRow({super.key, required this.label, required this.current, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: TextStyle(color: AppTheme.text, fontSize: 13)),
      subtitle: Text(
        ParabolaThemePalette.formatHex(current),
        style: TextStyle(
            color: AppTheme.textMuted, fontSize: 11, fontFamily: 'monospace'),
      ),
      trailing: Container(
        width: 34,
        height: 24,
        decoration: BoxDecoration(
          color: current,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.border),
        ),
      ),
      onTap: () async {
        final hexCtrl =
            TextEditingController(text: ParabolaThemePalette.formatHex(current));
        final chosen = await showDialog<Color>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l.setApPickColor(label)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: kCuratedSwatches
                        .map(
                          (sw) => ButtonInkWell(
                            onTap: () => Navigator.pop(ctx, sw),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: sw,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppTheme.border),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: hexCtrl,
                    decoration: InputDecoration(
                      labelText: l.setApHex,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l.actionCancel),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  ParabolaThemePalette.parseHex(hexCtrl.text, current),
                ),
                child: Text(l.setCdApply),
              ),
            ],
          ),
        );
        hexCtrl.dispose();
        if (chosen != null) onPick(chosen);
      },
    );
  }
}
