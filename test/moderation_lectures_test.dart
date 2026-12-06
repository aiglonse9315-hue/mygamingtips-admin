// Onglet « Lectures » de l'écran Modération (P10 A1174a ; conception
// tools/PLAN_VISION2_P10_CONCEPTION.md §70, choix 2091 ; réponse Q9 « A » du
// propriétaire) : modèle (lecture tolérante ; valeurs du serveur distinctes
// des replis), routes du panneau (corps exacts, réponse illisible, 404),
// onglet (vide, liste, 403, 401, « Suspendre la lecture » et « Lever » après
// confirmation, bilans, relecture, erreur de liste et « Réessayer », échec
// d'action incertain ou certain, 401 pendant une action, bouton occupé, pages,
// page devenue vide, relecture sur « Actualiser », infobulles) et pastille
// « Lectures : N à traiter » de l'en-tête. LIMITE : l'écran Modération
// (Provider) n'est monté par aucun essai ; son câblage (pastille relue par
// onChanged après une action, refreshSeq de l'onglet sur « Actualiser ») n'est
// prouvé par rien : le regard P1 du propriétaire ne voit que l'ouverture
// (pastille et onglet). Aucun réseau.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/models/lectures_appli.dart';
import 'package:mgt_admin/domain/moderation_screen_rules.dart';
import 'package:mgt_admin/ui/screens/moderation/lectures_tab.dart';
import 'package:mgt_admin/ui/screens/moderation/moderation_common.dart';
import 'package:mgt_admin/ui/widgets/moderation/moderation_ui.dart' show kButtonSpinner;

import 'support/http_fixtures.dart';
import 'support/widget_fixtures.dart';

const String _u1 = '11111111-2222-4333-8444-555555555555';
const String _u2 = '66666666-7777-4888-9999-aaaaaaaaaaaa';

Map<String, Object?> _ligne(String id, {String? suspenduLe, int jours = 3}) =>
    <String, Object?>{
      'user_id': id,
      'pseudo': 'Joueur $jours',
      'email': 'j$jours@exemple.invalid',
      'jours': jours,
      'refus': 12,
      'limites': <String>['minute', 'jeux'],
      'derniere': '2026-12-06T03:00:00+00:00',
      'suspendu_le': suspenduLe,
      'suspendu_par': suspenduLe == null ? null : 'owner',
    };

Map<String, Object?> _page(
  List<Map<String, Object?>> lignes, {
  int aTraiter = 1,
  int? total,
  int fenetre = 7,
  int seuil = 3,
}) =>
    <String, Object?>{
      'resultat': 'ok',
      'total': total ?? lignes.length,
      'a_traiter': aTraiter,
      'fenetre_jours': fenetre,
      'seuil_jours': seuil,
      'suspects': lignes,
    };

/// `SupabaseSync` factice : réponses préparées, appels notés, aucun réseau.
class _FakeSync extends SupabaseSync {
  _FakeSync()
    : super(
        supabaseUrl: 'https://exemple.invalid',
        anonKey: 'anon',
        catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
        adminToken: testJwt(),
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

  final List<String> calls = <String>[];
  Map<String, Object?> donnees = _page(<Map<String, Object?>>[], aTraiter: 0);

  /// Pages préparées une à une (sinon [donnees]).
  final Map<int, Map<String, Object?>> pages = <int, Map<String, Object?>>{};
  String suspendre = 'suspendu';
  String lever = 'leve';
  Object? erreurListe;
  Object? erreurAction;

  /// Suspension en attente (bouton occupé) tant qu'elle n'est pas complétée.
  Completer<String>? attente;

  @override
  Future<LecturesPage> fetchLectures({int page = 0, int pageSize = 50}) async {
    calls.add('liste $page $pageSize');
    final Object? e = erreurListe;
    if (e != null) throw e;
    return LecturesPage.fromJson(pages[page] ?? donnees);
  }

  @override
  Future<String> suspendreLecture(String userId) async {
    calls.add('suspendre $userId');
    final Object? e = erreurAction;
    if (e != null) throw e;
    final Completer<String>? c = attente;
    if (c != null) return c.future;
    return suspendre;
  }

  @override
  Future<String> leverLecture(String userId) async {
    calls.add('lever $userId');
    final Object? e = erreurAction;
    if (e != null) throw e;
    return lever;
  }
}

Future<void> _pumpTab(WidgetTester tester, Widget tab) async {
  setWindow(tester, const Size(1400, 2400));
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: tab)));
  await tester.pump();
  await tester.pump();
}

