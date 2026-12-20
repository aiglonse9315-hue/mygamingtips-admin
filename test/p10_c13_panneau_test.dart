// P10 C13 « Check : menu « Liens » et résultats en tableau par jeu », volet
// panneau (conception P10 §82.6, Q8 « A » du propriétaire) : la recherche du
// menu « Contenus » regarde le titre ET l'adresse ; un morceau d'adresse suffit
// (nom de site, bout de chemin), sans tenir compte des majuscules ; un lien
// collé en entier n'est trouvé que s'il est écrit comme en base. Aperçu local,
// aucun réseau.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mgt_admin/core/auth/auth_controller.dart';
import 'package:mgt_admin/core/auth/auth_service.dart';
import 'package:mgt_admin/data/local_storage.dart';
import 'package:mgt_admin/data/store.dart';
import 'package:mgt_admin/state/store_controller.dart';
import 'package:mgt_admin/ui/screens/contents_screen.dart';
import 'package:provider/provider.dart';

String _ligne(String id, String titre, String url) =>
    '{"id":"$id","gameId":"g1","category":"guides","titleAdmin":"$titre",'
    '"url":"$url","validated":true,"publishedAt":"2026-10-01T00:00:00.000Z"}';

Store _store() => Store(
  gamesSeed: '[{"id":"g1","name":"Jeu Un"}]',
  contentsSeed: '[${_ligne('c1', 'Guide du phare', 'https://soluces.example/jeu/Phare-Nord')},'
      '${_ligne('c2', 'Boss final', 'https://www.youtube.com/watch?v=AbCdEfGhIjK')},'
      '${_ligne('c3', 'Carte des trésors', 'https://wiki.example/carte')}]',
  suggestionsSeed: '[]',
  bannedSeed: '[]',
  plusSeed: '[]',
);

Future<void> _monter(WidgetTester t) async {
  t.view.physicalSize = const Size(2000, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>(
          create: (_) => AuthController(AuthService(endpoint: '')),
        ),
        ChangeNotifierProvider<StoreController>(
          create: (_) => StoreController(_store()),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: ContentsScreen())),
    ),
  );
  await t.pump();
}

void main() {
  setUp(browserLocalStorage.clear);

  testWidgets('(C13-P1) recherche par le titre ou un morceau d\'adresse, sans '
      'tenir compte des majuscules ; un lien d\'une autre forme n\'est pas '
      'trouvé', (WidgetTester t) async {
    await _monter(t);
    final Finder champ = find.byType(TextField).first;
    expect(
      find.text('Rechercher un contenu (titre ou morceau d\'adresse)…'),
      findsOneWidget,
    );
    Future<List<String>> chercher(String q) async {
      await t.enterText(champ, q);
      await t.pump();
      return <String>[
        for (final String titre in <String>['Guide du phare', 'Boss final', 'Carte des trésors'])
          if (find.text(titre).evaluate().isNotEmpty) titre,
      ];
    }

    expect(await chercher(''), <String>['Guide du phare', 'Boss final', 'Carte des trésors']);
    // Un nom de site, un bout de chemin (majuscules de l'adresse comprises).
    expect(await chercher('soluces.example'), <String>['Guide du phare']);
    expect(await chercher('phare-nord'), <String>['Guide du phare']);
    expect(await chercher('youtube'), <String>['Boss final']);
    // Le titre seul, comme avant.
    expect(await chercher('trésors'), <String>['Carte des trésors']);
    // Le lien collé en entier, écrit comme en base : trouvé ; une autre forme
    // de la même vidéo (youtu.be) : non.
    expect(
      await chercher('https://www.youtube.com/watch?v=AbCdEfGhIjK'),
      <String>['Boss final'],
    );
    expect(await chercher('https://youtu.be/AbCdEfGhIjK'), isEmpty);
    expect(await chercher('rien.example'), isEmpty);
  });
}
