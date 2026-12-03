/// Gemini settings, passed at build time with
/// `flutter run --dart-define-from-file=.env`.
///
/// The key ends up inside the built app, so this is only suitable for
/// development and testing. A public release should call Gemini through a
/// server that keeps the key.
abstract final class AiConfig {
  static const apiKey = String.fromEnvironment('AI_API_KEY');
  static const model = String.fromEnvironment(
    'AI_MODEL',
    defaultValue: 'gemini-3.5-flash-lite',
  );

  static bool get isEnabled => apiKey.isNotEmpty;
}
