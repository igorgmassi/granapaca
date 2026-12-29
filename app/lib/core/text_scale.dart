const List<double> supportedTextScaleFactors = [1.0, 1.25, 1.5, 2.0];

double normalizeTextScaleFactor(double? value) {
  if (value == null || !value.isFinite) return 1.0;
  var best = 1.0;
  var bestDiff = double.infinity;
  for (final candidate in supportedTextScaleFactors) {
    final diff = (value - candidate).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = candidate;
    }
  }
  return best;
}
