// P10 B6a (conception tools/PLAN_VISION2_P10_CONCEPTION.md §68, choix 2033) —
// tests VM : le panneau lit les contenus (liste et compte) par la route de
// lecture de l'EF (v99, `contents/list`) au jeton admin, jamais plus par la
// clé publique (que la règle de 0112, B6b, restreint pour l'appli) : corps
// exacts (vue `panneau` ou `compte`), lecture des lignes (colonnes de
// Content.fromJson, curseur `updated_at`), réponses hors forme, sans jeton
// (aucune requête), 401, compte indisponible (-1). Client HTTP simulé,
// adresses réservées (`.invalid`), aucun secret, aucun réseau.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/models/category.dart';
import 'package:mgt_admin/domain/models/content.dart';

import 'support/http_fixtures.dart';

const String _id1 = '00000000-0000-4000-8000-0000000b6a01';
const String _id2 = '00000000-0000-4000-8000-0000000b6a02';
const String _jeu = '11111111-1111-4111-8111-111111111111';

/// Ligne de la vue `panneau` (les 16 colonnes de la route, snake_case).
Map<String, Object?> _ligne(String id, {String maj = '2026-12-04T09:00:00.123456+00:00'}) =>
    <String, Object?>{
      'id': id,
      'game_id': _jeu,
      'category': 'mods',
      'url': 'https://exemple.invalid/c/$id',
      'title_source': 'Titre source',
      'title_admin': 'Titre admin',
      'image_url': 'https://exemple.invalid/i.webp',
      'published_at': '2026-11-20T10:00:00+00:00',
      'created_at': '2026-11-21T08:00:00+00:00',
      'validated': true,
      // Relecture de B6a (panneau#1) : valeur autre que le défaut de
      // Content.fromJson, pour prouver la lecture de la colonne.
      'is_video': true,
      'video_language': 'FR',
      'checked_at': '2026-11-22T11:00:00+00:00',
      'manual_date': true,
      'manual_check': true,
      'updated_at': maj,
    };

SupabaseSync _sync({String? jeton}) => SupabaseSync(
  supabaseUrl: 'https://exemple.invalid',
  anonKey: 'anon',
  catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
  adminToken: jeton ?? testJwt(),
  retryDelays: const <Duration>[Duration.zero, Duration.zero],
);

