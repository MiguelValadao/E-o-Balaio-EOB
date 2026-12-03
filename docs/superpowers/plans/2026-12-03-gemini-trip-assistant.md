# Gemini Trip Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Use Gemini to turn vague destination searches into real places, and to pick and explain the best bus line among the ones the app's own planner found.

**Architecture:** Two new collaborators, `PlaceInterpreter` and `TripAdvisor`, each an interface with a Gemini implementation and a no-op implementation, are injected into `TripPlannerController`. Search becomes: interpret → geocode each place with the existing Nominatim repository → existing local ranking → advice in the background (validated against the candidates). Every Gemini failure falls back to today's behaviour.

**Tech Stack:** Flutter/Dart, the existing `http` package (`package:http/testing.dart` `MockClient` in tests), Gemini REST `generateContent`, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-03-gemini-trip-assistant-design.md`

## Global Constraints

- Key: `AI_API_KEY`, read with `String.fromEnvironment('AI_API_KEY')`; app run with `flutter run --dart-define-from-file=.env`. Never log or print the key.
- Model: `String.fromEnvironment('AI_MODEL', defaultValue: 'gemini-3.5-flash-lite')` (verified live on 2026-12-03: `gemini-flash-latest` returned 503 high demand, `gemini-2.5-flash` 404 for new users, `gemini-3.5-flash` exceeded the 8 s timeout).
- Endpoint: `POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`, key in the `x-goog-api-key` header (not in the URL).
- Gemini timeout: 8 s. No new dependencies in `pubspec.yaml`.
- A recommended line must always be one the local planner produced; Gemini output naming any other line is discarded.
- All rider-facing text and prompts in Portuguese (pt-BR). Reasons at most 2 short sentences.
- With an empty key the app must behave exactly as it does today.
- Existing tests in `test/` must keep passing without changes (new constructor params are optional, defaulting to no-op).

## Review Focus

1. Gemini answers 200 but with no candidates, a safety block, or text that isn't the requested JSON. Expect: treated as failure, silent fallback. Test in Task 1.
2. The rider picks another destination (or searches again) while advice or interpretation is still in flight. Expect: the late response is ignored. Tests in Tasks 4 and 5.
3. Two suggested places geocode to the same spot, or one place geocodes to nothing. Expect: duplicates within 100 m collapse; missing ones are skipped; if all fail, the raw query is tried. Tests in Task 4.
4. Gemini returns the line with different spacing or case (`" 5106 "`, `"sc01a"` vs `"SC01A"`). Expect: matched after `trim().toUpperCase()`. Test in Task 5.
5. Search without a known location. Expect: today's error message and no Gemini call. Test in Task 4.

---

### Task 1: Gemini client and config

**Files:**
- Create: `lib/core/config/ai_config.dart`
- Create: `lib/features/live_tracking/data/gemini_client.dart`
- Test: `test/gemini_client_test.dart`

**Interfaces:**
- Produces:
  - `abstract final class AiConfig { static const apiKey; static const model; static bool get isEnabled => apiKey.isNotEmpty; }`
  - `class GeminiClient { GeminiClient({required String apiKey, String model = AiConfig.model, http.Client? client, Duration timeout = const Duration(seconds: 8)}); Future<Map<String, dynamic>> generateJson({required String systemPrompt, required String userPrompt, required Map<String, dynamic> responseSchema}); void dispose(); }`
  - `class GeminiException implements Exception { const GeminiException(this.message); final String message; }`

- [ ] **Step 1: Write the failing tests** in `test/gemini_client_test.dart`, using `MockClient`:
  - `sends the prompt, schema and key header`: capture the request and assert:
    - `request.url.toString() == 'https://generativelanguage.googleapis.com/v1beta/models/test-model:generateContent'`
    - `request.headers['x-goog-api-key'] == 'k'`
    - the decoded body has `systemInstruction.parts[0].text == 'sys'`, `contents[0].parts[0].text == 'user'`, `generationConfig.responseMimeType == 'application/json'`, and `generationConfig.responseSchema == schema`.
  - `returns the decoded JSON from the first candidate`: the response is `{"candidates":[{"content":{"parts":[{"text":"{\"a\":1}"}]}}]}`, and the result is `{'a': 1}`.
  - `throws GeminiException on non-200`: status 429 → `throwsA(isA<GeminiException>())`.
  - `throws GeminiException when there are no candidates`: body `{"promptFeedback":{"blockReason":"SAFETY"}}`.
  - `throws GeminiException when the text is not JSON`: part text `"desculpe"`.
  - `throws GeminiException on timeout`: the mock awaits `Future.delayed(100ms)`, with `timeout: Duration(milliseconds: 10)`.
- [ ] **Step 2: Run** `flutter test test/gemini_client_test.dart`. Expected: FAIL (files don't exist).
- [ ] **Step 3: Implement `AiConfig` and `GeminiClient`** as specified in Interfaces. Catch `TimeoutException`, `FormatException` and type errors, and rethrow them as `GeminiException`. `dispose()` closes the client only if the client created it (same pattern as `NominatimDestinationSearchRepository`).
- [ ] **Step 4: Run** `flutter test test/gemini_client_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(ai): add Gemini client and config`.

### Task 2: Place interpreter

**Files:**
- Create: `lib/features/live_tracking/domain/place_suggestion.dart`
- Create: `lib/features/live_tracking/data/place_interpreter.dart`
- Test: `test/place_interpreter_test.dart`

**Interfaces:**
- Consumes: `GeminiClient.generateJson`, `GeminiException` (Task 1).
- Produces:
  - `class PlaceSuggestion { const PlaceSuggestion({required this.name, required this.address}); final String name; final String address; }`
  - `abstract interface class PlaceInterpreter { Future<List<PlaceSuggestion>> interpret(String query); }`
  - `class NoOpPlaceInterpreter implements PlaceInterpreter`: always returns `const []`.
  - `class GeminiPlaceInterpreter implements PlaceInterpreter { GeminiPlaceInterpreter(GeminiClient client); }`. Returns at most 3 suggestions, most likely first; throws `GeminiException` on failure.

- [ ] **Step 1: Write the failing tests** with a `MockClient`-backed `GeminiClient`:
  - `parses up to three places in order`: the model returns 4 places → 3 results, names in order.
  - `skips places with blank name or address`.
  - `prompt names Belo Horizonte and includes the query`: assert the captured `contents[0].parts[0].text` contains the query, and the `systemInstruction` text contains `'Belo Horizonte'`.
  - `NoOpPlaceInterpreter returns no places`.
- [ ] **Step 2: Run** `flutter test test/place_interpreter_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Response schema: `{type: OBJECT, properties: {places: {type: ARRAY, items: {type: OBJECT, properties: {name: {type: STRING}, address: {type: STRING}}, required: [name, address]}}}, required: [places]}`.
  - The system prompt (pt-BR) says:
    - the rider is in Belo Horizonte, MG, and is looking for a place to travel to by bus;
    - return up to 3 real places that match what they typed, most likely first;
    - `address` must be a street address or a well-known place name that a geocoder can find, ending with ", Belo Horizonte, MG";
    - never invent places.
