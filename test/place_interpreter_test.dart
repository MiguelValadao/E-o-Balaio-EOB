import 'package:eob/features/live_tracking/data/place_interpreter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/gemini_fakes.dart';

Map<String, String> _place(String name, String address) => {
  'name': name,
  'address': address,
};

void main() {
  test('parses up to three places in order', () async {
    final interpreter = GeminiPlaceInterpreter(
      geminiClientAnswering({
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
      geminiClientAnswering({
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
      geminiClientAnswering({'places': []}, onRequest: (captured) => body = captured),
    );

    await interpreter.interpret('hospital perto do centro');

    expect(
      userPromptOf(body),
      contains('hospital perto do centro'),
    );
    expect(
      systemPromptOf(body),
      contains('Belo Horizonte'),
    );
  });

  test('NoOpPlaceInterpreter returns no places', () async {
    expect(await const NoOpPlaceInterpreter().interpret('qualquer'), isEmpty);
  });
}
