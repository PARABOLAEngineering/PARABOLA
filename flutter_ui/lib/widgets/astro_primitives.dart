import 'package:flutter/material.dart';
import '../theme.dart';
import 'liquid_glass.dart';
import '../icons/parabola_icons.dart';

/// Shared compact UI primitives powering PARABOLA Observatory panels and screens.

class AstroSectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? accent;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const AstroSectionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.accent,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppTheme.primary;
    final radius = BorderRadius.circular(AppRadius.card);
    final glass = AppTheme.isGlassTheme;

    final body = Material(
      color: glass ? Colors.transparent : AppTheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: AppTheme.cardBorderSide,
      ),
      child: Ink(
        decoration: BoxDecoration(
          gradient: glass ? null : AppTheme.cardGradient,
          borderRadius: radius,
        ),
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: color),
                    const SizedBox(width: AppSpace.sm),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppText.headline(context).copyWith(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
                            style: AppText.caption(context).copyWith(
                              color: AppTheme.textMuted,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: AppSpace.md),
              child,
            ],
          ),
        ),
      ),
    );

    if (AppTheme.isLiquidGlass) {
      return SizedBox(
        width: double.infinity,
        child: LiquidGlassSurface(
          borderRadius: radius,
          blurSigma: 16,
          refraction: 10,
          band: 14,
          specular: 0.35,
          tint: AppTheme.surface,
          tintAmount: 0.26,
          edgeLight: 0.03,
          shadow: AppTheme.shadowSoft,
          child: body,
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppTheme.shadowSoft,
        ),
        child: body,
      ),
    );
  }
}

class AstroMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? detail;
  final Color? accent;
  final IconData? icon;
  final VoidCallback? onTap;

  const AstroMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.accent,
    this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = accent ?? AppTheme.primary;
    final box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: c),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (detail != null && detail!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              detail!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return box;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: box,
    );
  }
}

class AstroStatusPill extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;

  const AstroStatusPill({
    super.key,
    required this.label,
    this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.secondary;
    final labelText = Text(
      label,
      style: TextStyle(
        color: c,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: icon == null
          ? labelText
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: c),
                const SizedBox(width: 4),
                Flexible(child: labelText),
              ],
            ),
    );
  }
}

class AstroScrollableDataTable extends StatelessWidget {
  final List<String> columns;
  final List<List<String>> rows;
  final int? highlightColumn;

  const AstroScrollableDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.highlightColumn,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 34,
        dataRowMinHeight: 30,
        dataRowMaxHeight: 42,
        columnSpacing: 16,
        horizontalMargin: 8,
        headingTextStyle: TextStyle(
          color: AppTheme.secondary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
        dataTextStyle: TextStyle(
          color: AppTheme.text,
          fontSize: 11.5,
        ),
        columns: [
          for (final c in columns) DataColumn(label: Text(c)),
        ],
        rows: [
          for (final r in rows)
            DataRow(
              cells: [
                for (var i = 0; i < columns.length; i++)
                  DataCell(
                    Text(
                      i < r.length ? r[i] : '',
                      style: i == highlightColumn
                          ? TextStyle(
                              color: AppTheme.gold,
                              fontWeight: FontWeight.w700,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class AstroCollapsiblePanel extends StatefulWidget {
  final String title;
  final String? subtitle;
  final bool initiallyExpanded;
  final Widget child;

  const AstroCollapsiblePanel({
    super.key,
    required this.title,
    this.subtitle,
    this.initiallyExpanded = false,
    required this.child,
  });

  @override
  State<AstroCollapsiblePanel> createState() => _AstroCollapsiblePanelState();
}

class _AstroCollapsiblePanelState extends State<AstroCollapsiblePanel> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surfaceHighlight.withValues(alpha: 0.45),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppTheme.border),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (widget.subtitle != null)
                          Text(
                            widget.subtitle!,
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 10.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? PIcons.keyboard_arrow_up_rounded
                        : PIcons.keyboard_arrow_down_rounded,
                    color: AppTheme.textMuted,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: widget.child,
            ),
        ],
      ),
    );
  }
}

class AstroEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  const AstroEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: AppTheme.textMuted),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            if (action != null) ...[
              const SizedBox(height: 12),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
