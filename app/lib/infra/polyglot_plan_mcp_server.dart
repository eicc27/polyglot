import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:acp/acp.dart';
import 'package:flutter/foundation.dart';

/// Callback invoked whenever an ACP agent updates a session's execution plan
/// through Polyglot's built-in loopback MCP `update_plan` tool.
typedef PlanUpdateCallback = void Function(List<PlanEntry> entries);

/// Built-in local loopback Streamable HTTP MCP server (`127.0.0.1:0`) that
/// equips any HTTP-MCP-capable ACP agent (such as Codex or Custom ACP servers)
/// with a strictly-typed `update_plan` checklist tool feeding directly into
/// Polyglot's Mission Trajectory (`Plan`) panel.
///
/// Security:
/// - Listens strictly on `127.0.0.1` (ephemeral loopback port, never exposed).
/// - Authenticated via a per-launch cryptographically random Bearer token.
/// - Read-only / non-destructive MCP tool annotations (`readOnlyHint: true`).
final class PolyglotPlanMcpServer {
  PolyglotPlanMcpServer();

  static const String serverName = 'polyglot_plan';
  static const String toolName = 'update_plan';

  /// Official ACP `session/new` `systemPrompt` payload (`mode: "append"`)
  /// sent only when the agent advertises both `mcpCapabilities.http` and
  /// `sessionCapabilities.systemPrompt`.
  ///
  /// Enforces BOTH:
  /// 1. Live structured step updates via `polyglot_plan:update_plan`.
  /// 2. A strict `## Steps` numbered list format in Plan mode so Polyglot's
  ///    fallback plan parser never guesses from arbitrary prose.
  static const String planProtocolInstruction =
      'Polyglot Plan Protocol:\n'
      '1. For any multi-step task (3+ steps) and whenever you are in Plan mode, '
      'call the MCP tool `polyglot_plan:update_plan` with the full ordered `steps` '
      'array (`{ "title": "<concise imperative step>", "status": "pending" | '
      '"in_progress" | "completed" | "skipped" | "failed" }`) so the user sees live '
      'progress in Polyglot\'s Plan panel.\n'
      '2. Update `polyglot_plan:update_plan` as you move between steps (mark the '
      'active step `in_progress` and finished steps `completed`).\n'
      '3. When in Plan mode, ALWAYS call `polyglot_plan:update_plan` with all '
      'planned steps as `pending` BEFORE presenting your final plan, AND include '
      'a `## Steps` section in your proposed plan where each step is a single '
      'numbered line (`1. <concise imperative step>`).';

  static Map<String, Object?> get systemPromptAppend => <String, Object?>{
    'mode': 'append',
    'content': <Map<String, Object?>>[
      <String, Object?>{'type': 'text', 'text': planProtocolInstruction},
    ],
  };

  HttpServer? _server;
  String? _authToken;
  Future<void>? _starting;
  bool _closed = false;

  final Map<String, PlanUpdateCallback> _sessionHandlers = {};

  /// Whether the loopback HTTP server is currently running.
  bool get isRunning => _server != null && !_closed;

  /// Bound local port, or `null` if not started yet.
  int? get port => _server?.port;

  /// Lazily binds `127.0.0.1:0` and starts serving MCP requests.
  Future<void> ensureStarted() {
    if (_closed) return Future<void>.value();
    if (_server != null) return Future<void>.value();
    return _starting ??= _start();
  }

  Future<void> _start() async {
    try {
      final rng = Random.secure();
      final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
      _authToken = base64UrlEncode(bytes);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (_closed) {
        await server.close(force: true);
        return;
      }
      _server = server;
      server.listen(
        _handleHttpRequest,
        onError: (Object error) {
          debugPrint('PolyglotPlanMcpServer error: $error');
        },
      );
    } finally {
      _starting = null;
    }
  }

  /// Registers a session callback so `/mcp/<sessionId>` routes directly to it.
  void registerSession(String sessionId, PlanUpdateCallback onPlan) {
    if (_closed) return;
    _sessionHandlers[sessionId] = onPlan;
  }

