# Gemini trip assistant — design

## Intent

When a rider types where they want to go, the app should (1) understand vague
searches ("o shopping perto da Savassi", "hospital mais perto do centro") and
(2) tell them which bus line is best and why, in plain Portuguese. Today the
search only works for addresses Nominatim recognises, and the result is a bare
"Melhor opção: linha X" with no reasoning.

## Goals

- Vague or informal searches resolve to real places in Belo Horizonte.
- When the search is ambiguous, the rider can choose between the likely places
  (the existing destination picker already supports this).
- The best line comes with a short explanation, plus a note for each
  alternative line.

## Non-goals

- Trips with transfers or multiple legs.
- A chat interface.
- A backend proxy for the key (needed before a public release, not now).

## Anti-goals (would be a failure even if it "works")

- Recommending a line, stop or route that isn't in the app's own data.
- Search becoming unusable when Gemini is slow, offline, or the key is missing.

## Constraints

- The key is `AI_API_KEY` in `.env` (gitignored). It is passed at build time
  with `flutter run --dart-define-from-file=.env` and read with
  `String.fromEnvironment`. It is still embedded in the built app, so this is
  for development and testing only.
- Gemini REST API (`generateContent`, `x-goog-api-key` header) through the
  existing `http` package. No new dependencies.
- Model name comes from an optional `AI_MODEL` define, with a current Flash
  model as the default (the builder confirms the current model id).

## Approaches considered

- **A. Gemini before and after the existing planner (chosen).** Gemini turns the
  search into concrete places, Nominatim geocodes them, the existing planner
  finds the lines that really serve the trip, and Gemini picks and explains
  among those candidates only. Accurate and safe, at the cost of two calls
  (about 1–3 s).
- B. One call where Gemini also returns coordinates. Faster, but guessed
  coordinates can shift which line is best, and explanations would be fixed
  templates.
- C. A with Gemini's Google Maps grounding for the place step. Most accurate for
  vague searches, but more cost and extra usage terms.

Chosen: **A**, because it covers both needs while line choices still come from
the real route data.

## Design

### Flow (inside `TripPlannerController.search`)

1. **Interpret.** `PlaceInterpreter.interpret(query)` returns up to 3 places
   (`name`, `address`), most likely first. On any failure, or with no key, it
   falls back to the raw query, as today.
2. **Geocode.** Each place's address goes to the existing Nominatim repository.
   Take the first hit per place and drop duplicates within ~100 m. The results
   fill `destinationMatches`, with the label using Gemini's place name. If every
   place fails, also try the raw query before showing "not found".
3. **Plan.** The first match is selected and the existing `_recalculate` ranks
   the candidate lines. This is unchanged.
4. **Advise.** `TripAdvisor.advise(...)` receives the destination name and up to
   5 candidates: line, walk to boarding (m), ride (km), walk from alighting (m),
   and the number of that line's buses currently running (from live tracking).
   It returns `{bestLine, reason, alternatives: [{line, note}]}`.
   - If `bestLine` isn't one of the candidates, the advice is discarded and the
     local ranking stands.
   - If it's valid but differs from the local #1, that candidate moves to the
     front, so `bestRecommendation` (and the map's selected line) follows it.
   - Choosing another destination in the picker re-runs steps 3–4. Each advice
     request carries a token, and stale responses are ignored.

### Gemini calls

- `GeminiClient` makes one `generateContent` call with
  `responseMimeType: application/json` and a `responseSchema`, and an 8 s
  timeout. It throws a typed exception on HTTP, timeout or parse errors.
- Prompts are in Portuguese. The interpreter prompt says the city is Belo
  Horizonte, MG. The advisor prompt says "choose only among these lines" and
  asks for a reason of at most 2 short sentences.

### Structure

- `core/config/ai_config.dart` holds the key and model from `fromEnvironment`,
  plus `isEnabled`.
- `domain/` adds the models `PlaceSuggestion` and `TripAdvice`
  (`bestLine`, `reason`, `alternatives`).
- `data/` adds `GeminiClient`, `GeminiPlaceInterpreter` and
  `GeminiTripAdvisor`, each behind an interface (`PlaceInterpreter`,
  `TripAdvisor`) like the existing repositories. When the key is missing,
  no-op implementations are used.
- `TripPlannerController` gets both interfaces through its constructor, exposes
  `advice` and `isAdvising`, and gets an `updateActiveBuses(Map<String, int>)`
  input that the map page feeds from `LiveTrackingController`.

### UI (`TripPlannerPanel`)

```
[ Para onde você vai? ......................... → ]
[ 📍 BH Shopping                              ▾ ]   ← existing picker
✨ Melhor opção: linha 5106 • embarque a 220 m
   Menos caminhada e 3 ônibus rodando agora; a 9206
   anda menos, mas deixa você a 900 m do destino.
   Outras linhas ▸                                  ← expands: line + note
```

While advising: "Analisando as linhas…" in place of the explanation. With no
advice (failure or no key), the panel looks exactly like today.

### Failure behaviour

Any Gemini failure is silent and the app falls back to current behaviour. The
error text only changes when the search itself fails.

### Tests

- `GeminiClient` with `http.testing.MockClient`: request shape, header, schema
  parsing, timeout and error mapping.
- Controller with fake interpreter and advisor:
  - interpreter failure falls back to the raw query;
  - multiple places fill the matches;
  - advice naming an unknown line is ignored;
  - a valid different pick reorders the recommendations;
  - stale advice is dropped.
- Panel widget test: explanation, alternatives and loading state.

## Left to the builder

- Exact prompt wording and the current default model id.
- Small visual details of the explanation and the "Outras linhas" section.
