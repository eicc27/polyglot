import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'acpd_ffi_bindings.dart';
import 'json_helpers.dart';
import 'json_rpc.dart';

/// Exception thrown when an `acpd-ffi` native call fails.
final class AcpdFfiException implements Exception {
  const AcpdFfiException(this.message, {this.notFound = false});

  final String message;
  final bool notFound;

  @override
  String toString() => 'AcpdFfiException: $message';
}

/// Embedded Rust `polyglot-acpd` FFI runtime exposing both:
/// 1. Low-level supervised ACP process + NDJSON JSON-RPC connections ([spawnConnection])
/// 2. High-level Polyglot Node/Hub Protocol v1 engine ([sendEngineEnvelope], [engineEvents])
final class AcpdFfiRuntime {
  AcpdFfiRuntime._({
    required this.bindings,
    required this._handle,
  }) {
    _engineCallable = NativeCallable<AcpdEventCallbackNative>.listener(
      _onNativeEngineEvent,
    );
    _engineCallable.keepIsolateAlive = false;
    final ackPtr = bindings.engineSetEventCallback(
      _handle,
      _engineCallable.nativeFunction,
      nullptr,
    );
    bindings.consumeRustString(ackPtr);
  }

  /// Opens `acpd_ffi` and creates a configured Rust `AcpdHandle`.
  /// Returns `null` if the native shared library is unavailable on this system.
  static AcpdFfiRuntime? tryCreate({
    String? libraryPath,
    String? nodeId,
    String? nodeName,
    String? providersDir,
    String? dataDir,
    List<String> manifestsYaml = const <String>[],
    int? coalesceWindowMs,
  }) {
    final bindings = AcpdFfiBindings.tryOpen(explicitPath: libraryPath);
    if (bindings == null) return null;

    final config = <String, Object?>{
      'nodeId': ?nodeId,
      'nodeName': ?nodeName,
      'providersDir': ?providersDir,
      'dataDir': ?dataDir,
      if (manifestsYaml.isNotEmpty) 'manifestsYaml': manifestsYaml,
      'coalesceWindowMs': ?coalesceWindowMs,
    };

    final Pointer<Opaque> handle;
    if (config.isEmpty) {
      handle = bindings.create();
    } else {
      final cfgPtr = jsonEncode(config).toNativeUtf8();
      try {
        handle = bindings.createWithConfig(cfgPtr);
      } finally {
        calloc.free(cfgPtr);
      }
    }
    if (handle == nullptr) {
      throw const AcpdFfiException('Failed to initialize Rust AcpdHandle.');
    }
    return AcpdFfiRuntime._(bindings: bindings, handle: handle);
  }

  final AcpdFfiBindings bindings;
  Pointer<Opaque> _handle;
  bool _disposed = false;

  late final NativeCallable<AcpdEventCallbackNative> _engineCallable;
  final StreamController<Map<String, Object?>> _engineEvents =
      StreamController<Map<String, Object?>>.broadcast();
  final Set<AcpdFfiConnection> _activeConnections = <AcpdFfiConnection>{};

  bool get isDisposed => _disposed;
  String? get libraryPath => bindings.libraryPath;
  int get protocolVersion => bindings.protocolVersion();

  /// Stream of outgoing Polyglot Node/Hub Protocol v1 envelopes pushed asynchronously
  /// from the embedded Rust `AcpdEngine` with zero polling.
  Stream<Map<String, Object?>> get engineEvents => _engineEvents.stream;

  /// Parses and validates a declarative `spec/providers/*.yaml` manifest via Rust `acpd-core`.
  Map<String, Object?> parseProviderManifestYaml(String yaml) {
    final yamlPtr = yaml.toNativeUtf8();
    try {
      final raw = bindings.consumeRustString(
        bindings.parseProviderManifestJson(yamlPtr),
      );
      final decoded = requireJsonMap(
        jsonDecode(raw),
        context: 'acpd_parse_provider_manifest_json',
      );
      if (decoded['ok'] != true) {
        throw AcpdFfiException(
          optionalString(decoded, 'error') ?? 'Failed to parse provider YAML',
        );
      }
      return requireJsonMap(
        decoded['manifest'],
        context: 'acpd_parse_provider_manifest_json.manifest',
      );
    } finally {
      calloc.free(yamlPtr);
    }
  }

