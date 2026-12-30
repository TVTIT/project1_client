import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/routes.dart';
import '../../../core/utils/date_time_format.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/metadata_edit_launcher.dart';
import '../../../shared/widgets/states.dart';
import '../../../shared/widgets/temporal_history_panel.dart';
import '../data/gateway_dto.dart';
import '../providers/gateway_detail_provider.dart';
import 'assign_gateway_user_dialog.dart';
import 'create_sensor_dialog.dart';
import 'mqtt_credential_dialog.dart';
import 'transfer_gateway_owner_dialog.dart';

/// Screen presenting Gateway Details and associated Sensor Catalog.
///
/// Features:
/// - Composed via `GET /v1/gateways` (metadata & role) and `GET /v1/gateways/{id}/sensors`.
/// - Strict ASCII 1-64 validation and reserved `backend_service` check.
/// - Anti-enumeration defense: returns 404 on missing/foreign gateways while preserving URL.
/// - Distinct failure handling: displays gateway metadata even when sensors fail.
/// - Read-only policy: displays gateway role without fake stats or downlink controls.
/// - Responsive card view for mobile (<640px) and data table for desktop/tablet (>=640px).
/// - Client-side sensor search filtering by ID, name, or unit.
class GatewayDetailScreen extends ConsumerStatefulWidget {
  const GatewayDetailScreen({super.key, required this.gatewayId});

  final String gatewayId;

  @override
  ConsumerState<GatewayDetailScreen> createState() =>
      _GatewayDetailScreenState();
}

class _GatewayDetailScreenState extends ConsumerState<GatewayDetailScreen> {
  late final TextEditingController _sensorSearchController;
  int _selectedTab = 0;
  String? _selectedSensorId;

