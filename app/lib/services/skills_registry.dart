import 'dart:io';

import 'package:acp/acp.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../agents/agent_profile.dart';

/// Origin source where a [PolyglotSkill] was discovered.
enum SkillSource {
  workspace('workspace', 'Workspace', '.agents/skills', editable: true),
  polyglotHub('polyglot', 'Polyglot Hub', '~/.polyglot/skills', editable: true),
  agentsShared('agents', 'Shared (.agents)', '~/.agents/skills', editable: false),
  antigravity('antigravity', 'Antigravity', '~/.gemini/.../skills', editable: false),
  codex('codex', 'Codex', '~/.codex/skills', editable: false),
  grok('grok', 'Grok', '~/.grok/skills', editable: false),
  claude('claude', 'Claude', '~/.claude/skills', editable: false);

  const SkillSource(
    this.id,
    this.label,
    this.pathHint, {
    required this.editable,
  });

  final String id;
  final String label;
  final String pathHint;
  final bool editable;

  static SkillSource? fromId(String id) {
    for (final s in values) {
      if (s.id == id) return s;
    }
    return null;
  }
}

/// Execution tier selected by [SkillCompatibilityBridge] when invoking a skill
/// on a target ACP provider.
enum SkillCompatTier {
  /// Provider natively advertises `/<slug>` or `/$<slug>` — pass through as-is.
  nativePassThrough,

  /// Projected into `.agents/skills` (Tier 2) and natively discoverable.
  workspaceProjected,

  /// Provider does not natively advertise the skill — Polyglot injects the
  /// parsed `SKILL.md` with rewritten absolute asset paths + MCP notice.
  embeddedCompat,
}

/// Immutable parsed `SKILL.md` metadata and instructions managed by
/// [SkillsRegistry].
@immutable
final class PolyglotSkill {
  const PolyglotSkill({
    required this.slug,
    required this.name,
    required this.description,
    required this.source,
    required this.directoryPath,
    required this.skillFilePath,
    required this.body,
    required this.rawContent,
    this.requiredMcpHints = const [],
    this.tags = const [],
    this.alsoFoundIn = const [],
  });

  final String slug;
  final String name;
  final String description;
  final SkillSource source;
  final String directoryPath;
  final String skillFilePath;
  final String body;
  final String rawContent;
  final List<String> requiredMcpHints;
  final List<String> tags;
  final List<SkillSource> alsoFoundIn;

  bool get isInCanonicalHub =>
      source == SkillSource.polyglotHub ||
      alsoFoundIn.contains(SkillSource.polyglotHub);

  bool get isWorkspaceSkill => source == SkillSource.workspace;

  PolyglotSkill copyWith({List<SkillSource>? alsoFoundIn}) => PolyglotSkill(
    slug: slug,
    name: name,
    description: description,
    source: source,
    directoryPath: directoryPath,
    skillFilePath: skillFilePath,
    body: body,
    rawContent: rawContent,
    requiredMcpHints: requiredMcpHints,
    tags: tags,
    alsoFoundIn: alsoFoundIn ?? this.alsoFoundIn,
  );
}

/// Concrete routing plan produced by [SkillCompatibilityBridge] for running a
/// [PolyglotSkill] on the active provider.
@immutable
final class SkillInvocationPlan {
  const SkillInvocationPlan({
    required this.tier,
    required this.skill,
    required this.wirePrompt,
    required this.displayPrompt,
    this.compatNotice,
  });

  final SkillCompatTier tier;
  final PolyglotSkill skill;
  final String wirePrompt;
  final String displayPrompt;
  final String? compatNotice;
}

