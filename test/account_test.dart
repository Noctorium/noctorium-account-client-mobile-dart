import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noctorium_account/app.dart';
import 'package:noctorium_account/screens/account.dart';
import 'package:noctorium_account/service.dart';
import 'package:noctorium_account/store.dart';
import 'package:noctorium_account/theme.dart';
import 'package:noctorium_account/update.dart';

/// The service as a test sees it: answers made up here, and every request written down.
class FakeAccount {
  final requests = <http.Request>[];
  Map<String, Object?> user = {
    'id': 7,
    'email': 'robin@example.test',
    'displayName': 'Robin Vale',
    'avatarUrl': null,
    'hasPassword': true,
    'twoStep': {'totp': true, 'telegram': false},
    'linked': {'discord': true, 'telegram': false},
  };

  /// What else is answered, by path.
  final answers = <String, Object?>{};

  late final client = MockClient((request) async {
    requests.add(request);
    return switch ((request.method, request.url.path)) {
      ('GET', '/api/auth/me') => http.Response(jsonEncode({'user': user}), 200),
      ('GET', '/api/scrobblers') => http.Response(jsonEncode({'lastfm': {'username': 'robinvale', 'sessionKey': 'k'}, 'listenbrainz': null}), 200),
      ('POST', '/api/account/profile') when jsonDecode(request.body)['action'] == 'password' =>
        http.Response(jsonEncode({'ok': true, 'token': 'token-2'}), 200),
      ('POST', '/api/account/profile') when jsonDecode(request.body)['action'] == 'delete' => http.Response(jsonEncode({'ok': true}), 200),
      ('POST', '/api/account/profile') => http.Response(jsonEncode({'error': 'That password is not right.'}), 400),
      _ => http.Response(jsonEncode(answers[request.url.path] ?? {}), 200),
    };
  });
}

Widget app(FakeAccount fake, MemoryTokenStore tokens) => AccountApp(
      deps: Dependencies(
        service: NoctoriumService(baseUrl: 'https://stats.example.test', accountBaseUrl: 'https://account.example.test', client: fake.client),
        tokens: tokens,
        version: '0.0.0',
        openLink: (_) async => true,
        updates: null,
      ),
    );

void main() {
  testWidgets('signed in, it reads the account and shows every card', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final fake = FakeAccount();
    await tester.pumpWidget(app(fake, MemoryTokenStore('token-1')));
    await tester.pumpAndSettle();
    expect(fake.requests.map((r) => r.url.path), containsAll(['/api/auth/me', '/api/scrobblers']));
    for (final words in ['Robin Vale', 'Profile', 'Two-step verification', 'Scrobbling', 'Linked as robinvale', 'App icon', 'Delete the account']) {
      expect(find.text(words), findsWidgets, reason: words);
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/account.png'));
  }, tags: 'golden');

  testWidgets('a password change keeps the token it hands back, and a refusal says why', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final fake = FakeAccount();
    final tokens = MemoryTokenStore('token-1');
    await tester.pumpWidget(app(fake, tokens));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'New password'), 'a-new-password');
    await tester.enterText(find.widgetWithText(TextField, 'The new password again'), 'a-new-password');
    await tester.enterText(find.widgetWithText(TextField, 'Your current password').first, 'the-old-one');
    await tester.ensureVisible(find.text('Change password'));
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    final sent = fake.requests.lastWhere((r) => r.url.path == '/api/account/profile');
    expect(jsonDecode(sent.body), containsPair('current', 'the-old-one'));
    expect(await tokens.read(), 'token-2');
    expect(find.text('Done.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'New email'), 'new@example.test');
    await tester.ensureVisible(find.text('Change email'));
    await tester.tap(find.text('Change email'));
    await tester.pumpAndSettle();
    expect(find.text('That password is not right.'), findsOneWidget);
  });

  testWidgets('people are found and followed back', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final fake = FakeAccount();
    fake.user.addAll({
      'username': 'robin',
      'private': false,
      'people': {'friends': 0, 'followers': 1, 'following': 0},
    });
    Map<String, Object?> bo(bool friends) =>
        {'username': 'bo', 'name': 'Bo', 'avatarUrl': null, 'private': true, 'following': friends, 'followsYou': true, 'friends': friends};
    fake.answers['/api/people'] = {'people': [bo(false)]};
    fake.answers['/api/people/bo'] = {'person': bo(true)};
    await tester.pumpWidget(app(fake, MemoryTokenStore('token-1')));
    await tester.pumpAndSettle();
    // Below the fold, which a list only builds once it is scrolled to.
    await tester.scrollUntilVisible(find.text('Private profile'), 400, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r.url.path == '/api/people').single.url.query, 'list=friends');
    await tester.enterText(find.widgetWithText(TextField, 'Find people by username or name'), 'bo & co');
    await tester.ensureVisible(find.byTooltip('Find'));
    await tester.tap(find.byTooltip('Find'));
    await tester.pumpAndSettle();
    expect(fake.requests.last.url.queryParameters, {'q': 'bo & co'});
    expect(find.text('@bo · Follows you'), findsOneWidget);
    await tester.tap(find.text('Follow back'));
    await tester.pumpAndSettle();
    expect(find.text('@bo · Friends'), findsOneWidget);
    final sent = fake.requests.lastWhere((r) => r.url.path == '/api/people/bo');
    expect(sent.method, 'POST');
    expect(jsonDecode(sent.body), {'action': 'follow'});
    await tester.ensureVisible(find.text('Private profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Private profile'));
    await tester.pumpAndSettle();
    expect(jsonDecode(fake.requests.lastWhere((r) => r.url.path == '/api/account/profile').body), {'action': 'privacy', 'private': true});
  });

  testWidgets('deleting asks for the phrase, then signs out', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final fake = FakeAccount();
    final tokens = MemoryTokenStore('token-1');
    await tester.pumpWidget(app(fake, tokens));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(OutlinedButton, 'Delete my account');
    // The foot of a long page, which a list only builds once it is scrolled to.
    await tester.scrollUntilVisible(button, 400, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Type "$deletePhrase" to confirm'), deletePhrase);
    await tester.pump();
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(await tokens.read(), isNull);
    expect(find.text('Your account was deleted.'), findsOneWidget);
  });

  test('the account reads its two-step and links', () {
    final profile = Profile.fromMe({
      'hasPassword': true,
      'twoStep': {'totp': false, 'telegram': true},
      'linked': {'discord': false, 'telegram': true},
    });
    expect(profile.asksForCode, isTrue);
    expect(profile.telegram && !profile.discord, isTrue);
    expect(Night.accent, isNotNull);
    expect(UpdateChecker, isNotNull);
  });
}
