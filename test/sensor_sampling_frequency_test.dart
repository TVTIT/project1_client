import 'package:flutter_test/flutter_test.dart';
import 'package:kite/features/digital_twin/data/sampling_frequency.dart';

void main() {
  test('calculates interval using exact half-up arithmetic', () {
    expect(SamplingFrequency.parse('1.5').intervalMicros, BigInt.from(666667));
    expect(
      SamplingFrequency.parse('0.1').intervalMicros,
      BigInt.from(10000000),
    );
    expect(SamplingFrequency.parse('100').intervalMicros, BigInt.from(10000));
    expect(
      SamplingFrequency.parse('0.000000000111022302462515654').intervalMicros,
      BigInt.one << 53,
    );
  });

  test('preserves the decimal token for a JSON number', () {
    expect(
      SamplingFrequency.parse('0.10000000001').jsonNumber,
      '0.10000000001',
    );
    expect(SamplingFrequency.parse('1e-1').jsonNumber, '1e-1');
  });

  test('rejects invalid, out of range and unrepresentable numbers', () {
    for (final input in [
      '0',
      '-1',
      '101',
      'NaN',
      '1,5',
      '01',
      '1e129',
      '0.00000000011102230246251564',
      '1' * 129,
    ]) {
      expect(() => SamplingFrequency.parse(input), throwsFormatException);
    }
  });
}
