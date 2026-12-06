import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp/acp.dart';
import 'package:path/path.dart' as p;

import '../infra/app_paths.dart';
import '../infra/log_buffer.dart';
import '../infra/process_runner.dart';
import 'agent_connection.dart';
import 'agent_detector.dart';
import 'agent_profile.dart';
import 'agent_quota.dart';
import 'composer_attachment.dart';

/// Normalized configuration slots exposed across heterogeneous ACP agents.
enum AgentConfigSlot {
  model,
  thoughtLevel,
  speed,
  mode,
  collaborationMode,
}

/// Cached, schema-driven capability snapshot for one ACP agent provider.
///
/// Persisted in SQLite (`agent_capabilities_cache`) so Polyglot renders exact
/// models, lunar effort scales, modes, and slash commands immediately on launch
/// at `~0%` idle CPU before spawning any child process.
final class AgentCapabilityProfile {
  const AgentCapabilityProfile({
    required this.agentId,
    this.agentName,
    this.agentVersion,
    this.tierLabel,
    this.capabilities = const AgentCapabilities(),
    this.configOptions = const [],
    this.authMethods = const [],
    this.commands = const [],
    this.updatedAt,
  });

  factory AgentCapabilityProfile.fromJson(Map<String, Object?> json) {
    final capsRaw = json['capabilities'];
    final caps = capsRaw is Map<Object?, Object?>
        ? AgentCapabilities.fromJson(capsRaw.cast<String, Object?>())
        : const AgentCapabilities();

    final cfgRaw = json['configOptions'];
    final cfg = cfgRaw is List<Object?>
        ? cfgRaw
              .whereType<Map<Object?, Object?>>()
              .map((m) => ConfigOption.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
        : const <ConfigOption>[];

    final authRaw = json['authMethods'];
    final auth = authRaw is List<Object?>
        ? authRaw
              .whereType<Map<Object?, Object?>>()
              .map((m) => AuthMethod.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
        : const <AuthMethod>[];

    final cmdsRaw = json['commands'];
    final cmds = cmdsRaw is List<Object?>
        ? cmdsRaw
              .whereType<Map<Object?, Object?>>()
              .map((m) => AvailableCommand.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
        : const <AvailableCommand>[];

    final updatedMs = json['updatedAtMs'];
    return AgentCapabilityProfile(
      agentId: (json['agentId'] as String?) ?? '',
      agentName: json['agentName'] as String?,
      agentVersion: json['agentVersion'] as String?,
      tierLabel: json['tierLabel'] as String?,
      capabilities: caps,
      configOptions: List<ConfigOption>.unmodifiable(cfg),
      authMethods: List<AuthMethod>.unmodifiable(auth),
      commands: List<AvailableCommand>.unmodifiable(cmds),
      updatedAt: updatedMs is int
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs)
          : null,
    );
  }

  final String agentId;
  final String? agentName;
  final String? agentVersion;
  final String? tierLabel;
  final AgentCapabilities capabilities;
  final List<ConfigOption> configOptions;
  final List<AuthMethod> authMethods;
  final List<AvailableCommand> commands;
  final DateTime? updatedAt;

  ConfigOption? optionForSlot(AgentConfigSlot slot) =>
      AgentAdapter.findOptionForSlot(configOptions, slot);

  int get modelCount => optionForSlot(AgentConfigSlot.model)?.options.length ?? 0;

  int get effortLevelCount =>
      optionForSlot(AgentConfigSlot.thoughtLevel)?.options.length ?? 0;

  bool get hasSpeedMode => optionForSlot(AgentConfigSlot.speed) != null;

  bool get hasCollaborationMode =>
      optionForSlot(AgentConfigSlot.collaborationMode) != null;

  AgentCapabilityProfile copyWith({
    String? agentName,
    String? agentVersion,
    String? tierLabel,
    AgentCapabilities? capabilities,
    List<ConfigOption>? configOptions,
    List<AuthMethod>? authMethods,
    List<AvailableCommand>? commands,
    DateTime? updatedAt,
  }) => AgentCapabilityProfile(
    agentId: agentId,
    agentName: agentName ?? this.agentName,
    agentVersion: agentVersion ?? this.agentVersion,
    tierLabel: tierLabel ?? this.tierLabel,
    capabilities: capabilities ?? this.capabilities,
    configOptions: configOptions ?? this.configOptions,
    authMethods: authMethods ?? this.authMethods,
    commands: commands ?? this.commands,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'agentId': agentId,
    'agentName': ?agentName,
    'agentVersion': ?agentVersion,
    'tierLabel': ?tierLabel,
    'capabilities': capabilities.toJson(),
    'configOptions': configOptions.map((o) => o.toJson()).toList(growable: false),
    'authMethods': authMethods.map((a) => a.toJson()).toList(growable: false),
    'commands': commands.map((c) => c.toJson()).toList(growable: false),
    if (updatedAt != null) 'updatedAtMs': updatedAt!.millisecondsSinceEpoch,
  };
}

/// Live handshake probe result used by the Custom ACP Profile Editor.
final class AgentHandshakeResult {
  const AgentHandshakeResult({
    required this.success,
    this.protocolVersion,
    this.agentName,
    this.agentVersion,
    this.loadSession = false,
    this.configOptionCount = 0,
    this.capabilityProfile,
    this.errorMessage,
  });

  final bool success;
  final int? protocolVersion;
  final String? agentName;
  final String? agentVersion;
  final bool loadSession;
  final int configOptionCount;
  final AgentCapabilityProfile? capabilityProfile;
  final String? errorMessage;
}

/// Unification contract for plugging any ACP-supported agent client into Polyglot.
///
/// Built-in adapters ([AntigravityAgentAdapter], [CodexAgentAdapter]) and the
/// universal [GenericAcpAgentAdapter] normalize discovery, auth, capabilities,
/// tier metadata, configOption slot resolution, and multimodal prompt blocks.
abstract class AgentAdapter {
  const AgentAdapter(this.profile);

  final AgentProfile profile;

  String get id => profile.id;
  String get name => profile.name;
  AgentProviderKind get providerKind => profile.providerKind;
  bool get isBuiltIn => profile.isBuiltIn;

  /// Probes installation, version, and local auth readiness.
  Future<AgentDetectionResult> detect(
    ProcessRunner runner, {
    String? executableOverride,
    bool checkAuth = true,
  });

  /// Launches the ACP server and completes `initialize`.
  Future<AgentConnection> connect(
    ProcessRunner runner, {
    required String workingDirectory,
    String? executableOverride,
    LogBuffer? logBuffer,
    PermissionRequestHandler? onPermissionRequest,
    ElicitationRequestHandler? onElicitationRequest,
  }) => AgentConnection.connect(
    profile: profile,
    processRunner: runner,
    workingDirectory: workingDirectory,
    executableOverride: executableOverride,
    logBuffer: logBuffer,
    onPermissionRequest: onPermissionRequest,
    onElicitationRequest: onElicitationRequest,
    initializeTimeout: connectTimeout,
  );

  /// Startup handshake timeout (npx-backed agents allow extra time for warm-up).
  Duration get connectTimeout => const Duration(seconds: 25);

  /// Whether this provider supports querying account-level rolling rate-limit
  /// windows (e.g., 5-hour and weekly subscription quotas).
  bool get supportsSubscriptionQuota => false;

  /// Fetches the live subscription quota snapshot for this provider, or `null`
  /// if unsupported. Implementations should consume zero LLM tokens.
  Future<AgentQuotaSnapshot?> fetchUsageQuota(
    ProcessRunner runner, {
    String? executableOverride,
    String? workingDirectory,
    String? tierLabel,
    LogBuffer? logBuffer,
  }) async => null;

  /// Extracts subscription/account tier label when advertised by this agent.
  String? extractTierLabel({
    InitializeResult? initResult,
    SessionNewResult? sessionResult,
    AgentDetectionResult? detection,
  }) => sessionResult?.tierName ?? detection?.tierLabel;

  /// Converts user prompt text + uniform attachments into ACP [ContentBlock]s.
  Future<List<ContentBlock>> buildPromptBlocks({
    required String text,
    required List<ComposerAttachment> attachments,
    required PromptCapabilities capabilities,
  }) async {
    final blocks = <ContentBlock>[];
    final contextNotes = <String>[];

    for (final att in attachments) {
      switch (att.kind) {
        case ComposerAttachmentKind.image:
          var bytes = att.bytes;
          if (bytes == null && att.path != null) {
            try {
              final f = File(att.path!);
              if (await f.exists()) {
                bytes = await f.readAsBytes();
              }
            } catch (_) {
              // Unreadable image path; fall back to text note below.
            }
          }
          if (bytes != null && capabilities.image) {
            blocks.add(
              ImageContent(
                data: base64Encode(bytes),
                mimeType: att.mimeType ?? 'image/png',
                uri: att.path != null ? Uri.file(att.path!).toString() : null,
              ),
            );
          } else {
            contextNotes.add('[Attached image: ${att.displayName}]');
          }
        case ComposerAttachmentKind.file:
          final path = att.path;
          if (path == null) continue;
          final uri = Uri.file(path).toString();
          String? inlineText;
          try {
            final f = File(path);
            if (await f.exists()) {
              final len = await f.length();
              if (len <= 120 * 1024) {
                inlineText = await f.readAsString();
              }
            }
          } catch (_) {
            // Binary or unreadable file: fall back to resource link.
          }
          if (capabilities.embeddedContext && inlineText != null) {
            blocks.add(
              EmbeddedResourceContent(uri: uri, text: inlineText),
            );
          } else {
            blocks.add(
              ResourceLinkContent(
                uri: uri,
                name: att.relativePath ?? att.displayName,
                size: att.byteSize,
              ),
            );
          }
        case ComposerAttachmentKind.folder:
          final path = att.path;
          if (path == null) continue;
          blocks.add(
            ResourceLinkContent(
              uri: Uri.file(path).toString(),
              name: att.relativePath ?? att.displayName,
              description: 'Workspace folder reference',
            ),
          );
      }
    }

    final finalText = contextNotes.isEmpty
        ? text
        : '${contextNotes.join('\n')}\n\n$text';
    blocks.insert(0, TextContent(finalText));
    return List<ContentBlock>.unmodifiable(blocks);
  }

  /// Resolves a normalized [AgentConfigSlot] against raw ACP [configOptions].
  static ConfigOption? findOptionForSlot(
    List<ConfigOption> options,
    AgentConfigSlot slot,
  ) {
    for (final opt in options) {
      final cat = opt.category?.toLowerCase().trim() ?? '';
      final id = opt.id.toLowerCase().trim();
      final matches = switch (slot) {
        AgentConfigSlot.model => cat == 'model' || id == 'model',
        AgentConfigSlot.thoughtLevel =>
          cat == 'thought_level' ||
              id == 'thought_level' ||
              id == 'reasoning_effort' ||
              id == 'thinking_level',
        AgentConfigSlot.speed =>
          cat == 'speed' || id == 'fast-mode' || id == 'fast_mode' || id == 'speed',
        AgentConfigSlot.mode => cat == 'mode' || id == 'mode',
        AgentConfigSlot.collaborationMode =>
          cat == 'collaboration_mode' ||
              id == 'collaboration_mode' ||
              cat == '_collaboration_mode',
      };
      if (matches) return opt;
    }
    return null;
  }
}

/// Built-in adapter for Google Antigravity (`agy acp`).
final class AntigravityAgentAdapter extends AgentAdapter {
  const AntigravityAgentAdapter(super.profile);

  @override
  bool get supportsSubscriptionQuota => true;

  @override
  Future<AgentDetectionResult> detect(
    ProcessRunner runner, {
    String? executableOverride,
    bool checkAuth = true,
  }) async {
    final detector = AgentDetector(processRunner: runner);
    return detector.detect(
      profile,
      executableOverride: executableOverride,
      checkAuth: checkAuth,
    );
  }

  @override
  Future<AgentQuotaSnapshot?> fetchUsageQuota(
    ProcessRunner runner, {
    String? executableOverride,
    String? workingDirectory,
    String? tierLabel,
    LogBuffer? logBuffer,
  }) async {
    final override = executableOverride?.trim();
    final commandToFind = (override != null && override.isNotEmpty)
        ? override
        : profile.command;
    final resolved = await runner.findExecutable(
      commandToFind,
      extraSearchPaths: profile.fallbackSearchPaths,
    );
    if (resolved == null) {
      throw StateError('Antigravity CLI ("$commandToFind") was not found.');
    }
    final out = await runner.run(
      resolved,
      const ['usage', '--json'],
      timeout: const Duration(seconds: 20),
    );
    final parsed = AgentQuotaSnapshot.parseAgyUsageJson(
      out.stdout,
      agentId: id,
      tierLabel: tierLabel,
    );
    if (parsed != null) return parsed;

    final combined = '${out.stderr}\n${out.stdout}'.toLowerCase();
    if (combined.contains('auth') ||
        combined.contains('login') ||
        combined.contains('sign in') ||
        combined.contains('unauthorized')) {
      throw StateError('Sign in to Antigravity to view subscription limits.');
    }
    throw StateError(
      out.succeeded
          ? 'Antigravity did not return quota windows.'
          : 'Failed to read Antigravity usage (exit ${out.exitCode}).',
    );
  }
}

/// Built-in adapter for OpenAI Codex (`@agentclientprotocol/codex-acp`).
final class CodexAgentAdapter extends AgentAdapter {
  const CodexAgentAdapter(super.profile, {this.environment});

  final Map<String, String>? environment;

  @override
  Duration get connectTimeout => const Duration(seconds: 40);

  @override
  bool get supportsSubscriptionQuota => true;

  @override
  Future<AgentQuotaSnapshot?> fetchUsageQuota(
    ProcessRunner runner, {
    String? executableOverride,
    String? workingDirectory,
    String? tierLabel,
    LogBuffer? logBuffer,
  }) async {
    // Always run the zero-token `/status` query inside an isolated scratch dir
    // (or caller-provided dir) so it works cleanly in folderless sessions too.
    String effectiveDir;
    final trimmedDir = workingDirectory?.trim();
    if (trimmedDir != null &&
        trimmedDir.isNotEmpty &&
        await Directory(trimmedDir).exists()) {
      effectiveDir = trimmedDir;
    } else {
      final scratch = AppPaths.resolve(
        environment: environment,
      ).scratchWorkspaceDirPath;
      await Directory(scratch).create(recursive: true);
      effectiveDir = scratch;
    }

    AgentConnection? conn;
    StreamSubscription<SessionUpdateEvent>? sub;
    try {
      conn = await connect(
        runner,
        workingDirectory: effectiveDir,
        executableOverride: executableOverride,
        logBuffer: logBuffer,
      );
      final buffer = StringBuffer();
      sub = conn.client.updates.listen((event) {
        final update = event.update;
        if (update is AgentMessageChunkUpdate) {
          final content = update.content;
          if (content is TextContent) {
            buffer.write(content.text);
          }
        }
      });

      final session = await conn.client
          .newSession(cwd: effectiveDir)
          .timeout(const Duration(seconds: 25));

      await conn.client
          .prompt(
            sessionId: session.sessionId,
            prompt: const [TextContent('/status')],
          )
          .timeout(const Duration(seconds: 25));

      final reply = buffer.toString().trim();
      final parsed = AgentQuotaSnapshot.parseCodexStatusMarkdown(
        reply,
        agentId: id,
        fallbackTierLabel: tierLabel,
      );
      if (parsed != null) return parsed;
      throw StateError(
        reply.isEmpty
            ? 'Codex did not return quota limits.'
            : 'Quota limits are unavailable for this Codex account (e.g., API key billing).',
      );
    } finally {
      await sub?.cancel();
      await conn?.disconnect();
    }
  }

  @override
  Future<AgentDetectionResult> detect(
    ProcessRunner runner, {
    String? executableOverride,
    bool checkAuth = true,
  }) async {
    final override = executableOverride?.trim();
    final commandToFind = (override != null && override.isNotEmpty)
        ? override
        : profile.command;
    final resolvedPath = await runner.findExecutable(
      commandToFind,
      extraSearchPaths: profile.fallbackSearchPaths,
    );
    if (resolvedPath == null) {
      return AgentDetectionResult(
        profile: profile,
        installed: false,
        authStatus: AgentAuthStatus.unknown,
        statusDetail: 'Node.js / npx not found on PATH.',
        fixHint: 'Install Node.js (npx) or set a local codex-acp binary in Settings.',
      );
    }

    final env = environment ?? Platform.environment;
    final localAuth = await _inspectLocalCodexAuth(env);
    return AgentDetectionResult(
      profile: profile,
      installed: true,
      resolvedPath: resolvedPath,
      authStatus: localAuth.status,
      tierLabel: localAuth.tierLabel,
      statusDetail: localAuth.detail,
      fixHint: localAuth.status == AgentAuthStatus.notSignedIn
          ? 'Sign in via Settings → Agents or run "codex login".'
          : null,
    );
  }

  Future<_CodexLocalAuthInfo> _inspectLocalCodexAuth(
    Map<String, String> env,
  ) async {
    final apiKey = env['OPENAI_API_KEY'] ?? profile.env['OPENAI_API_KEY'];
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      return const _CodexLocalAuthInfo(
        status: AgentAuthStatus.signedIn,
        tierLabel: 'API Key',
        detail: 'OPENAI_API_KEY configured',
      );
    }

    final home = AppPaths.userHomeDir(environment: env);
    if (home != null) {
      final authFile = File(p.join(home, '.codex', 'auth.json'));
      try {
        if (await authFile.exists()) {
          final raw = await authFile.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map<Object?, Object?>) {
            final tokens = decoded['tokens'];
            final hasTokens = tokens is Map && tokens.isNotEmpty;
            final hasKey =
                decoded['OPENAI_API_KEY'] is String &&
                (decoded['OPENAI_API_KEY']! as String).trim().isNotEmpty;
            if (hasTokens) {
              final plan = _extractCodexPlanFromAuth(decoded);
              return _CodexLocalAuthInfo(
                status: AgentAuthStatus.signedIn,
                tierLabel: plan ?? 'ChatGPT Plus',
                detail: 'Signed in via ~/.codex',
              );
            }
            if (hasKey) {
              return const _CodexLocalAuthInfo(
                status: AgentAuthStatus.signedIn,
                tierLabel: 'API Key',
                detail: 'Signed in via ~/.codex',
              );
            }
          }
        }
      } catch (_) {
        // Ignore unreadable auth file; ACP authenticate handles login cleanly.
      }
    }

    return const _CodexLocalAuthInfo(
      status: AgentAuthStatus.notSignedIn,
      detail: 'Not signed in',
    );
  }