/// Laisse expirer les SnackBar affichées (une à la fois) : aucun minuteur en
/// attente à la fin d'un essai.
Future<void> _drainSnacks(WidgetTester tester) async {
  for (int i = 0; i < 3; i++) {
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
  }
}

void main() {
  group('modèle', () {
    test('page complète ; lecture tolérante des lignes', () {
      final LecturesPage p = LecturesPage.fromJson(<String, dynamic>{
        ..._page(<Map<String, Object?>>[
          _ligne(_u1),
          _ligne(_u2, suspenduLe: '2026-12-05T10:00:00+00:00', jours: 0),
        ], aTraiter: 37, fenetre: 9, seuil: 4),
        'total': 120.0,
      });
      // Valeurs du serveur, toutes distinctes des replis (2 lignes, 1 non suspendue, 7 et 3).
      expect([p.total, p.aTraiter, p.fenetreJours, p.seuilJours], <int>[120, 37, 9, 4]);
      final LectureSuspect a = p.suspects[0];
      expect([a.userId, a.pseudo, a.email, a.jours, a.refus], <Object?>[_u1, 'Joueur 3', 'j3@exemple.invalid', 3, 12]);
      expect(a.limites, <String>['minute', 'jeux']);
      expect(a.derniere, DateTime.utc(2026, 12, 6, 3));
      expect([a.suspendu, a.suspenduPar], <Object?>[false, null]);
      expect([p.suspects[1].suspendu, p.suspects[1].suspenduPar], <Object?>[true, 'owner']);
      final LecturesPage t = LecturesPage.fromJson(<String, dynamic>{
        'suspects': <Object?>[
          null,
          'x',
          <String, Object?>{'pseudo': 'sans id'},
          <String, Object?>{'user_id': _u1, 'jours': 'trois', 'limites': <Object?>['minute', 5, null]},
        ],
      });
      expect(t.suspects.length, 1);
      expect([t.suspects[0].jours, t.suspects[0].limites, t.total, t.aTraiter, t.fenetreJours, t.seuilJours],
          <Object?>[0, <String>['minute'], 1, 1, 7, 3]);
      expect(LecturesPage.fromJson(<String, dynamic>{}).suspects, isEmpty);
    });

    test('libellés : limites, pastille, aide, bilans', () {
      expect(<String>['minute', 'jour', 'jeux', 'ip', 'zz'].map(limiteLectureLabel).toList(),
          <String>['par minute', 'par jour', 'jeux du jour', 'adresse IP', 'zz']);
      expect(lecturesPillLabel(4), 'Lectures : 4 à traiter');
      expect(lecturesHelp(3, 7), contains('au moins 3 jour(s) sur les 7 derniers'));
      expect([suspendreLectureBilan('suspendu'), suspendreLectureBilan('deja_suspendu')],
          <String>['Lecture suspendue.', 'Ce compte était déjà suspendu.']);
      expect([leverLectureBilan('leve'), leverLectureBilan('non_suspendu')],
          <String>['Suspension levée.', 'Ce compte n\'était pas suspendu.']);
    });
  });

  group('routes du panneau', () {
    test('fetchLectures : route, corps exact (taille bornée à 200), suspects exigés', () async {
      final List<http.Request> seen = <http.Request>[];
      final LecturesPage p = await withMock(seen, (http.Request r) => jsonResponse(_page(<Map<String, Object?>>[_ligne(_u1)])),
          () => fakeSync().fetchLectures(page: 2, pageSize: 500));
      expect(isRoute(seen.single, 'moderation/lectures-list'), isTrue);
      expect(bodyOf(seen.single), <String, Object?>{'page': 2, 'pageSize': 200});
      expect(p.suspects.single.userId, _u1);
      await expectLater(
        withMock(<http.Request>[], (http.Request r) => jsonResponse(<String, Object?>{'resultat': 'ok'}),
            () => fakeSync().fetchLectures()),
        throwsA(isA<AdminApiException>().having((AdminApiException e) => e.statusCode, 'statut', 200)),
      );
    });

    test('suspendreLecture et leverLecture : routes, {user_id}, issues admises, sinon illisible ; 404', () async {
      for (final (String route, Future<String> Function(SupabaseSync s) appel, List<String> admises, String autre) in <(
        String,
        Future<String> Function(SupabaseSync),
        List<String>,
        String,
      )>[
        ('moderation/lectures-suspendre', (SupabaseSync s) => s.suspendreLecture(_u1), <String>['suspendu', 'deja_suspendu'], 'leve'),
        ('moderation/lectures-lever', (SupabaseSync s) => s.leverLecture(_u1), <String>['leve', 'non_suspendu'], 'suspendu'),
      ]) {
        for (final String issue in admises) {
          final List<http.Request> seen = <http.Request>[];
          final String r = await withMock(seen, (http.Request q) => jsonResponse(<String, Object?>{'result': issue}),
              () => appel(fakeSync()));
          expect(r, issue);
          expect(isRoute(seen.single, route), isTrue);
          expect(bodyOf(seen.single), <String, Object?>{'user_id': _u1});
        }
        await expectLater(
          withMock(<http.Request>[], (http.Request q) => jsonResponse(<String, Object?>{'result': autre}),
              () => appel(fakeSync())),
          throwsA(isA<AdminApiException>().having((AdminApiException e) => e.statusCode, 'statut', 200)),
        );
        await expectLater(
          withMock(<http.Request>[], (http.Request q) => jsonResponse(<String, Object?>{'error': 'Compte introuvable.'}, 404),
              () => appel(fakeSync())),
          throwsA(isA<AdminApiException>().having((AdminApiException e) => e.isNotFound, '404', isTrue)),
        );
      }
    });
  });

  group('onglet « Lectures »', () {
    testWidgets('vide : message, aide lue du serveur ; une seule lecture', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()..donnees = _page(<Map<String, Object?>>[], aTraiter: 0, fenetre: 9, seuil: 4);
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      expect(find.byKey(const Key('moderation-lectures-empty')), findsOneWidget);
      expect(find.text(kNoLecturesMessage), findsOneWidget);
      expect(find.textContaining('au moins 4 jour(s) sur les 9 derniers'), findsOneWidget);
      expect(s.calls, <String>['liste 0 $kLecturesPageSize']);
    });

    testWidgets('liste : compte actif « Suspendre la lecture », compte suspendu « Lever »', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[
          _ligne(_u1),
          _ligne(_u2, suspenduLe: '2026-12-05T10:00:00+00:00', jours: 0),
        ], fenetre: 9);
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      expect(find.byKey(const Key('moderation-lectures-table')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('moderation-lecture-lever-$_u2')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')),
          matching: find.text('Suspendre la lecture'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('moderation-lecture-lever-$_u2')),
          matching: find.text('Lever'),
        ),
        findsOneWidget,
      );
      expect(find.text('3 / 9'), findsOneWidget);
      expect(find.text('par minute, jeux du jour'), findsNWidgets(2));
      final Text etat = tester.widget<Text>(find.byKey(const ValueKey<String>('moderation-lecture-etat-$_u2')));
      expect(etat.data, allOf(startsWith('Suspendu le '), endsWith(' par owner')));
      expect(tester.widget<Text>(find.byKey(const ValueKey<String>('moderation-lecture-etat-$_u1'))).data, 'Actif');
    });

    testWidgets('suspendre : confirmation, appel, bilan, relecture, en-tête prévenu ; annuler : rien', (WidgetTester tester) async {
      int changes = 0;
      final _FakeSync s = _FakeSync()..donnees = _page(<Map<String, Object?>>[_ligne(_u1)]);
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}, onChanged: () => changes++));
      await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')));
      await tester.pumpAndSettle();
      expect(find.text(kSuspendreLectureTitle), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(s.calls, <String>['liste 0 $kLecturesPageSize']);
      await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspendre la lecture').last);
      await tester.pumpAndSettle();
      expect(s.calls, <String>['liste 0 $kLecturesPageSize', 'suspendre $_u1', 'liste 0 $kLecturesPageSize']);
      expect(find.text('Lecture suspendue.'), findsOneWidget);
      expect(changes, 1);
      await _drainSnacks(tester);
    });

    testWidgets('lever « non_suspendu » : bilan dédié ; erreur d\'action : message d\'erreur, aucun plantage', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[_ligne(_u2, suspenduLe: '2026-12-05T10:00:00+00:00')])
        ..lever = 'non_suspendu';
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-lever-$_u2')));
      await tester.pumpAndSettle();
      expect(find.text(kLeverLectureTitle), findsOneWidget);
      await tester.tap(find.text('Lever').last);
      await tester.pumpAndSettle();
      expect(find.text('Ce compte n\'était pas suspendu.'), findsOneWidget);
      await _drainSnacks(tester);
      s.erreurAction = const AdminApiException(404, 'Compte introuvable.');
      await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-lever-$_u2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lever').last);
      await tester.pumpAndSettle();
      expect(find.text('Compte introuvable.'), findsOneWidget);
      expect(s.calls.where((String c) => c.startsWith('lever')).length, 2);
      await _drainSnacks(tester);
    });

    testWidgets('403 → réservé au compte principal ; 401 → déconnexion', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()..erreurListe = const AdminForbiddenException('Accès réservé au compte principal.');
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      expect(find.byType(ModerationForbiddenView), findsOneWidget);
      int deconnexions = 0;
      final _FakeSync t = _FakeSync()..erreurListe = const AdminAuthException('Session expirée.');
      // Clé neuve : un onglet NEUF (sinon Flutter garde l'état du premier, sans relecture).
      await _pumpTab(tester, LecturesTab(key: const Key('neuf'), sync: t, onAuthError: () => deconnexions++));
      expect(deconnexions, 1);
    });

    testWidgets('erreur de liste : bandeau et « Réessayer » ; relue, la liste revient', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[_ligne(_u1)])
        ..erreurListe = const AdminApiException(503, 'Service indisponible.');
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      expect(find.byType(ModerationErrorBanner), findsOneWidget);
      expect(
        find.descendant(of: find.byType(ModerationErrorBanner), matching: find.textContaining('Service indisponible.')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('moderation-lectures-table')), findsNothing);
      s.erreurListe = null;
      await tester.tap(find.text('Réessayer'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(ModerationErrorBanner), findsNothing);
      expect(find.byKey(const Key('moderation-lectures-table')), findsOneWidget);
      expect(s.calls, <String>['liste 0 $kLecturesPageSize', 'liste 0 $kLecturesPageSize']);
    });

    testWidgets('action en échec incertain : page et en-tête relus ; échec certain : rien de relu', (WidgetTester tester) async {
      int changes = 0;
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[_ligne(_u1)])
        ..erreurAction = const AdminApiException(503, 'Service indisponible.');
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}, onChanged: () => changes++));
      Future<void> suspendre() async {
        await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Suspendre la lecture').last);
        await tester.pumpAndSettle();
      }

      await suspendre();
      expect(s.calls, <String>['liste 0 $kLecturesPageSize', 'suspendre $_u1', 'liste 0 $kLecturesPageSize']);
      expect(changes, 1, reason: 'issue inconnue : l\'en-tête est relu');
      await _drainSnacks(tester);
      s.erreurAction = const AdminApiException(404, 'Compte introuvable.');
      await suspendre();
      expect(s.calls.skip(3).toList(), <String>['suspendre $_u1'], reason: 'échec certain : aucune relecture');
      expect(changes, 1);
      await _drainSnacks(tester);
    });

    testWidgets('401 pendant une action → déconnexion, sans relecture', (WidgetTester tester) async {
      int deconnexions = 0;
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[_ligne(_u1)])
        ..erreurAction = const AdminAuthException('Session expirée.');
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () => deconnexions++));
      await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspendre la lecture').last);
      await tester.pumpAndSettle();
      expect(deconnexions, 1);
      expect(s.calls, <String>['liste 0 $kLecturesPageSize', 'suspendre $_u1']);
    });

    testWidgets('pendant l\'action : bouton inactif et indicateur ; ensuite, bouton rendu', (WidgetTester tester) async {
      final Completer<String> attente = Completer<String>();
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[_ligne(_u1)])
        ..attente = attente;
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      final Finder bouton = find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1'));
      await tester.tap(bouton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspendre la lecture').last);
      await tester.pump();
      await tester.pump();
      expect(tester.widget<OutlinedButton>(bouton).onPressed, isNull);
      expect(find.byWidget(kButtonSpinner), findsOneWidget);
      attente.complete('suspendu');
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(bouton).onPressed, isNotNull);
      expect(find.byWidget(kButtonSpinner), findsNothing);
      await _drainSnacks(tester);
    });

    testWidgets('pages : page suivante lue ; « Actualiser » sur une page devenue vide → dernière page valide', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()
        ..pages[0] = _page(<Map<String, Object?>>[_ligne(_u1)], total: 75)
        ..pages[1] = _page(<Map<String, Object?>>[_ligne(_u2, jours: 4)], total: 75);
      Widget onglet(int seq) => LecturesTab(sync: s, onAuthError: () {}, refreshSeq: seq);
      await _pumpTab(tester, onglet(0));
      // Même refreshSeq : aucune relecture.
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: onglet(0))));
      await tester.pump();
      expect(s.calls, <String>['liste 0 $kLecturesPageSize']);
      await tester.tap(find.byTooltip('Page suivante'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('moderation-lecture-pseudo-$_u2')), findsOneWidget);
      // La liste a raccourci (50 comptes) : relue sur « Actualiser », la page 1 revient vide → page 0.
      s.pages[0] = _page(<Map<String, Object?>>[_ligne(_u1)], total: 50);
      s.pages[1] = _page(<Map<String, Object?>>[], total: 50, aTraiter: 0);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: onglet(1))));
      await tester.pump();
      await tester.pump();
      expect(s.calls, <String>[
        'liste 0 $kLecturesPageSize',
        'liste 1 $kLecturesPageSize',
        'liste 1 $kLecturesPageSize',
        'liste 0 $kLecturesPageSize',
      ]);
      expect(find.byKey(const Key('moderation-lectures-empty')), findsNothing);
      expect(find.byKey(const ValueKey<String>('moderation-lecture-pseudo-$_u1')), findsOneWidget);
    });

    testWidgets('page 4 devenue vide → dernière page valide (2) ; action, échec incertain et « Réessayer » relisent la page 2', (WidgetTester tester) async {
      int changes = 0;
      final _FakeSync s = _FakeSync()
        ..pages[0] = _page(<Map<String, Object?>>[_ligne(_u1)], total: 250)
        ..pages[4] = _page(<Map<String, Object?>>[_ligne(_u2, jours: 4)], total: 250);
      Widget onglet(int seq) => LecturesTab(sync: s, onAuthError: () {}, onChanged: () => changes++, refreshSeq: seq);
      await _pumpTab(tester, onglet(0));
      await tester.tap(find.byTooltip('Dernière page'));
      await tester.pump();
      await tester.pump();
      expect(s.calls, <String>['liste 0 $kLecturesPageSize', 'liste 4 $kLecturesPageSize']);
      // La liste a raccourci (120 comptes : pages 0 à 2) ; « Actualiser » : la page 4 revient vide → page 2 (ni 3 ni 0).
      s.pages[4] = _page(<Map<String, Object?>>[], total: 120, aTraiter: 0);
      s.pages[2] = _page(<Map<String, Object?>>[_ligne(_u1)], total: 120);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: onglet(1))));
      await tester.pump();
      await tester.pump();
      expect(s.calls.skip(2).toList(), <String>['liste 4 $kLecturesPageSize', 'liste 2 $kLecturesPageSize']);
      Future<void> suspendre() async {
        await tester.tap(find.byKey(const ValueKey<String>('moderation-lecture-suspendre-$_u1')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Suspendre la lecture').last);
        await tester.pumpAndSettle();
      }

      // Action réussie sur la page 2 : la page 2 est relue (pas la page 0).
      await suspendre();
      expect(s.calls.skip(4).toList(), <String>['suspendre $_u1', 'liste 2 $kLecturesPageSize']);
      await _drainSnacks(tester);
      // Échec incertain sur la page 2 : la page 2 est relue, l'en-tête aussi.
      s.erreurAction = const AdminApiException(503, 'Service indisponible.');
      await suspendre();
      expect(s.calls.skip(6).toList(), <String>['suspendre $_u1', 'liste 2 $kLecturesPageSize']);
      expect(changes, 2);
      await _drainSnacks(tester);
      // Erreur de liste sur la page 2, puis « Réessayer » : la page 2 est relue.
      s.erreurAction = null;
      s.erreurListe = const AdminApiException(503, 'Service indisponible.');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: onglet(2))));
      await tester.pump();
      await tester.pump();
      expect(find.byType(ModerationErrorBanner), findsOneWidget);
      s.erreurListe = null;
      await tester.tap(find.text('Réessayer'));
      await tester.pump();
      await tester.pump();
      expect(s.calls.skip(8).toList(), <String>['liste 2 $kLecturesPageSize', 'liste 2 $kLecturesPageSize']);
      expect(find.byType(ModerationErrorBanner), findsNothing);
    });

    testWidgets('page vide que le total couvre encore → page précédente (jamais la même : fin assurée)', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()
        ..pages[0] = _page(<Map<String, Object?>>[_ligne(_u1)], total: 100)
        ..pages[1] = _page(<Map<String, Object?>>[], total: 100, aTraiter: 0);
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      await tester.tap(find.byTooltip('Page suivante'));
      await tester.pump();
      await tester.pump();
      // Dernière page selon le total : (100 - 1) ~/ 50 = 1, la page demandée ; la page précédente est lue.
      expect(s.calls, <String>['liste 0 $kLecturesPageSize', 'liste 1 $kLecturesPageSize', 'liste 0 $kLecturesPageSize']);
      expect(find.byKey(const ValueKey<String>('moderation-lecture-pseudo-$_u1')), findsOneWidget);
    });

    testWidgets('compte : infobulles avec la valeur entière et l\'identifiant', (WidgetTester tester) async {
      final _FakeSync s = _FakeSync()
        ..donnees = _page(<Map<String, Object?>>[
          _ligne(_u1),
          <String, Object?>{..._ligne(_u2, jours: 4), 'pseudo': null, 'email': null},
        ]);
      await _pumpTab(tester, LecturesTab(sync: s, onAuthError: () {}));
      RevealedCell cellule(String k) => tester.widget<RevealedCell>(find.byKey(ValueKey<String>(k)));
      expect(cellule('moderation-lecture-pseudo-$_u1').tooltip, 'Joueur 3');
      expect(cellule('moderation-lecture-email-$_u1').tooltip, 'j3@exemple.invalid\n$_u1');
      expect(cellule('moderation-lecture-pseudo-$_u2').tooltip, isNull);
      expect(cellule('moderation-lecture-email-$_u2').tooltip, _u2);
    });
  });

  group('en-tête', () {
    testWidgets('pastille « Lectures : N à traiter » seulement quand le compte est lu', (WidgetTester tester) async {
      setWindow(tester, const Size(1400, 800));
      Widget entete(int? n) => MaterialApp(
        home: Scaffold(
          body: ModerationHeader(settings: null, lecturesATraiter: n, onRefresh: () {}, onOpenSettings: () {}),
        ),
      );
      await tester.pumpWidget(entete(2));
      expect(find.byKey(const Key('moderation-header-lectures')), findsOneWidget);
      expect(find.text('Lectures : 2 à traiter'), findsOneWidget);
      await tester.pumpWidget(entete(null));
      expect(find.byKey(const Key('moderation-header-lectures')), findsNothing);
    });
  });
}
