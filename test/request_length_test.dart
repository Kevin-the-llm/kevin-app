// A request with a body must say how long the body is: the errand server
// reads only that many bytes, and nothing when the length is missing.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';

void main() {
  test('a saved word is sent with the length of its body', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final address = 'http://127.0.0.1:${server.port}';
    var saidLength = -1;
    var body = '';
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/api/auth/refresh') {
        request.response.write('{"token": "t"}');
      } else {
        saidLength = request.contentLength;
        body = await utf8.decodeStream(request);
        request.response.write('{}');
      }
      await request.response.close();
    });

    final api = Api(address, errands: address, refreshCookie: 'refreshToken=x');
    await api.muteNudges('café');

    expect(jsonDecode(body), containsPair('word', 'café'));
    expect(saidLength, utf8.encode(body).length);
  });
}
