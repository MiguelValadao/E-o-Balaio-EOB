import 'dart:convert';

import 'package:eob/features/live_tracking/data/gemini_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A [GeminiClient] whose model always answers [answer]. [onRequest] receives
/// each decoded request body.
GeminiClient geminiClientAnswering(
  Map<String, dynamic> answer, {
  void Function(Map<String, dynamic> body)? onRequest,
}) => GeminiClient(
  apiKey: 'k',
  model: 'm',
  client: MockClient((request) async {
    onRequest?.call(jsonDecode(request.body) as Map<String, dynamic>);
    return http.Response(
      jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': jsonEncode(answer)},
              ],
            },
          },
        ],
      }),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }),
);

String userPromptOf(Map<String, dynamic> body) =>
    body['contents'][0]['parts'][0]['text'] as String;

String systemPromptOf(Map<String, dynamic> body) =>
    body['systemInstruction']['parts'][0]['text'] as String;
