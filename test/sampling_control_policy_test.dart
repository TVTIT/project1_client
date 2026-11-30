import 'package:flutter_test/flutter_test.dart';
import 'package:kite/features/digital_twin/data/sampling_control_policy.dart';
import 'package:kite/features/gateways/data/gateway_dto.dart';

void main() {
  test('only current owner or operator may initiate an idle command', () {
    for (final role in GatewayRole.values) {
      expect(
        canEditSampling(
          role: role,
          enabled: true,
          hasFreshState: true,
          commandsKnown: true,
          hasActiveCommand: false,
          hasUncertainIntent: false,
        ),
        role != GatewayRole.viewer,
      );
    }
  });
  test('fails closed if authority, state, or command safety is unknown', () {
    expect(
      canEditSampling(
        role: null,
        enabled: true,
        hasFreshState: true,
        commandsKnown: true,
        hasActiveCommand: false,
        hasUncertainIntent: false,
      ),
      isFalse,
    );
    expect(
      canEditSampling(
        role: GatewayRole.owner,
        enabled: true,
        hasFreshState: false,
        commandsKnown: true,
        hasActiveCommand: false,
        hasUncertainIntent: false,
      ),
      isFalse,
    );
    expect(
      canEditSampling(
        role: GatewayRole.owner,
        enabled: true,
        hasFreshState: true,
        commandsKnown: false,
        hasActiveCommand: false,
        hasUncertainIntent: false,
      ),
      isFalse,
    );
    expect(
      canEditSampling(
        role: GatewayRole.operator,
        enabled: true,
        hasFreshState: true,
        commandsKnown: true,
        hasActiveCommand: true,
        hasUncertainIntent: false,
      ),
      isFalse,
    );
    expect(
      canEditSampling(
        role: GatewayRole.owner,
        enabled: true,
        hasFreshState: true,
        commandsKnown: true,
        hasActiveCommand: false,
        hasUncertainIntent: true,
      ),
      isFalse,
    );
  });
}
