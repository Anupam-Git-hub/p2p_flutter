import 'package:flutter/material.dart';

import 'services/app_controller.dart';
import 'ui/screens/lobby_screen.dart';
import 'ui/screens/room_shell_screen.dart';
import 'ui/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const P2pRoomApp());
}

class P2pRoomApp extends StatefulWidget {
  const P2pRoomApp({super.key});

  @override
  State<P2pRoomApp> createState() => _P2pRoomAppState();
}

class _P2pRoomAppState extends State<P2pRoomApp> {
  final AppController _controller = AppController();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (ctx, _) {
        return MaterialApp(
          title: 'P2P Room',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _controller.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: _controller.inRoom
              ? RoomShellScreen(controller: _controller)
              : LobbyScreen(controller: _controller),
        );
      },
    );
  }
}
