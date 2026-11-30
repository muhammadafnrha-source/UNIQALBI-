import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_student_app/features/community/community_feed_screen.dart';

void main() {
  group('community author identity', () {
    test('uses the stored profile name as the primary label', () {
      final post = <String, dynamic>{
        'authorId': 'uid-abcdefghijklmnop',
        'authorDisplayName': 'Ayesha Perera',
      };
      expect(communityAuthorName(post), 'Ayesha Perera');
      expect(communityAuthorName(post), isNot(contains('uid-')));
    });

    test('falls back to a friendly label when the name is missing', () {
      expect(communityAuthorName(<String, dynamic>{
        'authorId': 'uid-abcdefghijklmnop',
      }), 'Student');
      expect(communityAuthorName(<String, dynamic>{
        'authorDisplayName': '   ',
      }), 'Student');
      expect(communityAuthorName(<String, dynamic>{
        'authorDisplayName': 42,
      }), 'Student');
    });

    test('reads the optional profile photo', () {
      expect(
        communityAuthorPhotoUrl(<String, dynamic>{
          'authorPhotoUrl': ' https://cdn.example.test/a.png ',
        }),
        'https://cdn.example.test/a.png',
      );
      expect(
        communityAuthorPhotoUrl(<String, dynamic>{
          'authorPhotoUrl': '   ',
        }),
        isNull,
      );
      expect(communityAuthorPhotoUrl(<String, dynamic>{}), isNull);
    });

    test('comments use the same profile-name rules', () {
      final comment = <String, dynamic>{
        'authorId': 'uid-12345678',
        'authorDisplayName': 'Nimal',
        'authorPhotoUrl': 'https://cdn.example.test/n.png',
      };
      expect(communityAuthorName(comment), 'Nimal');
      expect(communityAuthorPhotoUrl(comment), 'https://cdn.example.test/n.png');
    });
  });
}
