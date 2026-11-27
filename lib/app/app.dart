import 'dart:async';

import 'package:flutter/material.dart';

import '../core/platform/auto_lock_manager.dart';
import 'router.dart';
import 'theme/arcana_theme.dart';
import 'vault_controller.dart';

/// Root Arcana application widget binding Dark & Light Figma themes,
/// lifecycle/inactivity auto-lock, and the lock-state guarded [ArcanaRouter].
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

class _ArcanaAppState extends State<ArcanaApp> with WidgetsBindingObserver {
  late final VaultController _controller;
  late final bool _ownsController;
  late final AutoLockManager _autoLockManager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? VaultController();
    _autoLockManager = AutoLockManager(
      onLock: _controller.lockVault,
      initialTimeout: _controller.autoLockTimeout,
      isUnlocked: () => _controller.stage == VaultAuthStage.unlocked,
    )..start();
    _controller.addListener(_syncAutoLock);
    unawaited(_controller.initialize(skipSplashDelay: widget.skipSplashDelay));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _controller.stage == VaultAuthStage.unlocked) {
      _controller.scheduleBackgroundSync();
    }
  }

  void _syncAutoLock() {
    if (_autoLockManager.timeout != _controller.autoLockTimeout) {
      _autoLockManager.updateTimeout(_controller.autoLockTimeout);
    } else if (_controller.stage == VaultAuthStage.unlocked) {
      _autoLockManager.resetInactivityTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_syncAutoLock);
    _autoLockManager.dispose();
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
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _autoLockManager.recordUserActivity(),
          onPointerMove: (_) => _autoLockManager.recordUserActivity(),
          child: Focus(
            onKeyEvent: (_, _) {
              _autoLockManager.recordUserActivity();
              return KeyEventResult.ignored;
            },
            child: MaterialApp(
              title: 'Arcana',
              debugShowCheckedModeBanner: false,
              theme: ArcanaTheme.light(),
              darkTheme: ArcanaTheme.dark(),
              themeMode: _controller.themeMode,
              home: ArcanaRouter(controller: _controller),
            ),
          ),
        );
      },
    );
  }
}
