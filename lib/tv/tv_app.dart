import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import '../widgets/splash_overlay.dart';
import 'tv_shell.dart';

class TvVibeApp extends StatelessWidget {
  const TvVibeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title:                      'ViBE',
      debugShowCheckedModeBanner: false,
      scrollBehavior:             const _TvScrollBehavior(),
      theme: ThemeData(
        brightness:              Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme:             ColorScheme.dark(primary: const Color(0xFF7C3AED)),
        // TV text should never scale — the layout is designed for the TV
        // display distance and font sizes are already large.
        textTheme: Typography.material2021().white.apply(
          bodyColor:    Colors.white,
          displayColor: Colors.white,
        ),
      ),
      // No routes — TV experience is a single shell with internal tab switching.
      home: const TvShell(),
      builder: (context, child) => SplashOverlay(child: child!),
    );
  }
}

// D-pad + remote control navigation: include game controller and stylus as
// drag devices so scroll interactions work with TV remotes that emulate touch.
// No bouncing physics — TV lists should stop immediately.
class _TvScrollBehavior extends ScrollBehavior {
  const _TvScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  // No overscroll glow — doesn't fit the TV aesthetic.
  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}
