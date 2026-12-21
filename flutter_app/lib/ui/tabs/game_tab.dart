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
    final hairline = Theme.of(context).dividerColor;
    final cardColor = Theme.of(context).cardTheme.color;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    final isPeerMatch = g.mode == TttMode.peer && g.opponentId != null;
    final isPeerIdle = g.mode == TttMode.peer && g.opponentId == null;
    final hasScore = g.xScore > 0 || g.oScore > 0 || g.draws > 0;
    final hasAnyMove = g.board.any((cell) => cell != null);

    String statusText;
    if (isPeerIdle) {
      statusText = controller.peers.isEmpty
          ? 'Connect a peer to play online, or switch to Bot / Local below.'
          : 'Pick a connected peer below to start a live match.';
    } else if (g.winner != null) {
      if (g.winner == 'draw') {
        statusText = 'Round draw!';
      } else if (isPeerMatch) {
        statusText = g.winner == g.myMark
            ? 'You win! (${g.myMark})'
            : '${g.opponentName ?? 'Opponent'} wins! (${g.winner})';
      } else if (g.mode == TttMode.bot) {
        statusText = g.winner == 'X' ? 'You win! (X)' : 'Bot wins! (O)';
      } else {
        statusText = 'Player ${g.winner} wins!';
      }
    } else if (isPeerMatch) {
      final base = g.turn == g.myMark
          ? 'Your turn (${g.myMark})'
          : '${g.opponentName ?? 'Opponent'}\'s turn (${g.turn})';
      statusText = fading != null ? '$base · oldest mark fades next' : base;
    } else if (g.mode == TttMode.bot) {
      final base = g.turn == 'X' ? 'Your turn (X)' : 'Bot thinking… (O)';
      statusText = fading != null ? '$base · oldest mark fades next' : base;
    } else {
      final base = 'Player ${g.turn}\'s turn';
      statusText = fading != null ? '$base · oldest mark fades next' : base;
    }

    final xLabel = isPeerMatch
        ? (g.myMark == 'X' ? 'You (X)' : '${g.opponentName ?? 'Peer'} (X)')
        : (g.mode == TttMode.bot ? 'You (X)' : 'Player X');
    final oLabel = isPeerMatch
        ? (g.myMark == 'O' ? 'You (O)' : '${g.opponentName ?? 'Peer'} (O)')
        : (g.mode == TttMode.bot ? 'Bot (O)' : 'Player O');

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (incomingInv != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.info.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                      border: Border.all(
                        color: AppTheme.info.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.sports_esports, color: AppTheme.info),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${incomingInv.peerName} invited you (${incomingInv.variant == TttVariant.infinity ? 'Infinity' : 'Classic'}).',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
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

                if (outgoingInv != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                      border: Border.all(color: hairline),
                    ),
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
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: controller.cancelOutgoingTttInvite,
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),

                // 1. Top Scoreboard Card (matches HTML xl position)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _ScoreTile(
                          label: xLabel,
                          count: g.xScore,
                          accentColor: const Color(0xFF10B981),
                          active: !isPeerIdle && g.winner == null && g.turn == 'X',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ScoreTile(
                          label: isPeerMatch ? 'Draws · R${g.round}' : 'Draws',
                          count: g.draws,
                          accentColor: muted,
                          active: false,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ScoreTile(
                          label: oLabel,
                          count: g.oScore,
                          accentColor: Colors.blueAccent,
                          active: !isPeerIdle && g.winner == null && g.turn == 'O',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Turn / Winner Status Line
                Center(
                  child: Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: g.winner != null
                          ? AppTheme.accentText(isDark)
                          : (isPeerIdle ? muted : null),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 3. Center 3x3 Hero Board
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 336),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Opacity(
                        opacity: isPeerIdle ? 0.45 : 1.0,
                        child: GridView.builder(
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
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
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusCard),
                              onTap: isPeerIdle
                                  ? null
                                  : () => controller.makeTttMove(idx),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radiusCard),
                                  color: isWin
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.18)
                                      : cardColor,
                                  border: Border.all(
                                    width: isWin ? 1.5 : 1,
                                    color: isWin
                                        ? Theme.of(context).colorScheme.primary
                                        : hairline,
                                  ),
                                ),
                                child: Center(
                                  child: AnimatedOpacity(
                                    duration: AppTheme.motionDuration(
                                      context,
                                      AppTheme.snappyDuration,
                                    ),
                                    curve: AppTheme.snappyCurve,
                                    opacity: isFading ? 0.35 : 1.0,
                                    child: Text(
                                      mark ?? '',
                                      style: TextStyle(
                                        fontSize: 44,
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
                ),
                const SizedBox(height: 14),

                // 4. Restart / Rematch / Reset Scores row directly under the board (matches HTML)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isPeerMatch) ...[
                      if (g.winner != null) ...[
                        FilledButton.icon(
                          onPressed:
                              g.rematchMe ? null : controller.resetTttRound,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: Text(
                            g.rematchMe
                                ? 'Waiting for rematch…'
                                : (g.rematchPeer
                                    ? 'Accept rematch'
                                    : 'Rematch'),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      OutlinedButton.icon(
                        onPressed: () => controller.leavePeerTtt(),
                        icon: const Icon(Icons.logout_rounded, size: 16),
                        label: const Text('Leave match'),
                      ),
                    ] else if (!isPeerIdle) ...[
                      if (g.winner != null)
                        FilledButton.icon(
                          onPressed: controller.resetTttRound,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Play again'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed:
                              hasAnyMove ? controller.resetTttRound : null,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Restart'),
                        ),
                      if (hasScore) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: controller.resetTttScores,
                          child: const Text('Reset scores'),
                        ),
                      ],
                    ],
                  ],
                ),
                const SizedBox(height: 16),

                // 5. Controls Card BELOW the board (matches HTML aside panel)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mode',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _SegmentedRow<TttMode>(
                        isDark: isDark,
                        selected: g.mode,
                        items: [
                          _SegmentedOption(
                            value: TttMode.peer,
                            label: 'Peer',
                            icon: Icons.people_outline_rounded,
                            dotColor: (incomingInv != null || isPeerMatch)
                                ? AppTheme.info
                                : (controller.peers.isNotEmpty
                                    ? AppTheme.accent
                                    : null),
                          ),
                          const _SegmentedOption(
                            value: TttMode.bot,
                            label: 'Bot',
                            icon: Icons.smart_toy_outlined,
                          ),
                          const _SegmentedOption(
                            value: TttMode.local,
                            label: 'Local',
                            icon: Icons.devices_rounded,
                          ),
                        ],
                        onSelect: (m) => controller.configureTtt(mode: m),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Text(
                            'Rules',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: muted,
                            ),
                          ),
                          const Spacer(),
                          if (isPeerMatch)
                            Text(
                              'Locked during match',
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Opacity(
                        opacity: isPeerMatch ? 0.6 : 1.0,
                        child: _SegmentedRow<TttVariant>(
                          isDark: isDark,
                          selected: g.variant,
                          enabled: !isPeerMatch,
                          items: const [
                            _SegmentedOption(
                              value: TttVariant.classic,
                              label: 'Classic',
                            ),
                            _SegmentedOption(
                              value: TttVariant.infinity,
                              label: 'Infinity',
                            ),
                          ],
                          onSelect: (v) => controller.configureTtt(variant: v),
                        ),
                      ),
                      if (g.variant == TttVariant.infinity)
                        Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: Text(
                            'Max 3 marks per player; the dimmed mark vanishes on your next move.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11.5),
                          ),
                        ),

                      if (g.mode == TttMode.bot) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Difficulty',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _SegmentedRow<TttDifficulty>(
                          isDark: isDark,
                          selected: g.difficulty,
                          items: const [
                            _SegmentedOption(
                              value: TttDifficulty.easy,
                              label: 'Easy',
                            ),
                            _SegmentedOption(
                              value: TttDifficulty.medium,
                              label: 'Medium',
                            ),
                            _SegmentedOption(
                              value: TttDifficulty.hard,
                              label: 'Hard',
                            ),
                          ],
                          onSelect: (d) =>
                              controller.configureTtt(difficulty: d),
                        ),
                      ],

                      if (g.mode == TttMode.peer ||
                          controller.peers.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Divider(height: 1, color: hairline),
                        const SizedBox(height: 12),
                        Text(
                          controller.peers.isEmpty
                              ? 'Challenge a peer'
                              : 'Connected peers',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (controller.peers.isEmpty)
                          Text(
                            'No peers connected in this room yet.',
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        else
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: controller.peers.values.map((p) {
                              final isCurrentOpponent =
                                  isPeerMatch && g.opponentId == p.id;
                              return OutlinedButton.icon(
                                onPressed: isCurrentOpponent
                                    ? null
                                    : () => controller.challengePeerTtt(p.id),
                                icon: const Icon(
                                  Icons.sports_esports_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  isCurrentOpponent
                                      ? 'Playing ${p.name}'
                                      : 'Challenge ${p.name}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              );
                            }).toList(),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ScoreTile extends StatelessWidget {
  final String label;
  final int count;
  final Color accentColor;
  final bool active;

  const _ScoreTile({
    required this.label,
    required this.count,
    required this.accentColor,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.inputDark : AppTheme.inputLight,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(
          color: active
              ? accentColor.withValues(alpha: 0.75)
              : Theme.of(context).dividerColor,
          width: active ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: active ? accentColor : null,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$count',
            style: AppTheme.monoStyle(
              context,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedOption<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Color? dotColor;

  const _SegmentedOption({
    required this.value,
    required this.label,
    this.icon,
    this.dotColor,
  });
}

class _SegmentedRow<T> extends StatelessWidget {
  final bool isDark;
  final T selected;
  final bool enabled;
  final List<_SegmentedOption<T>> items;
  final ValueChanged<T> onSelect;

  const _SegmentedRow({
    required this.isDark,
    required this.selected,
    this.enabled = true,
    required this.items,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final trackColor = isDark ? AppTheme.inputDark : AppTheme.inputLight;
    final activeBg = isDark ? AppTheme.cardDark : Colors.white;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        children: items.map((opt) {
          final isSel = opt.value == selected;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: enabled ? () => onSelect(opt.value) : null,
              child: Container(
                height: 36,
                decoration: BoxDecoration(
                  color: isSel ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: isSel
                      ? Border.all(color: Theme.of(context).dividerColor)
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (opt.icon != null) ...[
                      Icon(opt.icon, size: 14),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        opt.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (opt.dotColor != null && !isSel) ...[
                      const SizedBox(width: 5),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: opt.dotColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
