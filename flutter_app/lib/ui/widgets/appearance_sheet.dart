import 'package:flutter/material.dart';

import '../../services/app_controller.dart';
import '../theme/app_theme.dart';

Future<void> showAppearanceSheet(
  BuildContext context,
  AppController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => ListenableBuilder(
      listenable: controller,
      builder: (ctx, _) => _AppearanceSheetBody(controller: controller),
    ),
  );
}

class _AppearanceSheetBody extends StatelessWidget {
  final AppController controller;
  const _AppearanceSheetBody({required this.controller});

  @override
  Widget build(BuildContext context) {
    final isDark = controller.darkMode;
    final active = controller.accentPreset;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Appearance',
              style: AppTheme.headingStyle(context, fontSize: 18),
            ),
            const SizedBox(height: 4),
            Text(
              'Choose light or dark mode and your accent color. Each peer gets their own distinct color in chats and calls.',
              style: TextStyle(fontSize: 12.5, color: muted, height: 1.35),
            ),
            const SizedBox(height: 16),

            // Light / Dark Mode Selector
            Row(
              children: [
                Expanded(
                  child: _ModeOptionCard(
                    icon: Icons.dark_mode_rounded,
                    label: 'Dark',
                    selected: isDark,
                    accent: active.color,
                    onTap: () {
                      if (!controller.darkMode) controller.toggleTheme();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ModeOptionCard(
                    icon: Icons.light_mode_rounded,
                    label: 'Light',
                    selected: !isDark,
                    accent: active.color,
                    onTap: () {
                      if (controller.darkMode) controller.toggleTheme();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            Text(
              'Accent color',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            const SizedBox(height: 10),

            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AccentPreset.values.map((preset) {
                final selected = preset == active;
                return InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                  onTap: () => controller.setAccentPreset(preset),
                  child: AnimatedContainer(
                    duration: AppTheme.motionDuration(context),
                    curve: AppTheme.snappyCurve,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusControl),
                      color: selected
                          ? preset.color.withValues(alpha: isDark ? 0.18 : 0.12)
                          : (isDark
                              ? const Color(0xFF15181E)
                              : const Color(0xFFF4F4F5)),
                      border: Border.all(
                        color: selected
                            ? preset.color
                            : Theme.of(context).dividerColor,
                        width: selected ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: preset.color,
                          ),
                          child: selected
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 13,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          preset.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected
                                ? (isDark ? Colors.white : preset.lightText)
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // Live mini preview of accent + per-peer colors
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                color: isDark
                    ? const Color(0xFF15181E)
                    : const Color(0xFFF4F4F5),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: active.color,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Live preview · ${active.label}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.accentText(isDark),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: ['Alex', 'Mia', 'Sam', 'Leo']
                        .map((sampleName) {
                      final pc = AppTheme.peerColor(
                        'preview_$sampleName',
                        isDark: isDark,
                      );
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: pc.withValues(alpha: isDark ? 0.16 : 0.10),
                          border: Border.all(
                            color: pc.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          sampleName,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: pc,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeOptionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _ModeOptionCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppTheme.motionDuration(context),
        curve: AppTheme.snappyCurve,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          color: selected
              ? accent.withValues(alpha: isDark ? 0.16 : 0.12)
              : (isDark ? const Color(0xFF15181E) : const Color(0xFFF4F4F5)),
          border: Border.all(
            color: selected ? accent : Theme.of(context).dividerColor,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? AppTheme.accentText(isDark)
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? AppTheme.accentText(isDark)
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
