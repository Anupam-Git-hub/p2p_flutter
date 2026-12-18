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

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
                      onSelected: (_) =>
                          controller.configureTtt(variant: TttVariant.classic),
                    ),
                    ChoiceChip(
                      label: const Text('Infinity (Max 3)'),
                      selected: g.variant == TttVariant.infinity,
                      onSelected: (_) =>
                          controller.configureTtt(variant: TttVariant.infinity),
                    ),
                  ],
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
                ? 'Turn: ${g.turn}${g.mode == TttMode.peer ? ' (You: ${g.myMark})' : ''}'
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
          child: FilledButton.icon(
            onPressed: controller.resetTttRound,
            icon: const Icon(Icons.refresh),
            label: Text(g.winner == null ? 'Restart Board' : 'Play Rematch'),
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
    return Chip(label: Text('$label: $count'));
  }
}
