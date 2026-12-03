import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';

import '../../../../theme/app_theme.dart';
import '../../view_models/arp_scout_view_model.dart';

class MultiRangeTargetResult {
  const MultiRangeTargetResult({
    required this.targetSpec,
    this.sweepImmediately = false,
  });

  final String targetSpec;
  final bool sweepImmediately;
}

class MultiRangeTargetDialog extends StatefulWidget {
  const MultiRangeTargetDialog({
    super.key,
    required this.initialTarget,
    this.adapterIp,
  });

  final String initialTarget;
  final String? adapterIp;

  static Future<MultiRangeTargetResult?> show(
    BuildContext context,
    ArpScoutViewModel vm,
  ) {
    return showDialog<MultiRangeTargetResult>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: vm,
        child: MultiRangeTargetDialog(
          initialTarget: vm.scanProgress.targetSubnet,
          adapterIp: vm.selectedAdapter.isAllInterfaces
              ? null
              : vm.selectedAdapter.ipAddress,
        ),
      ),
    );
  }

  @override
  State<MultiRangeTargetDialog> createState() => _MultiRangeTargetDialogState();
}

class _MultiRangeTargetDialogState extends State<MultiRangeTargetDialog> {
  final TextEditingController _inputCtrl = TextEditingController();
  final TextEditingController _profileNameCtrl = TextEditingController();
  final NumberFormat _numFmt = NumberFormat('#,###');

  final List<String> _tokens = [];
  List<String> _inlineInvalidTokens = const [];
  bool _showSaveProfileRow = false;

  @override
  void initState() {
    super.initState();
    _addRawInput(widget.initialTarget, clearInput: false);
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _profileNameCtrl.dispose();
    super.dispose();
  }

  TargetExpansionResult get _parsed => _tokens.isEmpty
      ? const TargetExpansionResult(
          hosts: [],
          segments: [],
          invalidTokens: [],
          wasTruncated: false,
          totalUncappedCount: 0,
        )
      : TargetRangeParser.parse(_tokens.join(', '));

  void _addRawInput(String raw, {bool clearInput = true}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final parsed = TargetRangeParser.parse(trimmed);
    setState(() {
      for (final seg in parsed.segments) {
        if (!_tokens.contains(seg.normalized)) {
          _tokens.add(seg.normalized);
        }
      }
      _inlineInvalidTokens = parsed.invalidTokens;
      if (clearInput && parsed.invalidTokens.isEmpty) {
        _inputCtrl.clear();
      } else if (clearInput && parsed.invalidTokens.isNotEmpty) {
        _inputCtrl.text = parsed.invalidTokens.join(', ');
      }
    });
  }

  void _removeToken(String token) {
    setState(() {
      _tokens.remove(token);
      _inlineInvalidTokens = const [];
    });
  }

  void _loadProfile(String spec) {
    setState(() {
      _tokens.clear();
      _inlineInvalidTokens = const [];
    });
    _addRawInput(spec, clearInput: false);
  }