- [ ] **Step 4: Run** `flutter test test/place_interpreter_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(ai): interpret vague destination searches`.

### Task 3: Trip advisor

**Files:**
- Create: `lib/features/live_tracking/domain/trip_advice.dart`
- Create: `lib/features/live_tracking/data/trip_advisor.dart`
- Test: `test/trip_advisor_test.dart`

**Interfaces:**
- Consumes: `GeminiClient` (Task 1); `TripRecommendation` (existing).
- Produces:
  - `class TripAdvice { const TripAdvice({required this.bestLine, required this.reason, this.alternatives = const []}); final String bestLine; final String reason; final List<LineNote> alternatives; }`
  - `class LineNote { const LineNote({required this.line, required this.note}); final String line; final String note; }`
  - `abstract interface class TripAdvisor { Future<TripAdvice?> advise({required String destinationName, required List<TripRecommendation> candidates, required Map<String, int> activeBuses}); }`
  - `class NoOpTripAdvisor implements TripAdvisor`: always returns `null`.
  - `class GeminiTripAdvisor implements TripAdvisor { GeminiTripAdvisor(GeminiClient client); }`. Sends at most the first 5 candidates and returns the parsed advice without validating lines (the controller validates). Throws `GeminiException` on failure.

- [ ] **Step 1: Write the failing tests:**
  - `sends each candidate's line, walks, ride and active buses`: for one candidate (line `'100'`, walks 220/150 m, ride 4300 m, activeBuses `{'100': 3}`), the user prompt contains `'100'`, `'220'`, `'150'`, `'4.3'` and `'3'`.
  - `sends at most five candidates`: with 7 candidates, the lines of candidates 6 and 7 are absent from the prompt.
  - `parses best line, reason and alternatives`.
  - `NoOpTripAdvisor returns null`.
