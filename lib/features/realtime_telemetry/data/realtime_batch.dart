import '../../digital_twin/data/digital_twin_dto.dart';

/// A single committed batch. The original timestamp and sequence are retained
/// because JavaScript numbers and DateTime cannot preserve all wire precision.
class RealtimeBatch {
  const RealtimeBatch({
    required this.entityId,
    required this.messageId,
    required this.bootId,
    required this.firstSequence,
    required this.measuredAt,
    required this.sampleIntervalMicros,
    required this.samples,
  });

  final String entityId;
  final String messageId;
  final String bootId;
  final BigInt firstSequence;
  final String measuredAt;
  final BigInt sampleIntervalMicros;
  final List<double> samples;

  /// Exact UTC microseconds since Unix epoch for [measuredAt], preserving
  /// sub-millisecond precision on JavaScript/Web.
  BigInt get measuredAtEpochMicros => parseRfc3339EpochMicros(measuredAt);

  /// Exact UTC microseconds since Unix epoch for sample [index].
  BigInt sampleEpochMicros(int index) =>
      measuredAtEpochMicros + BigInt.from(index) * sampleIntervalMicros;

  static BigInt parseRfc3339EpochMicros(String timestamp) {
    final dt = DateTime.parse(timestamp).toUtc();
    // Extract exact sub-second digits (up to 6) because DateTime.parse on JS
    // can truncate or round sub-millisecond digits in some runtimes.
    final dotMatch = RegExp(r'\.([0-9]+)(?:Z|[+-][0-9]{2}:[0-9]{2})$')
        .firstMatch(timestamp);
    final secOnly = DateTime.utc(
      dt.year,
      dt.month,
      dt.day,
      dt.hour,
      dt.minute,
      dt.second,
    );
    final secMicros =
        BigInt.from(secOnly.millisecondsSinceEpoch) * BigInt.from(1000);
    if (dotMatch == null) return secMicros;
    final frac = dotMatch.group(1)!;
    final padded = frac.length >= 6
        ? frac.substring(0, 6)
        : frac.padRight(6, '0');
    return secMicros + BigInt.from(int.parse(padded));
  }

  factory RealtimeBatch.parse(
    Map<String, dynamic> json,
    String expectedEntity,
  ) {
    final entity = EntityUrn.parse(expectedEntity);
    final sequence = json['first_sequence'];
    final count = json['sample_count'];
    final interval = json['sample_interval_us'];
    final samples = json['samples'];
    final timestamp = json['measured_at'];
    final uuidPattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    );
    bool validUuid(Object? value) =>
        value is String &&
        uuidPattern.hasMatch(value) &&
        value != '00000000-0000-0000-0000-000000000000';
    final micros = switch (interval) {
      int n => BigInt.from(n),
      BigInt n => n,
      _ => null,
    };
    if (entity.type != EntityType.sensor ||
        json['protocol_version'] != 1 ||
        json['message_type'] != 'telemetry' ||
        json['entity_id'] != expectedEntity ||
        json['gateway_id'] != entity.gatewayId ||
        json['sensor_id'] != entity.sensorId ||
        !validUuid(json['message_id']) ||
        !validUuid(json['boot_id']) ||
        sequence is! String ||
        !RegExp(r'^[0-9]{1,19}$').hasMatch(sequence) ||
        count is! int ||
        count < 1 ||
        samples is! List ||
        samples.length != count ||
        count > 66560 ||
        micros == null ||
        micros <= BigInt.zero ||
        micros > (BigInt.one << 53) ||
        timestamp is! String ||
        DateTime.tryParse(timestamp) == null) {
      throw const FormatException('Invalid telemetry batch');
    }
    final firstSequence = BigInt.parse(sequence);
    if (firstSequence + BigInt.from(count - 1) >
        BigInt.parse('9223372036854775807')) {
      throw const FormatException('Sequence out of range');
    }
    final values = <double>[];
    for (final value in samples) {
      if (value is! num || !value.isFinite) {
        throw const FormatException('Invalid telemetry sample');
      }
      values.add(value.toDouble());
    }
    return RealtimeBatch(
      entityId: expectedEntity,
      messageId: json['message_id'] as String,
      bootId: json['boot_id'] as String,
      firstSequence: firstSequence,
      measuredAt: timestamp,
      sampleIntervalMicros: micros,
      samples: List.unmodifiable(values),
    );
  }
}
