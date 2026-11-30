/// Read-only projection of the backend's desired and confirmed configuration.
class SamplingSnapshot {
  const SamplingSnapshot({
    this.desiredVersion,
    this.desiredIntervalMicros,
    this.desiredAt,
    this.confirmedVersion,
    this.confirmedIntervalMicros,
    this.confirmedAt,
  });

  final String? desiredVersion;
  final BigInt? desiredIntervalMicros;
  final DateTime? desiredAt;
  final String? confirmedVersion;
  final BigInt? confirmedIntervalMicros;
  final DateTime? confirmedAt;

  static String? _version(Object? raw) {
    if (raw is! String || !RegExp(r'^[0-9]{1,19}$').hasMatch(raw)) {
      return null;
    }
    final value = BigInt.tryParse(raw);
    if (value == null || value > BigInt.parse('9223372036854775807')) {
      return null;
    }
    return raw;
  }

  static BigInt? _interval(Object? raw) {
    final value = switch (raw) {
      int n => BigInt.from(n),
      BigInt n => n,
      _ => null,
    };
    if (value == null ||
        value < BigInt.from(10000) ||
        value > (BigInt.one << 53)) {
      return null;
    }
    return value;
  }

  factory SamplingSnapshot.fromJson(Map<String, dynamic> json) {
    final desired = json['desired_state'];
    final reported = json['reported_state'];
    final configuration = reported is Map ? reported['configuration'] : null;
    final applied = configuration is Map ? configuration['applied_at'] : null;
    final desiredAt = json['last_desired_at'];
    return SamplingSnapshot(
      desiredVersion: _version(json['desired_version']),
      desiredAt: desiredAt is String
          ? DateTime.tryParse(desiredAt)?.toUtc()
          : null,
      desiredIntervalMicros: _interval(
        desired is Map ? desired['sample_interval_us'] : null,
      ),
      confirmedVersion: _version(
        configuration is Map ? configuration['desired_version'] : null,
      ),
      confirmedIntervalMicros: _interval(
        configuration is Map ? configuration['sample_interval_us'] : null,
      ),
      confirmedAt: applied is String
          ? DateTime.tryParse(applied)?.toUtc()
          : null,
    );
  }
}
