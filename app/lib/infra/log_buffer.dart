import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Origin category for an entry in [LogBuffer].
enum LogSource { app, stderr, acpIn, acpOut }

/// Single timestamped diagnostic log record.
final class LogEntry {
  const LogEntry({
    required this.timestamp,
    required this.source,
    required this.message,
    this.tag,
  });

  final DateTime timestamp;
  final LogSource source;
  final String message;
  final String? tag;

  /// Formats this entry as a single readable diagnostic line.
  String formatLine() {
    final ts = timestamp.toIso8601String();
    final label = switch (source) {
      LogSource.app => 'APP',
      LogSource.stderr => 'STDERR',
      LogSource.acpIn => 'ACP<<<',
      LogSource.acpOut => 'ACP>>>',
    };
    final prefix = tag != null ? '[$ts] [$label:$tag]' : '[$ts] [$label]';
    return '$prefix $message';
  }
}

/// Bounded in-memory log buffer backing the Log tab and diagnostics export.
final class LogBuffer extends ChangeNotifier {
  LogBuffer({this.maxEntries = 2000, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final int maxEntries;
  final DateTime Function() _clock;
  final ListQueue<LogEntry> _entries = ListQueue<LogEntry>();

  /// Snapshot of stored log entries in chronological order.
  List<LogEntry> get entries => List<LogEntry>.unmodifiable(_entries);

  /// Appends a log entry, evicting the oldest entry if over [maxEntries].
  void add(
    LogSource source,
    String message, {
    String? tag,
    DateTime? timestamp,
  }) {
    if (_entries.length >= maxEntries) {
      _entries.removeFirst();
    }
    _entries.addLast(
      LogEntry(
        timestamp: timestamp ?? _clock(),
        source: source,
        message: message,
        tag: tag,
      ),
    );
    notifyListeners();
  }

  /// Clears all buffered entries.
  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  /// Renders all entries as plain text for diagnostics copy/export.
  String formatDiagnostics() =>
      _entries.map((entry) => entry.formatLine()).join('\n');
}