- [ ] **Step 2: Run** `flutter test test/trip_advisor_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Schema: `{bestLine: STRING, reason: STRING, alternatives: ARRAY of {line: STRING, note: STRING}}`, with `bestLine` and `reason` required.
  - The user prompt lists one candidate per line: `linha X: caminhar Y m até o ponto, Z km de ônibus, caminhar W m até o destino, N ônibus rodando agora`.
  - The system prompt (pt-BR):
    - choose only among the listed lines;
    - weigh total walking, ride length, and whether buses are running;
    - `reason` is at most 2 short sentences for the rider;
    - one short `note` per other line.
- [ ] **Step 4: Run** `flutter test test/trip_advisor_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(ai): explain which line is best`.

### Task 4: Controller — interpretation and geocoding

**Files:**
- Modify: `lib/features/live_tracking/application/trip_planner_controller.dart` (constructor, `search`)
- Test: `test/trip_planner_ai_test.dart` (fakes declared in this file)

**Interfaces:**
- Consumes: `PlaceInterpreter`, `NoOpPlaceInterpreter`, `PlaceSuggestion` (Task 2).
- Produces: the constructor gains `PlaceInterpreter placeInterpreter = const NoOpPlaceInterpreter()` and `TripAdvisor tripAdvisor = const NoOpTripAdvisor()`. Give both no-op classes `const` constructors.

- [ ] **Step 1: Write the failing tests.** The fake interpreter records its calls and can throw. The fake destination repo maps query → results.
  - `geocodes each suggested place and lists them as matches`: 2 suggestions → `destinationMatches` has 2 entries whose `label`s start with the suggestion `name`s, and the first is selected.
  - `falls back to the raw query when the interpreter throws`: the repo is called with the raw query; behaves as today.
  - `tries the raw query when no suggestion geocodes`.
  - `collapses matches within 100 m of each other`.
  - `does not call the interpreter when the origin is unknown`: the interpreter's call count is 0 and the error is `'Use sua localização antes de buscar um destino.'`.
  - `ignores an older search that finishes after a newer one`: the first interpreter call is delayed; the second search's destination wins.
- [ ] **Step 2: Run** `flutter test test/trip_planner_ai_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement in `search`.**
  - Check the origin (unchanged), then increment a `_searchToken`.
  - `interpret` → for each suggestion, `search(address)` and take the first hit, relabelled `'${name}, ${hit.label}'`.
  - Skip empty results; drop any match within 100 m (`Distance`) of an earlier one.
  - If nothing was found, run the current raw-query path.
  - After each `await`, return early if the token has changed.
  - Existing error messages are unchanged.
- [ ] **Step 4: Run** `flutter test`. Expected: all tests pass, including the existing ones.
- [ ] **Step 5: Commit** `feat(trip-planner): resolve vague searches with Gemini`.

### Task 5: Controller — advice

**Files:**
- Modify: `lib/features/live_tracking/application/trip_planner_controller.dart`
- Test: `test/trip_planner_ai_test.dart`

**Interfaces:**
- Consumes: `TripAdvisor`, `TripAdvice` (Task 3).
- Produces, on `TripPlannerController`:
  - `TripAdvice? get advice`
  - `bool get isAdvising`
  - `void updateActiveBuses(Map<String, int> activeBuses)`: stores the counts; no re-advice and no notify.