  @override
  void initState() {
    super.initState();
    _sensorSearchController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(gatewayDetailProvider(widget.gatewayId).notifier).load();
      }
    });
  }

  @override
  void didUpdateWidget(covariant GatewayDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gatewayId != widget.gatewayId) {
      _sensorSearchController.clear();
      _selectedTab = 0;
      _selectedSensorId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(gatewayDetailProvider(widget.gatewayId).notifier).load();
        }
      });
    }
  }

  @override
  void dispose() {
    _sensorSearchController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime? dt) => formatLocalDateTimeOrDash(dt);

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => (s.status, s.user?.userId)), (
      _,
      _,
    ) {
      _selectedSensorId = null;
      _selectedTab = 0;
      _sensorSearchController.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(sessionProvider).isAuthenticated) {
          ref.read(gatewayDetailProvider(widget.gatewayId).notifier).load();
        }
      });
    });
    final state = ref.watch(gatewayDetailProvider(widget.gatewayId));
    final isPlatformAdmin = ref.watch(isPlatformAdminProvider);
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    final l = L.of(context);
    final isMobile = KiteBreak.isMobile(context);

    return SelectionArea(
      child: RefreshIndicator(
        onRefresh: () =>
            ref.read(gatewayDetailProvider(widget.gatewayId).notifier).load(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(KiteSpace.xl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Back button and header
                  _buildHeader(
                    context,
                    ref,
                    state,
                    isPlatformAdmin,
                    isMobile,
                    c,
                    t,
                    l,
                  ),
                  const SizedBox(height: KiteSpace.lg),

                  // Stage 2 read-only banner
                  _buildReadOnlyNotice(c, t, l),
                  const SizedBox(height: KiteSpace.xl),

                  // Body content
                  _buildBody(context, ref, state, isMobile, c, t, l),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    WidgetRef ref,
    GatewayDetailState state,
    bool isPlatformAdmin,
    bool isMobile,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: KiteButton.outline(
            onPressed: () => context.go(R.gateways),
            leading: const Icon(Icons.arrow_back, size: 16),
            child: Text(isMobile ? 'Quay lại' : l.gatewayBackToList),
          ),
        ),
        const SizedBox(height: KiteSpace.lg),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: KiteSpace.md,
          runSpacing: KiteSpace.sm,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${l.gatewayDetailTitle}: ${widget.gatewayId}',
                  style: t.h3,
                ),
                const SizedBox(height: KiteSpace.xs),
                Text(l.gatewayDetailSubtitle, style: t.muted),
              ],
            ),
            Wrap(
              spacing: KiteSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (state.gateway != null)
                  KiteButton.outline(
                    onPressed: () =>
                        context.go(R.gatewayTwin(widget.gatewayId)),
                    child: Text(l.twinOpen),
                  ),
                if (state.membershipRole != null &&
                    AppConfig.currentOrNull?.videoPlaybackOrigin != null)
                  KiteButton.outline(
                    key: const ValueKey('gateway-videos-btn'),
                    onPressed: () =>
                        context.go(R.gatewayVideos(widget.gatewayId)),
                    leading: const Icon(Icons.video_library_outlined, size: 16),
                    child: Text(l.videoLibraryTitle),
                  ),
                if (isPlatformAdmin) ...[
                  KiteButton.outline(
                    key: const ValueKey('gateway-edit-metadata-btn'),
                    onPressed: () {
                      ref.read(metadataEditLauncherProvider)(
                        context,
                        entityUrn: 'urn:ngsi-ld:Gateway:${widget.gatewayId}',
                        initialName: state.gateway?.name,
                        initialDescription: state.gateway?.description,
                      );
                    },
                    leading: const Icon(Icons.edit_note_outlined, size: 16),
                    child: Text(l.actionEditMetadata),
                  ),
                  KiteButton.outline(
                    onPressed: () => showAssignGatewayUserDialog(
                      context,
                      gatewayId: widget.gatewayId,
                    ),
                    leading: const Icon(Icons.person_add_outlined, size: 16),
                    child: Text(
                      isMobile ? l.adminAssignRoleButton : 'Phân quyền',
                    ),
                  ),
                  KiteButton.outline(
                    onPressed: () => showTransferGatewayOwnerDialog(
                      context,
                      gatewayId: widget.gatewayId,
                    ),
                    leading: const Icon(Icons.swap_horiz_outlined, size: 16),
                    child: Text(
                      isMobile ? 'Chuyển Owner' : l.adminTransferOwnerButton,
                    ),
                  ),
                  KiteButton.outline(
                    onPressed: () => showMqttCredentialDialog(
                      context,
                      initialGatewayId: widget.gatewayId,
                    ),
                    leading: const Icon(Icons.vpn_key_outlined, size: 16),
                    child: Text(isMobile ? 'MQTT' : 'Thông tin xác thực MQTT'),
                  ),
                ],
                KiteButton.outline(
                  onPressed: state.isLoading
                      ? null
                      : () => ref
                            .read(
                              gatewayDetailProvider(widget.gatewayId).notifier,
                            )
                            .load(),
                  leading: const Icon(Icons.refresh, size: 16),
                  child: Text(l.actionRefresh),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReadOnlyNotice(KiteColors c, KiteText t, L l) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: KiteSpace.lg,
        vertical: KiteSpace.md,
      ),
      decoration: BoxDecoration(
        color: c.muted.withValues(alpha: 0.3),
        borderRadius: KiteRadius.allMd,
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, size: 18, color: c.mutedForeground),
          const SizedBox(width: KiteSpace.md),
          Expanded(
            child: Text(
              l.gatewayReadOnlyNotice,
              style: t.small.copyWith(color: c.mutedForeground),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    GatewayDetailState state,
    bool isMobile,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    // 1. Initial or Loading
    if ((state.status == GatewayDetailStatus.initial || state.isLoading) &&
        state.gateway == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: KiteSpace.xxl * 2),
        child: LoadingState(),
      );
    }

    // 2. Anti-enumeration 404 or Invalid Gateway ID
    if (state.isNotFound) {
      final msg = state.invalidId
          ? l.gatewayInvalidIdMessage
          : l.gatewayNotFoundMessage;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: KiteSpace.xxl),
        child: EmptyState(
          title: l.gatewayNotFoundTitle,
          message: msg,
          actionLabel: isMobile ? 'Quay lại' : 'Quay lại danh sách',
          onAction: () => context.go(R.gateways),
        ),
      );
    }

    // 3. Metadata Failure
    if (state.hasGeneralError) {
      String errorMsg = 'Không thể tải thông tin Gateway.';
      if (state.metadataError is ApiException) {
        final apiErr = state.metadataError as ApiException;
        errorMsg = apiErr.message;
        if (apiErr.requestId != null) {
          errorMsg = '$errorMsg (Mã tra cứu: ${apiErr.requestId})';
        }
      } else if (state.metadataError is NetworkException) {
        errorMsg = (state.metadataError as NetworkException).message;
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: KiteSpace.xxl),
        child: ErrorState(
          message: errorMsg,
          onRetry: () =>
              ref.read(gatewayDetailProvider(widget.gatewayId).notifier).load(),
        ),
      );
    }

    // 4. Gateway Metadata Loaded
    if (state.gateway == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: KiteSpace.xxl * 2),
        child: LoadingState(),
      );
    }
    final gateway = state.gateway!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section A: Gateway Metadata Card (completely unchanged)
        _buildGatewayMetadataCard(gateway, isMobile, c, t, l),
        const SizedBox(height: KiteSpace.xl),

        // Section B: Two Tabs (Telemetry History / Sensor Catalog)
        _buildTabsHeader(c, t, l),
        const SizedBox(height: KiteSpace.lg),

        // Section C: Selected Tab Content
        if (_selectedTab == 0)
          _buildTelemetryHistoryTab(context, ref, state, isMobile, c, t, l)
        else
          _buildSensorsSection(context, ref, state, isMobile, c, t, l),
      ],
    );
  }

  Widget _buildTabsHeader(KiteColors c, KiteText t, L l) {
    return Container(
      decoration: BoxDecoration(
        color: c.muted.withValues(alpha: 0.3),
        borderRadius: KiteRadius.allMd,
        border: Border.all(color: c.border),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const Key('tab-telemetry-history'),
              onTap: () => setState(() => _selectedTab = 0),
              borderRadius: KiteRadius.allSm,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedTab == 0 ? c.card : null,
                  borderRadius: KiteRadius.allSm,
                  boxShadow: _selectedTab == 0
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 2,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  l.gatewayTabTelemetryHistory,
                  style: t.p.copyWith(
                    fontWeight: _selectedTab == 0
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: _selectedTab == 0 ? c.foreground : c.mutedForeground,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              key: const Key('tab-sensor-catalog'),
              onTap: () => setState(() => _selectedTab = 1),
              borderRadius: KiteRadius.allSm,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedTab == 1 ? c.card : null,
                  borderRadius: KiteRadius.allSm,
                  boxShadow: _selectedTab == 1
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 2,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  l.gatewayTabSensors,
                  style: t.p.copyWith(
                    fontWeight: _selectedTab == 1
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: _selectedTab == 1 ? c.foreground : c.mutedForeground,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryHistoryTab(
    BuildContext context,
    WidgetRef ref,
    GatewayDetailState state,
    bool isMobile,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    // 1. Admin without gateway membership: exact sensor-read denial, no temporal call
    if (state.isSensorReadDenied) {
      return Container(
        padding: const EdgeInsets.all(KiteSpace.xl),
        decoration: BoxDecoration(
          color: c.muted.withValues(alpha: 0.2),
          borderRadius: KiteRadius.allMd,
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: [
            Icon(Icons.lock_outline, size: 20, color: c.mutedForeground),
            const SizedBox(width: KiteSpace.md),
            Expanded(
              child: Text(
                l.gatewaySensorReadDeniedMessage,
                style: t.p.copyWith(color: c.mutedForeground),
              ),
            ),
          ],
        ),
      );
    }

    // 2. Sensor loading or error
    if (state.hasSensorsError) {
      return Container(
        padding: const EdgeInsets.all(KiteSpace.lg),
        decoration: BoxDecoration(
          color: c.destructive.withValues(alpha: 0.08),
          borderRadius: KiteRadius.allMd,
          border: Border.all(color: c.destructive.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 20, color: c.destructive),
            const SizedBox(width: KiteSpace.md),
            Expanded(
              child: Text(
                l.sensorErrorTitle,
                style: t.p.copyWith(color: c.destructive),
              ),
            ),
            KiteButton.outline(
              onPressed: () => ref
                  .read(gatewayDetailProvider(widget.gatewayId).notifier)
                  .load(reloadSensorsOnly: true),
              child: Text(l.sensorErrorRetry),
            ),
          ],
        ),
      );
    }

    if (state.isLoading && state.sensors.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: KiteSpace.xxl),
        child: LoadingState(),
      );
    }

    // 3. No sensors available
    if (state.sensors.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(KiteSpace.xl),
        decoration: BoxDecoration(
          color: c.card,
          border: Border.all(color: c.border),
          borderRadius: KiteRadius.allMd,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.sensors_off_outlined,
                size: 36,
                color: c.mutedForeground,
              ),
              const SizedBox(height: KiteSpace.md),
              Text(
                l.gatewayNoSensorsForHistory,
                style: t.muted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    // 4. Sensors available: select sensor and display history
    final validSensorIds = state.sensors.map((s) => s.sensorId).toSet();
    if (_selectedSensorId == null ||
        !validSensorIds.contains(_selectedSensorId)) {
      _selectedSensorId = state.sensors.first.sensorId;
    }

    final selectedSensor = state.sensors.firstWhere(
      (s) => s.sensorId == _selectedSensorId,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sensor Selection Row with actual Flutter DropdownMenu
        Container(
          padding: const EdgeInsets.all(KiteSpace.md),
          decoration: BoxDecoration(
            color: c.card,
            border: Border.all(color: c.border),
            borderRadius: KiteRadius.allMd,
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: KiteSpace.md,
            runSpacing: KiteSpace.sm,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sensors, size: 20, color: c.primary),
                  const SizedBox(width: KiteSpace.sm),
                  Text(
                    l.gatewaySelectSensor,
                    style: t.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              DropdownMenu<String>(
                key: ValueKey(
                  'sensor-dropdown-${widget.gatewayId}-$_selectedSensorId',
                ),
                initialSelection: _selectedSensorId,
                label: Text(l.gatewaySelectSensor),
                dropdownMenuEntries: [
                  for (final s in state.sensors)
                    DropdownMenuEntry<String>(
                      value: s.sensorId,
                      label: s.unit != null && s.unit!.isNotEmpty
                          ? '${s.name} (${s.sensorId}) [${s.unit}]'
                          : '${s.name} (${s.sensorId})',
                    ),
                ],
                onSelected: (val) {
                  if (val != null && val != _selectedSensorId) {
                    setState(() => _selectedSensorId = val);
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: KiteSpace.lg),

        // Temporal History Panel for selected sensor
        TemporalHistoryPanel(
          key: ValueKey('gw-history-${widget.gatewayId}-$_selectedSensorId'),
          sensorUrn:
              'urn:ngsi-ld:Sensor:${widget.gatewayId}:$_selectedSensorId',
          unit: selectedSensor.unit,
          sensorName: selectedSensor.name,
        ),
      ],
    );
  }

  Widget _buildGatewayMetadataCard(
    GatewayCatalogItem item,
    bool isMobile,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    return Container(
      padding: const EdgeInsets.all(KiteSpace.xl),
      decoration: BoxDecoration(
        color: c.card,
        border: Border.all(color: c.border),
        borderRadius: KiteRadius.allLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(Icons.router_outlined, size: 28, color: c.primary),
              const SizedBox(width: KiteSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: t.large.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.gatewayId,
                      style: t.muted.copyWith(
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              if (item.role != null)
                KiteBadge(item.role!.label, tone: item.role!.tone)
              else
                const Text('—'),
            ],
          ),
          const SizedBox(height: KiteSpace.xl),
          const Divider(height: 1),
          const SizedBox(height: KiteSpace.xl),

          // Metadata Grid
          Wrap(
            spacing: KiteSpace.xxl,
            runSpacing: KiteSpace.lg,
            children: [
              _buildMetadataField(
                label: l.gatewayId,
                value: item.gatewayId,
                isMonospace: true,
                c: c,
                t: t,
              ),
              _buildMetadataField(
                label: l.gatewayRole,
                value: item.role != null ? item.role!.label : '—',
                c: c,
                t: t,
              ),
              _buildMetadataField(
                label: l.gatewayCreatedAt,
                value: _formatDate(item.createdAt),
                c: c,
                t: t,
              ),
            ],
          ),
          if (item.description != null && item.description!.isNotEmpty) ...[
            const SizedBox(height: KiteSpace.lg),
            _buildMetadataField(
              label: l.gatewayDescription,
              value: item.description!,
              c: c,
              t: t,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetadataField({
    required String label,
    required String value,
    bool isMonospace = false,
    required KiteColors c,
    required KiteText t,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.muted.copyWith(fontSize: 12)),
        const SizedBox(height: KiteSpace.xs),
        SelectableText(
          value,
          style: isMonospace
              ? t.p.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w500,
                )
              : t.p.copyWith(fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _buildSensorsSection(
    BuildContext context,
    WidgetRef ref,
    GatewayDetailState state,
    bool isMobile,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    final filtered = state.filteredSensors;
    final permissionsState = ref.watch(userPermissionsProvider);
    final canAddSensor =
        resolveSensorProvisionAuthority(
          permissionsState: permissionsState,
          detailState: state,
          gatewayId: widget.gatewayId,
        ) !=
        null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section Header
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: KiteSpace.md,
          runSpacing: KiteSpace.sm,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: KiteSpace.sm,
              children: [
                Text(l.gatewaySectionSensors, style: t.h4),
                if (!state.isSensorReadDenied)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KiteSpace.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.muted.withValues(alpha: 0.3),
                      borderRadius: KiteRadius.allSm,
                    ),
                    child: Text(
                      '${state.sensors.length}',
                      style: t.small.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
            if (canAddSensor)
              KiteButton(
                onPressed: () => showCreateSensorDialog(
                  context,
                  gatewayId: widget.gatewayId,
                ),
                leading: const Icon(Icons.add, size: 16),
                child: Text(l.sensorAddButton),
              ),
          ],
        ),
        const SizedBox(height: KiteSpace.lg),

        if (state.isSensorReadDenied) ...[
          Container(
            padding: const EdgeInsets.all(KiteSpace.xl),
            decoration: BoxDecoration(
              color: c.muted.withValues(alpha: 0.2),
              borderRadius: KiteRadius.allMd,
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 20, color: c.mutedForeground),
                const SizedBox(width: KiteSpace.md),
                Expanded(
                  child: Text(
                    l.gatewaySensorReadDeniedMessage,
                    style: t.p.copyWith(color: c.mutedForeground),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // Sensor Failure Banner (when metadata succeeded but sensors failed)
          if (state.hasSensorsError) ...[
            Container(
              padding: const EdgeInsets.all(KiteSpace.lg),
              decoration: BoxDecoration(
                color: c.destructive.withValues(alpha: 0.08),
                borderRadius: KiteRadius.allMd,
                border: Border.all(color: c.destructive.withValues(alpha: 0.3)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: KiteSpace.md,
                runSpacing: KiteSpace.sm,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.error_outline, size: 20, color: c.destructive),
                      const SizedBox(width: KiteSpace.md),
                      Text(
                        l.sensorErrorTitle,
                        style: t.p.copyWith(
                          color: c.destructive,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  KiteButton.outline(
                    onPressed: () => ref
                        .read(gatewayDetailProvider(widget.gatewayId).notifier)
                        .load(reloadSensorsOnly: true),
                    leading: const Icon(Icons.refresh, size: 14),
                    child: Text(l.sensorErrorRetry),
                  ),
                ],
              ),
            ),
            const SizedBox(height: KiteSpace.lg),
          ],

          // Search Bar (shown when sensor list has items)
          if (state.sensors.isNotEmpty) ...[
            KiteInput(
              controller: _sensorSearchController,
              placeholder: l.sensorSearchPlaceholder,
              leading: Icon(Icons.search, size: 18, color: c.mutedForeground),
              trailing: _sensorSearchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      splashRadius: 16,
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _sensorSearchController.clear();
                        ref
                            .read(
                              gatewayDetailProvider(widget.gatewayId).notifier,
                            )
                            .setSearchQuery('');
                      },
                    )
                  : null,
              onChanged: (val) {
                ref
                    .read(gatewayDetailProvider(widget.gatewayId).notifier)
                    .setSearchQuery(val);
              },
            ),
            const SizedBox(height: KiteSpace.lg),
          ],

          // Empty sensors state
          if (state.isSensorsEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KiteSpace.xl),
              child: EmptyState(
                title: l.sensorEmptyTitle,
                message: l.sensorEmptyMessage,
              ),
            ),
          ] else if (state.sensors.isNotEmpty && filtered.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KiteSpace.xl),
              child: EmptyState(
                title: l.sensorSearchEmptyTitle,
                message: l.sensorSearchEmptyMessage,
                actionLabel: l.actionClear,
                onAction: () {
                  _sensorSearchController.clear();
                  ref
                      .read(gatewayDetailProvider(widget.gatewayId).notifier)
                      .setSearchQuery('');
                },
              ),
            ),
          ] else if (filtered.isNotEmpty) ...[
            if (isMobile)
              _buildMobileSensorCards(filtered, c, t, l)
            else
              _buildDesktopSensorTable(filtered, c, t, l),
          ],
        ],
      ],
    );
  }

  Widget _buildMobileSensorCards(
    List<SensorItem> items,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: KiteSpace.md),
      itemBuilder: (context, index) {
        final item = items[index];
        final unitDisplay = (item.unit != null && item.unit!.isNotEmpty)
            ? item.unit!
            : '—';

        return Material(
          color: c.card,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: c.border),
            borderRadius: KiteRadius.allMd,
          ),
          child: Padding(
            padding: const EdgeInsets.all(KiteSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.sensors, size: 20, color: c.primary),
                    const SizedBox(width: KiteSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: t.p.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.sensorId,
                            style: t.muted.copyWith(
                              fontSize: 12,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (item.unit != null && item.unit!.isNotEmpty)
                      KiteBadge(item.unit!, tone: KiteTone.neutral),
                  ],
                ),
                const SizedBox(height: KiteSpace.md),
                TextButton(
                  onPressed: () =>
                      context.go(R.sensorTwin(widget.gatewayId, item.sensorId)),
                  child: Text(l.twinOpen),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${l.sensorUnit}: $unitDisplay',
                      style: t.small.copyWith(color: c.mutedForeground),
                    ),
                    Text(
                      _formatDate(item.createdAt),
                      style: t.muted.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDesktopSensorTable(
    List<SensorItem> items,
    KiteColors c,
    KiteText t,
    L l,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        border: Border.all(color: c.border),
        borderRadius: KiteRadius.allMd,
      ),
      child: ClipRRect(
        borderRadius: KiteRadius.allMd,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 800),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(
                c.muted.withValues(alpha: 0.3),
              ),
              dataRowMinHeight: 52,
              dataRowMaxHeight: 64,
              horizontalMargin: KiteSpace.xl,
              columnSpacing: KiteSpace.xl,
              showCheckboxColumn: false,
              columns: [
                DataColumn(
                  label: Text(
                    l.sensorId,
                    style: t.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                DataColumn(
                  label: Text(
                    l.sensorName,
                    style: t.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                DataColumn(
                  label: Text(
                    l.sensorUnit,
                    style: t.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                DataColumn(
                  label: Text(
                    l.sensorCreatedAt,
                    style: t.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              rows: [
                for (final item in items)
                  DataRow(
                    cells: [
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sensors, size: 16, color: c.primary),
                            const SizedBox(width: KiteSpace.sm),
                            SelectableText(
                              item.sensorId,
                              style: t.small.copyWith(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SelectableText(
                              item.name,
                              style: t.small.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            IconButton(
                              tooltip: l.twinOpen,
                              icon: const Icon(Icons.hub_outlined, size: 16),
                              onPressed: () => context.go(
                                R.sensorTwin(widget.gatewayId, item.sensorId),
                              ),
                            ),
                          ],
                        ),
                      ),
                      DataCell(
                        SelectableText(
                          (item.unit != null && item.unit!.isNotEmpty)
                              ? item.unit!
                              : '—',
                          style: t.small.copyWith(
                            color: item.unit != null ? null : c.mutedForeground,
                          ),
                        ),
                      ),
                      DataCell(
                        SelectableText(
                          _formatDate(item.createdAt),
                          style: t.small.copyWith(color: c.mutedForeground),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
