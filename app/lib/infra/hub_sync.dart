/// Application-layer Sync Protocol client primitives shared across all Flutter
/// targets (Desktop Windows/macOS and future Mobile iOS/Android).
///
/// Enforces per-session `seq` monotonicity, duplicate suppression, gap-triggered
/// `fromSeq` resync, reconnect catch-up, and stable `clientMessageId` tracking
/// without coupling to raw ACP or UI widgets.
library;

/// Decision produced by [SessionSyncTracker.ingestDelta] for an incoming `session.delta`.
enum DeltaIngestKind {
  /// Delta sequence matches `lastSeq + 1`; apply its operations immediately.
  apply,

  /// Delta sequence is `<= lastSeq`; ignore idempotently.
  ignoreDuplicate,

  /// Sequence gap detected (`seq > lastSeq + 1`); caller should emit
  /// `session.subscribe(fromSeq: fromSeq)` to catch up without corrupting order.
  requestResync,

  /// A gap resync is already in flight; buffer/drop out-of-order frames until
  /// the requested catch-up deltas or fallback `session.snapshot` arrive.
  awaitingResync,
}

/// Result returned by [SessionSyncTracker.ingestDelta].
final class DeltaIngestResult {
  const DeltaIngestResult._(this.kind, {this.fromSeq, this.receivedSeq});

  const DeltaIngestResult.apply(int seq)
    : this._(DeltaIngestKind.apply, receivedSeq: seq);

  const DeltaIngestResult.duplicate(int seq)
    : this._(DeltaIngestKind.ignoreDuplicate, receivedSeq: seq);

  const DeltaIngestResult.requestResync({
    required int fromSeq,
    required int receivedSeq,
  }) : this._(
         DeltaIngestKind.requestResync,
         fromSeq: fromSeq,
         receivedSeq: receivedSeq,
       );

  const DeltaIngestResult.awaitingResync(int seq)
    : this._(DeltaIngestKind.awaitingResync, receivedSeq: seq);

  final DeltaIngestKind kind;
  final int? fromSeq;
  final int? receivedSeq;
}

/// Per-session sequence guard enforcing in-order `session.delta` application
/// and automatic `fromSeq` catch-up on packet loss, backpressure drops, or short disconnects.
final class SessionSyncTracker {
  SessionSyncTracker({int initialSeq = 0}) : _lastSeq = initialSeq;

  int _lastSeq;
  bool _awaitingResync = false;

  /// Latest contiguous sequence number successfully applied to local state.
  int get lastSeq => _lastSeq;

  /// Whether a `fromSeq` catch-up or full snapshot resync is currently in flight.
  bool get awaitingResync => _awaitingResync;

  /// Resets local sync cursor to [seq] after applying an authoritative `session.snapshot`.
  void applySnapshot(int seq) {
    _lastSeq = seq < 0 ? 0 : seq;
    _awaitingResync = false;
  }

  /// Clears resync flag when the Hub/Node confirms the client is already `up_to_date`.
  void markUpToDate() {
    _awaitingResync = false;
  }

  /// Validates an incoming `session.delta` with sequence number [seq].
  DeltaIngestResult ingestDelta(int seq) {
    if (seq <= _lastSeq) {
      return DeltaIngestResult.duplicate(seq);
    }
    if (seq == _lastSeq + 1) {
      _lastSeq = seq;
      _awaitingResync = false;
      return DeltaIngestResult.apply(seq);
    }
    if (_awaitingResync) {
      return DeltaIngestResult.awaitingResync(seq);
    }
    _awaitingResync = true;
    return DeltaIngestResult.requestResync(
      fromSeq: _lastSeq,
      receivedSeq: seq,
    );
  }

  /// Marks this session as needing catch-up after a transport disconnect and
  /// returns the `fromSeq` cursor to include in `session.subscribe`.
  int beginReconnectResync() {
    _awaitingResync = true;
    return _lastSeq;
  }
}

/// Unacknowledged prompt entry retained for safe idempotent retries across brief disconnects.
final class PendingIdempotentPrompt {
  const PendingIdempotentPrompt({
    required this.clientMessageId,
    required this.nodeId,
    required this.sessionId,
    required this.prompt,
    required this.dispatchMode,
    required this.createdAt,
  });

  final String clientMessageId;
  final String nodeId;
  final String sessionId;
  final String prompt;
  final String dispatchMode;
  final DateTime createdAt;
}

/// Tracks unacknowledged outbound prompts with stable `clientMessageId` values so
/// weak-network retries never double-dispatch a turn on the owning Node.
final class PromptIdempotencyTracker {
  PromptIdempotencyTracker({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, PendingIdempotentPrompt> _inFlight =
      <String, PendingIdempotentPrompt>{};
  int _counter = 0;

  /// Creates and registers a fresh stable `clientMessageId` for an outbound prompt.
  PendingIdempotentPrompt register({
    required String nodeId,
    required String sessionId,
    required String prompt,
    String dispatchMode = 'normal',
    String? explicitClientMessageId,
  }) {
    final now = _clock().toUtc();
    final cmid =
        explicitClientMessageId ??
        'cmid_${now.microsecondsSinceEpoch}_${++_counter}';
    final entry = PendingIdempotentPrompt(
      clientMessageId: cmid,
      nodeId: nodeId,
      sessionId: sessionId,
      prompt: prompt,
      dispatchMode: dispatchMode,
      createdAt: now,
    );
    _inFlight[cmid] = entry;
    return entry;
  }

  /// Marks [clientMessageId] delivered/acknowledged and removes it from retry tracking.
  bool acknowledge(String clientMessageId) =>
      _inFlight.remove(clientMessageId) != null;

  /// Returns all unacknowledged prompts eligible for idempotent resend after reconnect.
  List<PendingIdempotentPrompt> get pendingRetries =>
      List<PendingIdempotentPrompt>.unmodifiable(_inFlight.values);

  void clear() => _inFlight.clear();
}
