import 'package:arp_scout/data/repositories/arp_repository.dart';
import 'package:arp_scout/ui/features/scout/view_models/arp_scout_view_model.dart';
import 'package:arp_scout/ui/features/scout/views/arp_control_bar.dart';
import 'package:arp_scout/ui/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'MultiRangeTargetDialog adds/removes ranges, shows live counts/warnings, and updates ArpControlBar summary',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final vm = ArpScoutViewModel(repository: ArpRepository());
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<ArpScoutViewModel>.value(
          value: vm,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(body: ArpControlBar()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Multi-Range Target Builder Dialog
      await tester.tap(find.byKey(const Key('multi_range_builder_button')));
      await tester.pumpAndSettle();

      expect(find.text('Multi-Range Target Builder'), findsOneWidget);

      // Clear initial default range
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();

      // Enter invalid token -> shows inline error banner
      await tester.enterText(
        find.byKey(const Key('multi_range_input_field')),
        'not-a-valid-range',
      );
      await tester.tap(find.byKey(const Key('multi_range_add_button')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Invalid target token(s): not-a-valid-range'),
        findsOneWidget,
      );

      // Test truncation warning with a /16
      await tester.enterText(
        find.byKey(const Key('multi_range_input_field')),
        '10.101.0.0/16',
      );
      await tester.tap(find.byKey(const Key('multi_range_add_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('multi_range_truncation_banner')),
        findsOneWidget,
      );
      expect(find.textContaining('Capped at 2,048 of 65,534 hosts'), findsOneWidget);

      // Clear and add 3 targeted ranges: 126 + 254 + 510 = 890 hosts
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('multi_range_input_field')),
        '10.101.1.0/25 & 10.101.50.0/24 & 10.101.100/23',
      );
      await tester.tap(find.byKey(const Key('multi_range_add_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Total: 890 unique hosts (max 2,048)'),
        findsOneWidget,
      );
      expect(find.text('10.101.1.0/25 • 126 hosts'), findsOneWidget);
      expect(find.text('10.101.50.0/24 • 254 hosts'), findsOneWidget);
      expect(find.text('10.101.100.0/23 • 510 hosts'), findsOneWidget);

      // Apply Target -> dialog closes and ArpControlBar displays compact summary
      await tester.tap(find.byKey(const Key('multi_range_apply_button')));
      await tester.pumpAndSettle();

      expect(find.text('Multi-Range Target Builder'), findsNothing);
      expect(find.text('3 ranges (890 hosts)'), findsOneWidget);
    },
  );
}
