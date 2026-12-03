import '../domain/trip_advice.dart';
import '../domain/trip_recommendation.dart';
import 'gemini_client.dart';

/// Chooses and explains the best line among trips the local planner found.
abstract interface class TripAdvisor {
  /// The returned [TripAdvice.bestLine] is not validated here: callers must
  /// check it is one of [candidates]. May throw on failure.
  Future<TripAdvice?> advise({
    required String destinationName,
    required List<TripRecommendation> candidates,
    required Map<String, int> activeBuses,
  });
}

/// Used when no AI key is configured: the local ranking stands unexplained.
class NoOpTripAdvisor implements TripAdvisor {
  const NoOpTripAdvisor();

  @override
  Future<TripAdvice?> advise({
    required String destinationName,
    required List<TripRecommendation> candidates,
    required Map<String, int> activeBuses,
  }) async => null;
}

class GeminiTripAdvisor implements TripAdvisor {
  GeminiTripAdvisor(this._client);

  static const _maximumCandidates = 5;

  static const _systemPrompt = '''
Você ajuda passageiros de ônibus em Belo Horizonte a escolher a melhor linha direta até o destino.
Você recebe a lista de linhas que atendem a viagem, calculada a partir dos dados oficiais de itinerários e pontos.
Escolha somente entre as linhas da lista. Nunca cite outras linhas, pontos ou trajetos.
Considere a caminhada total (até o ponto e do ponto até o destino), a distância de ônibus e se há ônibus da linha rodando agora.
- "bestLine": o número da linha escolhida, exatamente como aparece na lista.
- "reason": no máximo 2 frases curtas, em português, para o passageiro, explicando por que essa linha é a melhor.
- "alternatives": uma nota curta para cada uma das outras linhas da lista.''';

  static const _schema = {
    'type': 'OBJECT',
    'properties': {
      'bestLine': {'type': 'STRING'},
      'reason': {'type': 'STRING'},
      'alternatives': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'line': {'type': 'STRING'},
            'note': {'type': 'STRING'},
          },
          'required': ['line', 'note'],
        },
      },
    },
    'required': ['bestLine', 'reason'],
  };

  final GeminiClient _client;

  @override
  Future<TripAdvice?> advise({
    required String destinationName,
    required List<TripRecommendation> candidates,
    required Map<String, int> activeBuses,
  }) async {
    final lines = candidates
        .take(_maximumCandidates)
        .map(
          (trip) =>
              '- linha ${trip.line}: caminhar ${trip.walkToBoardingMeters.round()} m até o ponto, '
              '${(trip.rideMeters / 1000).toStringAsFixed(1)} km de ônibus, '
              'caminhar ${trip.walkFromAlightingMeters.round()} m até o destino, '
              '${activeBuses[trip.line] ?? 0} ônibus rodando agora',
        )
        .join('\n');
    final answer = await _client.generateJson(
      systemPrompt: _systemPrompt,
      userPrompt: 'Destino: $destinationName\nLinhas que atendem a viagem:\n$lines',
      responseSchema: _schema,
    );

    final bestLine = answer['bestLine']?.toString() ?? '';
    final reason = answer['reason']?.toString().trim() ?? '';
    if (bestLine.trim().isEmpty || reason.isEmpty) {
      throw const GeminiException('advice missing best line or reason');
    }
    final alternatives = answer['alternatives'];
    return TripAdvice(
      bestLine: bestLine,
      reason: reason,
      alternatives: [
        if (alternatives is List)
          for (final item in alternatives.whereType<Map<String, dynamic>>())
            if ((item['line']?.toString().trim() ?? '').isNotEmpty &&
                (item['note']?.toString().trim() ?? '').isNotEmpty)
              LineNote(
                line: item['line'].toString().trim(),
                note: item['note'].toString().trim(),
              ),
      ],
    );
  }
}
