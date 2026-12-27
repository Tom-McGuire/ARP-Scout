import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../widgets/guided_tour_overlay.dart';
import '../view_models/arp_scout_view_model.dart';
import 'arp_control_bar.dart';
import 'arp_detail_panel.dart';
import 'arp_filter_bar.dart';
import 'arp_table_view.dart';
import 'l2_role_pills.dart';

class ArpScoutScreen extends StatefulWidget {
  const ArpScoutScreen({
    super.key,
    this.onBeforeAppExit,
  });

  final Future<void> Function()? onBeforeAppExit;

  @override
  State<ArpScoutScreen> createState() => _ArpScoutScreenState();
}

class _ArpScoutScreenState extends State<ArpScoutScreen>
    with WidgetsBindingObserver {
  final GlobalKey _adapterSubnetZoneKey = GlobalKey();
  final GlobalKey _sweepActionsZoneKey = GlobalKey();
  final GlobalKey _telemetryRibbonKey = GlobalKey();
  final GlobalKey _hostTableKey = GlobalKey();
  final GlobalKey _detailPanelKey = GlobalKey();

  late final List<GuidedTourStep> _tourSteps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tourSteps = [
      GuidedTourStep(
        targetKey: _adapterSubnetZoneKey,
        title: 'Interface & Subnet Selection',
        description:
            'Choose a local network adapter and target subnet CIDR or IP range (for example 192.168.10.0/24) to focus discovery on a specific VLAN or interface.',
      ),
      GuidedTourStep(
        targetKey: _sweepActionsZoneKey,
        title: 'Active Sweep & OS ARP Cache',
        description:
            'Run a full L2/L3 subnet sweep, read the OS ARP table instantly, or enable 15-second continuous Watch Mode with automatic Web Port probing and passive STP/IGMP/mDNS discovery.',
      ),
      GuidedTourStep(
        targetKey: _telemetryRibbonKey,
        title: 'Summary Telemetry Ribbon',
        description:
            'Filter hosts instantaneously by IP, MAC/OUI, vendor, status triage counters (Online, Conflict, ARP-Only, Stale), or shared Network Suite device badges.',
      ),
      GuidedTourStep(
        targetKey: _hostTableKey,
        title: 'Discovered Host Table & Conflict Badges',
        description:
            'Inspect every discovered IP/MAC pair with hardware OUI vendors, STP Root Bridge & IGMP Querier role badges, mDNS service pills, clickable Web UI port links, and duplicate IP conflict alerts.',
      ),
      GuidedTourStep(
        targetKey: _detailPanelKey,
        title: 'Host Details Inspector & Cross-App Launch',
        description:
            'Click any row to inspect competing MACs, raw ARP hex frames, L2 infrastructure roles, and open Web UIs or launch a Net Route Scout trace directly to the host.',
        onStepEnter: () {
          final vm = Provider.of<ArpScoutViewModel>(context, listen: false);
          if (vm.selectedRecord == null && vm.hosts.isNotEmpty) {
            final conflict = vm.hosts.where((h) => h.hasConflict);
            vm.selectRecord(conflict.isNotEmpty ? conflict.first : vm.hosts.first);
          }
        },
      ),
    ];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    final vm = Provider.of<ArpScoutViewModel>(context, listen: false);
    if (vm.isScanningOrWatching) {
      await vm.stopAllServices();
    }
    if (widget.onBeforeAppExit != null) {
      await widget.onBeforeAppExit!();
    }
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {
    final hasSelection = context.select<ArpScoutViewModel, bool>(
      (vm) => vm.selectedRecord != null,
    );
    final isDemoMode = context.select<ArpScoutViewModel, bool>(
      (vm) => vm.isDemoMode,
    );

    return GuidedTourOverlay(
      isActive: isDemoMode,
      steps: _tourSteps,
      onFinish: () =>
          Provider.of<ArpScoutViewModel>(context, listen: false)
              .endDemoWalkthrough(),
      child: Scaffold(
        body: Column(
          children: [
            // Tier 1 & 2: Top Control Bar + Conditional Scan/Conflict Alert Banner
            ArpControlBar(
              adapterSubnetZoneKey: _adapterSubnetZoneKey,
              sweepActionsZoneKey: _sweepActionsZoneKey,
            ),

            if (context.select<ArpScoutViewModel, bool>(
              (vm) => vm.l2RolesMisaligned,
            ))
              const L2RoleMisalignmentBanner(),

            // Tier 3: Dense Filter & Triage Toolbar (Search, IP, MAC/OUI, Vendor, Status Chips)
            KeyedSubtree(
              key: _telemetryRibbonKey,
              child: const ArpFilterBar(),
            ),

            // Tier 4: Primary Data Workspace (Virtualized High-Density ARP Table)
            Expanded(
              child: KeyedSubtree(
                key: _hostTableKey,
                child: const ArpTableView(),
              ),
            ),

            // Tier 5: Collapsible Bottom Detail Inspector
            if (hasSelection)
              KeyedSubtree(
                key: _detailPanelKey,
                child: const ArpDetailPanel(),
              ),
          ],
        ),
      ),
    );
  }
}
