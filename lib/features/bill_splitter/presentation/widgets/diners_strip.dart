import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Instagram Stories–inspired horizontal diner strip with circular 54px
/// avatars, crisp selection ring, live tabular totals cleanly underneath, and a
/// circular dashed `+` button.
class DinersStrip extends StatelessWidget {
  /// Creates a [DinersStrip].
  const DinersStrip({
    required this.participants,
    required this.summary,
    required this.activeParticipantId,
    required this.isLocked,
    required this.onSelectParticipant,
    required this.onAddParticipant,
    required this.onRemoveParticipant,
    super.key,
  });

  /// Current diners at the table.
  final List<Participant> participants;

  /// Latest split summary providing each diner's live total.
  final BillSplitSummary summary;

  /// Currently active diner ID for 1-thumb dish assignment.
  final String? activeParticipantId;

  /// Whether the bill is locked against edits.
  final bool isLocked;

  /// Called when tapping a diner avatar.
  final ValueChanged<String> onSelectParticipant;

  /// Called when tapping "+ Comensal".
  final VoidCallback onAddParticipant;

  /// Called when long-pressing a diner avatar to remove them.
  final ValueChanged<Participant> onRemoveParticipant;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return SizedBox(
      height: 106,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        scrollDirection: Axis.horizontal,
        itemCount: participants.length + (isLocked ? 0 : 1),
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          if (index == participants.length) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                onAddParticipant();
              },
              child: SizedBox(
                width: 68,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IgnorePointer(
                      child: DashedCircleButton(
                        icon: Icons.add_rounded,
                        onTap: onAddParticipant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Comensal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.vermut,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
            );
          }

          final participant = participants[index];
          final share = summary.shareForParticipant(participant.id);
          final isSelected = participant.id == activeParticipantId;
          final avatarColor = AppTheme.avatarColorFor(participant.colorIndex);

          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              onSelectParticipant(participant.id);
            },
            onLongPress: isLocked
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    onRemoveParticipant(participant);
                  },
            child: SizedBox(
              width: 68,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedScale(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    scale: isSelected ? 1.07 : 1.0,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 54,
                      height: 54,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? avatarColor
                              : colors.hairline,
                          width: isSelected ? 2.6 : 1.2,
                        ),
                      ),
                      child: CircleAvatar(
                        backgroundColor: avatarColor,
                        child: Text(
                          participant.initials,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    participant.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                      color: isSelected ? colors.ink : colors.inkMuted,
                    ),
                  ),
                  Text(
                    share?.total.format() ?? '0,00 €',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.tabularPriceStyle(
                      const TextStyle(fontSize: 11),
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                      color: isSelected ? avatarColor : colors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
