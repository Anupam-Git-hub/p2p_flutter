import 'package:flutter/material.dart';

import 'services/app_controller.dart';
import 'ui/screens/lobby_screen.dart';
import 'ui/screens/room_shell_screen.dart';
import 'ui/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const P2pRoomApp());
}

class _MaterialYouScrollBehavior extends MaterialScrollBehavior {
  const _MaterialYouScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return StretchingOverscrollIndicator(
      axisDirection: details.direction,
      child: child,
    );
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics(
      parent: RangeMaintainingScrollPhysics(),
    );
  }
}

class P2pRoomApp extends StatefulWidget {
  const P2pRoomApp({super.key});

  @override
  State<P2pRoomApp> createState() => _P2pRoomAppState();
}

class _P2pRoomAppState extends State<P2pRoomApp> {
  final AppController _controller = AppController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (ctx, _) {
        return MaterialApp(
          title: 'P2P Room',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _MaterialYouScrollBehavior(),
          theme: AppTheme.light(preset: _controller.accentPreset),
          darkTheme: AppTheme.dark(preset: _controller.accentPreset),
          themeMode: _controller.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: AnimatedSwitcher(
            duration: AppTheme.motionDuration(
              context,
              const Duration(milliseconds: 200),
            ),
            switchInCurve: AppTheme.snappyCurve,
            switchOutCurve: AppTheme.snappyCurve,
            transitionBuilder: (child, anim) {
              return FadeTransition(
                opacity: anim,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.98, end: 1.0).animate(
                    CurvedAnimation(parent: anim, curve: AppTheme.snappyCurve),
                  ),
                  child: child,
                ),
              );
            },
            child: _controller.inRoom
                ? RoomShellScreen(
                    key: const ValueKey('room'),
                    controller: _controller,
                  )
                : LobbyScreen(
                    key: const ValueKey('lobby'),
                    controller: _controller,
                  ),
          ),
        );
      },
    );
  }
}
