import 'dart:async';

import 'package:flutter/material.dart';

/// Shows an UNDO message, then runs [delete] when the message goes away or the
/// app leaves the foreground, so closing the app does not bring the item back.
Future<void> deleteWithUndo({
  required ScaffoldMessengerState messenger,
  required String message,
  required String undoLabel,
  required VoidCallback restore,
  required Future<void> Function() delete,
}) async {
  Future<void>? running;
  var undone = false;
  Future<void> commit() => running ??= delete();

  // An earlier message closes now, so its delete is not kept waiting.
  messenger.hideCurrentSnackBar();
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      // With an action the message would otherwise stay until dismissed.
      persist: false,
      action: SnackBarAction(
        label: undoLabel,
        onPressed: () {
          if (running != null) return;
          undone = true;
          restore();
        },
      ),
    ),
  );
  final lifecycle = AppLifecycleListener(
    onPause: () {
      if (undone) return;
      unawaited(commit());
      messenger.removeCurrentSnackBar();
    },
  );
  try {
    await controller.closed;
  } finally {
    lifecycle.dispose();
  }
  if (!undone) await commit();
}
