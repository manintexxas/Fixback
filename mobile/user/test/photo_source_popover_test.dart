import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/photo_source_popover.dart';

void main() {
  testWidgets('shows the shared photo actions and returns the selected action',
      (tester) async {
    await tester.pumpWidget(const _PhotoPopoverTestHost());

    await tester.tap(find.byKey(const ValueKey('photo-source-anchor')));
    await tester.pumpAndSettle();

    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Upload Photo'), findsOneWidget);
    expect(find.text('Open camera'), findsOneWidget);
    expect(find.text('Choose from photos'), findsOneWidget);

    await tester.tap(find.text('Upload Photo'));
    await tester.pumpAndSettle();

    expect(find.text('Selected: uploadPhoto'), findsOneWidget);
    expect(find.text('Take Photo'), findsNothing);
    expect(find.text('Upload Photo'), findsNothing);
  });

  testWidgets('dismisses the popover when the user taps outside it',
      (tester) async {
    await tester.pumpWidget(const _PhotoPopoverTestHost());

    await tester.tap(find.byKey(const ValueKey('photo-source-anchor')));
    await tester.pumpAndSettle();

    expect(find.text('Take Photo'), findsOneWidget);

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    expect(find.text('Take Photo'), findsNothing);
    expect(find.text('Selected: none'), findsOneWidget);
  });
}

class _PhotoPopoverTestHost extends StatefulWidget {
  const _PhotoPopoverTestHost();

  @override
  State<_PhotoPopoverTestHost> createState() => _PhotoPopoverTestHostState();
}

class _PhotoPopoverTestHostState extends State<_PhotoPopoverTestHost> {
  final GlobalKey _anchorKey = GlobalKey();
  final PhotoSourcePopoverController _popover =
      PhotoSourcePopoverController();

  PhotoSourceAction? _selectedAction;

  Future<void> _showPopover() async {
    final action = await _popover.show(
      context: context,
      anchorKey: _anchorKey,
    );
    if (!mounted) return;
    setState(() => _selectedAction = action);
  }

  @override
  void dispose() {
    _popover.dismiss();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selection = _selectedAction?.name ?? 'none';

    return MaterialApp(
      theme: FixbackTheme.light,
      home: Scaffold(
        body: Stack(
          children: [
            Align(
              alignment: Alignment.center,
              child: SizedBox(
                key: const ValueKey('photo-source-anchor'),
                child: SizedBox(
                  key: _anchorKey,
                  child: FilledButton(
                    onPressed: _showPopover,
                    child: const Text('Open photo source'),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 16,
              child: Text('Selected: $selection'),
            ),
          ],
        ),
      ),
    );
  }
}
