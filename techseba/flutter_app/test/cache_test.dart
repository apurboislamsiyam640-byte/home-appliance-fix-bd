import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:techseba/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('cached session/profile/settings/data survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final a = AppState()
      ..cacheReady = true
      ..loggedIn = true
      ..name = 'Enumo'
      ..email = 'admin@example.com'
      ..role = 'technician'
      ..bn = false
      ..themeIdx = 2
      ..walletBalance = 9999;
    a.posts.insert(0, Post('Enumo', 'টেকনিশিয়ান', 'এইমাত্র', 'hello',
        a.posts.first.icon, a.posts.first.grad, mine: true));
    a.chats.first.msgs.add((true, 'cached message'));
    await a.saveCache();

    final b = AppState();
    await b.loadCache();
    expect(b.cacheReady, isTrue);
    expect(b.loggedIn, isTrue);
    expect(b.name, 'Enumo');
    expect(b.email, 'admin@example.com');
    expect(b.role, 'technician');
    expect(b.bn, isFalse);
    expect(b.themeIdx, 2);
    expect(b.walletBalance, 9999);
    expect(b.posts.first.caption, 'hello');
    expect(b.posts.first.mine, isTrue);
    expect(b.chats.first.msgs.last.$2, 'cached message');
  });

  testWidgets('entrance does not block: auth shows within ~1s',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const TechSebaApp());
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump();
    expect(find.text('টেকনিশিয়ান'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
