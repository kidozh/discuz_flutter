import '../entity/SpecialThread.dart';

import 'package:html/parser.dart' show parseFragment;
import 'package:material_ui/material_ui.dart';

import '../generated/l10n.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/best_answer_style.dart';

/// Compact post moderation labels, shared by paginated and sliver readers.
class PostStatusBadges extends StatelessWidget {
  final bool blocked;
  final bool warned;
  final bool revised;
  final RewardInfo? reward;
  final int replyCredit;
  final bool winningFloor;
  final bool isBestAnswer;
  final ValueChanged<int>? onSelectPost;

  const PostStatusBadges({
    required this.blocked,
    required this.warned,
    required this.revised,
    this.reward,
    this.replyCredit = 0,
    this.winningFloor = false,
    this.isBestAnswer = false,
    this.onSelectPost,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (!blocked &&
        !warned &&
        !revised &&
        reward == null &&
        !isBestAnswer &&
        replyCredit <= 0 &&
        !winningFloor) {
      return const SizedBox.shrink();
    }
    final strings = S.of(context);
    final amount = parseFragment(reward?.price ?? '').text?.trim() ?? '';
    final rewardLabel =
        '${strings.specialReward}${amount.isEmpty ? '' : ' · $amount'}';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final bestForeground = bestAnswerForeground(context);
    final bestBackground = bestAnswerBackground(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (isBestAnswer)
              _StatusBadge(
                label: strings.specialBestAnswer,
                description: strings.specialBestAnswer,
                icon: PlatformIcons(context).bestAnswerSeal,
                foreground: bestForeground,
                background: bestBackground,
              ),
            if (reward != null)
              ForumRewardBadge(
                label: rewardLabel,
                icon: PlatformIcons(context).bounty,
              ),
            if (replyCredit > 0)
              ForumRewardBadge(
                label: strings.replyCreditReceived(replyCredit),
                icon: PlatformIcons(context).replyReward,
              ),
            if (winningFloor)
              _StatusBadge(
                label: strings.rushReplyWinningFloor,
                description: strings.rushReplyWinningFloor,
                icon: PlatformIcons(context).flag,
                foreground: colors.onSurfaceVariant,
                background: colors.surfaceContainerHighest,
              ),
            if (reward != null && reward!.bestPid > 0 && onSelectPost != null)
              Semantics(
                button: true,
                onTap: () => onSelectPost!(reward!.bestPid),
                child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelectPost!(reward!.bestPid),
                  child: _StatusBadge(
                    label: strings.specialBestAnswer,
                    description: strings.specialBestAnswer,
                    icon: PlatformIcons(context).bestAnswerSeal,
                    foreground: bestForeground,
                    background: bestBackground,
                  ),
                ),
              ),
            if (blocked)
              _StatusBadge(
                label: strings.postBlockedLabel,
                description: strings.blockedPost,
                icon: PlatformIcons(context).blocked,
                foreground: colors.onErrorContainer,
                background: colors.errorContainer,
              ),
            if (warned)
              _StatusBadge(
                label: strings.postWarnedLabel,
                description: strings.warnedPost,
                icon: PlatformIcons(context).warning,
                foreground: dark
                    ? const Color(0xFFFFDDB0)
                    : const Color(0xFF6B3E00),
                background: dark
                    ? const Color(0xFF503000)
                    : const Color(0xFFFFEBCB),
              ),
            if (revised)
              _StatusBadge(
                label: strings.postRevisedLabel,
                description: strings.revisedPost,
                icon: PlatformIcons(context).edit,
                foreground: colors.onSecondaryContainer,
                background: colors.secondaryContainer,
              ),
          ],
        ),
      ),
    );
  }
}

/// The same passive, wrapping badge for a bounty, a reply offer or earned credit.
class ForumRewardBadge extends StatelessWidget {
  const ForumRewardBadge({
    super.key,
    required this.label,
    required this.icon,
    this.description,
  });

  final String label;
  final String? description;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _StatusBadge(
      label: label,
      description: description ?? label,
      icon: icon,
      foreground: colors.onTertiaryContainer,
      background: colors.tertiaryContainer,
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final String description;
  final IconData icon;
  final Color foreground;
  final Color background;

  const _StatusBadge({
    required this.label,
    required this.description,
    required this.icon,
    required this.foreground,
    required this.background,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
    message: description,
    excludeFromSemantics: true,
    child: Semantics(
      label: description,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: background,
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
