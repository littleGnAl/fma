import 'package:mini_app_sdk/mini_app_host.dart';
import 'package:test/test.dart';

void main() {
  for (final target in [
    'miniapp://hello/a/../home',
    'miniapp://hello/./home',
    'miniapp://hello/a/%2E./home',
    'miniapp://hello/a//home',
    r'miniapp://hello/a\home',
    'miniapp://hello/a%5Chome',
    'miniapp://hello/a%2Fhome',
    'miniapp://hello/home?name=%FF',
  ]) {
    test('rejects ambiguous or malformed location $target', () {
      expect(
        () => MiniAppLocation.parse(target),
        throwsA(
          isA<MiniAppException>().having(
            (error) => error.code,
            'code',
            MiniAppErrorCode.invalidArguments,
          ),
        ),
      );
    });
  }

  test('decodes query values independently of path validation', () {
    final location = MiniAppLocation.parse(
      'miniapp://hello/item/detail?next=%2Fa%2F..%2Fb&text=one+two',
    );
    expect(location.path, '/item/detail');
    expect(location.query, {'next': '/a/../b', 'text': 'one two'});
  });
}