  /// Resolves an executable using Rust `acpd-core` PATH + fallback-path template rules.
  String? resolveExecutable(
    String command, {
    List<String> fallbackSearchPaths = const <String>[],
  }) {
    final cmdPtr = command.toNativeUtf8();
    final fbPtr = jsonEncode(fallbackSearchPaths).toNativeUtf8();
    try {
      final raw = bindings.consumeRustString(
        bindings.resolveExecutableJson(cmdPtr, fbPtr),
      );
      final decoded = requireJsonMap(
        jsonDecode(raw),
        context: 'acpd_resolve_executable_json',
      );
      if (decoded['ok'] != true) return null;
      return optionalString(decoded, 'path');
    } finally {
      calloc.free(cmdPtr);
      calloc.free(fbPtr);
    }
  }

  /// Spawns a Rust-supervised ACP agent process (Win32 Job Object / Unix process group)
  /// with a zero-polling Rust Tokio NDJSON JSON-RPC 2.0 peer.
  AcpdFfiConnection spawnConnection({
    required String command,
    List<String> args = const <String>[],
    String? workingDirectory,
    Map<String, String> environment = const <String, String>{},
    List<String> fallbackSearchPaths = const <String>[],
    DateTime Function()? clock,
  }) {
    _ensureNotDisposed();

    late final AcpdFfiConnection connection;
    final callable = NativeCallable<AcpdEventCallbackNative>.listener((
      Pointer<Utf8> eventPtr,
      Pointer<Void> _,
    ) {
      if (eventPtr == nullptr) return;
      final raw = bindings.consumeRustString(eventPtr);
      connection._handleNativeEvent(raw);
    });
    callable.keepIsolateAlive = false;

    final config = <String, Object?>{
      'command': command,
      'args': args,
      'workingDirectory': ?workingDirectory,
      if (environment.isNotEmpty) 'env': environment,
      if (fallbackSearchPaths.isNotEmpty)
        'fallbackSearchPaths': fallbackSearchPaths,
    };

    final cfgPtr = jsonEncode(config).toNativeUtf8();
    final String rawResp;
    try {
      rawResp = bindings.consumeRustString(
        bindings.connSpawn(_handle, cfgPtr, callable.nativeFunction, nullptr),
      );
    } finally {
      calloc.free(cfgPtr);
    }

    final decoded = requireJsonMap(
      jsonDecode(rawResp),
      context: 'acpd_conn_spawn',
    );
    if (decoded['ok'] != true) {
      callable.close();
      throw AcpdFfiException(
        optionalString(decoded, 'error') ?? 'Failed to spawn ACP process',
        notFound: decoded['notFound'] == true,
      );
    }

    final connId = optionalInt(decoded, 'connId')!;
    final pid = optionalInt(decoded, 'pid') ?? 0;
    final resolvedExecutable =
        optionalString(decoded, 'resolvedExecutable') ?? command;

    connection = AcpdFfiConnection._(
      runtime: this,
      connId: connId,
      pid: pid,
      resolvedExecutable: resolvedExecutable,
      callable: callable,
      clock: clock ?? DateTime.now,
    );
    _activeConnections.add(connection);
    return connection;
  }

  /// Returns the embedded engine's `node.register` Hub Protocol v1 envelope.
  Map<String, Object?> getNodeRegisterEnvelope() {
    _ensureNotDisposed();
    final raw = bindings.consumeRustString(
      bindings.engineRegisterJson(_handle),
    );
    return requireJsonMap(jsonDecode(raw), context: 'acpd_engine_register_json');
  }

  /// Returns the embedded engine's current `node.inventory` Hub Protocol v1 envelope.
  Map<String, Object?> getNodeInventoryEnvelope() {
    _ensureNotDisposed();
    final raw = bindings.consumeRustString(
      bindings.engineInventoryJson(_handle),
    );
    return requireJsonMap(
      jsonDecode(raw),
      context: 'acpd_engine_inventory_json',
    );
  }

