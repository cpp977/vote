import 'package:flutter_test/flutter_test.dart';
import 'package:vote/services/deep_link_service.dart';

void main() {
  group('DeepLinkService admin routes', () {
    test('recognizes every guarded admin path and trailing slash', () {
      const paths = <String>{
        '/admin',
        '/admin/questions',
        '/admin/answer-submissions',
        '/admin/users',
        '/admin/maintenance',
      };
      for (final path in paths) {
        expect(
          DeepLinkService.extractAdminRoute(Uri.parse('https://vote.app$path')),
          path,
        );
        expect(
          DeepLinkService.extractAdminRoute(
            Uri.parse('https://vote.app$path/'),
          ),
          path,
        );
      }
    });

    test('ignores unrelated and unsupported detail paths', () {
      expect(
        DeepLinkService.extractAdminRoute(
          Uri.parse('https://vote.app/questions'),
        ),
        isNull,
      );
      expect(
        DeepLinkService.extractAdminRoute(
          Uri.parse('https://vote.app/admin/users/42'),
        ),
        isNull,
      );
      expect(
        DeepLinkService.extractAdminRoute(
          Uri.parse('https://vote.app/reset-password?token=abc'),
        ),
        isNull,
      );
    });

    test('reset-token extraction remains independent', () {
      final uri = Uri.parse('https://vote.app/reset-password?token=abc');
      expect(DeepLinkService.extractResetToken(uri), 'abc');
      expect(DeepLinkService.extractAdminRoute(uri), isNull);
    });
  });
}
