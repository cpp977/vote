import 'package:material_ui/material_ui.dart';

/// A tappable answer option with vote feedback.
///
/// Plays a short scale pulse while the option is pressed and animates the
/// color transition when the option becomes voted. When the platform reduce
/// motion setting is enabled ([MediaQuery.disableAnimationsOf]), the pulse
/// is skipped and colors change immediately.
class AnswerOptionTile extends StatefulWidget {
  const AnswerOptionTile({
    super.key,
    required this.text,
    required this.isVoted,
    required this.isSubmitting,
    required this.onVote,
  });

  /// The answer text shown in the tile.
  final String text;

  /// Whether the current user has voted for this option.
  final bool isVoted;

  /// Whether a vote for this option is currently being submitted.
  final bool isSubmitting;

  /// Called when the user taps the option to submit a vote.
  final VoidCallback onVote;

  @override
  State<AnswerOptionTile> createState() => _AnswerOptionTileState();
}

class _AnswerOptionTileState extends State<AnswerOptionTile>
    with SingleTickerProviderStateMixin {
  static const Duration _animationDuration = Duration(milliseconds: 200);
  static const double _pressedScale = 1.04;

  late final AnimationController _pulseController;
  late final Animation<double> _scale;

  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: _animationDuration,
      vsync: this,
    );
    _scale = Tween<double>(
      begin: 1,
      end: _pressedScale,
    ).animate(CurvedAnimation(parent: _pulseController, curve: Curves.easeOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (_reduceMotion || widget.isVoted || widget.isSubmitting) return;
    if (pressed) {
      _pulseController.forward();
    } else {
      _pulseController.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final disabled = widget.isVoted || widget.isSubmitting;
    final duration = _reduceMotion ? Duration.zero : _animationDuration;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ScaleTransition(
        scale: _scale,
        child: Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: InkWell(
            onTap: disabled ? null : widget.onVote,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: duration,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: widget.isVoted
                    ? colorScheme.primaryContainer.withValues(alpha: 0.4)
                    : colorScheme.surface,
              ),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: duration,
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: widget.isVoted
                          ? colorScheme.primary
                          : colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: widget.isSubmitting
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onSecondaryContainer,
                            ),
                          )
                        : Icon(
                            widget.isVoted
                                ? Icons.check_circle
                                : Icons.check_circle_outline,
                            color: widget.isVoted
                                ? colorScheme.onPrimary
                                : colorScheme.onSecondaryContainer,
                            size: 20,
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      widget.text,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    widget.isVoted
                        ? Icons.how_to_vote
                        : Icons.how_to_vote_outlined,
                    color: widget.isVoted
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    size: 20,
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
