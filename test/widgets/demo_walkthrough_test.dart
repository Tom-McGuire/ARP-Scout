import 'package:arp_scout/data/repositories/arp_repository.dart';
import 'package:arp_scout/ui/features/scout/view_models/arp_scout_view_model.dart';
import 'package:arp_scout/ui/features/scout/views/arp_scout_screen.dart';
import 'package:arp_scout/ui/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'Demo walkthrough loads in-memory hosts, steps through tour, and auto-clears on exit',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final repo = ArpRepository();
      final vm = ArpScoutViewModel(repository: repo);
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<ArpScoutViewModel>.value(
          value: vm,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const ArpScoutScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(vm.isDemoMode, isFalse);
      expect(vm.hosts, isEmpty);
      expect(find.byKey(const Key('demo_walkthrough_button')), findsOneWidget);

      // Start demo walkthrough
      await tester.ensureVisible(
        find.byKey(const Key('demo_walkthrough_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('demo_walkthrough_button')));
      await tester.pumpAndSettle();

      expect(vm.isDemoMode, isTrue);
      expect(vm.hosts, isNotEmpty);
      expect(find.text('Exit Demo'), findsOneWidget);
      expect(find.text('Interface & Subnet Selection'), findsOneWidget);

      // Advance to Step 2
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Active Sweep & OS ARP Cache'), findsOneWidget);

      // Exit demo via End Demo -> auto-clears demo data
      await tester.tap(find.text('End Demo'));
      await tester.pumpAndSettle();

      expect(vm.isDemoMode, isFalse);
      expect(vm.hosts, isEmpty);
      expect(find.text('Demo'), findsOneWidget);
    },
  );
}