  /// Dispatches a Polyglot Node/Hub Protocol v1 envelope into the embedded Rust engine.
  void sendEngineEnvelope(Map<String, Object?> envelope) {
    _ensureNotDisposed();
    final ptr = jsonEncode(envelope).toNativeUtf8();
    try {
      final raw = bindings.consumeRustString(
        bindings.engineSendEnvelope(_handle, ptr),
      );
      final decoded = requireJsonMap(
        jsonDecode(raw),
        context: 'acpd_engine_send_envelope',
      );
      if (decoded['ok'] != true) {
        throw AcpdFfiException(
          optionalString(decoded, 'error') ?? 'Failed to send engine envelope',
        );
      }
    } finally {
      calloc.free(ptr);
    }
  }

  void _onNativeEngineEvent(Pointer<Utf8> eventPtr, Pointer<Void> _) {
    if (eventPtr == nullptr) return;
    final raw = bindings.consumeRustString(eventPtr);
    if (_disposed || _engineEvents.isClosed) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<Object?, Object?>) {
        _engineEvents.add(decoded.cast<String, Object?>());
      }
    } catch (_) {
      // Ignore malformed engine event frames.
    }
  }

  void _ensureNotDisposed() {
    if (_disposed || _handle == nullptr) {
      throw const AcpdFfiException('AcpdFfiRuntime has been disposed.');
    }
  }

  /// Destroys the Rust `AcpdHandle`, terminates all supervised child process trees,
  /// and releases all native callbacks.
  void dispose() {
    if (_disposed) return;
    _disposed = true;

    for (final conn in _activeConnections.toList(growable: false)) {
      conn._markDisposedByRuntime();
    }
    _activeConnections.clear();

    final clearAck = bindings.engineSetEventCallback(_handle, nullptr, nullptr);
    bindings.consumeRustString(clearAck);

    bindings.destroy(_handle);
    _handle = nullptr;

    _engineCallable.close();
    if (!_engineEvents.isClosed) {
      unawaited(_engineEvents.close());
    }
  }
}

/// Active Rust-supervised ACP process + NDJSON JSON-RPC 2.0 connection.
final class AcpdFfiConnection {
  AcpdFfiConnection._({
    required this._runtime,
    required this.connId,
    required this.pid,
    required this.resolvedExecutable,
    required this._callable,
    required DateTime Function() clock,
  }) {
    peer = AcpdFfiJsonRpcPeer._(connection: this, clock: clock);
  }

  final AcpdFfiRuntime _runtime;
  final int connId;
  final int pid;
  final String resolvedExecutable;
  final NativeCallable<AcpdEventCallbackNative> _callable;

  late final AcpdFfiJsonRpcPeer peer;

  final StreamController<String> _stderrLines =
      StreamController<String>.broadcast();
  final Completer<int> _exitCodeCompleter = Completer<int>();
  bool _closed = false;

  /// Stream of UTF-8 stderr lines captured from the Rust-supervised child process.
  Stream<String> get stderrLines => _stderrLines.stream;

  /// Completes with the child process exit code when it terminates.
  Future<int> get exitCode => _exitCodeCompleter.future;

  bool get isClosed => _closed;

  void _handleNativeEvent(String raw) {
    if (_closed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map<Object?, Object?>) return;
    final map = decoded.cast<String, Object?>();
    final type = map['type'] as String?;
    switch (type) {
      case 'stderr_line':
        final line = map['line'] as String? ?? '';
        if (!_stderrLines.isClosed) {
          _stderrLines.add(line);
        }
      case 'exited':
        final code = optionalInt(map, 'exitCode') ?? -1;
        if (!_exitCodeCompleter.isCompleted) {
          _exitCodeCompleter.complete(code);
        }
      default:
        peer._handleNativeEvent(map);
    }
  }

  /// Closes the ACP peer and terminates the child process tree via Rust Job Object / pgid.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _runtime._activeConnections.remove(this);

