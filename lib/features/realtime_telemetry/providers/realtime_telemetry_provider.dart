import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/auth/session.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../digital_twin/data/digital_twin_dto.dart';
import '../../digital_twin/data/digital_twin_repository.dart';
import '../../digital_twin/providers/digital_twin_providers.dart';
import '../data/realtime_batch.dart';
import '../data/telemetry_ws_client.dart';

const Duration kRealtimeWindowDuration = Duration(seconds: 30);
const int kMaxRealtimeBufferSamples = 4000;
const int kMaxRealtimeRenderPoints = 600;
const int kMaxPreAckBatches = 16;
const int kMaxSeenMessageIds = 512;
const int kMaxCatchUpSubwindows = 6;
const int kMaxReconnectAttempts = 5;
const Duration kRealtimeRedrawInterval = Duration(milliseconds: 200);

enum RealtimeStatus {
  disconnected,
  connecting,
  subscribing,
  syncing,
  live,
  waitingForSamples,
  interrupted,
  unavailable,
  unauthorized,
}

class RealtimeSample {
  const RealtimeSample({
    required this.epochMicros,
    required this.timestamp,
    required this.value,
    required this.fromRest,
  });

  final BigInt epochMicros;
  final DateTime timestamp;
  final double value;
  final bool fromRest;
}

class RealtimeTelemetryState {
  const RealtimeTelemetryState({
    this.status = RealtimeStatus.disconnected,
    this.latestValue,
    this.latestObservedAt,
    this.points = const [],
    this.hasGap = false,
    this.stale = false,
    this.reconnectAttempts = 0,
    this.errorMessage,
  });

  final RealtimeStatus status;
  final double? latestValue;
  final DateTime? latestObservedAt;
  final List<TemporalChartPoint> points;
  final bool hasGap;
  final bool stale;
  final int reconnectAttempts;
  final String? errorMessage;

  bool get canReconnect =>
      status == RealtimeStatus.interrupted &&
      reconnectAttempts >= kMaxReconnectAttempts;