  /// Removes a closed/disconnected session callback.
  void unregisterSession(String sessionId) {
    _sessionHandlers.remove(sessionId);
  }

  /// Builds the ACP `mcpServers` entry for [sessionId].
  /// Returns `null` if the server is not running yet.
  Map<String, Object?>? mcpServerConfigForSession(String sessionId) {
    final server = _server;
    final token = _authToken;
    if (server == null || token == null || _closed) return null;
    final encodedId = Uri.encodeComponent(sessionId);
    return <String, Object?>{
      'type': 'http',
      'name': serverName,
      'url': 'http://127.0.0.1:${server.port}/mcp/$encodedId',
      'headers': <Map<String, Object?>>[
        <String, Object?>{'name': 'Authorization', 'value': 'Bearer $token'},
      ],
    };
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    try {
      // Authenticate via per-launch random Bearer token
      final expectedAuth = 'Bearer $_authToken';
      final providedAuth = request.headers.value(HttpHeaders.authorizationHeader);
      if (providedAuth != expectedAuth) {
        request.response
          ..statusCode = HttpStatus.unauthorized
          ..write('Unauthorized');
        await request.response.close();
        return;
      }

      if (request.method == 'DELETE') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        return;
      }

      if (request.method != 'POST') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        await request.response.close();
        return;
      }

      final body = await utf8.decoder.bind(request).join();
      if (body.trim().isEmpty) {
        request.response.statusCode = HttpStatus.accepted;
        await request.response.close();
        return;
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map<Object?, Object?>) {
        await _writeJson(request.response, <String, Object?>{
          'jsonrpc': '2.0',
          'id': null,
          'error': <String, Object?>{
            'code': -32600,
            'message': 'Invalid Request',
          },
        });
        return;
      }

      final msg = decoded.cast<String, Object?>();
      final id = msg['id'];
      final method = msg['method'] as String?;

      // JSON-RPC notifications (e.g., `notifications/initialized`) have no `id`.
      if (id == null) {
        request.response.statusCode = HttpStatus.accepted;
        await request.response.close();
        return;
      }

      final segments = request.uri.pathSegments;
      final sessionId = segments.length >= 2 && segments[0] == 'mcp'
          ? Uri.decodeComponent(segments[1])
          : null;

