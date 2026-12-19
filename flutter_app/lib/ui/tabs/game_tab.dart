import 'package:flutter/material.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';

class GameTab extends StatelessWidget {
  final AppController controller;
  const GameTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final g = controller.ttt;
    final fading = g.fadingIndex;
    final incomingInv = controller.incomingTttInvite;
    final outgoingInv = controller.outgoingTttInvite;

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
                    ChoiceChip(
                      label: const Text('vs Bot'),
                      selected: g.mode == TttMode.bot,
                      onSelected: (_) =>
                          controller.configureTtt(mode: TttMode.bot),
                    ),
                    ChoiceChip(
                      label: const Text('Pass & Play'),
                      selected: g.mode == TttMode.local,
                      onSelected: (_) =>
                          controller.configureTtt(mode: TttMode.local),
                    ),
                    ChoiceChip(
                      label: const Text('Classic'),
                      selected: g.variant == TttVariant.classic,
                      onSelected: g.mode == TttMode.peer
                          ? null
                          : (_) =>
                              controller.configureTtt(variant: TttVariant.classic),
                    ),
                    ChoiceChip(
                      label: const Text('Infinity (Max 3)'),
                      selected: g.variant == TttVariant.infinity,
                      onSelected: g.mode == TttMode.peer
                          ? null
                          : (_) => controller.configureTtt(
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
                        .map((p) => ActionChip(
                              avatar: const Icon(Icons.sports_esports, size: 16),
                              label: Text('Challenge ${p.name}'),
                              onPressed: () =>
                                  controller.challengePeerTtt(p.id),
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
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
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
                          duration: const Duration(milliseconds: 220),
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
      child: Text(
        '$label  $count',
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
