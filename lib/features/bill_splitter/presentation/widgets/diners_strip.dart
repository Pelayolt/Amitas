import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:flutter/material.dart';

/// Horizontal strip of quick table diners with live running totals and
/// 1-thumb selection highlight.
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

  /// Called when tapping a diner chip.
  final ValueChanged<String> onSelectParticipant;

  /// Called when tapping "+ Comensal".
  final VoidCallback onAddParticipant;

  /// Called when long-pressing a diner chip to remove them.
  final ValueChanged<Participant> onRemoveParticipant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      height: 82,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withAlpha(120),
          ),
        ),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        scrollDirection: Axis.horizontal,
        itemCount: participants.length + (isLocked ? 0 : 1),
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == participants.length) {
            return OutlinedButton.icon(
              onPressed: onAddParticipant,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Comensal'),
            );
          }

          final participant = participants[index];
          final share = summary.shareForParticipant(participant.id);
          final isSelected = participant.id == activeParticipantId;
          final avatarColor = AppTheme.avatarColorFor(participant.colorIndex);

          return Material(
            color: isSelected ? avatarColor.withAlpha(28) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onSelectParticipant(participant.id),
              onLongPress:
                  isLocked ? null : () => onRemoveParticipant(participant),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected
                        ? avatarColor
                        : theme.colorScheme.outlineVariant.withAlpha(140),
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: avatarColor,
                      child: Text(
                        participant.initials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          participant.name,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          share?.total.format() ?? '0,00 €',
                          style: AppTheme.tabularPriceStyle(
                            theme.textTheme.bodySmall,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? avatarColor
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