      final response = _dispatchRpc(
        id: id,
        method: method,
        params: msg['params'] is Map<Object?, Object?>
            ? (msg['params']! as Map<Object?, Object?>).cast<String, Object?>()
            : const <String, Object?>{},
        sessionId: sessionId,
      );
      await _writeJson(request.response, response);
    } catch (error) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {
        // Ignore broken client socket.
      }
      debugPrint('PolyglotPlanMcpServer request failed: $error');
    }
  }

  Map<String, Object?> _dispatchRpc({
    required Object id,
    required String? method,
    required Map<String, Object?> params,
    required String? sessionId,
  }) {
    switch (method) {
      case 'initialize':
        final requestedVersion = params['protocolVersion'];
        return <String, Object?>{
          'jsonrpc': '2.0',
          'id': id,
          'result': <String, Object?>{
            'protocolVersion': requestedVersion is String
                ? requestedVersion
                : '2025-06-18',
            'capabilities': <String, Object?>{
              'tools': <String, Object?>{'listChanged': false},
            },
            'serverInfo': <String, Object?>{
              'name': serverName,
              'version': '1.0.0',
            },
          },
        };

      case 'ping':
        return <String, Object?>{
          'jsonrpc': '2.0',
          'id': id,
          'result': const <String, Object?>{},
        };

      case 'tools/list':
        return <String, Object?>{
          'jsonrpc': '2.0',
          'id': id,
          'result': <String, Object?>{
            'tools': <Map<String, Object?>>[
              <String, Object?>{
                'name': toolName,
                'description':
                    'Update the user-visible Polyglot execution plan checklist '
                    'for the current task. Always pass the full ordered list '
                    'of steps with their current status.',
                'annotations': <String, Object?>{
                  'readOnlyHint': true,
                  'destructiveHint': false,
                  'idempotentHint': true,
                  'openWorldHint': false,
                },
                'inputSchema': <String, Object?>{
                  'type': 'object',
                  'additionalProperties': false,
                  'properties': <String, Object?>{
                    'steps': <String, Object?>{
                      'type': 'array',
                      'description':
                          'Full ordered list of steps (typically 3 to 10 concise imperative items).',
                      'items': <String, Object?>{
                        'type': 'object',
                        'additionalProperties': false,
                        'properties': <String, Object?>{
                          'title': <String, Object?>{
                            'type': 'string',
                            'description':
                                'Concise imperative step title (2-8 words).',
                          },
                          'status': <String, Object?>{
                            'type': 'string',
                            'enum': const <String>[
                              'pending',
                              'in_progress',
                              'completed',
                              'skipped',
                              'failed',
                            ],
                          },
                        },
                        'required': const <String>['title', 'status'],
                      },
                    },
                  },
                  'required': const <String>['steps'],
                },
              },
            ],
          },
        };

      case 'tools/call':
        final name = params['name'] as String?;
        if (name != toolName) {
          return <String, Object?>{
            'jsonrpc': '2.0',
            'id': id,
            'result': <String, Object?>{
              'content': <Map<String, Object?>>[
                <String, Object?>{'type': 'text', 'text': 'Unknown tool: $name'},
              ],
              'isError': true,
            },
          };
        }
        final args = params['arguments'];
        final entries = parseStrictStepsPayload(args);
        if (entries == null) {
          return <String, Object?>{
            'jsonrpc': '2.0',
            'id': id,
            'result': <String, Object?>{
              'content': <Map<String, Object?>>[
                <String, Object?>{
                  'type': 'text',
                  'text':
                      'Invalid arguments: expected {"steps": [{"title": string, "status": "pending"|"in_progress"|"completed"|"skipped"|"failed"}]}.',
                },
              ],
              'isError': true,
            },
          };
        }
        if (sessionId != null) {
          _sessionHandlers[sessionId]?.call(entries);
        }
        final done = entries.where((e) => e.status == 'completed').length;
        return <String, Object?>{
          'jsonrpc': '2.0',
          'id': id,
          'result': <String, Object?>{
            'content': <Map<String, Object?>>[
              <String, Object?>{
                'type': 'text',
                'text':
                    'Plan updated ($done/${entries.length} completed).',
              },
            ],
            'isError': false,
          },
        };

      default:
        return <String, Object?>{
          'jsonrpc': '2.0',
          'id': id,
          'error': <String, Object?>{
            'code': -32601,
            'message': 'Method not found: $method',
          },
        };
    }
  }

  /// Strictly parses `{steps: [{title, status}, ...]}` into [PlanEntry] items.
  static List<PlanEntry>? parseStrictStepsPayload(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final rawSteps = raw['steps'];
    if (rawSteps is! List<Object?> || rawSteps.isEmpty) return null;

    final entries = <PlanEntry>[];
    for (final item in rawSteps) {
      if (item is! Map<Object?, Object?>) return null;
      final title = item['title'];
      if (title is! String || title.trim().isEmpty) return null;
      final rawStatus = item['status'];
      final normalized = (rawStatus is String ? rawStatus : 'pending')
          .toLowerCase()
          .trim();
      final status = switch (normalized) {
        'done' || 'completed' || 'complete' => 'completed',
        'in_progress' || 'inprogress' || 'running' || 'active' => 'in_progress',
        'skipped' || 'cancelled' || 'canceled' => 'skipped',
        'failed' || 'error' => 'failed',
        'pending' => 'pending',
        _ => 'pending',
      };
      entries.add(PlanEntry(content: title.trim(), status: status));
    }
    return entries.isEmpty ? null : List<PlanEntry>.unmodifiable(entries);
  }

  Future<void> _writeJson(
    HttpResponse response,
    Map<String, Object?> payload,
  ) async {
    response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(payload));
    await response.close();
  }

  /// Shuts down the local loopback HTTP server cleanly.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _sessionHandlers.clear();
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }
}
