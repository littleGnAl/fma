/// The only host capability exposed to the first dynamic module prototype.
abstract interface class ModuleRegistry {
  void registerMessage(String moduleId, String message);
}

/// Result type returned by each annotated dynamic module entry point.
typedef ModuleInitializer = void Function(ModuleRegistry registry);
