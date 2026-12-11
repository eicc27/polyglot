import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../infra/hub_protocol.dart';
import '../../../l10n/l10n.dart';
import '../../../services/app_settings.dart';
import '../../../services/hub_relay_service.dart';
import '../../design/polyglot_theme.dart';
import 'settings_primitives.dart';

/// Settings tab for pairing with a self-hosted `polyglot-server` Relay Hub
/// (M6.1 C2C), sharing this desktop as a Node, and inspecting/controlling
/// live remote peer sessions.
final class RelaySettingsTab extends StatefulWidget {
  const RelaySettingsTab({
    super.key,
    required this.settingsService,
    required this.hubRelayService,
    this.onOpenRemoteSession,
    this.onCreateRemoteSession,
  });

  final SettingsService settingsService;
  final HubRelayService hubRelayService;
  final void Function(String nodeId, String sessionId)? onOpenRemoteSession;
  final Future<void> Function(
    String nodeId, {
    String? projectId,
    String? workspacePath,
  })?
  onCreateRemoteSession;

  @override
  State<RelaySettingsTab> createState() => _RelaySettingsTabState();
}

final class _RelaySettingsTabState extends State<RelaySettingsTab> {
  late final TextEditingController _serverUrlController;
  late final TextEditingController _pairingCodeController;
  late final TextEditingController _deviceNameController;
  late Listenable _mergedListenable;

  bool _busy = false;
  String? _notice;
  SettingsTone _noticeTone = SettingsTone.accent;
  HubPairingCodeResponse? _mintedCode;

  @override
  void initState() {
    super.initState();
    final settings = widget.settingsService.settings;
    _serverUrlController = TextEditingController(
      text: settings.hubRelayUrl.isNotEmpty
          ? settings.hubRelayUrl
          : 'http://127.0.0.1:8787',
    );
    _pairingCodeController = TextEditingController();
    _deviceNameController = TextEditingController(
      text: settings.hubRelayDeviceName,
    );
    _rebuildMergedListenable();
  }

  void _rebuildMergedListenable() {
    _mergedListenable = Listenable.merge([
      widget.settingsService,
      widget.hubRelayService,
    ]);
  }