    if (!_runtime.isDisposed && _runtime._handle != nullptr) {
      final raw = _runtime.bindings.consumeRustString(
        _runtime.bindings.connClose(_runtime._handle, connId),
      );
      // Rust clears callback target synchronously before connClose returns.
      assert(raw.isNotEmpty);
    }
    _callable.close();

    peer._finishClosed('ACP connection closed.');
    if (!_exitCodeCompleter.isCompleted) {
      _exitCodeCompleter.complete(0);
    }
    if (!_stderrLines.isClosed) {
      await _stderrLines.close();
    }
  }

  void _markDisposedByRuntime() {
    if (_closed) return;
    _closed = true;
    _callable.close();
    peer._finishClosed('AcpdFfiRuntime disposed.');
    if (!_exitCodeCompleter.isCompleted) {
      _exitCodeCompleter.complete(0);
    }
    if (!_stderrLines.isClosed) {
      unawaited(_stderrLines.close());
    }
  }
}

/// Rust-backed implementation of [AcpJsonRpcPeer] over `acpd-ffi`.
final class AcpdFfiJsonRpcPeer implements AcpJsonRpcPeer {
  AcpdFfiJsonRpcPeer._({
    required AcpdFfiConnection connection,
    required this._clock,
  }) : _conn = connection;

  final AcpdFfiConnection _conn;
  final DateTime Function() _clock;

  final Map<int, _PendingFfiCall> _pending = <int, _PendingFfiCall>{};
  final Map<String, JsonRpcRequestHandler> _requestHandlers =
      <String, JsonRpcRequestHandler>{};
  final Queue<void Function()> _inboundQueue = Queue<void Function()>();
  bool _inboundDrainScheduled = false;

  final StreamController<JsonRpcNotification> _notifications =
      StreamController<JsonRpcNotification>.broadcast(sync: true);
  final StreamController<AcpWireLogEntry> _wireLogs =
      StreamController<AcpWireLogEntry>.broadcast();
  final StreamController<AcpTransportException> _protocolErrors =
      StreamController<AcpTransportException>.broadcast();
  final Completer<void> _doneCompleter = Completer<void>();

  int _nextCallId = 1;
  bool _closed = false;

  @override
  Stream<JsonRpcNotification> get notifications => _notifications.stream;

  @override
  Stream<AcpWireLogEntry> get wireLogs => _wireLogs.stream;

  @override
  Stream<AcpTransportException> get protocolErrors => _protocolErrors.stream;

  @override
  Future<void> get done => _doneCompleter.future;

  @override
  bool get isClosed => _closed;

  @override
  void registerRequestHandler(String method, JsonRpcRequestHandler handler) {
    _requestHandlers[method] = handler;
  }

  @override
  Future<Map<String, Object?>> sendRequest(
    String method, [
    Map<String, Object?>? params,
  ]) {
    if (_closed || _conn.isClosed || _conn._runtime.isDisposed) {
      return Future<Map<String, Object?>>.error(
        const AcpTransportException('Cannot send request on closed ACP peer.'),
      );
    }
    final callId = _nextCallId++;
    final completer = Completer<Map<String, Object?>>();
    _pending[callId] = _PendingFfiCall(method: method, completer: completer);

    final methodPtr = method.toNativeUtf8();
    final paramsPtr = params != null ? jsonEncode(params).toNativeUtf8() : nullptr;
    try {
      final raw = _conn._runtime.bindings.consumeRustString(
        _conn._runtime.bindings.connRpcRequest(
          _conn._runtime._handle,
          _conn.connId,
          callId,
          methodPtr,
          paramsPtr,
        ),
      );
      final ack = requireJsonMap(jsonDecode(raw), context: 'acpd_conn_rpc_request');
      if (ack['ok'] != true) {
        _pending.remove(callId);
        return Future<Map<String, Object?>>.error(
          AcpTransportException(
            optionalString(ack, 'error') ?? 'Failed to dispatch FFI RPC request',
          ),
        );
      }
    } finally {
      calloc.free(methodPtr);
      if (paramsPtr != nullptr) calloc.free(paramsPtr);
    }

    return completer.future;
  }