  List<String> _buildQuickSlash16Helpers() {
    final ip = widget.adapterIp?.trim();
    if (ip != null && ip.isNotEmpty) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        final a = int.tryParse(parts[0]);
        final b = int.tryParse(parts[1]);
        if (a != null && b != null) {
          final isPrivateWide =
              a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
          if (isPrivateWide) {
            return [
              '$a.$b.0.0/24',
              '$a.$b.1.0/24',
              '$a.$b.10.0/24',
              '$a.$b.50.0/24',
              '$a.$b.100.0/24',
            ];
          }
        }
      }
    }
    return const [
      '10.101.0.0/24',
      '10.101.1.0/24',
      '10.101.10.0/24',
      '10.101.50.0/24',
      '10.101.100.0/24',
    ];
  }

  void _submit({required bool sweepImmediately}) {
    // Also fold any un-added text in the input box if present
    if (_inputCtrl.text.trim().isNotEmpty) {
      _addRawInput(_inputCtrl.text, clearInput: true);
    }
    final parsed = _parsed;
    if (!parsed.isValid || _inlineInvalidTokens.isNotEmpty) return;

    Navigator.of(context).pop(
      MultiRangeTargetResult(
        targetSpec: parsed.canonicalInput,
        sweepImmediately: sweepImmediately,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ArpScoutViewModel>();
    final parsed = _parsed;
    final allInvalid = <String>{
      ..._inlineInvalidTokens,
      ...parsed.invalidTokens,
    }.toList();
    final quickHelpers = _buildQuickSlash16Helpers();
    final savedProfiles = vm.savedTargetProfiles;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceElevated,
      title: Row(
        children: [
          Icon(Icons.playlist_add, size: 20, color: AppTheme.accent),
          const SizedBox(width: 8),
          Text(
            'Multi-Range Target Builder',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add one or more CIDR subnets, hyphen ranges, or single IPs (separated by commas, &, semicolons, or newlines):',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 10),

              // Input + [+ Add]
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('multi_range_input_field'),
                      controller: _inputCtrl,
                      autofocus: true,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontFamily: 'monospace',
                        color: AppTheme.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText:
                            'e.g. 10.101.1.0/25 & 10.101.50.0/24 & 10.101.100/23',
                        isDense: true,
                      ),
                      onSubmitted: (val) => _addRawInput(val),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    key: const Key('multi_range_add_button'),
                    onPressed: () => _addRawInput(_inputCtrl.text),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Add'),
                  ),
                ],
              ),

              // Invalid token error banner
              if (allInvalid.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppTheme.error.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    'Invalid target token(s): ${allInvalid.join(", ")}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Live Host Counter / Truncation Banner
              _buildHostCounterBanner(parsed),

              const SizedBox(height: 10),

              // Active Segment Chips
              if (parsed.segments.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHigh,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    'No target ranges added yet. Enter a CIDR or click a quick helper chip below.',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: parsed.segments.map((seg) {
                    return InputChip(
                      label: Text(
                        '${seg.normalized} • ${_numFmt.format(seg.hostCount)} ${seg.hostCount == 1 ? 'host' : 'hosts'}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      backgroundColor: AppTheme.surfaceHigh,
                      side: BorderSide(color: AppTheme.borderStrong),
                      deleteIcon: Icon(
                        Icons.close,
                        size: 14,
                        color: AppTheme.textSecondary,
                      ),
                      onDeleted: () => _removeToken(seg.normalized),
                    );
                  }).toList(),
                ),

              const SizedBox(height: 12),

              // Quick /16 Helper Chips
              Text(
                'Quick /16 Slice Helpers',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: quickHelpers.map((cidr) {
                  final alreadyAdded = _tokens.contains(cidr);
                  return ActionChip(
                    label: Text(
                      '+ $cidr',
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: alreadyAdded
                            ? AppTheme.textMuted
                            : AppTheme.accent,
                      ),
                    ),
                    backgroundColor: AppTheme.surfaceHigh,
                    side: BorderSide(
                      color: alreadyAdded
                          ? AppTheme.border
                          : AppTheme.accent.withValues(alpha: 0.45),
                    ),
                    onPressed: alreadyAdded
                        ? null
                        : () => _addRawInput(cidr, clearInput: false),
                  );
                }).toList(),
              ),

              const SizedBox(height: 12),
              Divider(height: 1, color: AppTheme.border),
              const SizedBox(height: 10),

              // Saved Profiles Section
              Row(
                children: [
                  Text(
                    'Saved Multi-Range Profiles',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  if (parsed.isValid)
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _showSaveProfileRow = !_showSaveProfileRow,
                      ),
                      icon: const Icon(Icons.bookmark_add_outlined, size: 14),
                      label: const Text(
                        'Save Current',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
              if (_showSaveProfileRow) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _profileNameCtrl,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Profile name (e.g. Main Stage /16)',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final name = _profileNameCtrl.text.trim();
                        if (name.isEmpty || !parsed.isValid) return;
                        vm.saveTargetProfile(name, parsed.canonicalInput);
                        _profileNameCtrl.clear();
                        setState(() => _showSaveProfileRow = false);
                      },
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
              if (savedProfiles.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: savedProfiles.entries.map((entry) {
                    return Tooltip(
                      message: entry.value,
                      child: InputChip(
                        avatar: Icon(
                          Icons.bookmarks_outlined,
                          size: 13,
                          color: AppTheme.accent,
                        ),
                        label: Text(
                          entry.key,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        backgroundColor: AppTheme.surfaceHigh,
                        side: BorderSide(color: AppTheme.borderStrong),
                        onPressed: () => _loadProfile(entry.value),
                        onDeleted: () => vm.deleteTargetProfile(entry.key),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_tokens.isNotEmpty)
          TextButton(
            onPressed: () => setState(() {
              _tokens.clear();
              _inlineInvalidTokens = const [];
            }),
            child: const Text('Clear All'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          key: const Key('multi_range_apply_button'),
          onPressed: parsed.isValid && _inlineInvalidTokens.isEmpty
              ? () => _submit(sweepImmediately: false)
              : null,
          child: const Text('Apply Target'),
        ),
        FilledButton.icon(
          key: const Key('multi_range_apply_sweep_button'),
          onPressed: parsed.isValid && _inlineInvalidTokens.isEmpty
              ? () => _submit(sweepImmediately: true)
              : null,
          icon: const Icon(Icons.radar, size: 15),
          label: const Text('Apply & Sweep'),
        ),
      ],
    );
  }

  Widget _buildHostCounterBanner(TargetExpansionResult parsed) {
    final maxLabel = _numFmt.format(TargetRangeParser.defaultMaxHosts);
    if (parsed.wasTruncated) {
      return Container(
        key: const Key('multi_range_truncation_banner'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppTheme.warning.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppTheme.warning.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 15, color: AppTheme.warning),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Capped at $maxLabel of ${_numFmt.format(parsed.totalUncappedCount)} hosts — narrow ranges to avoid skipped IPs',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.warning,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (parsed.hosts.isNotEmpty) {
      return Container(
        key: const Key('multi_range_host_counter'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppTheme.success.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppTheme.success.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline, size: 15, color: AppTheme.success),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Total: ${_numFmt.format(parsed.hosts.length)} unique ${parsed.hosts.length == 1 ? 'host' : 'hosts'} (max $maxLabel)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.success,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
