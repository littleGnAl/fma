/// The route grammar shared by host links, page pushes and components.
bool isValidRoute(String path) {
  if (path == '/') return true;
  if (!path.startsWith('/') ||
      path.contains('?') ||
      path.contains('#') ||
      path.contains('\\')) {
    return false;
  }
  return !path
      .substring(1)
      .split('/')
      .any((segment) => segment.isEmpty || segment == '.' || segment == '..');
}