- [ ] **Step 1: Write the failing tests:**
  - `asks for advice after a destination is planned`: `isAdvising` is true until the fake completes; then `advice` is set and the advisor received the candidates and the active-bus map.
  - `moves Gemini's pick to the front`: local order `[A, B]`, advice `bestLine: 'B'` → `bestRecommendation!.line == 'B'`.
  - `matches the line ignoring case and spacing`: advice `' b '` with a candidate `'B'` → accepted.
  - `discards advice naming a line that is not a candidate`: `advice` is null and the order is unchanged.
  - `keeps the local ranking when the advisor throws`.
  - `ignores advice for a destination the rider already left`: delay the first advice, call `selectDestination(other)`; the first advice never appears.
  - `does not ask for advice when there are no recommendations`.
- [ ] **Step 2: Run** `flutter test test/trip_planner_ai_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.**
  - After `_recalculate()` in `_selectDestination`, and in `search`'s success path, clear `advice` and call `unawaited(_requestAdvice())`. Don't do this from `updateOrigin`, so GPS updates don't trigger Gemini calls.
  - `_requestAdvice` uses an `_adviceToken`. On a valid result, reorder `_recommendations` and set `advice`. On a throw or an invalid line, set `advice = null`. Always clear `isAdvising` and notify.
  - Line comparison uses `trim().toUpperCase()`.
- [ ] **Step 4: Run** `flutter test`. Expected: all tests pass.
- [ ] **Step 5: Commit** `feat(trip-planner): rank lines with Gemini advice`.

### Task 6: Panel UI and wiring

**Files:**
- Modify: `lib/features/live_tracking/presentation/widgets/live_map_widgets.dart` (`TripPlannerPanel`, lines 363–545)
- Modify: `lib/features/live_tracking/presentation/live_map_page.dart` (`initState`, `_onTrackingChanged`, `_onTripPlanChanged`, `TripPlannerPanel(...)` at line 263)
- Modify: `test/trip_planner_panel_test.dart`
- Modify: `README.md` (run instructions), only if a README exists

**Interfaces:**
- Consumes: `TripAdvice`, `LineNote`, `AiConfig`, `GeminiClient`, `GeminiPlaceInterpreter`, `GeminiTripAdvisor`, and the controller's `advice`, `isAdvising`, `updateActiveBuses`.
- Produces: `TripPlannerPanel` gains `TripAdvice? advice` and `bool isAdvising`, both optional and defaulting to `null` and `false`.

- [ ] **Step 1: Write the failing widget tests:**
  - `shows Gemini's reason under the best option`: the `advice.reason` text is found.
  - `lists alternative lines when expanded`: tapping `'Outras linhas'` shows the line `'B'` and its note.
  - `shows the analysing message while advising`: `'Analisando as linhas…'` is found.
  - `looks like today without advice`: `'O ponto marcado está no sentido do destino.'` is still shown, and `'Outras linhas'` is absent.
- [ ] **Step 2: Run** `flutter test test/trip_planner_panel_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the panel.**
  - Under the "Melhor opção" row, show one of:
    - the reason (`fontSize: 11`, max 3 lines, ellipsis), when there is advice;
    - `'Analisando as linhas…'`, while advising;
    - today's static line, otherwise.
  - When there are alternatives, add an `ExpansionTile`-style toggle `'Outras linhas'` listing `linha X — note`.
- [ ] **Step 4: Wire the page.**
  - In `initState`, when `AiConfig.isEnabled`, create one `GeminiClient(apiKey: AiConfig.apiKey)` and pass `GeminiPlaceInterpreter` and `GeminiTripAdvisor` to `TripPlannerController`. Dispose the client in `dispose`.
  - In `_onTrackingChanged`, call `_tripPlanner.updateActiveBuses` with the counts per line from `widget.tracking.vehicles`.
  - In `_onTripPlanChanged`, when `bestRecommendation`'s line differs from the last focused one, call `_focusTripRecommendation`.
  - Pass `advice` and `isAdvising` to the panel.
- [ ] **Step 5: Run** `flutter test` and `flutter analyze`. Expected: all tests pass, and no new analyzer issues.
- [ ] **Step 6: Manual check.** Run `flutter run --dart-define-from-file=.env`, search `shopping perto da savassi`, and confirm:
  - the picker lists the suggested places;
  - an explanation appears;
  - "Outras linhas" expands.

  Then run without the define and confirm the app behaves as before.
- [ ] **Step 7: Commit** `feat(trip-planner): show Gemini explanation in the panel`.
