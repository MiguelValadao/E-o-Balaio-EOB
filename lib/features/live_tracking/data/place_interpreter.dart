import '../domain/place_suggestion.dart';
import 'gemini_client.dart';

/// Turns what the rider typed into the places they most likely mean.
abstract interface class PlaceInterpreter {
  /// Up to three places, most likely first. May throw on failure.
  Future<List<PlaceSuggestion>> interpret(String query);
}

/// Used when no AI key is configured: the raw query is geocoded as before.
class NoOpPlaceInterpreter implements PlaceInterpreter {
  const NoOpPlaceInterpreter();

  @override
  Future<List<PlaceSuggestion>> interpret(String query) async => const [];
}

class GeminiPlaceInterpreter implements PlaceInterpreter {
  GeminiPlaceInterpreter(this._client);

  static const _maximumPlaces = 3;

  static const _systemPrompt = '''
Você ajuda passageiros de ônibus em Belo Horizonte, MG, Brasil, a encontrar o destino da viagem.
A pessoa digita um endereço ou uma descrição informal ou vaga de um lugar.
Responda com até 3 lugares reais em Belo Horizonte que correspondam ao que ela digitou, do mais provável para o menos provável.
- "name": o nome curto do lugar, como as pessoas o conhecem.
- "address": um endereço com rua e número, ou o nome de um lugar conhecido, que um geocodificador como o OpenStreetMap consiga encontrar, terminando com ", Belo Horizonte, MG".
Nunca invente lugares. Se não souber de nenhum lugar real, responda com a lista vazia.''';

  static const _schema = {
    'type': 'OBJECT',
    'properties': {
      'places': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'name': {'type': 'STRING'},
            'address': {'type': 'STRING'},
          },
          'required': ['name', 'address'],
        },
      },
    },
    'required': ['places'],
  };

  final GeminiClient _client;

  @override
  Future<List<PlaceSuggestion>> interpret(String query) async {
    final answer = await _client.generateJson(
      systemPrompt: _systemPrompt,
      userPrompt: 'O passageiro digitou: "${query.trim()}"',
      responseSchema: _schema,
    );
    final places = answer['places'];
    if (places is! List) throw const GeminiException('places missing');
    return places
        .whereType<Map<String, dynamic>>()
        .map((place) {
          final name = place['name']?.toString().trim() ?? '';
          final address = place['address']?.toString().trim() ?? '';
          if (name.isEmpty || address.isEmpty) return null;
          return PlaceSuggestion(name: name, address: address);
        })
        .whereType<PlaceSuggestion>()
        .take(_maximumPlaces)
        .toList(growable: false);
  }
}
