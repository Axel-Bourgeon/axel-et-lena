import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:axel_lena/core/settings.dart';
import 'package:axel_lena/home/home_page.dart';

void main() {
  testWidgets('accueil sans débordement sur un écran de téléphone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: HomePage(settings: settings)));
    await tester.pumpAndSettle();

    expect(find.text('Axel & Léna'), findsOneWidget);
    expect(find.textContaining('Ensemble depuis'), findsOneWidget);
    expect(find.text('Fourmis'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bandeau bébé : âge une fois la naissance notée', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings.babyBirth': DateTime.now().subtract(const Duration(days: 9)).toIso8601String(),
      'settings.babyName': 'Rose',
    });
    final settings = await AppSettings.load();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: HomePage(settings: settings)));
    await tester.pumpAndSettle();

    expect(find.text('Rose a 9 jours'), findsOneWidget);
    expect(find.textContaining('arrive dans'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bandeau Favoris', (tester) async {
    SharedPreferences.setMockInitialValues({'settings.favorites': <String>['des']});
    final settings = await AppSettings.load();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: HomePage(settings: settings)));
    await tester.pumpAndSettle();

    expect(find.text('Favoris'), findsOneWidget);
    expect(find.text('Dés', skipOffstage: false), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