/// Pure-Dart 3-tier cross-provider skill compatibility layer.
///
/// - **Tier 1 (Native Pass-Through):** If the active provider advertises the
///   skill natively (`/<slug>` on Antigravity/Grok, `/$<slug>` on Codex),
///   forwards the native slash token verbatim.
/// - **Tier 2 (Canonical Projection):** Skills promoted into `~/.polyglot/skills`
///   and `~/.agents/skills` are automatically discovered by Open Agent Skills
///   compatible runtimes.
/// - **Tier 3 (Universal Embedded Injection):** When the active provider does
///   not advertise the skill natively, rewrites relative `references/` /
///   `scripts/` / `assets/` paths inside `SKILL.md` to absolute on-disk paths,
///   surfaces a gentle non-blocking notice if provider-specific MCP servers are
///   referenced, and injects structured `<polyglot_skill>` instructions ahead of
///   the user's task.
abstract final class SkillCompatibilityBridge {
  /// Finds the exact advertised command name if [advertisedCommands] already
  /// includes [slug] natively (matching `slug` or `$slug`).
  static String? findNativeCommandName(
    String slug,
    List<AvailableCommand> advertisedCommands,
  ) {
    final norm = _normalizeSlug(slug);
    for (final cmd in advertisedCommands) {
      final cleaned = _normalizeSlug(
        cmd.name.startsWith(r'$') ? cmd.name.substring(1) : cmd.name,
      );
      if (cleaned == norm) return cmd.name;
    }
    return null;
  }

  /// Resolves how to invoke [skill] with optional [userArgs] on the current
  /// provider (`providerKind` + `advertisedCommands`).
  static SkillInvocationPlan buildInvocation({
    required PolyglotSkill skill,
    required String userArgs,
    required AgentProviderKind providerKind,
    required List<AvailableCommand> advertisedCommands,
  }) {
    final trimmedArgs = userArgs.trim();
    final display = trimmedArgs.isEmpty
        ? '/${skill.slug}'
        : '/${skill.slug} $trimmedArgs';

    // Tier 1: Native pass-through if the active provider advertises this skill.
    final nativeCmd = findNativeCommandName(skill.slug, advertisedCommands);
    if (nativeCmd != null) {
      final wire = trimmedArgs.isEmpty ? '/$nativeCmd' : '/$nativeCmd $trimmedArgs';
      return SkillInvocationPlan(
        tier: SkillCompatTier.nativePassThrough,
        skill: skill,
        wirePrompt: wire,
        displayPrompt: display,
      );
    }

    // Tier 3: Universal embedded SKILL.md injection with rewritten local paths.
    final rewrittenBody = rewriteRelativeSkillPaths(
      skill.body,
      skill.directoryPath,
    );
    final noticeParts = <String>[
      'Running ${skill.source.label} skill "${skill.name}" via Polyglot Compat Layer.',
    ];
    if (skill.requiredMcpHints.isNotEmpty) {
      noticeParts.add(
        'Note: this skill references external tools/MCP (${skill.requiredMcpHints.join(', ')}); '
        'if unavailable on this provider, adapt using local shell/file tools.',
      );
    }
    final compatNotice = noticeParts.join(' ');

    final wireBuf = StringBuffer()
      ..writeln(
        '<polyglot_skill name="${skill.slug}" source="${skill.source.id}" '
        'directory="${skill.directoryPath.replaceAll('\\', '/')}">',
      )
      ..writeln(
        'Apply the following reusable skill instructions accurately to the user request below.',
      );
    if (skill.requiredMcpHints.isNotEmpty) {
      wireBuf.writeln(
        'Compatibility note: if referenced MCP tools (${skill.requiredMcpHints.join(', ')}) '
        'are not connected in this runtime, fall back gracefully to available workspace tools '
        'and mention any skipped capability concisely.',
      );
    }
    wireBuf
      ..writeln()
      ..writeln(rewrittenBody.trim())
      ..writeln('</polyglot_skill>')
      ..writeln();

    if (trimmedArgs.isNotEmpty) {
      wireBuf.write(trimmedArgs);
    } else {
      wireBuf.write(
        'Follow the "${skill.name}" skill instructions for the current workspace context.',
      );
    }

    return SkillInvocationPlan(
      tier: SkillCompatTier.embeddedCompat,
      skill: skill,
      wirePrompt: wireBuf.toString().trim(),
      displayPrompt: display,
      compatNotice: compatNotice,
    );
  }

