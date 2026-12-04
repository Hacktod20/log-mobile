import 'package:flutter_test/flutter_test.dart';
import 'package:log_companion/github_updates.dart';

void main() {
  test('compares released versions and ignores build metadata', () {
    expect(GithubUpdateService.isNewerVersion('v1.1.0', '1.0.9'), isTrue);
    expect(GithubUpdateService.isNewerVersion('1.1.0+4', '1.1.0+2'), isFalse);
    expect(GithubUpdateService.isNewerVersion('1.0.0', '1.0.0'), isFalse);
  });

  test('orders stable and numeric prerelease versions correctly', () {
    expect(GithubUpdateService.isNewerVersion('1.0.0', '1.0.0-rc.2'), isTrue);
    expect(
      GithubUpdateService.isNewerVersion('1.0.0-rc.10', '1.0.0-rc.2'),
      isTrue,
    );
    expect(GithubUpdateService.isNewerVersion('1.0.0-rc.1', '1.0.0'), isFalse);
  });
}
