enum MiniAppPreparationStage {
  resolving,
  downloading,
  verifying,
  installing,
  loading,
  creating,
  resolvingPage,
  awaitingRetry,
}

// A shared preparation keeps progress observers separate from its consumers.
// Cancelling an observer must not cancel work still needed by another consumer.
final class Preparation<T> {
  Preparation(Future<T> Function(void Function(MiniAppPreparationStage)) run) {
    future = run(_update);
  }

  late final Future<T> future;
  MiniAppPreparationStage _stage = MiniAppPreparationStage.resolving;
  final _listeners = <void Function(MiniAppPreparationStage)>{};

  Future<T> observe(void Function(MiniAppPreparationStage)? listener) async {
    if (listener != null) {
      _listeners.add(listener);
      listener(_stage);
    }
    try {
      return await future;
    } finally {
      _listeners.remove(listener);
    }
  }

  void _update(MiniAppPreparationStage stage) {
    _stage = stage;
    for (final listener in _listeners.toList()) {
      listener(stage);
    }
  }
}
