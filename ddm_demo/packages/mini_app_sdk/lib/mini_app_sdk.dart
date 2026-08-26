import 'dart:typed_data';

typedef MiniAppInitializer = void Function(MiniAppRegistrar registrar);
typedef MiniPageFactory = Object Function(MiniPageContext context);

abstract interface class MiniAppRegistrar {
  void registerPage(String path, MiniPageFactory factory);
}

abstract interface class MiniPageContext {
  String get appId;

  String get version;

  String get sessionId;

  String get path;

  Map<String, String> get query;

  MiniAppNavigator get navigator;

  MiniAppAssets get assets;
}

abstract interface class MiniAppNavigator {
  Future<void> push(
    String path, {
    Map<String, String> query = const <String, String>{},
  });

  void pop();
}

abstract interface class MiniAppAssets {
  Uint8List bytes(String path);
}
