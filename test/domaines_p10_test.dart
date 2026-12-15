// P10 « domaines et tri » (conception P10 §79, choix 2191, 2200, 2206) : date
// lue par Sentinelle pour toute plateforme, crayon de date en JJ/MM/AAAA, vue
// « Bannis » de l'annuaire. Faux serveur sans HTTP.

import 'dart:convert' show jsonDecode;
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';
import 'package:mgt_admin/domain/models/suggestion.dart';
import 'package:mgt_admin/state/annuaire_vue.dart';
import 'package:mgt_admin/ui/screens/annuaire_dialog.dart';
import 'package:mgt_admin/ui/widgets/choix_date.dart';

import 'support/annuaire_fixtures.dart';
import 'support/widget_fixtures.dart';

void main() {
  test('date de publication : YouTube, RUTUBE, bilibili et page web ; gardée '
      'par la copie locale ; absente ou illisible : aucune', () {
    final DateTime jour = DateTime.utc(2021, 11, 7, 8);
    for (final String cle in <String>[
      'youtube_published_at',
      'rutube_published_at',
      'bili_published_at',
      'web_published_at',
    ]) {
      final AiRecommendation r = AiRecommendation.fromJson(<String, dynamic>{
        'verdict': 'recommended',
        cle: '2021-11-07T08:00:00.000Z',
      });
      expect(r.youtubePublishedAt, jour, reason: cle);
      expect(
        AiRecommendation.fromJson(r.toJson()).youtubePublishedAt,
        jour,
        reason: cle,
      );
    }
    // Sans fuseau : lue en UTC, jamais à l'heure du PC.
    expect(
      AiRecommendation.fromJson(<String, dynamic>{
        'verdict': 'recommended',
        'rutube_published_at': '2021-11-07T08:00:00',
      }).youtubePublishedAt,
      jour,
    );
    for (final Object? v in <Object?>[null, '', 'hier', 3]) {
      expect(
        AiRecommendation.fromJson(<String, dynamic>{
          'verdict': 'caution',
          'web_published_at': v,
        }).youtubePublishedAt,
        isNull,
      );
    }
  });

  testWidgets('crayon de date : écrit et lit JJ/MM/AAAA', (
    WidgetTester tester,
  ) async {
    DateTime? choisie;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async => choisie = await choisirDate(
              context: context,
              initialDate: DateTime(2026, 12, 5),
              firstDate: DateTime(2000),
              lastDate: DateTime(2030),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.text('05/12/2026'), findsOneWidget);
    // 13/02 n'existe pas en MM/JJ : le jour est bien lu d'abord.
    await tester.enterText(find.byType(TextField), '13/02/2024');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(choisie, DateTime(2024, 2, 13));
  });

  group('vue « Bannis »', () {
    late FauxSyncAnnuaire sync;
    AnnuaireVue vue() =>
        AnnuaireVue(sync: sync, principal: false, onSessionFinie: () {});
    setUp(() => sync = FauxSyncAnnuaire());

    test('toutes les pages « ignoré », réduites à celles d’un humain', () async {
      sync.liste = (String? etat, _, int p) async => (
        lignes: <LigneAnnuaire>[
          ligneFictive('auto$p.example', etat: 'ignore'),
          ligneFictive('moi${2 - p}.example', etat: 'ignore', origine: 'manuel'),
        ],
        total: 401,
      );
      final AnnuaireVue v = vue();
      await v.filtrer(etat: kFiltreBannis);
      expect(sync.appels, <String>[
        'list ignore|null|0',
        'list ignore|null|1',
        'list ignore|null|2',
      ]);
      expect(v.lignes.map((LigneAnnuaire l) => l.unite), <String>[
        'moi0.example',
        'moi1.example',
        'moi2.example',
      ]);
      expect(v.total, 3);
      expect(v.pages, 1);
    });

    test('bannir : ajout, puis « ignoré » sur l’unité du serveur ; site déjà '
        'banni : rien de plus ; second geste en échec : dit', () async {
      final AnnuaireVue v = vue();
      sync.geste = (String route, _) async => ReponseGesteAnnuaire(
        issue: 'fait',
        unite: route == 'add' ? 'a.example' : null,
      );
      expect(await v.bannir('https://www.a.example/x'), isTrue);
      expect(
        sync.appels.where((String a) => !a.startsWith('list')),
        <String>['add https://www.a.example/x', 'decide a.example ignore'],
      );
      sync.appels.clear();
      sync.geste = (_, _) async =>
          const ReponseGesteAnnuaire(issue: 'refus', motif: 'archive');
      expect(await v.bannir('web.archive.org'), isFalse);
      expect(sync.appels.where((String a) => a.startsWith('decide')), isEmpty);
      expect(v.message, contains('déjà banni par le programme'));
      sync.geste = (String route, _) async => route == 'add'
          ? const ReponseGesteAnnuaire(issue: 'fait', unite: 'a.example')
          : throw Exception('coupure');
      expect(await v.bannir('a.example'), isFalse);
      expect(v.message, contains('PAS encore banni'));
      expect(v.messageErreur, isTrue);
      // Déjà dans la vue « Bannis » : rien n'est envoyé (l'ajout le rendrait
      // actif un instant).
      sync.liste = (_, _, _) async => (
        lignes: <LigneAnnuaire>[
          ligneFictive('a.example', etat: 'ignore', origine: 'manuel'),
        ],
        total: 1,
      );
      await v.filtrer(etat: kFiltreBannis);
      sync.appels.clear();
      expect(await v.bannir(' A.example '), isTrue);
      expect(sync.appels, isEmpty);
      expect(v.message, contains('déjà dans tes bannis'));
    });

    testWidgets('écran : ses sites avec leurs gestes, la liste du programme en '
        'lecture, le champ bannit', (WidgetTester tester) async {
      sync.liste = (String? etat, _, _) async => (
        lignes: <LigneAnnuaire>[
          if (etat == 'ignore')
            ligneFictive('moi.example', etat: 'ignore', origine: 'manuel')
          else
            ligneFictive('auto.example', etat: 'ignore'),
        ],
        total: 1,
      );
      await openDialog<void>(
        tester,
        (_) => AnnuaireDialog(
          creerVue: (VoidCallback fin) =>
              AnnuaireVue(sync: sync, principal: false, onSessionFinie: fin),
          deconnecter: () {},
        ),
      );
      await tester.pumpAndSettle();
      // Ignoré par le Scruteur seul : le propriétaire peut encore l'ignorer.
      expect(find.text('ignoré par le Scruteur'), findsOneWidget);
      expect(find.text(gesteLabel('ignore')), findsOneWidget);
      await tester.tap(find.byKey(const Key('annuaire_filtre')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bannis').last);
      await tester.pumpAndSettle();
      expect(find.text('ignoré par toi'), findsOneWidget);
      expect(find.text(gesteLabel('ignore')), findsNothing);
      expect(find.text('Tes sites ignorés (1)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('archive.org'),
        80,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('annuaire_bannis')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Bannir'), findsOneWidget);
      expect(find.text('Ajouter'), findsNothing);
    });
  });

  // La copie du panneau suit celle du serveur ; le miroir public du panneau
  // n'a pas ce fichier : essai sauté là-bas.
  final File parite = File(
    '../supabase/tests/fixtures/annuaire_panneau_parite.json',
  );
  test(
    'liste du programme égale à celle du serveur, sans les catégories encore '
    'proposées',
    () {
      final Map<String, dynamic> j =
          jsonDecode(parite.readAsStringSync()) as Map<String, dynamic>;
      final List<String> montres = <String>[
        for (final List<String> l in kBannisDuProgramme.values) ...l,
      ];
      final Set<String> serveur = <String>{
        for (final dynamic c in j['jamais_lus'] as List<dynamic>)
          if (const <String>{
            'video',
            'archive',
            'interdit',
          }.contains(c['categorie']))
            ...(c['domaines'] as List<dynamic>).cast<String>(),
      };
      for (final String d in (j['exclus'] as List<dynamic>).cast<String>()) {
        if (!serveur.any((String s) => s == d || d.endsWith('.$s'))) {
          serveur.add(d);
        }
      }
      expect(montres.toSet(), serveur);
      expect(montres.toSet().length, montres.length, reason: 'sans doublon');
    },
    skip: parite.existsSync() ? false : 'fichier de parité hors du miroir',
  );
}
