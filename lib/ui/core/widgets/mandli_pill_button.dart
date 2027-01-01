import 'package:flutter/services.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:material_ui/material_ui.dart';

enum MandliButtonFeedback { idle, loading, success, error }

/// 48px high full-width pill button with tactile press animation, haptics,
/// loading spinner, and optional success/error visual states.
class MandliPillButton extends StatefulWidget {
  const MandliPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.backgroundColor = MandliColors.plum,
    this.foregroundColor = MandliColors.surface,
    this.borderColor,
    this.isLoading = false,
    this.loadingLabel,
    this.feedback = MandliButtonFeedback.idle,
    this.icon,
    this.leadingWidget,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;
  final bool isLoading;
  final String? loadingLabel;
  final MandliButtonFeedback feedback;
  final IconData? icon;
  final Widget? leadingWidget;

  @override
  State<MandliPillButton> createState() => _MandliPillButtonState();
}

class _MandliPillButtonState extends State<MandliPillButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _shakeController;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void didUpdateWidget(covariant MandliPillButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feedback == MandliButtonFeedback.error &&
        oldWidget.feedback != MandliButtonFeedback.error) {
      HapticFeedback.mediumImpact();
      if (!MediaQuery.disableAnimationsOf(context)) {
        _shakeController.forward(from: 0);
      }
    } else if (widget.feedback == MandliButtonFeedback.success &&
        oldWidget.feedback != MandliButtonFeedback.success) {
      HapticFeedback.lightImpact();
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveLoading =
        widget.isLoading || widget.feedback == MandliButtonFeedback.loading;
    final enabled = !effectiveLoading && widget.onPressed != null;
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    final Color bgColor = switch (widget.feedback) {
      MandliButtonFeedback.success => MandliColors.jade,
      MandliButtonFeedback.error => MandliColors.red,
      _ => widget.backgroundColor,
    };
    final Color fgColor = switch (widget.feedback) {
      MandliButtonFeedback.success ||
      MandliButtonFeedback.error => MandliColors.surface,
      _ => widget.foregroundColor,
    };

    return GestureDetector(
      onTapDown: enabled
          ? (_) {
              HapticFeedback.lightImpact();
              setState(() => _pressed = true);
            }
          : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      child: AnimatedBuilder(
        animation: _shakeController,
        builder: (context, child) {
          final t = _shakeController.value;
          final dx = (t > 0 && t < 1 && !disableAnim)
              ? 6.0 * (t < 0.25 ? 1 : (t < 0.5 ? -1 : (t < 0.75 ? 0.6 : -0.4)))
              : 0.0;
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: AnimatedScale(
          scale: (_pressed && !disableAnim) ? 0.96 : 1.0,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
          child: SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              onPressed: effectiveLoading ? null : widget.onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: bgColor,
                foregroundColor: fgColor,
                disabledBackgroundColor: bgColor.withValues(alpha: 0.55),
                disabledForegroundColor: fgColor.withValues(alpha: 0.85),
                side: widget.borderColor != null
                    ? BorderSide(color: widget.borderColor!, width: 1.2)
                    : null,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                textStyle: MandliTheme.bodyStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: fgColor,
                ),
              ),
              child: effectiveLoading
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: fgColor,
                          ),
                        ),
                        if (widget.loadingLabel != null) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              widget.loadingLabel!,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    )
                  : widget.feedback == MandliButtonFeedback.success
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_rounded, size: 20, color: fgColor),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            widget.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leadingWidget != null) ...[
                          widget.leadingWidget!,
                          const SizedBox(width: 10),
                        ] else if (widget.icon != null) ...[
                          Icon(widget.icon, size: 20),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            widget.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