  @override
  void sendNotification(String method, [Map<String, Object?>? params]) {
    if (_closed || _conn.isClosed || _conn._runtime.isDisposed) {
      throw const AcpTransportException(
        'Cannot send notification on closed ACP peer.',
      );
    }
    final methodPtr = method.toNativeUtf8();
    final paramsPtr = params != null ? jsonEncode(params).toNativeUtf8() : nullptr;
    try {
      final raw = _conn._runtime.bindings.consumeRustString(
        _conn._runtime.bindings.connRpcNotify(
          _conn._runtime._handle,
          _conn.connId,
          methodPtr,
          paramsPtr,
        ),
      );
      final ack = requireJsonMap(jsonDecode(raw), context: 'acpd_conn_rpc_notify');
      if (ack['ok'] != true) {
        throw AcpTransportException(
          optionalString(ack, 'error') ?? 'Failed to dispatch FFI notification',
        );
      }
    } finally {
      calloc.free(methodPtr);
      if (paramsPtr != nullptr) calloc.free(paramsPtr);
    }
  }

  void _handleNativeEvent(Map<String, Object?> map) {
    final type = map['type'] as String?;
    switch (type) {
      case 'wire_log':
        if (!_wireLogs.isClosed) {
          final dir = map['direction'] == 'outgoing'
              ? AcpWireDirection.outgoing
              : AcpWireDirection.incoming;
          final rawTs = map['timestamp'] as String?;
          final ts = (rawTs != null ? DateTime.tryParse(rawTs) : null) ?? _clock();
          _wireLogs.add(
            AcpWireLogEntry(
              timestamp: ts,
              direction: dir,
              rawLine: (map['rawLine'] as String?) ?? '',
            ),
          );
        }
      case 'protocol_error':
        if (!_protocolErrors.isClosed) {
          _protocolErrors.add(
            AcpTransportException((map['message'] as String?) ?? 'Protocol error'),
          );
        }
      case 'notification':
        final method = map['method'] as String? ?? '';
        final rawParams = map['params'];
        _enqueueInbound(() {
          if (_notifications.isClosed) return;
          final params = rawParams is Map<Object?, Object?>
              ? rawParams.cast<String, Object?>()
              : null;
          _notifications.add(JsonRpcNotification(method: method, params: params));
        });
      case 'incoming_request':
        final id = map['id']!;
        final method = map['method'] as String? ?? '';
        final rawParams = map['params'];
        _enqueueInbound(
          () => unawaited(_handleIncomingRequest(id, method, rawParams)),
        );
      case 'rpc_response':
        final callId = optionalInt(map, 'callId');
        final rawResult = map['result'];
        if (callId != null) {
          _enqueueInbound(() => _completeResponse(callId, rawResult));
        }
      case 'rpc_error':
        final callId = optionalInt(map, 'callId');
        final code = optionalInt(map, 'code') ?? AcpErrorCodes.internalError;
        final message = (map['message'] as String?) ?? 'Unknown JSON-RPC error';
        final data = map['data'];
        if (callId != null) {
          _enqueueInbound(() {
            final pending = _pending.remove(callId);
            if (pending != null && !pending.completer.isCompleted) {
              pending.completer.completeError(
                AcpRpcException(
                  method: pending.method,
                  error: JsonRpcError(code: code, message: message, data: data),
                ),
              );
            }
          });
        }
      case 'rpc_transport_error':
        final callId = optionalInt(map, 'callId');
        final message = (map['message'] as String?) ?? 'Transport error';
        if (callId != null) {
          _enqueueInbound(() {
            final pending = _pending.remove(callId);
            if (pending != null && !pending.completer.isCompleted) {
              pending.completer.completeError(AcpTransportException(message));
            }
          });
        }
      case 'closed':
        _enqueueInbound(
          () => _finishClosed('ACP connection closed before response arrived.'),
        );
    }
  }