  static String? _extractCodexPlanFromAuth(Map<Object?, Object?> auth) {
    final rawMode = auth['auth_mode']?.toString().toLowerCase();
    final tokens = auth['tokens'];
    if (tokens is Map<Object?, Object?>) {
      final idToken = tokens['id_token'];
      if (idToken is String) {
        final parts = idToken.split('.');
        if (parts.length >= 2) {
          try {
            final normalized = base64Url.normalize(parts[1]);
            final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
            if (payload is Map<Object?, Object?>) {
              final authClaim = payload['https://api.openai.com/auth'];
              if (authClaim is Map<Object?, Object?>) {
                final plan = authClaim['chatgpt_plan_type']?.toString().trim();
                if (plan != null && plan.isNotEmpty) {
                  final pretty =
                      '${plan[0].toUpperCase()}${plan.substring(1).toLowerCase()}';
                  return 'ChatGPT $pretty';
                }
              }
            }
          } catch (_) {
            // Fall through cleanly if JWT payload differs.
          }
        }
      }
    }
    if (rawMode == 'chatgpt') return 'ChatGPT Plus';
    return null;
  }
}

final class _CodexLocalAuthInfo {
  const _CodexLocalAuthInfo({
    required this.status,
    this.tierLabel,
    this.detail,
  });

  final AgentAuthStatus status;
  final String? tierLabel;
  final String? detail;
}

/// Universal adapter for any user-added custom stdio JSON-RPC 2.0 ACP server.
final class GenericAcpAgentAdapter extends AgentAdapter {
  const GenericAcpAgentAdapter(super.profile);

  @override
  Future<AgentDetectionResult> detect(
    ProcessRunner runner, {
    String? executableOverride,
    bool checkAuth = true,
  }) async {
    final detector = AgentDetector(processRunner: runner);
    return detector.detect(
      profile,
      executableOverride: executableOverride,
      checkAuth: false,
    );
  }
}

/// Factory resolving the appropriate [AgentAdapter] for any [AgentProfile].
abstract final class AgentAdapterFactory {
  static AgentAdapter forProfile(
    AgentProfile profile, {
    Map<String, String>? environment,
  }) => switch (profile.providerKind) {
    AgentProviderKind.antigravity => AntigravityAgentAdapter(profile),
    AgentProviderKind.codex => CodexAgentAdapter(
      profile,
      environment: environment,
    ),
    AgentProviderKind.custom => GenericAcpAgentAdapter(profile),
  };
}