  /// Rewrites relative Markdown & inline references to `references/`,
  /// `scripts/`, `assets/`, `templates/`, or `./` paths inside a `SKILL.md` body
  /// so any provider can locate sibling skill files regardless of `cwd`.
  static String rewriteRelativeSkillPaths(String body, String skillDir) {
    final normalizedDir = skillDir.replaceAll('\\', '/').replaceFirst(
      RegExp(r'/$'),
      '',
    );
    // 1. Markdown links: [label](references/foo.md) or [label](./scripts/run.py)
    var out = body.replaceAllMapped(
      RegExp(
        r'\]\(\s*(?:\./)?((?:references|scripts|assets|templates|examples)/[^)\s]+)\s*\)',
      ),
      (m) => ']($normalizedDir/${m.group(1)})',
    );
    // 2. Backtick code paths: `scripts/check.sh` or `references/guide.md`
    out = out.replaceAllMapped(
      RegExp(
        r'`(?:\./)?((?:references|scripts|assets|templates|examples)/[^`\s]+)`',
      ),
      (m) => '`$normalizedDir/${m.group(1)}`',
    );
    return out;
  }

  static String _normalizeSlug(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
      .replaceAll(RegExp(r'-{2,}'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
}

/// Centralized Cross-Provider Skills Hub managing canonical `~/.polyglot/skills`,
/// workspace `.agents/skills`, and opt-in read-only federation across installed
/// Antigravity, Codex, Grok, and Claude skill directories.
final class SkillsRegistry extends ChangeNotifier {
  SkillsRegistry({String? homeDirectoryOverride})
    : homeDirectoryOverride = homeDirectoryOverride?.trim();

  final String? homeDirectoryOverride;

  List<PolyglotSkill> _skills = const [];
  bool _loading = false;
  DateTime? _lastRefreshed;
  String? _lastWorkspacePath;
  Set<String> _disabledSourceIds = const {};

  List<PolyglotSkill> get skills => _skills;
  bool get isLoading => _loading;
  DateTime? get lastRefreshed => _lastRefreshed;
  Set<String> get disabledSourceIds => _disabledSourceIds;

  /// Resolves the user's home directory across Windows, macOS, and Linux.
  String get homeDirectory {
    final override = homeDirectoryOverride;
    if (override != null && override.isNotEmpty) return override;
    return Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
  }

  /// Canonical Polyglot Skills Hub directory (`~/.polyglot/skills`).
  String get canonicalHubDir => p.join(homeDirectory, '.polyglot', 'skills');

  /// Shared Open Agent Skills directory (`~/.agents/skills`).
  String get sharedAgentsSkillsDir => p.join(homeDirectory, '.agents', 'skills');

  /// Looks up a skill by slug (case-insensitive, tolerant of leading `/` or `$`).
  PolyglotSkill? bySlug(String rawSlug) {
    final cleaned = rawSlug
        .trim()
        .replaceFirst(RegExp(r'^/'), '')
        .replaceFirst(RegExp(r'^\$'), '')
        .toLowerCase();
    for (final s in _skills) {
      if (s.slug.toLowerCase() == cleaned) return s;
    }
    return null;
  }

  /// Scans canonical hub, workspace skills, and enabled federated provider
  /// directories without blocking the UI thread.
  Future<List<PolyglotSkill>> refresh({
    String? workspacePath,
    Set<String>? disabledSourceIds,
  }) async {
    _loading = true;
    _lastWorkspacePath = workspacePath ?? _lastWorkspacePath;
    if (disabledSourceIds != null) {
      _disabledSourceIds = Set<String>.unmodifiable(disabledSourceIds);
    }
    notifyListeners();

    try {
      final scanned = await _scanAllRoots(
        workspacePath: _lastWorkspacePath,
        disabledSources: _disabledSourceIds,
      );
      _skills = List<PolyglotSkill>.unmodifiable(scanned);
      _lastRefreshed = DateTime.now();
      return _skills;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Copies a read-only federated or workspace skill into `~/.polyglot/skills/`
  /// (and optionally mirrors it into `~/.agents/skills/` for Tier 2 native
  /// discovery by Open Agent Skills runtimes).
  Future<PolyglotSkill> promoteToHub(
    PolyglotSkill skill, {
    bool alsoProjectToAgents = true,
  }) async {
    final destDir = Directory(p.join(canonicalHubDir, skill.slug));
    await _copyDirectory(Directory(skill.directoryPath), destDir);

    if (alsoProjectToAgents) {
      final sharedDest = Directory(p.join(sharedAgentsSkillsDir, skill.slug));
      if (!sharedDest.existsSync()) {
        try {
          await _copyDirectory(Directory(skill.directoryPath), sharedDest);
        } catch (_) {
          // Best-effort Tier 2 mirror; canonical hub copy already succeeded.
        }
      }
    }

    await refresh();
    return bySlug(skill.slug) ?? skill;
  }

  /// Creates a new reusable `SKILL.md` inside `~/.polyglot/skills/<slug>/`
  /// (or `<workspace>/.agents/skills/<slug>/` when [workspaceScoped] is true).
  Future<PolyglotSkill> createSkill({
    required String rawSlug,
    required String description,
    required String instructions,
    bool workspaceScoped = false,
    String? workspacePath,
    bool alsoProjectToAgents = true,
  }) async {
    final slug = SkillCompatibilityBridge._normalizeSlug(rawSlug);
    if (slug.isEmpty) {
      throw const FormatException('Skill slug must contain letters or digits.');
    }
    final root = workspaceScoped &&
            workspacePath != null &&
            workspacePath.trim().isNotEmpty
        ? p.join(workspacePath, '.agents', 'skills')
        : canonicalHubDir;
    final dir = Directory(p.join(root, slug));
    await dir.create(recursive: true);

    final safeDesc = description.trim().replaceAll('\n', ' ');
    final md = StringBuffer()
      ..writeln('---')
      ..writeln('name: $slug')
      ..writeln('description: $safeDesc')
      ..writeln('---')
      ..writeln()
      ..writeln('# $slug')
      ..writeln()
      ..writeln(instructions.trim());
    final file = File(p.join(dir.path, 'SKILL.md'));
    await file.writeAsString(md.toString(), flush: true);

    if (!workspaceScoped && alsoProjectToAgents) {
      try {
        final sharedDir = Directory(p.join(sharedAgentsSkillsDir, slug));
        await sharedDir.create(recursive: true);
        await File(p.join(sharedDir.path, 'SKILL.md'))
            .writeAsString(md.toString(), flush: true);
      } catch (_) {}
    }

    await refresh(workspacePath: workspacePath ?? _lastWorkspacePath);
    return bySlug(slug)!;
  }

  /// Safely deletes a user-owned skill from `~/.polyglot/skills` or
  /// `<workspace>/.agents/skills` (plus any Tier-2 mirror in `~/.agents/skills`
  /// when deleting from the canonical Polyglot Hub). Never deletes read-only
  /// federated provider directories.
  Future<bool> deleteEditableSkill(PolyglotSkill skill) async {
    if (!skill.source.editable) return false;
    final dir = Directory(skill.directoryPath);
    if (!await dir.exists()) return false;
    await dir.delete(recursive: true);

    if (skill.source == SkillSource.polyglotHub) {
      final sharedMirror = Directory(p.join(sharedAgentsSkillsDir, skill.slug));
      if (await sharedMirror.exists()) {
        try {
          await sharedMirror.delete(recursive: true);
        } catch (_) {}
      }
    }
    await refresh();
    return true;
  }

  /// Parses a single `SKILL.md` file into a [PolyglotSkill] (exposed for unit
  /// testing and direct inspection).
  static PolyglotSkill? parseSkillFile(
    File skillFile, {
    required SkillSource source,
  }) {
    if (!skillFile.existsSync()) return null;
    final raw = skillFile.readAsStringSync();
    final dirPath = p.dirname(skillFile.path);
    final folderSlug = SkillCompatibilityBridge._normalizeSlug(
      p.basename(dirPath),
    );

    final parsed = _splitFrontmatter(raw);
    final fmName = parsed.frontmatter['name']?.trim();
    final slug = SkillCompatibilityBridge._normalizeSlug(
      (fmName != null && fmName.isNotEmpty) ? fmName : folderSlug,
    );
    if (slug.isEmpty) return null;

    final name = (fmName != null && fmName.isNotEmpty) ? fmName : slug;
    var desc = parsed.frontmatter['description']?.trim() ?? '';
    if (desc.isEmpty) {
      desc = _extractFirstSummaryLine(parsed.body);
    }
    if (desc.isEmpty) {
      desc = 'Reusable skill from ${source.label}';
    }

    final tags = <String>[];
    final rawTags = parsed.frontmatter['tags'];
    if (rawTags != null && rawTags.isNotEmpty) {
      for (final token in rawTags.replaceAll('[', '').replaceAll(']', '').split(',')) {
        final clean = token.trim().replaceAll('"', '').replaceAll("'", '');
        if (clean.isNotEmpty) tags.add(clean);
      }
    }

    final mcpHints = _detectMcpHints(parsed.body);

    return PolyglotSkill(
      slug: slug,
      name: name,
      description: desc,
      source: source,
      directoryPath: dirPath,
      skillFilePath: skillFile.path,
      body: parsed.body,
      rawContent: raw,
      requiredMcpHints: List<String>.unmodifiable(mcpHints),
      tags: List<String>.unmodifiable(tags),
    );
  }

  Future<List<PolyglotSkill>> _scanAllRoots({
    required String? workspacePath,
    required Set<String> disabledSources,
  }) async {
    final orderedRoots = <(SkillSource, List<String>)>[
      if (workspacePath != null && workspacePath.trim().isNotEmpty)
        (SkillSource.workspace, [p.join(workspacePath, '.agents', 'skills')]),
      (SkillSource.polyglotHub, [canonicalHubDir]),
      (SkillSource.agentsShared, [sharedAgentsSkillsDir]),
      (SkillSource.antigravity, [
        p.join(homeDirectory, '.gemini', 'antigravity', 'skills'),
        p.join(homeDirectory, '.gemini', 'antigravity', 'builtin', 'skills'),
        ..._antigravityPluginSkillRoots(),
      ]),
      (SkillSource.codex, [p.join(homeDirectory, '.codex', 'skills')]),
      (SkillSource.grok, [p.join(homeDirectory, '.grok', 'skills')]),
      (SkillSource.claude, [p.join(homeDirectory, '.claude', 'skills')]),
    ];

    final bySlug = <String, PolyglotSkill>{};

    for (final (source, roots) in orderedRoots) {
      if (disabledSources.contains(source.id)) continue;
      for (final rootPath in roots) {
        final rootDir = Directory(rootPath);
        if (!await rootDir.exists()) continue;
        try {
          await for (final entity in rootDir.list(followLinks: false)) {
            if (entity is! Directory) continue;
            final skillMd = File(p.join(entity.path, 'SKILL.md'));
            if (!skillMd.existsSync()) continue;
            final parsed = parseSkillFile(skillMd, source: source);
            if (parsed == null) continue;
            final existing = bySlug[parsed.slug];
            if (existing == null) {
              bySlug[parsed.slug] = parsed;
            } else if (existing.source != source &&
                !existing.alsoFoundIn.contains(source)) {
              bySlug[parsed.slug] = existing.copyWith(
                alsoFoundIn: List<SkillSource>.unmodifiable([
                  ...existing.alsoFoundIn,
                  source,
                ]),
              );
            }
          }
        } catch (_) {
          // Ignore unreadable or permission-restricted directories.
        }
      }
    }

    final result = bySlug.values.toList(growable: false)
      ..sort((a, b) {
        final srcCmp = a.source.index.compareTo(b.source.index);
        if (srcCmp != 0) return srcCmp;
        return a.slug.compareTo(b.slug);
      });
    return result;
  }

  List<String> _antigravityPluginSkillRoots() {
    final pluginsRoot = Directory(
      p.join(homeDirectory, '.gemini', 'config', 'plugins'),
    );
    if (!pluginsRoot.existsSync()) return const [];
    final dirs = <String>[];
    try {
      for (final entity in pluginsRoot.listSync(followLinks: false)) {
        if (entity is Directory) {
          final skillsDir = p.join(entity.path, 'skills');
          if (Directory(skillsDir).existsSync()) {
            dirs.add(skillsDir);
          }
        }
      }
    } catch (_) {}
    return dirs;
  }

  static Future<void> _copyDirectory(Directory source, Directory dest) async {
    if (!await source.exists()) return;
    await dest.create(recursive: true);
    await for (final entity in source.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is File) {
        await entity.copy(p.join(dest.path, name));
      } else if (entity is Directory) {
        await _copyDirectory(entity, Directory(p.join(dest.path, name)));
      }
    }
  }

  static ({Map<String, String> frontmatter, String body}) _splitFrontmatter(
    String raw,
  ) {
    final normalized = raw.replaceAll('\r\n', '\n');
    if (!normalized.startsWith('---\n')) {
      return (frontmatter: const {}, body: normalized);
    }
    final closeIdx = normalized.indexOf('\n---', 4);
    if (closeIdx < 0) {
      return (frontmatter: const {}, body: normalized);
    }
    final fmBlock = normalized.substring(4, closeIdx);
    var bodyStart = closeIdx + 4;
    if (bodyStart < normalized.length && normalized[bodyStart] == '\n') {
      bodyStart++;
    }
    final body = normalized.substring(bodyStart).trimLeft();

    final map = <String, String>{};
    String? currentKey;
    final currentVal = StringBuffer();

    void flushKey() {
      if (currentKey != null) {
        map[currentKey!] = currentVal
            .toString()
            .trim()
            .replaceAll(RegExp(r'^["\x27]|["\x27]$'), '');
        currentKey = null;
        currentVal.clear();
      }
    }

    for (final line in fmBlock.split('\n')) {
      final kv = RegExp(r'^([A-Za-z0-9_-]+):\s*(.*)$').firstMatch(line);
      if (kv != null) {
        flushKey();
        currentKey = kv.group(1)!.toLowerCase();
        final v = kv.group(2)!.trim();
        if (v != '|' && v != '>' && v != '|-' && v != '>-') {
          currentVal.write(v);
        }
      } else if (currentKey != null &&
          (line.startsWith('  ') || line.startsWith('\t'))) {
        if (currentVal.isNotEmpty) currentVal.write(' ');
        currentVal.write(line.trim());
      }
    }
    flushKey();
    return (frontmatter: map, body: body);
  }

  static String _extractFirstSummaryLine(String body) {
    for (final line in body.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('#') ||
          trimmed.startsWith('```') ||
          trimmed.startsWith('---')) {
        continue;
      }
      return trimmed.length > 140 ? '${trimmed.substring(0, 137)}…' : trimmed;
    }
    return '';
  }

  static List<String> _detectMcpHints(String body) {
    final hints = <String>{};
    for (final m in RegExp(r'\b(mcp_[a-z0-9_-]+)\b', caseSensitive: false)
        .allMatches(body)) {
      hints.add(m.group(1)!);
    }
    final lower = body.toLowerCase();
    if (lower.contains('chrome devtools mcp') ||
        lower.contains('chrome-devtools')) {
      hints.add('chrome-devtools MCP');
    }
    if (lower.contains('figma mcp') || lower.contains('use_figma')) {
      hints.add('Figma MCP');
    }
    if (lower.contains('dart mcp') || lower.contains('flutter_driver_command')) {
      hints.add('Dart/Flutter MCP');
    }
    return hints.take(4).toList(growable: false);
  }
}
