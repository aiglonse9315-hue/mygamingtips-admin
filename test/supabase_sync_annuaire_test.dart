// Accès aux routes de l'annuaire (annuaire-lignes/list, decide, add,
// delete) : corps EXACTS envoyés, lecture des réponses, tentatives, erreurs
// (404 d'un serveur pas encore à jour, 403, 400, 503). Client HTTP simulé,
// unités fictives, aucun réseau.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';

import 'support/http_fixtures.dart';

void main() {
  late List<http.Request> seen;
  setUp(() => seen = <http.Request>[]);

  group('fetchAnnuaireLignes', () {
    test('corps minimal {page, pageSize} : etat et recherche absents', () async {
      final r = await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{
          'ok': true,
          'lignes': <Object?>[
            <String, dynamic>{'unite': 'a.example', 'etat': 'actif'},
            'pas un objet',
            <String, dynamic>{'etat': 'actif'},
            <String, dynamic>{'unite': 'b.example', 'autre_version': true},
          ],
          'total': 7,
          'page': 0,
          'pageSize': 50,
          'fresh_token': 'x',
        }),
        () => fakeSync().fetchAnnuaireLignes(),
      );
      expect(isRoute(seen.single, 'annuaire-lignes/list'), isTrue);
      expect(bodyOf(seen.single), <String, dynamic>{'page': 0, 'pageSize': 50});
      expect(r.total, 7);
      expect(r.lignes.map((LigneAnnuaire l) => l.unite).toList(), <String>['a.example', 'b.example']);
      expect(r.lignes.last.autreVersion, isTrue);
    });

    test('etat et recherche envoyés tels quels', () async {
      await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{'lignes': <Object?>[], 'total': 0}),
        () => fakeSync().fetchAnnuaireLignes(etat: 'a_verifier', recherche: 'wiki', page: 3),
      );
      expect(bodyOf(seen.single), <String, dynamic>{
        'page': 3,
        'pageSize': 50,
        'etat': 'a_verifier',
        'recherche': 'wiki',
      });
    });

    for (final Map<String, dynamic> corps in <Map<String, dynamic>>[
      <String, dynamic>{'total': 1},
      <String, dynamic>{'lignes': 'x', 'total': 1},
      <String, dynamic>{'lignes': <Object?>[]},
      <String, dynamic>{'lignes': <Object?>[], 'total': -1},
      <String, dynamic>{'lignes': <Object?>[], 'total': 1.5},
      <String, dynamic>{'lignes': <Object?>[], 'total': '3'},
    ]) {
      test('réponse hors forme $corps → réponse illisible (issue inconnue)', () async {
        await expectLater(
          withMock(seen, (_) => jsonResponse(corps), () => fakeSync().fetchAnnuaireLignes()),
          throwsA(isA<AdminApiException>().having((AdminApiException e) => isUncertainFailure(e), 'incertaine', isTrue)),
        );
      });
    }

    test('404 (serveur pas encore à jour) → AdminApiException.isNotFound', () async {
      await expectLater(
        withMock(seen, (_) => jsonResponse(<String, dynamic>{'error': 'Route inconnue : annuaire-lignes/list'}, 404),
            () => fakeSync().fetchAnnuaireLignes()),
        throwsA(isA<AdminApiException>().having((AdminApiException e) => e.isNotFound, 'isNotFound', isTrue)),
      );
      expect(seen, hasLength(1)); // un 404 n'est jamais rejoué
    });
  });

  group('gestes', () {
    test('decide : corps exact {unite, etat}', () async {
      final ReponseGesteAnnuaire r = await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{'ok': true, 'issue': 'fait'}),
        () => fakeSync().decideAnnuaire('a.example', 'ignore'),
      );
      expect(isRoute(seen.single, 'annuaire-lignes/decide'), isTrue);
      expect(bodyOf(seen.single), <String, dynamic>{'unite': 'a.example', 'etat': 'ignore'});
      expect(r.issue, 'fait');
      expect(r.tentatives, 1);
    });

    test('add : corps exact {saisie} envoyé tel quel ; unité et levée lues', () async {
      final ReponseGesteAnnuaire r = await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{'ok': true, 'issue': 'fait', 'unite': 'a.example', 'levee': true}),
        () => fakeSync().addAnnuaire('  https://A.example/page  '),
      );
      expect(isRoute(seen.single, 'annuaire-lignes/add'), isTrue);
      expect(bodyOf(seen.single), <String, dynamic>{'saisie': '  https://A.example/page  '});
      expect(r.unite, 'a.example');
      expect(r.levee, isTrue);
    });

    test('delete : corps exact {unite}', () async {
      await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{'ok': true, 'issue': 'deja'}),
        () => fakeSync().deleteAnnuaire('a.example'),
      );
      expect(isRoute(seen.single, 'annuaire-lignes/delete'), isTrue);
      expect(bodyOf(seen.single), <String, dynamic>{'unite': 'a.example'});
    });

    test('réponse perdue (500) puis rejouée → deja avec 2 tentatives', () async {
      int n = 0;
      final ReponseGesteAnnuaire r = await withMock(
        seen,
        (_) => ++n == 1
            ? jsonResponse(<String, dynamic>{'error': 'x'}, 500)
            : jsonResponse(<String, dynamic>{'ok': true, 'issue': 'deja'}),
        () => fakeSync().decideAnnuaire('a.example', 'actif'),
      );
      expect(seen, hasLength(2));
      expect(r.issue, 'deja');
      expect(r.tentatives, 2);
    });

    test('issue inconnue → inconnue', () async {
      final ReponseGesteAnnuaire r = await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{'ok': true, 'issue': 'acceptee'}),
        () => fakeSync().decideAnnuaire('a.example', 'actif'),
      );
      expect(r.issue, kIssueInconnue);
    });

    test('403 → AdminForbiddenException au texte du serveur', () async {
      await expectLater(
        withMock(seen, (_) => jsonResponse(<String, dynamic>{'error': 'Accès réservé au compte principal.'}, 403),
            () => fakeSync().deleteAnnuaire('a.example')),
        throwsA(isA<AdminForbiddenException>()
            .having((AdminForbiddenException e) => e.message, 'message', 'Accès réservé au compte principal.')),
      );
    });

    test('400 → AdminApiException 400, sans rejeu', () async {
      await expectLater(
        withMock(seen, (_) => jsonResponse(<String, dynamic>{'error': 'unite invalide.'}, 400),
            () => fakeSync().decideAnnuaire('a.example', 'actif')),
        throwsA(isA<AdminApiException>().having((AdminApiException e) => e.statusCode, 'statut', 400)),
      );
      expect(seen, hasLength(1));
    });

    test('503 « reessayer » rejoué par le client puis rendu avec son code', () async {
      await expectLater(
        withMock(
          seen,
          (_) => jsonResponse(<String, dynamic>{'error': 'Service momentanément indisponible.', 'code': 'reessayer'}, 503),
          () => fakeSync().decideAnnuaire('a.example', 'actif'),
        ),
        throwsA(isA<AdminApiException>()
            .having((AdminApiException e) => e.statusCode, 'statut', 503)
            .having((AdminApiException e) => e.body['code'], 'code', 'reessayer')),
      );
      expect(seen, hasLength(3)); // 1 envoi + 2 rejeux (fakeSync)
    });
  });
}