void main() {
  late List<http.Request> seen;
  setUp(() => seen = <http.Request>[]);

  group('fetchContents : route contents/list (vue panneau)', () {
    test('corps exact (vue, page, pageSize ; maj_depuis seulement avec un '
        'curseur), POST à l\'EF au jeton admin, jamais PostgREST', () async {
      http.Response page(http.Request req) => jsonResponse(<String, Object?>{
        'ok': true,
        'lignes': <Object?>[],
      });
      await withMock(seen, page, () => _sync().fetchContents(page: 2));
      await withMock(
        seen,
        page,
        () => _sync().fetchContents(
          page: 0,
          pageSize: 1000,
          since: '2026-12-04T09:58:00.000Z',
        ),
      );
      expect(seen, hasLength(2));
      for (final http.Request r in seen) {
        expect(isRoute(r, 'contents/list'), isTrue);
        expect(r.method, 'POST');
        expect(r.url.path, isNot(contains('/rest/v1/')));
        expect(r.headers['X-Admin-Token'], isNotEmpty);
      }
      expect(bodyOf(seen[0]), <String, Object?>{
        'vue': 'panneau',
        'page': 2,
        'pageSize': 1000,
      });
      expect(bodyOf(seen[1]), <String, Object?>{
        'vue': 'panneau',
        'page': 0,
        'pageSize': 1000,
        'maj_depuis': '2026-12-04T09:58:00.000Z',
      });
    });

    test('lignes lues comme avant (Content.fromJson après le passage en '
        'camelCase) ; curseur = plus grand updated_at ; fresh_token transmis '
        'puis retiré', () async {
      final String frais = testJwt(validFor: const Duration(hours: 3));
      final SupabaseSync s = _sync();
      final List<String> rafraichis = <String>[];
      s.onTokenRefreshed = rafraichis.add;
      final r = await withMock(
        seen,
        (http.Request req) => jsonResponse(<String, Object?>{
          'ok': true,
          'lignes': <Object?>[
            _ligne(_id1),
            _ligne(_id2, maj: '2026-12-04T09:30:00.654321+00:00'),
          ],
          'fresh_token': frais,
        }),
        () => s.fetchContents(),
      );
      expect(r.items, hasLength(2));
      final Content c = r.items.first;
      expect(c.id, _id1);
      expect(c.gameId, _jeu);
      expect(c.category, ContentCategory.mods);
      expect(c.url, 'https://exemple.invalid/c/$_id1');
      expect(c.titleSource, 'Titre source');
      expect(c.titleAdmin, 'Titre admin');
      expect(c.imageUrl, 'https://exemple.invalid/i.webp');
      expect(c.publishedAt, DateTime.utc(2026, 11, 20, 10));
      expect(c.createdAt, DateTime.utc(2026, 11, 21, 8));
      expect(c.validated, isTrue);
      expect(c.isVideo, isTrue);
      expect(c.videoLanguage, 'FR');
      expect(c.checkedAt, DateTime.utc(2026, 11, 22, 11));
      expect(c.manualDate, isTrue);
      expect(c.manualCheck, isTrue);
      expect(r.maxUpdatedAt, DateTime.parse('2026-12-04T09:30:00.654321+00:00'));
      expect(rafraichis, <String>[frais]);
    });

    test('réponse hors forme (sans « lignes », lignes non liste, ligne non '
        'objet) → AdminApiException « illisible », rien d\'appliqué', () async {
      for (final Object? corps in <Object?>[
        <String, Object?>{'ok': true},
        <String, Object?>{'ok': true, 'lignes': <String, Object?>{}},
        <String, Object?>{
          'ok': true,
          'lignes': <Object?>[_ligne(_id1), 'zz'],
        },
      ]) {
        await expectLater(
          withMock(
            seen,
            (http.Request req) => jsonResponse(corps),
            () => _sync().fetchContents(),
          ),
          throwsA(
            isA<AdminApiException>().having(
              (AdminApiException e) => e.message,
              'message',
              contains('illisible'),
            ),
          ),
          reason: '$corps',
        );
      }
    });

    test('sans jeton utilisable → AdminAuthException SANS requête ; 401 → '
        'AdminAuthException ; 400 → AdminApiException', () async {
      await expectLater(
        withMock(
          seen,
          (http.Request req) => jsonResponse(<String, Object?>{}),
          () => _sync(jeton: '').fetchContents(),
        ),
        throwsA(isA<AdminAuthException>()),
      );
      expect(seen, isEmpty);
      await expectLater(
        withMock(
          seen,
          (http.Request req) =>
              jsonResponse(<String, Object?>{'error': 'Non autorisé.'}, 401),
          () => _sync().fetchContents(),
        ),
        throwsA(isA<AdminAuthException>()),
      );
      await expectLater(
        withMock(
          seen,
          (http.Request req) => jsonResponse(<String, Object?>{
            'error': 'page invalide (entier de 0 à 999).',
          }, 400),
          () => _sync().fetchContents(page: 1000),
        ),
        throwsA(isA<AdminApiException>()),
      );
    });
  });

  group('fetchTableCount(\'contents\') : route contents/list (vue compte)', () {
    test('jeton utilisable → UN POST {vue: compte} → total', () async {
      final int n = await withMock(
        seen,
        (http.Request req) =>
            jsonResponse(<String, Object?>{'ok': true, 'total': 17442}),
        () => _sync().fetchTableCount('contents'),
      );
      expect(n, 17442);
      expect(seen, hasLength(1));
      expect(isRoute(seen.single, 'contents/list'), isTrue);
      expect(bodyOf(seen.single), <String, Object?>{'vue': 'compte'});
    });

    test('sans jeton utilisable (vide, illisible, expiré) ou avec un filtre → '
        '-1 SANS requête', () async {
      for (final String jeton in <String>[
        '',
        'jeton',
        testJwt(validFor: const Duration(minutes: -1)),
      ]) {
        final int n = await withMock(
          seen,
          (http.Request req) => jsonResponse(<String, Object?>{'total': 1}),
          () => _sync(jeton: jeton).fetchTableCount('contents'),
        );
        expect(n, -1, reason: jeton);
      }
      final int f = await withMock(
        seen,
        (http.Request req) => jsonResponse(<String, Object?>{'total': 1}),
        () => _sync().fetchTableCount('contents', filter: 'validated=eq.true'),
      );
      expect(f, -1);
      expect(seen, isEmpty);
    });

    test('total absent, négatif ou non entier, 401, 5xx (après rejeux) → -1, '
        'jamais d\'exception', () async {
      final List<http.Response Function(http.Request)> reponses =
          <http.Response Function(http.Request)>[
            (http.Request req) => jsonResponse(<String, Object?>{'ok': true}),
            (http.Request req) => jsonResponse(<String, Object?>{'total': -3}),
            (http.Request req) => jsonResponse(<String, Object?>{'total': 2.5}),
            (http.Request req) => jsonResponse(<String, Object?>{'total': '9'}),
            (http.Request req) =>
                jsonResponse(<String, Object?>{'error': 'Non autorisé.'}, 401),
            (http.Request req) =>
                jsonResponse(<String, Object?>{'error': 'zz'}, 500),
          ];
      for (final http.Response Function(http.Request) r in reponses) {
        expect(
          await withMock(seen, r, () => _sync().fetchTableCount('contents')),
          -1,
        );
      }
    });

    test('autres tables : comptage PostgREST inchangé (HEAD, clé publique)', () async {
      final int n = await withMock(
        seen,
        (http.Request req) =>
            http.Response('', 200, headers: const {'content-range': '*/7'}),
        () => _sync(jeton: '').fetchTableCount('games'),
      );
      expect(n, 7);
      expect(seen.single.method, 'HEAD');
      expect(seen.single.url.path, '/rest/v1/games');
    });
  });
}