  void _enqueueInbound(void Function() action) {
    if (_closed) return;
    _inboundQueue.add(action);
    if (!_inboundDrainScheduled) {
      _inboundDrainScheduled = true;
      scheduleMicrotask(_drainNextInbound);
    }
  }

  void _drainNextInbound() {
    _inboundDrainScheduled = false;
    if (_closed || _inboundQueue.isEmpty) return;
    final next = _inboundQueue.removeFirst();
    try {
      next();
    } finally {
      if (!_closed && _inboundQueue.isNotEmpty && !_inboundDrainScheduled) {
        _inboundDrainScheduled = true;
        scheduleMicrotask(_drainNextInbound);
      }
    }
  }

  void _completeResponse(int callId, Object? rawResult) {
    final pending = _pending.remove(callId);
    if (pending == null || pending.completer.isCompleted) return;
    if (rawResult == null) {
      pending.completer.complete(const <String, Object?>{});
      return;
    }
    if (rawResult is Map<Object?, Object?>) {
      pending.completer.complete(rawResult.cast<String, Object?>());
      return;
    }
    pending.completer.completeError(
      AcpTransportException(
        'Invalid result type for "${pending.method}": ${rawResult.runtimeType}',
      ),
    );
  }

  Future<void> _handleIncomingRequest(
    Object id,
    String method,
    Object? rawParams,
  ) async {
    final handler = _requestHandlers[method];
    if (handler == null) {
      _sendIncomingReply(
        id,
        error: JsonRpcError(
          code: AcpErrorCodes.methodNotFound,
          message: 'Client does not implement method "$method".',
        ),
      );
      return;
    }
    final params = rawParams is Map<Object?, Object?>
        ? rawParams.cast<String, Object?>()
        : null;
    try {
      final result = await handler(
        JsonRpcIncomingRequest(id: id, method: method, params: params),
      );
      if (!_closed) {
        _sendIncomingReply(id, result: result);
      }
    } on JsonRpcError catch (err) {
      if (!_closed) _sendIncomingReply(id, error: err);
    } catch (err) {
      if (!_closed) {
        _sendIncomingReply(
          id,
          error: JsonRpcError(
            code: AcpErrorCodes.internalError,
            message: 'Client handler for "$method" failed: $err',
          ),
        );
      }
    }
  }

  void _sendIncomingReply(
    Object id, {
    Map<String, Object?>? result,
    JsonRpcError? error,
  }) {
    if (_closed || _conn.isClosed || _conn._runtime.isDisposed) return;
    final idPtr = jsonEncode(id).toNativeUtf8();
    final resPtr = result != null ? jsonEncode(result).toNativeUtf8() : nullptr;
    final errPtr = error != null ? jsonEncode(error.toJson()).toNativeUtf8() : nullptr;
    try {
      final raw = _conn._runtime.bindings.consumeRustString(
        _conn._runtime.bindings.connRespondIncoming(
          _conn._runtime._handle,
          _conn.connId,
          idPtr,
          resPtr,
          errPtr,
        ),
      );
      assert(raw.isNotEmpty);
    } finally {
      calloc.free(idPtr);
      if (resPtr != nullptr) calloc.free(resPtr);
      if (errPtr != nullptr) calloc.free(errPtr);
    }
  }

  void _finishClosed(String reason) {
    if (_closed) return;
    _closed = true;
    _inboundQueue.clear();
    if (_pending.isNotEmpty) {
      final calls = _pending.values.toList(growable: false);
      _pending.clear();
      final err = AcpTransportException(reason);
      for (final call in calls) {
        if (!call.completer.isCompleted) {
          call.completer.completeError(err);
        }
      }
    }
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.complete();
    }
    if (!_notifications.isClosed) unawaited(_notifications.close());
    if (!_wireLogs.isClosed) unawaited(_wireLogs.close());
    if (!_protocolErrors.isClosed) unawaited(_protocolErrors.close());
  }

  @override
  Future<void> close() async {
    await _conn.close();
  }
}

final class _PendingFfiCall {
  const _PendingFfiCall({required this.method, required this.completer});
  final String method;
  final Completer<Map<String, Object?>> completer;
}
