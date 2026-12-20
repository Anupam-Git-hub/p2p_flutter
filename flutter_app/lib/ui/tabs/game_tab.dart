import 'package:flutter/material.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../theme/app_theme.dart';

class GameTab extends StatelessWidget {
  final AppController controller;
  const GameTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final g = controller.ttt;
    final fading = g.fadingIndex;
    final incomingInv = controller.incomingTttInvite;
    final outgoingInv = controller.outgoingTttInvite;

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (incomingInv != null)
          Card(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.sports_esports, color: Color(0xFF3B82F6)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${incomingInv.peerName} invited you to ${incomingInv.variant == TttVariant.infinity ? 'Infinity' : 'Classic'} Tic-Tac-Toe.',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: controller.declineIncomingTttInvite,
                    child: const Text('Decline'),
                  ),
                  FilledButton(
                    onPressed: controller.acceptIncomingTttInvite,
                    child: const Text('Accept'),
                  ),
                ],
              ),
            ),
          ),

        if (outgoingInv != null)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Waiting for ${outgoingInv.peerName} to accept…',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: controller.cancelOutgoingTttInvite,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          ),

        if (g.mode == TttMode.peer && g.opponentName != null)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'vs ${g.opponentName} · Round ${g.round} · You: ${g.myMark}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => controller.leavePeerTtt(),
                    child: const Text('Leave'),
                  ),
                ],
              ),
            ),
          ),

        // Controls
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _GamePill(
                      label: 'vs Bot',
                      selected: g.mode == TttMode.bot,
                      isDark: isDark,
                      onTap: () => controller.configureTtt(mode: TttMode.bot),
                    ),
                    _GamePill(
                      label: 'Pass & Play',
                      selected: g.mode == TttMode.local,
                      isDark: isDark,
                      onTap: () => controller.configureTtt(mode: TttMode.local),
                    ),
                    _GamePill(
                      label: 'Classic',
                      selected: g.variant == TttVariant.classic,
                      isDark: isDark,
                      onTap: g.mode == TttMode.peer
                          ? null
                          : () => controller.configureTtt(
                              variant: TttVariant.classic),
                    ),
                    _GamePill(
                      label: 'Infinity (Max 3)',
                      selected: g.variant == TttVariant.infinity,
                      isDark: isDark,
                      onTap: g.mode == TttMode.peer
                          ? null
                          : () => controller.configureTtt(
                              variant: TttVariant.infinity),
                    ),
                  ],
                ),
                if (g.variant == TttVariant.infinity)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Infinity rule: Each player holds at most 3 marks; the dimmed mark vanishes next.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (g.mode == TttMode.bot) ...[
                  const SizedBox(height: 10),
                  SegmentedButton<TttDifficulty>(
                    segments: const [
                      ButtonSegment(
                          value: TttDifficulty.easy, label: Text('Easy')),
                      ButtonSegment(
                          value: TttDifficulty.medium, label: Text('Medium')),
                      ButtonSegment(
                          value: TttDifficulty.hard, label: Text('Hard')),
                    ],
                    selected: {g.difficulty},
                    onSelectionChanged: (s) =>
                        controller.configureTtt(difficulty: s.first),
                  ),
                ],
                if (controller.peers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: controller.peers.values
                        .map((p) => _GamePill(
                              label: 'Challenge ${p.name}',
                              icon: Icons.sports_esports,
                              selected: false,
                              isDark: isDark,
                              onTap: () => controller.challengePeerTtt(p.id),
                            ))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Scoreboard & Turn status
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _ScoreChip(label: 'X', count: g.xScore),
            _ScoreChip(label: 'Draws', count: g.draws),
            _ScoreChip(label: 'O', count: g.oScore),
          ],
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            g.winner == null
                ? (g.mode == TttMode.peer
                    ? (g.turn == g.myMark
                        ? 'Your turn (${g.myMark})'
                        : '${g.opponentName ?? 'Opponent'}\'s turn (${g.turn})')
                    : 'Turn: ${g.turn}')
                : (g.winner == 'draw' ? 'Round Draw!' : 'Winner: ${g.winner}!'),
            style: AppTheme.headingStyle(context, fontSize: 17.5),
          ),
        ),
        const SizedBox(height: 14),

        // 3x3 Board
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: AspectRatio(
              aspectRatio: 1,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: 9,
                itemBuilder: (ctx, idx) {
                  final mark = g.board[idx];
                  final isWin = g.winningLine.contains(idx);
                  final isFading = fading == idx;
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => controller.makeTttMove(idx),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: isWin
                            ? Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.24)
                            : Theme.of(context).cardTheme.color,
                        border: Border.all(
                          width: isWin ? 2 : 1,
                          color: isWin
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Center(
                        child: AnimatedOpacity(
                          duration: AppTheme.motionDuration(
                            context,
                            AppTheme.snappyDuration,
                          ),
                          curve: AppTheme.snappyCurve,
                          opacity: isFading ? 0.38 : 1.0,
                          child: Text(
                            mark ?? '',
                            style: TextStyle(
                              fontSize: 42,
                              fontWeight: FontWeight.w800,
                              color: mark == 'X'
                                  ? const Color(0xFF10B981)
                                  : Colors.blueAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: g.mode == TttMode.peer
              ? (g.winner != null
                  ? FilledButton.icon(
                      onPressed: g.rematchMe ? null : controller.resetTttRound,
                      icon: const Icon(Icons.refresh),
                      label: Text(
                        g.rematchMe
                            ? 'Waiting for opponent…'
                            : (g.rematchPeer
                                ? 'Accept Rematch'
                                : 'Play Rematch'),
                      ),
                    )
                  : const SizedBox.shrink())
              : FilledButton.icon(
                  onPressed: controller.resetTttRound,
                  icon: const Icon(Icons.refresh),
                  label:
                      Text(g.winner == null ? 'Restart Board' : 'Play Rematch'),
                ),
        ),
      ],
    );
  }
}

class _ScoreChip extends StatelessWidget {
  final String label;
  final int count;
  const _ScoreChip({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label  ',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          Text(
            '$count',
            style: AppTheme.monoStyle(
              context,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _GamePill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool isDark;
  final IconData? icon;
  final VoidCallback? onTap;

  const _GamePill({
    required this.label,
    required this.selected,
    required this.isDark,
    this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final bg = selected
        ? (isDark ? const Color(0xFFF4F5F7) : const Color(0xFF09090B))
        : (disabled
            ? (isDark ? const Color(0xFF181B22) : const Color(0xFFF4F4F5))
            : (isDark ? const Color(0xFF15181E) : Colors.white));
    final fg = selected
        ? (isDark ? const Color(0xFF09090B) : Colors.white)
        : (disabled
            ? (isDark ? const Color(0xFF71717A) : const Color(0xFF71717A))
            : (isDark ? const Color(0xFFF4F5F7) : const Color(0xFF09090B)));
    final border = selected
        ? bg
        : (isDark
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFD4D4D8));

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
