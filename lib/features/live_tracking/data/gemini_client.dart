import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/ai_config.dart';

/// Calls Gemini's `generateContent` and returns its answer as a JSON object
/// shaped by [generateJson]'s `responseSchema`.
class GeminiClient {
  GeminiClient({
    required String apiKey,
    String model = AiConfig.model,
    http.Client? client,
    Duration timeout = const Duration(seconds: 8),
  }) : _apiKey = apiKey,
       _model = model,
       _client = client ?? http.Client(),
       _ownsClient = client == null,
       _timeout = timeout;

  final String _apiKey;
  final String _model;
  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;

  Future<Map<String, dynamic>> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required Map<String, dynamic> responseSchema,
  }) async {
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$_model:generateContent',
    );
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': userPrompt},
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': responseSchema,
      },
    });

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': _apiKey,
            },
            body: body,
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const GeminiException('timeout');
    } on http.ClientException catch (error) {
      throw GeminiException('network: ${error.message}');
    }

    if (response.statusCode != 200) {
      throw GeminiException('status ${response.statusCode}');
    }

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final candidates = decoded['candidates'];
      if (candidates is! List || candidates.isEmpty) {
        throw const GeminiException('no candidates');
      }
      final text = candidates.first['content']['parts'][0]['text'] as String;
      final answer = jsonDecode(text);
      if (answer is! Map<String, dynamic>) {
        throw const GeminiException('answer is not an object');
      }
      return answer;
    } on GeminiException {
      rethrow;
    } on FormatException {
      throw const GeminiException('invalid JSON');
    } on TypeError {
      throw const GeminiException('unexpected response shape');
    } on NoSuchMethodError {
      throw const GeminiException('unexpected response shape');
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}

class GeminiException implements Exception {
  const GeminiException(this.message);

  final String message;

  @override
  String toString() => 'GeminiException: $message';
}
