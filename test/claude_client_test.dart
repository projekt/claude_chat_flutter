import 'dart:convert';

import 'package:claude_chat_flutter/claude_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String sse(List<Map<String, dynamic>> events) =>
    events.map((e) => 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n').join();

void main() {
  test('streams text deltas from SSE', () async {
    final client = ClaudeClient(
      apiKey: 'test',
      httpClient: MockClient.streaming((request, body) async {
        final sent = jsonDecode(await body.bytesToString()) as Map;
        expect(sent['stream'], isTrue);
        expect((sent['messages'] as List).single['content'], 'Hi');
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              sse([
                {'type': 'message_start', 'message': {}},
                {
                  'type': 'content_block_delta',
                  'index': 0,
                  'delta': {'type': 'text_delta', 'text': 'Hel'},
                },
                {
                  'type': 'content_block_delta',
                  'index': 0,
                  'delta': {'type': 'text_delta', 'text': 'lo'},
                },
                {
                  'type': 'message_delta',
                  'delta': {'stop_reason': 'end_turn'},
                },
                {'type': 'message_stop'},
              ]),
            ),
          ),
          200,
        );
      }),
    );

    final chunks = await client.streamReply([
      ChatMessage(role: 'user', text: 'Hi'),
    ]).toList();
    expect(chunks.join(), 'Hello');
  });

  test('turns an HTTP error into a readable message', () async {
    final client = ClaudeClient(
      apiKey: 'bad',
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'type': 'error',
            'error': {
              'type': 'authentication_error',
              'message': 'invalid x-api-key',
            },
          }),
          401,
        ),
      ),
    );

    expect(
      client.streamReply([ChatMessage(role: 'user', text: 'Hi')]).toList(),
      throwsA(
        isA<ClaudeException>().having(
          (e) => e.message,
          'message',
          contains('authentication_error'),
        ),
      ),
    );
  });
}
