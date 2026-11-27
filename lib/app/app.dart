import 'dart:async';

import 'package:flutter/material.dart';

import 'router.dart';
import 'theme/arcana_theme.dart';
import 'vault_controller.dart';

/// Root Arcana application widget binding Dark & Light Figma themes and the
/// lock-state guarded [ArcanaRouter].
class ArcanaApp extends StatefulWidget {
  const ArcanaApp({
    super.key,
    this.controller,
    this.skipSplashDelay = false,
  });

  final VaultController? controller;
  final bool skipSplashDelay;

  @override
  State<ArcanaApp> createState() => _ArcanaAppState();
}

class _ArcanaAppState extends State<ArcanaApp> {
  late final VaultController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? VaultController();
    unawaited(_controller.initialize(skipSplashDelay: widget.skipSplashDelay));
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Arcana',
          debugShowCheckedModeBanner: false,
          theme: ArcanaTheme.light(),
          darkTheme: ArcanaTheme.dark(),
          themeMode: _controller.themeMode,
          home: ArcanaRouter(controller: _controller),
        );
      },
    );
  }
}