  @override
  void didUpdateWidget(covariant RelaySettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settingsService != widget.settingsService ||
        oldWidget.hubRelayService != widget.hubRelayService) {
      _rebuildMergedListenable();
    }
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    _pairingCodeController.dispose();
    _deviceNameController.dispose();
    super.dispose();
  }

  Future<void> _testHealth() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final health = await widget.hubRelayService.testConnection(
        _serverUrlController.text,
      );
      if (!mounted) return;
      final l10n = context.l10n;
      setState(() {
        _noticeTone = SettingsTone.success;
        _notice = l10n.relayHealthOk(
          health.version.isNotEmpty ? health.version : 'ok',
          health.protocolVersion,
          health.onlineNodes,
        );
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _noticeTone = SettingsTone.danger;
        _notice = err.toString();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pairAndConnect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final paired = await widget.hubRelayService.pairWithCode(
        serverUrl: _serverUrlController.text,
        pairingCode: _pairingCodeController.text,
        deviceName: _deviceNameController.text,
      );
      if (!mounted) return;
      _pairingCodeController.clear();
      if (_deviceNameController.text.trim().isEmpty) {
        _deviceNameController.text = paired.deviceName;
      }
      final l10n = context.l10n;
      setState(() {
        _noticeTone = SettingsTone.success;
        _notice = l10n.relayPairedAs(paired.deviceName, paired.deviceId);
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _noticeTone = SettingsTone.danger;
        _notice = err.toString();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final rawUrl = _serverUrlController.text.trim();
      if (rawUrl.isNotEmpty && rawUrl != widget.settingsService.settings.hubRelayUrl) {
        await widget.settingsService.setHubRelayConfig(url: rawUrl);
      }
      await widget.settingsService.setHubRelayConfig(enabled: true);
      await widget.hubRelayService.connect();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
    });
    try {
      await widget.settingsService.setHubRelayConfig(enabled: false);
      await widget.hubRelayService.disconnect(clearError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unpair() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _mintedCode = null;
      _notice = null;
    });
    try {
      await widget.hubRelayService.unpair();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mintPairingCode() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final minted = await widget.hubRelayService.mintPairingCode();
      if (!mounted) return;
      setState(() => _mintedCode = minted);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _noticeTone = SettingsTone.danger;
        _notice = err.toString();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyMintedCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() {
      _noticeTone = SettingsTone.success;
      _notice = context.l10n.relayCodeCopiedNotice;
    });
  }

  (String label, SettingsTone tone) _statusBadgeMeta(
    AppLocalizations l10n,
    HubRelayConnectionState state,
  ) => switch (state) {
    HubRelayConnectionState.connected => (
      l10n.relayStatusConnected,
      SettingsTone.success,
    ),
    HubRelayConnectionState.connecting => (
      l10n.relayStatusConnecting,
      SettingsTone.accent,
    ),
    HubRelayConnectionState.error => (
      l10n.relayStatusError,
      SettingsTone.danger,
    ),
    HubRelayConnectionState.disconnected => (
      l10n.relayStatusDisconnected,
      SettingsTone.neutral,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: _mergedListenable,
      builder: (context, _) {
        final settings = widget.settingsService.settings;
        final relay = widget.hubRelayService;
        final (statusLabel, statusTone) = _statusBadgeMeta(
          l10n,
          relay.connectionState,
        );
        final remoteNodes = relay.remoteNodes;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_notice != null) ...[
              SettingsNoticeBanner(
                tone: _noticeTone,
                message: _notice!,
                onDismiss: () => setState(() => _notice = null),
              ),
              const SizedBox(height: 12),
            ] else if (relay.lastError != null &&
                relay.lastError!.isNotEmpty) ...[
              SettingsNoticeBanner(
                tone: SettingsTone.danger,
                message: relay.lastError!,
              ),
              const SizedBox(height: 12),
            ],
            SettingsSectionCard(
              eyebrow: l10n.relayConnectionEyebrow,
              title: l10n.relayConnectionTitle,
              description: l10n.relayConnectionDesc,
              trailing: SettingsStatusBadge(
                label: statusLabel,
                tone: statusTone,
                showDot: true,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SettingsTextField(
                          controller: _serverUrlController,
                          hintText: l10n.relayServerUrlHint,
                          leadingIcon: Icons.cloud_outlined,
                          mono: true,
                          showClear: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SettingsButton(
                        label: l10n.relayTestButton,
                        icon: Icons.network_check_rounded,
                        onTap: _busy ? null : () => unawaited(_testHealth()),
                      ),
                    ],
                  ),
                  if (!settings.hasHubRelayPairing) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: SettingsTextField(
                            controller: _pairingCodeController,
                            hintText: l10n.relayPairingCodeHint,
                            leadingIcon: Icons.vpn_key_outlined,
                            mono: true,
                            onSubmitted: (_) => unawaited(_pairAndConnect()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SettingsTextField(
                            controller: _deviceNameController,
                            hintText: l10n.relayDeviceNameHint,
                            leadingIcon: Icons.devices_outlined,
                            onSubmitted: (_) => unawaited(_pairAndConnect()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SettingsButton(
                        label: l10n.relayPairAndConnectButton,
                        icon: Icons.link_rounded,
                        variant: SettingsButtonVariant.primary,
                        onTap: _busy ? null : () => unawaited(_pairAndConnect()),
                      ),
                    ),
                  ] else ...[
                    const SettingsCardDivider(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.relayPairedAs(
                              settings.hubRelayDeviceName.isNotEmpty
                                  ? settings.hubRelayDeviceName
                                  : 'Polyglot Desktop',
                              settings.hubRelayDeviceId,
                            ),
                            style: PolyglotTypography.uiLabel(
                              colors.textSecondary,
                              size: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (relay.isConnected)
                          SettingsButton(
                            label: l10n.relayDisconnectButton,
                            icon: Icons.link_off_rounded,
                            onTap: _busy
                                ? null
                                : () => unawaited(_disconnect()),
                          )
                        else
                          SettingsButton(
                            label: l10n.relayConnectButton,
                            icon: Icons.link_rounded,
                            variant: SettingsButtonVariant.primary,
                            onTap: _busy ? null : () => unawaited(_connect()),
                          ),
                        const SizedBox(width: 6),
                        SettingsButton(
                          label: l10n.relayUnpairButton,
                          icon: Icons.delete_outline_rounded,
                          onTap: _busy ? null : () => unawaited(_unpair()),
                        ),
                      ],
                    ),
                    const SettingsCardDivider(),
                    SettingsToggleRow(
                      title: l10n.relayShareNodeTitle,
                      subtitle: l10n.relayShareNodeSubtitle,
                      value: settings.hubRelayShareLocalNode,
                      onChanged: (v) =>
                          unawaited(relay.setShareLocalNode(v)),
                    ),
                    const SettingsCardDivider(),
                    Row(
                      children: [
                        SettingsButton(
                          label: l10n.relayGenerateCodeButton,
                          icon: Icons.vpn_key_outlined,
                          onTap: _busy
                              ? null
                              : () => unawaited(_mintPairingCode()),
                        ),
                        if (_mintedCode != null) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${l10n.relayGeneratedCodeLabel} ${_mintedCode!.pairingCode}',
                              style: PolyglotTypography.monoBadge(
                                colors.textPrimary,
                                size: 11.5,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          SettingsButton(
                            label: l10n.relayCopyCodeButton,
                            icon: Icons.copy_rounded,
                            onTap: () => unawaited(
                              _copyMintedCode(_mintedCode!.pairingCode),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (relay.isConnected) ...[
              const SizedBox(height: 14),
              SettingsSectionCard(
                eyebrow: l10n.relayNodesEyebrow,
                title: l10n.relayNodesTitle,
                description: l10n.relayNodesDesc,
                trailing: SettingsButton(
                  label: l10n.relayRefreshNodesButton,
                  icon: Icons.refresh_rounded,
                  onTap: () => unawaited(relay.refreshNodes()),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (remoteNodes.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          l10n.relayNoRemoteNodes,
                          style: PolyglotTypography.uiLabel(
                            colors.textMuted,
                            size: 12,
                          ),
                        ),
                      )
                    else
                      for (var i = 0; i < remoteNodes.length; i++) ...[
                        if (i > 0) const SettingsCardDivider(),
                        _buildRemoteNodeRow(
                          context,
                          colors,
                          l10n,
                          remoteNodes[i],
                        ),
                      ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildRemoteNodeRow(
    BuildContext context,
    PolyglotColors colors,
    AppLocalizations l10n,
    HubNodeInfo node,
  ) {
    final subtitleParts = <String>[
      if (node.platform.isNotEmpty) node.platform,
      if (node.arch.isNotEmpty) node.arch,
      if (node.appVersion.isNotEmpty) 'v${node.appVersion}',
    ];
    return Row(
      children: [
        Icon(
          Icons.computer_rounded,
          size: 16,
          color: colors.textSecondary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PolyglotTypography.uiLabel(
                  colors.textPrimary,
                  size: 12.5,
                  weight: FontWeight.w600,
                ),
              ),
              if (subtitleParts.isNotEmpty)
                Text(
                  subtitleParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PolyglotTypography.monoBadge(
                    colors.textMuted,
                    size: 10.5,
                    weight: FontWeight.w400,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        SettingsStatusBadge(
          label: node.online
              ? l10n.relayStatusConnected
              : l10n.relayStatusDisconnected,
          tone: node.online ? SettingsTone.success : SettingsTone.neutral,
          showDot: true,
        ),
      ],
    );
  }
}
