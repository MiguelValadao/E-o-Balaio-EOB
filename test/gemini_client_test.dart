import 'dart:convert';

import 'package:eob/features/live_tracking/data/gemini_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _candidateBody(String text) => jsonEncode({
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': text},
        ],
      },
    },
  ],
});

GeminiClient _client(
  MockClientHandler handler, {
  Duration timeout = const Duration(seconds: 8),
}) => GeminiClient(
  apiKey: 'k',
  model: 'test-model',
  client: MockClient(handler),
  timeout: timeout,
);

Future<Map<String, dynamic>> _generate(GeminiClient client) => client.generateJson(
  systemPrompt: 'sys',
  userPrompt: 'user',
  responseSchema: const {'type': 'OBJECT'},
);

void main() {
  test('sends the prompt, schema and key header', () async {
    late http.Request captured;
    final client = _client((request) async {
      captured = request;
      return http.Response(_candidateBody('{}'), 200);
    });

    await _generate(client);

    expect(
      captured.url.toString(),
      'https://generativelanguage.googleapis.com/v1beta/models/test-model:generateContent',
    );
    expect(captured.method, 'POST');
    expect(captured.headers['x-goog-api-key'], 'k');
    expect(captured.url.queryParameters, isEmpty);
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    expect(body['systemInstruction']['parts'][0]['text'], 'sys');
    expect(body['contents'][0]['parts'][0]['text'], 'user');
    expect(body['generationConfig']['responseMimeType'], 'application/json');
    expect(body['generationConfig']['responseSchema'], {'type': 'OBJECT'});
  });

  test('returns the decoded JSON from the first candidate', () async {
    final client = _client((_) async => http.Response(_candidateBody('{"a":1}'), 200));

    expect(await _generate(client), {'a': 1});
  });

  test('throws GeminiException on non-200', () async {
    final client = _client((_) async => http.Response('quota', 429));

    expect(_generate(client), throwsA(isA<GeminiException>()));
  });

  test('throws GeminiException when there are no candidates', () async {
    final client = _client(
      (_) async => http.Response('{"promptFeedback":{"blockReason":"SAFETY"}}', 200),
    );

    expect(_generate(client), throwsA(isA<GeminiException>()));
  });

  test('throws GeminiException when the text is not JSON', () async {
    final client = _client((_) async => http.Response(_candidateBody('desculpe'), 200));

    expect(_generate(client), throwsA(isA<GeminiException>()));
  });

  test('throws GeminiException when the JSON is not an object', () async {
    final client = _client((_) async => http.Response(_candidateBody('[1]'), 200));

    expect(_generate(client), throwsA(isA<GeminiException>()));
  });

  test('throws GeminiException on timeout', () async {
    final client = _client(
      (_) => Future.delayed(
        const Duration(milliseconds: 100),
        () => http.Response(_candidateBody('{}'), 200),
      ),
      timeout: const Duration(milliseconds: 10),
    );

    expect(_generate(client), throwsA(isA<GeminiException>()));
  });

  test('throws GeminiException when the network fails', () async {
    final client = _client((_) async => throw http.ClientException('offline'));

    expect(_generate(client), throwsA(isA<GeminiException>()));
  });
}
