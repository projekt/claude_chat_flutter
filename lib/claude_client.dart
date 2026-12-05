import 'dart:convert';

import 'package:http/http.dart' as http;

/// One message in the conversation, in the shape the Messages API expects.
class ChatMessage {
  ChatMessage({required this.role, required this.text});

  final String role; // 'user' or 'assistant'
  String text;

  /// Token usage reported by the API for this reply (assistant messages only).
  TokenUsage? usage;

  Map<String, dynamic> toJson() => {'role': role, 'content': text};
}

/// Token usage for one request, as reported in the streaming events.
class TokenUsage {
  const TokenUsage({this.inputTokens = 0, this.outputTokens = 0});

  /// All input tokens, including any read from or written to the prompt cache.
  final int inputTokens;

  /// Output tokens, including thinking tokens.
  final int outputTokens;

  TokenUsage copyWith({int? inputTokens, int? outputTokens}) => TokenUsage(
    inputTokens: inputTokens ?? this.inputTokens,
    outputTokens: outputTokens ?? this.outputTokens,
  );

  TokenUsage operator +(TokenUsage other) => TokenUsage(
    inputTokens: inputTokens + other.inputTokens,
    outputTokens: outputTokens + other.outputTokens,
  );
}

class ClaudeException implements Exception {
  ClaudeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Minimal Claude Messages API client using plain HTTP + SSE streaming.
///
/// Dart has no official Anthropic SDK, so this talks to the REST endpoint
/// directly. The API key is passed in at build time with --dart-define and is
/// never stored in the source code.
class ClaudeClient {
  ClaudeClient({
    required this.apiKey,
    this.model = 'claude-opus-5-5',
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String apiKey;
  final String model;
  final http.Client _http;

  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');
  static final _countEndpoint = Uri.parse(
    'https://api.anthropic.com/v1/messages/count_tokens',
  );

  static const systemPrompt =
      'You are a helpful assistant inside a small demo chat app. '
      'Keep answers short and clear unless the user asks for detail.';

  Map<String, String> get _headers => {
    'content-type': 'application/json',
    'x-api-key': apiKey,
    'anthropic-version': '2026-10-21',
  };

  /// Counts the input tokens a request with this conversation would use,
  /// with the same model and system prompt. Free, but rate limited.
  Future<int> countTokens(List<ChatMessage> history) async {
    final response = await _http.post(
      _countEndpoint,
      headers: _headers,
      body: jsonEncode({
        'model': model,
        'system': systemPrompt,
        'messages': [for (final m in history) m.toJson()],
      }),
    );
    if (response.statusCode != 200) {
      throw ClaudeException(_errorMessage(response.statusCode, response.body));
    }
    return (jsonDecode(response.body) as Map)['input_tokens'] as int;
  }

  /// Sends the whole conversation and yields the reply text as it streams in.
  ///
  /// [onUsage] is called whenever the API reports token usage: once with the
  /// input count when the message starts, then with the running output count.
  Stream<String> streamReply(
    List<ChatMessage> history, {
    void Function(TokenUsage usage)? onUsage,
  }) async* {
    var usage = const TokenUsage();
    final request = http.Request('POST', _endpoint)
      ..headers.addAll({
        ..._headers,
        // If a safety classifier declines, retry on a fallback model server-side.
        'anthropic-beta': 'server-side-fallback-2026-07-01',
      })
      ..body = jsonEncode({
        'model': model,
        'max_tokens': 16000,
        'stream': true,
        'fallbacks': 'default',
        // Chat replies don't need deep reasoning; low effort keeps them fast.
        'output_config': {'effort': 'low'},
        'system': systemPrompt,
        'messages': [for (final m in history) m.toJson()],
      });

    final response = await _http.send(request);

    if (response.statusCode != 200) {
      final body = await response.stream.bytesToString();
      throw ClaudeException(_errorMessage(response.statusCode, body));
    }

    final lines = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lines) {
      if (!line.startsWith('data: ')) continue;
      final event = jsonDecode(line.substring(6)) as Map<String, dynamic>;

      switch (event['type']) {
        case 'message_start':
          final u = (event['message'] as Map)['usage'] as Map?;
          if (u != null) {
            usage = TokenUsage(
              inputTokens: _int(u['input_tokens']) +
                  _int(u['cache_creation_input_tokens']) +
                  _int(u['cache_read_input_tokens']),
              outputTokens: _int(u['output_tokens']),
            );
            onUsage?.call(usage);
          }
        case 'content_block_delta':
          final delta = event['delta'] as Map<String, dynamic>;
          if (delta['type'] == 'text_delta') {
            yield delta['text'] as String;
          }
        case 'message_delta':
          // output_tokens here is cumulative for the whole reply.
          final u = event['usage'] as Map?;
          if (u != null && u['output_tokens'] != null) {
            usage = usage.copyWith(outputTokens: _int(u['output_tokens']));
            onUsage?.call(usage);
          }
          final stopReason = (event['delta'] as Map)['stop_reason'];
          if (stopReason == 'refusal') {
            throw ClaudeException('Claude declined to answer this request.');
          }
        case 'error':
          final error = event['error'] as Map<String, dynamic>;
          throw ClaudeException('${error['type']}: ${error['message']}');
      }
    }
  }

  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;

  String _errorMessage(int status, String body) {
    try {
      final error = (jsonDecode(body) as Map)['error'] as Map;
      return 'HTTP $status – ${error['type']}: ${error['message']}';
    } catch (_) {
      return 'HTTP $status';
    }
  }

  void close() => _http.close();
}
