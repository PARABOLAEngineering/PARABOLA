import 'package:flutter/material.dart';

/// An [InkWell] that screen readers announce as a button. A bare InkWell is
/// read as plain text, so a blind user is never told it can be activated.
class ButtonInkWell extends InkWell {
  const ButtonInkWell({
    super.key,
    super.child,
    super.onTap,
    super.onLongPress,
    super.onHover,
    super.borderRadius,
    super.customBorder,
  });

  @override
  Widget build(BuildContext context) =>
      Semantics(button: onTap == null ? null : true, child: super.build(context));
}
