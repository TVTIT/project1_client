/// An exact JSON decimal token and its backend-compatible sampling interval.
///
/// Do not convert the token to a double before sending it: different decimal
/// values may round to the same JavaScript number.
final class SamplingFrequency {
  const SamplingFrequency._(this.jsonNumber, this.intervalMicros);

  final String jsonNumber;
  final BigInt intervalMicros;

  static SamplingFrequency parse(String input) {
    final match = RegExp(
      r'^(0|[1-9][0-9]*)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$',
    ).firstMatch(input);
    if (input.length > 128 || match == null) {
      throw const FormatException('Invalid sampling frequency');
    }
    final exponent = int.tryParse(match.group(3) ?? '0');
    if (exponent == null || exponent.abs() > 128) {
      throw const FormatException('Invalid sampling frequency');
    }
    final fraction = match.group(2) ?? '';
    var numerator = BigInt.parse('${match.group(1)}$fraction');
    var denominator = BigInt.from(10).pow(fraction.length);
    if (exponent >= 0) {
      numerator *= BigInt.from(10).pow(exponent);
    } else {
      denominator *= BigInt.from(10).pow(-exponent);
    }
    if (numerator <= BigInt.zero ||
        numerator > denominator * BigInt.from(100)) {
      throw const FormatException('Sampling frequency out of range');
    }
    final periodNumerator = denominator * BigInt.from(1000000);
    var interval = periodNumerator ~/ numerator;
    if ((periodNumerator % numerator) * BigInt.two >= numerator) {
      interval += BigInt.one;
    }
    if (interval < BigInt.from(10000) || interval > (BigInt.one << 53)) {
      throw const FormatException('Sampling frequency not representable');
    }
    return SamplingFrequency._(input, interval);
  }

  /// Normalizes user-entered decimal text (allowing a single comma in `vi`
  /// locale) and validates it using [parse]. Rejects grouping separators.
  static SamplingFrequency parseUserInput(
    String raw, {
    bool allowCommaDecimal = false,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.contains(' ') || trimmed.contains('_')) {
      throw const FormatException('Invalid sampling frequency');
    }
    var normalized = trimmed;
    if (trimmed.contains(',')) {
      if (!allowCommaDecimal ||
          trimmed.contains('.') ||
          ','.allMatches(trimmed).length > 1) {
        throw const FormatException('Invalid sampling frequency');
      }
      normalized = trimmed.replaceFirst(',', '.');
    }
    return parse(normalized);
  }
}
