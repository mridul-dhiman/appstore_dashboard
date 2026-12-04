import 'package:appstore_dashboard/api/asc_client.dart';
import 'package:appstore_dashboard/api/testflight.dart';
import 'package:appstore_dashboard/ui/pages/what_to_test_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_asc.dart';

Map<String, dynamic> loc(String id, String locale, String? text) => {
  'type': 'betaBuildLocalizations',
  'id': id,
  'attributes': {'locale': locale, 'whatsNew': text},
};

/// Answers the dialog's two reads; [locs] is what the build already has. Writes are recorded and answered with success.
FakeAsc account(List<Map<String, dynamic>> locs) => FakeAsc((r) {
  final p = r.path.split('?').first;
  if (r.method == 'GET' && p == '/v1/builds/B1/betaBuildLocalizations') return json({'data': locs});
  if (r.method == 'GET' && p == '/v1/apps/APP') {
    return json({
      'data': {
        'type': 'apps',
        'id': 'APP',
        'attributes': {'primaryLocale': 'en-GB'},
      },
    });
  }
  if (r.method == 'PATCH' || r.method == 'POST') return json({'data': loc('L-new', 'en-GB', 'x')}, r.method == 'POST' ? 201 : 200);
  return null;
});

Future<void> open(WidgetTester tester, FakeAsc fake) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => WhatToTestDialog(client: fake.client, appId: 'APP', buildId: 'B1', title: '1.1.17 (3)'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('saveWhatToTest', () {
    test('updates an existing entry with only the text', () async {
      final fake = account(const []);
      await saveWhatToTest(fake.client, buildId: 'B1', localizationId: 'L1', locale: 'en-US', text: 'Try checkout');
      final w = fake.log.single;
      expect('${w.method} ${w.path}', 'PATCH /v1/betaBuildLocalizations/L1');
      expect(w.body!['data'], {
        'type': 'betaBuildLocalizations',
        'id': 'L1',
        'attributes': {'whatsNew': 'Try checkout'},
      });
    });

    test('creates one for the build when it has none in that language', () async {
      final fake = account(const []);
      await saveWhatToTest(fake.client, buildId: 'B1', locale: 'en-GB', text: 'Try checkout');
      final w = fake.log.single;
      expect('${w.method} ${w.path}', 'POST /v1/betaBuildLocalizations');
      expect(w.body!['data']['attributes'], {'locale': 'en-GB', 'whatsNew': 'Try checkout'});
      expect(w.body!['data']['relationships']['build']['data'], {'type': 'builds', 'id': 'B1'});
    });

    test('text over 4000 characters is refused before anything is sent', () async {
      final fake = account(const []);
      await expectLater(
        saveWhatToTest(fake.client, buildId: 'B1', localizationId: 'L1', locale: 'en-US', text: 'x' * 4001),
        throwsA(isA<AscException>()),
      );
      expect(fake.log, isEmpty);
    });
  });

  group('dialog', () {
    testWidgets('shows the current notes, saves only after an edit, and sends the trimmed text', (tester) async {
      final fake = account([loc('L1', 'en-US', 'Old notes')]);
      await open(tester, fake);
      expect(find.text('What to Test · 1.1.17 (3)'), findsOneWidget);
      expect(find.text('Old notes'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(save).onPressed, isNull, reason: 'nothing to save yet');

      await tester.enterText(find.byType(TextField), '  Please test restoring a purchase.  ');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();

      final w = fake.log.singleWhere((r) => r.method != 'GET');
      expect(w.path, '/v1/betaBuildLocalizations/L1');
      expect(w.body!['data']['attributes'], {'whatsNew': 'Please test restoring a purchase.'});
      expect(find.byType(WhatToTestDialog), findsNothing, reason: 'the dialog closes once saved');
    });

    testWidgets('a build with no entry gets one in the app primary language', (tester) async {
      final fake = account(const []);
      await open(tester, fake);
      await tester.enterText(find.byType(TextField), 'First notes');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      final w = fake.log.singleWhere((r) => r.method != 'GET');
      expect(w.method, 'POST');
      expect(w.body!['data']['attributes'], {'locale': 'en-GB', 'whatsNew': 'First notes'});
    });

    testWidgets('with several languages, each can be edited and only the changed ones are saved', (tester) async {
      final fake = account([loc('L1', 'en-US', 'English'), loc('L2', 'hi', 'Hindi')]);
      await open(tester, fake);
      expect(find.text('Language'), findsOneWidget);
      await tester.tap(find.text('en-US').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('hi').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hindi, updated');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      final writes = fake.log.where((r) => r.method != 'GET').toList();
      expect(writes.map((r) => r.path), ['/v1/betaBuildLocalizations/L2']);
    });

    testWidgets('an Apple refusal is shown and the dialog stays open', (tester) async {
      final fake = FakeAsc((r) {
        final p = r.path.split('?').first;
        if (p == '/v1/builds/B1/betaBuildLocalizations') {
          return json({
            'data': [loc('L1', 'en-US', '')],
          });
        }
        if (p == '/v1/apps/APP') {
          return json({
            'data': {
              'type': 'apps',
              'id': 'APP',
              'attributes': {'primaryLocale': 'en-US'},
            },
          });
        }
        return apiError(409, 'STATE_ERROR', 'The build is not ready.');
      });
      await open(tester, fake);
      await tester.enterText(find.byType(TextField), 'Notes');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The build is not ready.'), findsOneWidget);
      expect(find.byType(WhatToTestDialog), findsOneWidget);
    });
  });
}
