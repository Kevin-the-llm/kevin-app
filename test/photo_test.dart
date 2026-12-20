import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/photo.dart';

void main() {
  test('a photo from Android', () {
    final p = photoFrom({
      'bytes': Uint8List.fromList([1, 2, 3]),
      'width': 2048,
      'height': 1536,
    })!;
    expect(p.bytes, [1, 2, 3]);
    expect((p.width, p.height), (2048, 1536));
  });

  test('several photos from the picker, in the order picked', () {
    final ps = photosFrom({
      'photos': [
        {
          'bytes': Uint8List.fromList([1]),
          'width': 10,
          'height': 20,
        },
        {
          'bytes': Uint8List.fromList([2]),
          'width': 30,
          'height': 40,
        },
      ],
    });
    expect([for (final p in ps) p.bytes.single], [1, 2]);
    // The camera still answers with one photo.
    expect(
      photosFrom({
        'bytes': Uint8List.fromList([3]),
        'width': 1,
        'height': 1,
      }),
      hasLength(1),
    );
    expect(photosFrom(null), isEmpty);
    expect(() => photosFrom({'photos': []}), throwsA(isA<PhotoProblem>()));
    expect(
      () => photosFrom({
        'photos': ['text'],
      }),
      throwsA(isA<PhotoProblem>()),
    );
  });

  test('the person stopped: no photo and no problem', () {
    expect(photoFrom(null), isNull);
  });

  test('the camera not allowed: the person is told where to allow it', () {
    expect(
      () => photoFrom({'error': 'refused'}, camera: true),
      throwsA(
        isA<PhotoProblem>().having(
          (e) => e.message,
          'message',
          contains('Allow the camera'),
        ),
      ),
    );
  });

  test('no camera app, or a broken answer: a problem in plain words', () {
    expect(
      () => photoFrom({'error': 'missing'}, camera: true),
      throwsA(
        isA<PhotoProblem>().having(
          (e) => e.message,
          'message',
          contains('no camera app'),
        ),
      ),
    );
    expect(
      () => photoFrom({'error': 'missing'}),
      throwsA(
        isA<PhotoProblem>().having(
          (e) => e.message,
          'message',
          contains('pick a photo'),
        ),
      ),
    );
    for (final bad in [
      'text',
      {'error': 'unreadable'},
      {'bytes': Uint8List(0), 'width': 1, 'height': 1},
      {
        'bytes': Uint8List.fromList([1]),
        'width': '1',
        'height': 1,
      },
    ]) {
      expect(
        () => photoFrom(bad),
        throwsA(isA<PhotoProblem>()),
        reason: '$bad',
      );
    }
  });

  test('a message with a photo the person sent shows the photo', () {
    final m = Message.fromJson({
      'messageId': 'u1',
      'isCreatedByUser': true,
      'text': 'Make the sofa blue',
      'files': [
        {'filepath': '/images/u/1__photo.png', 'type': 'image/png'},
        {'filepath': '/uploads/u/notes.txt', 'type': 'text/plain'},
      ],
    });
    expect(m.fromUser, isTrue);
    expect(m.pictures, ['/images/u/1__photo.png']);
  });

  test('a changed photo from Kevin counts as a picture, not a home chat', () {
    final m = Message.fromJson({
      'messageId': 'k1',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {'name': 'edit_mcp_images', 'output': 'ok'},
        },
        {'type': 'text', 'text': 'Here are 2 options.'},
      ],
      'attachments': [
        {'filepath': '/images/u/a.jpg', 'width': 1024, 'height': 768},
      ],
    });
    expect(m.tools, ['images']);
    expect(m.pictures, ['/images/u/a.jpg']);
  });
}
