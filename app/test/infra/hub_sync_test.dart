import 'package:flutter_test/flutter_test.dart';
import 'package:polyglot/infra/hub_sync.dart';

void main() {
  group('SessionSyncTracker', () {
    test('applies sequential deltas and ignores duplicates idempotently', () {
      final tracker = SessionSyncTracker();
      expect(tracker.lastSeq, 0);

      expect(tracker.ingestDelta(1).kind, DeltaIngestKind.apply);
      expect(tracker.lastSeq, 1);

      expect(tracker.ingestDelta(2).kind, DeltaIngestKind.apply);
      expect(tracker.lastSeq, 2);

      // Replay / duplicate frames are safely ignored.
      expect(tracker.ingestDelta(1).kind, DeltaIngestKind.ignoreDuplicate);
      expect(tracker.ingestDelta(2).kind, DeltaIngestKind.ignoreDuplicate);
      expect(tracker.lastSeq, 2);
    });

    test('detects gaps, avoids duplicate resync storms, and heals via catch-up or snapshot', () {
      final tracker = SessionSyncTracker();
      tracker.applySnapshot(10);
      expect(tracker.lastSeq, 10);

      // Jump from 10 -> 13 indicates dropped seq 11 & 12.
      final gap = tracker.ingestDelta(13);
      expect(gap.kind, DeltaIngestKind.requestResync);
      expect(gap.fromSeq, 10);
      expect(tracker.awaitingResync, isTrue);

      // Further out-of-order frames while resync is in flight do not trigger storm.
      expect(tracker.ingestDelta(14).kind, DeltaIngestKind.awaitingResync);

      // Replayed catch-up deltas starting at 11 heal seamlessly in order!
      expect(tracker.ingestDelta(11).kind, DeltaIngestKind.apply);
      expect(tracker.ingestDelta(12).kind, DeltaIngestKind.apply);
      expect(tracker.ingestDelta(13).kind, DeltaIngestKind.apply);
      expect(tracker.lastSeq, 13);
      expect(tracker.awaitingResync, isFalse);

      // Reconnect flow uses lastSeq as fromSeq; snapshot resets cleanly.
      expect(tracker.beginReconnectResync(), 13);
      expect(tracker.awaitingResync, isTrue);
      tracker.applySnapshot(25);
      expect(tracker.lastSeq, 25);
      expect(tracker.awaitingResync, isFalse);
    });
  });

  group('PromptIdempotencyTracker', () {
    test('retains stable clientMessageId until acknowledged', () {
      final tracker = PromptIdempotencyTracker();
      final p1 = tracker.register(
        nodeId: 'node-1',
        sessionId: 'sess-1',
        prompt: 'Check build',
      );
      expect(p1.clientMessageId, isNotEmpty);
      expect(tracker.pendingRetries.length, 1);
      expect(tracker.pendingRetries.first.clientMessageId, p1.clientMessageId);

      expect(tracker.acknowledge(p1.clientMessageId), isTrue);
      expect(tracker.pendingRetries, isEmpty);
      expect(tracker.acknowledge(p1.clientMessageId), isFalse);
    });
  });
}
