import '../../gateways/data/gateway_dto.dart';

/// UI eligibility only. The backend remains authoritative for every request.
bool canEditSampling({
  required GatewayRole? role,
  required bool enabled,
  required bool hasFreshState,
  required bool commandsKnown,
  required bool hasActiveCommand,
  required bool hasUncertainIntent,
}) =>
    enabled &&
    (role == GatewayRole.owner || role == GatewayRole.operator) &&
    hasFreshState &&
    commandsKnown &&
    !hasActiveCommand &&
    !hasUncertainIntent;
