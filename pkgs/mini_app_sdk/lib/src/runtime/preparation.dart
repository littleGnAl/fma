/// Progress states reported while preparing a mini-app page or package.
///
/// Cached packages and running sessions can skip stages. These stages do not
/// measure the percentage of work completed.
enum MiniAppPreparationStage {
  /// Selecting a release compatible with the host runtime.
  resolving,

  /// Fetching package bytes from the artifact transport.
  downloading,

  /// Checking the downloaded or cached package.
  verifying,

  /// Writing verified package bytes to the package store.
  installing,

  /// Loading dynamic bytecode and obtaining the App factory.
  loading,

  /// Creating the App and delivering its launch lifecycle event.
  creating,

  /// Obtaining the requested page factory and delivering page load.
  resolvingPage,

  /// Preparation failed and the splash is waiting for retry or cancellation.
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
