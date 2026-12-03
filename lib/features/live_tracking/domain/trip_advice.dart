/// Which candidate line is best for the rider, and why.
class TripAdvice {
  const TripAdvice({
    required this.bestLine,
    required this.reason,
    this.alternatives = const [],
  });

  final String bestLine;
  final String reason;
  final List<LineNote> alternatives;
}

/// A short note on why a line other than the best one is worse or different.
class LineNote {
  const LineNote({required this.line, required this.note});

  final String line;
  final String note;
}