  RealtimeTelemetryState copyWith({
    RealtimeStatus? status,
    double? latestValue,
    DateTime? latestObservedAt,
    List<TemporalChartPoint>? points,
    bool? hasGap,
    bool? stale,
    int? reconnectAttempts,
    String? errorMessage,
    bool clearError = false,
    bool clearData = false,
  }) {
    return RealtimeTelemetryState(
      status: status ?? this.status,
      latestValue: clearData ? null : (latestValue ?? this.latestValue),
      latestObservedAt: clearData
          ? null
          : (latestObservedAt ?? this.latestObservedAt),
      points: clearData ? const [] : (points ?? this.points),
      hasGap: clearData ? false : (hasGap ?? this.hasGap),
      stale: clearData ? false : (stale ?? this.stale),
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Downsamples [samples] to at most [maxPoints] while preserving local min/max
/// extremes so spikes are not hidden on dense 100 Hz streams.
List<TemporalChartPoint> downsampleRealtimeSamples(
  List<RealtimeSample> samples, {
  int maxPoints = kMaxRealtimeRenderPoints,
}) {
  if (samples.isEmpty) return const [];
  if (samples.length <= maxPoints) {
    return [
      for (final s in samples)
        TemporalChartPoint(timestamp: s.timestamp, value: s.value),
    ];
  }
  final bucketCount = maxPoints ~/ 2;
  final bucketSize = samples.length / bucketCount;
  final result = <TemporalChartPoint>[];
  for (var b = 0; b < bucketCount; b++) {
    final start = (b * bucketSize).floor();
    final end = ((b + 1) * bucketSize).floor().clamp(start + 1, samples.length);
    var minSample = samples[start];
    var maxSample = samples[start];
    for (var i = start + 1; i < end; i++) {
      final s = samples[i];
      if (s.value < minSample.value) minSample = s;
      if (s.value > maxSample.value) maxSample = s;
    }
    if (minSample.epochMicros <= maxSample.epochMicros) {
      result.add(
        TemporalChartPoint(
          timestamp: minSample.timestamp,
          value: minSample.value,
        ),
      );
      if (!identical(minSample, maxSample)) {
        result.add(
          TemporalChartPoint(
            timestamp: maxSample.timestamp,
            value: maxSample.value,
          ),
        );
      }
    } else {
      result.add(
        TemporalChartPoint(
          timestamp: maxSample.timestamp,
          value: maxSample.value,
        ),
      );
      result.add(
        TemporalChartPoint(
          timestamp: minSample.timestamp,
          value: minSample.value,
        ),
      );
    }
  }
  return result;
}

class RealtimeTelemetryNotifier extends Notifier<RealtimeTelemetryState> {
  RealtimeTelemetryNotifier(this.entityId);
  final String entityId;

  TelemetryWsAdapter? _adapter;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _redrawTimer;
  final _random = Random();

  int _generation = 0;
  int _reqSeq = 0;
  bool _disposed = false;
  bool _paused = false;
  bool _acked = false;
  bool _dirty = false;
  String? _pendingSubReqId;

  final List<RealtimeBatch> _preAckBuffer = [];
  final Queue<String> _seenMessageOrder = Queue<String>();
  final Set<String> _seenMessageIds = <String>{};
  final Map<String, BigInt> _highestSequenceByBootId = <String, BigInt>{};
  final List<RealtimeSample> _samples = [];

  @override
  RealtimeTelemetryState build() {
    ref.watch(twinSessionScopeProvider);
    _teardownConnection();
    _clearBuffers();
    ref.onDispose(() {
      _disposed = true;
      _teardownConnection();
      _clearBuffers();
    });
    return const RealtimeTelemetryState();
  }

  void _clearBuffers() {
    _preAckBuffer.clear();
    _seenMessageOrder.clear();
    _seenMessageIds.clear();
    _highestSequenceByBootId.clear();
    _samples.clear();
    _dirty = false;
  }

  void _teardownConnection() {
    _generation++;
    _acked = false;
    _pendingSubReqId = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _redrawTimer?.cancel();
    _redrawTimer = null;
    final sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
    final adapter = _adapter;
    _adapter = null;
    if (adapter != null) unawaited(adapter.close(1000, 'client_teardown'));
  }

  Future<void> start() async {
    _paused = false;
    await _connect(resetAttempts: true);
  }

  Future<void> reconnect() async {
    _paused = false;
    await _connect(resetAttempts: true);
  }

  void pause() {
    _paused = true;
    _teardownConnection();
    if (!_disposed && ref.mounted) {
      state = state.copyWith(
        status: RealtimeStatus.disconnected,
        stale: _samples.isNotEmpty,
      );
    }
  }

  Future<void> resume() async {
    if (!_paused) return;
    _paused = false;
    await _connect(resetAttempts: true);
  }

  Uri? _resolveWsUri() {
    final raw = AppConfig.currentOrNull?.backendWsUrl;
    if (raw == null || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    if (uri.scheme != 'ws' && uri.scheme != 'wss') return null;
    if (kIsWeb && Uri.base.scheme == 'https' && uri.scheme != 'wss') {
      return null;
    }
    return uri;
  }

  Future<void> _connect({required bool resetAttempts}) async {
    if (_disposed || _paused || !ref.read(sessionProvider).isAuthenticated) {
      return;
    }
    final EntityUrn entity;
    try {
      entity = EntityUrn.parse(entityId);
    } on FormatException {
      state = state.copyWith(status: RealtimeStatus.unavailable);
      return;
    }
    if (entity.type != EntityType.sensor) {
      state = state.copyWith(status: RealtimeStatus.unavailable);
      return;
    }
    final wsUri = _resolveWsUri();
    if (wsUri == null) {
      state = state.copyWith(status: RealtimeStatus.unavailable);
      return;
    }

    _teardownConnection();
    final gen = _generation;
    final attempts = resetAttempts ? 0 : state.reconnectAttempts;
    state = state.copyWith(
      status: RealtimeStatus.connecting,
      reconnectAttempts: attempts,
      stale: _samples.isNotEmpty,
      clearError: true,
    );

    final jwt = await ref.read(authRepositoryProvider).getAccessToken();
    if (_disposed || _paused || gen != _generation || !ref.mounted) return;
    if (jwt == null || jwt.isEmpty) {
      _handleDisconnect(gen, 'Missing access token');
      return;
    }

    final adapter = ref.read(telemetryWsAdapterFactoryProvider)();
    _adapter = adapter;

    try {
      await adapter.connect(
        wsUri,
        protocols: [telemetryWsSubprotocol, 'bearer.$jwt'],
      );
    } catch (e) {
      if (_disposed || _paused || gen != _generation || !ref.mounted) return;
      _handleDisconnect(gen, e.toString());
      return;
    }

    if (_disposed || _paused || gen != _generation || !ref.mounted) {
      unawaited(adapter.close());
      return;
    }

    final negotiated = adapter.negotiatedProtocol;
    if (negotiated != null && negotiated != telemetryWsSubprotocol) {
      _handleDisconnect(gen, 'Unexpected WebSocket subprotocol');
      return;
    }

    _subscription = adapter.stream.listen(
      (raw) => _onFrame(gen, entity, raw),
      onError: (Object error) => _handleDisconnect(gen, error.toString()),
      onDone: () => _handleDisconnect(gen, 'Connection closed'),
      cancelOnError: false,
    );

    final reqId = 'sub-${++_reqSeq}';
    _pendingSubReqId = reqId;
    state = state.copyWith(status: RealtimeStatus.subscribing);
    try {
      final frame = buildControlWsFrame(
        requestId: reqId,
        action: 'subscribe',
        gatewayId: entity.gatewayId,
        sensorId: entity.sensorId!,
      );
      adapter.sendText(frame);
    } catch (e) {
      _handleDisconnect(gen, e.toString());
    }
  }

  void _onFrame(int gen, EntityUrn entity, dynamic raw) {
    if (_disposed || _paused || gen != _generation || !ref.mounted) return;
    final TelemetryWsFrame frame;
    try {
      frame = parseTelemetryWsFrame(raw, entity.urn);
    } on FormatException {
      // Drop malformed or oversized frame without crashing UI.
      return;
    }

    switch (frame) {
      case TelemetryAckFrame():
        if (frame.action == 'subscribe' &&
            frame.requestId == _pendingSubReqId &&
            frame.gatewayId == entity.gatewayId &&
            frame.sensorId == entity.sensorId) {
          _acked = true;
          _pendingSubReqId = null;
          state = state.copyWith(
            status: RealtimeStatus.syncing,
            reconnectAttempts: 0,
            stale: false,
            clearError: true,
          );
          for (final batch in _preAckBuffer) {
            _ingestBatch(batch);
          }
          _preAckBuffer.clear();
          _scheduleRedraw();
          unawaited(_runRestCatchUp(gen));
        }
      case TelemetryErrorFrame():
        if (frame.errorCode == 'UNAUTHORIZED') {
          _teardownConnection();
          _clearBuffers();
          state = const RealtimeTelemetryState(
            status: RealtimeStatus.unauthorized,
          );
        } else if (!_acked) {
          _handleDisconnect(gen, frame.errorCode);
        }
      case TelemetryDataFrame():
        if (!_acked) {
          if (_preAckBuffer.length < kMaxPreAckBatches) {
            _preAckBuffer.add(frame.batch);
          }
          return;
        }
        _ingestBatch(frame.batch);
        _scheduleRedraw();
    }
  }

  void _ingestBatch(RealtimeBatch batch) {
    if (!_seenMessageIds.add(batch.messageId)) return;
    _seenMessageOrder.addLast(batch.messageId);
    while (_seenMessageOrder.length > kMaxSeenMessageIds) {
      final oldest = _seenMessageOrder.removeFirst();
      _seenMessageIds.remove(oldest);
    }

    final batchEndSeq =
        batch.firstSequence + BigInt.from(batch.samples.length - 1);
    final highest = _highestSequenceByBootId[batch.bootId];
    final isLate = highest != null && batchEndSeq <= highest;
    if (!isLate) {
      _highestSequenceByBootId[batch.bootId] = batchEndSeq;
    }

    final baseMicros = batch.measuredAtEpochMicros;
    final interval = batch.sampleIntervalMicros;
    for (var i = 0; i < batch.samples.length; i++) {
      final epochMicros = baseMicros + BigInt.from(i) * interval;
      final dt = DateTime.fromMicrosecondsSinceEpoch(
        epochMicros.toInt(),
        isUtc: true,
      );
      _samples.add(
        RealtimeSample(
          epochMicros: epochMicros,
          timestamp: dt,
          value: batch.samples[i],
          fromRest: false,
        ),
      );
    }

    _pruneAndSortSamples();
    if (!isLate && batch.samples.isNotEmpty) {
      final lastIdx = batch.samples.length - 1;
      final lastMicros = baseMicros + BigInt.from(lastIdx) * interval;
      final lastDt = DateTime.fromMicrosecondsSinceEpoch(
        lastMicros.toInt(),
        isUtc: true,
      );
      state = state.copyWith(
        latestValue: batch.samples[lastIdx],
        latestObservedAt: lastDt,
        status: RealtimeStatus.live,
        stale: false,
      );
    }
    _dirty = true;
  }

  void _pruneAndSortSamples() {
    _samples.sort((a, b) => a.epochMicros.compareTo(b.epochMicros));
    final cutoff =
        BigInt.from(
          DateTime.now()
              .toUtc()
              .subtract(kRealtimeWindowDuration)
              .millisecondsSinceEpoch,
        ) *
        BigInt.from(1000);
    _samples.removeWhere((s) => s.epochMicros < cutoff);
    if (_samples.length > kMaxRealtimeBufferSamples) {
      final excess = _samples.length - kMaxRealtimeBufferSamples;
      _samples.removeRange(0, excess);
      state = state.copyWith(hasGap: true);
    }
  }

  void _scheduleRedraw() {
    if (_redrawTimer != null) return;
    _redrawTimer = Timer(kRealtimeRedrawInterval, () {
      _redrawTimer = null;
      if (_disposed || !ref.mounted || !_dirty) return;
      _dirty = false;
      _pruneAndSortSamples();
      state = state.copyWith(
        points: downsampleRealtimeSamples(_samples),
        status: _samples.isEmpty
            ? RealtimeStatus.waitingForSamples
            : RealtimeStatus.live,
      );
    });
  }

  Future<void> _runRestCatchUp(int gen) async {
    final now = DateTime.now().toUtc();
    final windowStart = now.subtract(kRealtimeWindowDuration);
    final repo = ref.read(digitalTwinRepositoryProvider);
    final queue = Queue<({DateTime start, DateTime end})>()
      ..add((start: windowStart, end: now));
    var requests = 0;
    var gap = state.hasGap;
    final restSamples = <RealtimeSample>[];

    while (queue.isNotEmpty && requests < kMaxCatchUpSubwindows) {
      if (_disposed || _paused || gen != _generation || !ref.mounted) return;
      final win = queue.removeFirst();
      requests++;
      try {
        final res = await repo.getSensorTemporal(
          entityId,
          attrs: 'measurement',
          timeAt: win.start,
          endTimeAt: win.end,
          maxPoints: 500,
        );
        if (_disposed || _paused || gen != _generation || !ref.mounted) return;
        for (final pt in res.rawPoints) {
          final micros =
              BigInt.from(pt.observedAt.toUtc().millisecondsSinceEpoch) *
                  BigInt.from(1000) +
              BigInt.from(pt.observedAt.microsecond);
          restSamples.add(
            RealtimeSample(
              epochMicros: micros,
              timestamp: pt.observedAt.toUtc(),
              value: pt.value,
              fromRest: true,
            ),
          );
        }
      } on ApiException catch (e) {
        if (_disposed || _paused || gen != _generation || !ref.mounted) return;
        if (e.isUnauthorized || e.isForbidden || e.isNotFound) {
          _teardownConnection();
          _clearBuffers();
          state = const RealtimeTelemetryState(
            status: RealtimeStatus.unauthorized,
          );
          return;
        }
        if (e.code == 'raw_limit_exceeded') {
          final mid = win.start.add(win.end.difference(win.start) ~/ 2);
          if (mid.isAfter(win.start) && win.end.isAfter(mid)) {
            queue.addFirst((start: mid, end: win.end));
            queue.addFirst((start: win.start, end: mid));
          } else {
            gap = true;
          }
        } else {
          gap = true;
        }
      } catch (_) {
        if (_disposed || _paused || gen != _generation || !ref.mounted) return;
        gap = true;
      }
    }

    if (queue.isNotEmpty) {
      gap = true;
    }

    // Replace previous REST snapshot in window, preserve live samples.
    _samples.removeWhere((s) => s.fromRest);
    _samples.addAll(restSamples);
    _pruneAndSortSamples();

    double? latestVal = state.latestValue;
    DateTime? latestAt = state.latestObservedAt;
    if (latestVal == null && _samples.isNotEmpty) {
      latestVal = _samples.last.value;
      latestAt = _samples.last.timestamp;
    }

    state = state.copyWith(
      status: _samples.isEmpty
          ? RealtimeStatus.waitingForSamples
          : RealtimeStatus.live,
      points: downsampleRealtimeSamples(_samples),
      latestValue: latestVal,
      latestObservedAt: latestAt,
      hasGap: gap,
      stale: false,
    );
  }

  void _handleDisconnect(int gen, String reason) {
    if (_disposed || _paused || gen != _generation || !ref.mounted) return;
    _teardownConnection();
    final nextAttempt = state.reconnectAttempts + 1;
    state = state.copyWith(
      status: RealtimeStatus.interrupted,
      stale: _samples.isNotEmpty,
      reconnectAttempts: nextAttempt,
      errorMessage: reason,
    );
    if (nextAttempt <= kMaxReconnectAttempts) {
      final baseSec = min(30, 1 << (nextAttempt - 1));
      final jitterMs = ((0.5 + 0.5 * _random.nextDouble()) * baseSec * 1000)
          .round();
      _reconnectTimer = Timer(Duration(milliseconds: jitterMs), () {
        if (!_disposed && !_paused && ref.mounted) {
          unawaited(_connect(resetAttempts: false));
        }
      });
    }
  }
}

final realtimeTelemetryProvider = NotifierProvider.autoDispose
    .family<RealtimeTelemetryNotifier, RealtimeTelemetryState, String>(
      RealtimeTelemetryNotifier.new,
    );
