import 'dart:convert';

import 'package:eob/features/live_tracking/data/gemini_client.dart';
import 'package:eob/features/live_tracking/data/place_interpreter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

GeminiClient _clientAnswering(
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

Map<String, String> _place(String name, String address) => {
  'name': name,
  'address': address,
};

void main() {
  test('parses up to three places in order', () async {
    final interpreter = GeminiPlaceInterpreter(
      _clientAnswering({
        'places': [
          _place('BH Shopping', 'BR-356, 3049, Belo Horizonte, MG'),
          _place('Pátio Savassi', 'Av. do Contorno, 6061, Belo Horizonte, MG'),
          _place('Boulevard', 'Av. dos Andradas, 3000, Belo Horizonte, MG'),
          _place('Diamond Mall', 'Av. Olegário Maciel, 1600, Belo Horizonte, MG'),
        ],
      }),
    );

    final places = await interpreter.interpret('shopping perto da savassi');

    expect(places.map((place) => place.name), [
      'BH Shopping',
      'Pátio Savassi',
      'Boulevard',
    ]);
    expect(places.first.address, 'BR-356, 3049, Belo Horizonte, MG');
  });

  test('skips places with blank name or address', () async {
    final interpreter = GeminiPlaceInterpreter(
      _clientAnswering({
        'places': [
          _place('  ', 'Rua A, Belo Horizonte, MG'),
          _place('Mercado Central', ' '),
          _place('Praça da Liberdade', 'Praça da Liberdade, Belo Horizonte, MG'),
        ],
      }),
    );

    final places = await interpreter.interpret('praça');

    expect(places.map((place) => place.name), ['Praça da Liberdade']);
  });

  test('prompt names Belo Horizonte and includes the query', () async {
    late Map<String, dynamic> body;
    final interpreter = GeminiPlaceInterpreter(
      _clientAnswering({'places': []}, onRequest: (captured) => body = captured),
    );

    await interpreter.interpret('hospital perto do centro');

    expect(
      body['contents'][0]['parts'][0]['text'] as String,
      contains('hospital perto do centro'),
    );
    expect(
      body['systemInstruction']['parts'][0]['text'] as String,
      contains('Belo Horizonte'),
    );
  });

  test('NoOpPlaceInterpreter returns no places', () async {
    expect(await const NoOpPlaceInterpreter().interpret('qualquer'), isEmpty);
  });
}
