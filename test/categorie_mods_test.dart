// P10 L0c « Patch / MoD : panneau » (conception P10 §5 bis.5 et §19) :
// présélection unique (`categorie_fine`, anciens avis `category_v` 2,
// interrupteur « Catégorie MoD ouverte »), libellés D10, catégorie inconnue
// jamais réécrite, caches invalidés au premier démarrage, `toJson` complet.
// Aucune dépendance dart:html — exécuté en VM par `flutter test`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mgt_admin/data/local_storage.dart';
import 'package:mgt_admin/data/store.dart';
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/categorie_preselection.dart';
import 'package:mgt_admin/domain/models/category.dart';
import 'package:mgt_admin/domain/models/content.dart';
import 'package:mgt_admin/domain/models/suggestion.dart';
import 'package:mgt_admin/state/store_controller.dart';
import 'package:mgt_admin/ui/screens/contents_screen.dart';
import 'package:provider/provider.dart';

import 'support/http_fixtures.dart' show testJwt;

/// Avis d'une vidéo (`suggested_category` [cat], `category_v` [v]).
AiRecommendation _avis(
  String? cat, {
  int? v,
  String? fine,
  String? famille,
}) => AiRecommendation.fromJson(<String, dynamic>{
  'verdict': 'recommended',
  'confidence': 0.9,
  'reason': 'Raison neutre',
  'suggested_category': ?cat,
  'category_v': ?v,
  'categorie_fine': ?fine,
  if (famille != null)
    'patch_mod_hint': <String, dynamic>{'term': 'terme', 'family': famille},
});

/// Présélection d'une vidéo, MoD ouvert ou fermé.
(ContentCategory, NotePreselection) _pre(
  AiRecommendation? ai, {
  bool modOuvert = true,
  bool estVideo = true,
}) {
  final r = preselectionCategorie(
    ai,
    estVideo: estVideo,
    modOuvert: modOuvert,
  );
  return (r.categorie, r.note);
}

/// Deux contenus en cache (mode aperçu local) : catégorie inconnue, MoD.
const String _contenus = '''
[{"id":"c-inconnu","gameId":"g1","category":"tutos","url":"https://exemple.invalid/a",
  "publishedAt":"2026-10-01T00:00:00.000Z"},
 {"id":"c-mod","gameId":"g1","category":"mods","url":"https://exemple.invalid/b",
  "publishedAt":"2026-10-01T00:00:00.000Z"}]''';

Store _store({String contents = '[]'}) => Store(
  gamesSeed: '[]',
  contentsSeed: contents,
  suggestionsSeed: '[]',
  bannedSeed: '[]',
  plusSeed: '[]',
);

/// `SupabaseSync` factice : catalogue vide ; compte les écritures de
/// contenus (aucune n'est attendue pour une catégorie inconnue).
class _FakeSync extends SupabaseSync {
  _FakeSync()
    : super(
        supabaseUrl: 'https://exemple.invalid',
        anonKey: 'anon',
        catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
        adminToken: testJwt(),
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

  int ecritures = 0;

  @override
  Future<Content> upsertContent(
    Content content, {
    bool langueAdmin = false,
  }) async {
    ecritures++;
    return content;
  }

  @override
  Future<({List<Content> items, DateTime? maxUpdatedAt})> fetchContents({
    int page = 0,
    int pageSize = 1000,
    String? since,
  }) async => (items: <Content>[], maxUpdatedAt: null);

  @override
  Future<int> fetchTableCount(String table, {String? filter}) async => 0;
}

final MockClient _neutralHttp = MockClient((http.Request req) async {
  final bool read = req.method == 'GET' || req.method == 'HEAD';
  return http.Response(
    read ? '[]' : '{}',
    200,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
});

void main() {
  setUp(browserLocalStorage.clear);

  group('Libellés (D10) et enum', () {
    test('Guide, Patch, MoD, Links ; MoD violet, icône extension', () {
      expect(ContentCategory.values.map((c) => c.name), <String>[
        'video',
        'guides',
        'mods',
        'links',
      ]);
      expect(ContentCategory.values.map((c) => c.label), <String>[
        'Guide',
        'Patch',
        'MoD',
        'Links',
      ]);
      expect(ContentCategory.mods.icon, Icons.extension_rounded);
      expect(ContentCategory.mods.color, const Color(0xFFAF52DE));
    });
  });

  group('Présélection unique', () {
    test('page web → Links ; → MoD si son titre parle d\'un mod '
        '(patch_mod_hint, 12/12/2026), Patch « MoD plus tard » si fermé', () {
      for (final AiRecommendation? ai in <AiRecommendation?>[
        null,
        _avis('links', v: 3),
        _avis('links', v: 3, famille: 'patch'),
        _avis('guides', v: 3, fine: 'mod'),
      ]) {
        expect(_pre(ai, estVideo: false), (
          ContentCategory.links,
          NotePreselection.aucune,
        ));
      }
      final AiRecommendation mod = _avis('links', v: 3, famille: 'mod');
      expect(_pre(mod, estVideo: false), (
        ContentCategory.mods,
        NotePreselection.aucune,
      ));
      expect(_pre(mod, estVideo: false, modOuvert: false), (
        ContentCategory.guides,
        NotePreselection.modPlusTard,
      ));
    });

    test('category_v 3 : categorie_fine mod → MoD, patch → Patch, absente '
        '→ Patch « à vérifier »', () {
      expect(_pre(_avis('guides', v: 3, fine: 'mod')), (
        ContentCategory.mods,
        NotePreselection.aucune,
      ));
      expect(_pre(_avis('guides', v: 3, fine: 'patch')), (
        ContentCategory.guides,
        NotePreselection.aucune,
      ));
      expect(_pre(_avis('guides', v: 3)), (
        ContentCategory.guides,
        NotePreselection.aVerifier,
      ));
      // En v3, l'indice n'est pas relu : categorie_fine seule décide.
      expect(_pre(_avis('guides', v: 3, famille: 'mod')), (
        ContentCategory.guides,
        NotePreselection.aVerifier,
      ));
    });

    test('category_v 2 (avant la séparation) : patch_mod_hint.family, sinon '
        'Patch « à vérifier »', () {
      expect(_pre(_avis('guides', v: 2, famille: 'mod')), (
        ContentCategory.mods,
        NotePreselection.aucune,
      ));
      expect(_pre(_avis('guides', v: 2, famille: 'patch')), (
        ContentCategory.guides,
        NotePreselection.aucune,
      ));
      expect(_pre(_avis('guides', v: 2)), (
        ContentCategory.guides,
        NotePreselection.aVerifier,
      ));
      // categorie_fine n'existe pas encore en v2 : ignorée.
      expect(_pre(_avis('guides', v: 2, fine: 'mod')), (
        ContentCategory.guides,
        NotePreselection.aVerifier,
      ));
    });

    test('avant category_v 2, vidéo, liens ou sans avis → Guide ; mods → '
        'MoD', () {
      expect(_pre(_avis('guides', v: 1, famille: 'mod')).$1, ContentCategory.video);
      expect(_pre(_avis('guides')).$1, ContentCategory.video);
      expect(_pre(_avis('video', v: 3)).$1, ContentCategory.video);
      expect(_pre(_avis('links', v: 3)).$1, ContentCategory.video);
      expect(_pre(null).$1, ContentCategory.video);
      expect(_pre(_avis('mods', v: 3)), (
        ContentCategory.mods,
        NotePreselection.aucune,
      ));
    });

    test('MoD fermé : toute présélection MoD devient Patch « MoD plus '
        'tard » ; le reste ne change pas', () {
      for (final AiRecommendation ai in <AiRecommendation>[
        _avis('guides', v: 3, fine: 'mod'),
        _avis('guides', v: 2, famille: 'mod'),
        _avis('mods', v: 3),
      ]) {
        expect(_pre(ai, modOuvert: false), (
          ContentCategory.guides,
          NotePreselection.modPlusTard,
        ));
      }
      expect(_pre(_avis('guides', v: 3, fine: 'patch'), modOuvert: false), (
        ContentCategory.guides,
        NotePreselection.aucune,
      ));
      expect(_pre(_avis('guides', v: 3), modOuvert: false), (
        ContentCategory.guides,
        NotePreselection.aVerifier,
      ));
      expect(NotePreselection.modPlusTard.texte, 'MoD plus tard');
      expect(NotePreselection.aVerifier.texte, 'à vérifier');
    });

    test('choix de l\'admin : mods → guides si fermé ; valeur inconnue → '
        'null', () {
      expect(categorieChoisie('mods', modOuvert: true), ContentCategory.mods);
      expect(categorieChoisie('mods', modOuvert: false), ContentCategory.guides);
      expect(categorieChoisie(' Guides ', modOuvert: false), ContentCategory.guides);
      expect(categorieChoisie('links', modOuvert: false), ContentCategory.links);
      expect(categorieChoisie('tutos', modOuvert: true), isNull);
      expect(categorieChoisie(null, modOuvert: true), isNull);
    });
  });

  group('Libellé de « Catégorie suggérée »', () {
    test('guides lu comme Patch ou MoD (v3 : categorie_fine ; v2 : '
        'indice) ; autres valeurs par leur libellé ; inconnue telle quelle', () {
      expect(libelleCategorieSuggeree(_avis('guides', v: 3, fine: 'mod')), 'MoD');
      expect(libelleCategorieSuggeree(_avis('guides', v: 3, fine: 'patch')), 'Patch');
      expect(libelleCategorieSuggeree(_avis('guides', v: 3, famille: 'mod')), 'Patch');
      expect(libelleCategorieSuggeree(_avis('guides', v: 2, famille: 'mod')), 'MoD');
      expect(libelleCategorieSuggeree(_avis('guides', v: 1, famille: 'mod')), 'Patch');
      expect(libelleCategorieSuggeree(_avis('video')), 'Guide');
      expect(libelleCategorieSuggeree(_avis('links')), 'Links');
      expect(libelleCategorieSuggeree(_avis('tutos')), 'tutos');
    });
  });

  group('AiRecommendation.toJson', () {
    test('categorie_fine et patch_mod_hint réécrits et relus (cache '
        'local)', () {
      final AiRecommendation ai = _avis(
        'guides',
        v: 3,
        fine: 'mod',
        famille: 'mod',
      );
      final Map<String, dynamic> json = ai.toJson();
      expect(json['categorie_fine'], 'mod');
      expect(json['patch_mod_hint'], <String, dynamic>{
        'term': 'terme',
        'family': 'mod',
      });
      final AiRecommendation relu = AiRecommendation.fromJson(json);
      expect(relu.categorieFine, 'mod');
      expect(relu.familleIndice, 'mod');
      expect(relu.categoryVersion, 3);
      // Absentes → clés absentes ; formes illisibles → ignorées.
      final Map<String, dynamic> vide = _avis('video').toJson();
      expect(vide.containsKey('categorie_fine'), isFalse);
      expect(vide.containsKey('patch_mod_hint'), isFalse);
      final AiRecommendation bizarre = AiRecommendation.fromJson(
        <String, dynamic>{
          'verdict': 'recommended',
          'categorie_fine': 3,
          'patch_mod_hint': 'mod',
        },
      );
      expect(bizarre.categorieFine, isNull);
      expect(bizarre.patchModHint, isNull);
    });
  });

  group('Catégorie inconnue jamais réécrite', () {
    test('lecture : affichée Links, valeur brute gardée (et dans le '
        'cache) ; mods lu tel quel', () {
      final Content c = Content.fromJson(<String, dynamic>{
        'id': 'c1',
        'gameId': 'g1',
        'category': 'tutos',
        'url': 'https://exemple.invalid/a',
      });
      expect(c.category, ContentCategory.links);
      expect(c.categorieInconnue, 'tutos');
      expect(c.toJson()['category'], 'tutos');
      expect(Content.fromJson(c.toJson()).categorieInconnue, 'tutos');
      expect(c.copyWith(titleAdmin: () => 'x').categorieInconnue, 'tutos');
      final Content m = Content.fromJson(<String, dynamic>{
        'id': 'c2',
        'gameId': 'g1',
        'category': 'mods',
        'url': 'https://exemple.invalid/b',
      });
      expect(m.category, ContentCategory.mods);
      expect(m.categorieInconnue, isNull);
      expect(m.toJson()['category'], 'mods');
      expect(m.copyWith(category: ContentCategory.mods).isVideo, isFalse);
    });

    test('modification et titre refusés avant toute écriture (rien ne '
        'change, même en local) ; un MoD se modifie', () async {
      final StoreController store = StoreController(
        _store(contents: _contenus),
      );
      Content du(String id) => store.contents.firstWhere((c) => c.id == id);
      final Content inconnu = du('c-inconnu');
      expect(inconnu.categorieInconnue, 'tutos');
      await store.updateContent(
        inconnu,
        titleAdmin: 'Nouveau',
        url: inconnu.url,
        category: ContentCategory.links,
      );
      expect(store.lastActionError, contains('« tutos » inconnue'));
      expect(du('c-inconnu').titleAdmin, isNull);
      expect(du('c-inconnu').categorieInconnue, 'tutos');
      store.lastActionError = null;
      await store.updateContentTitle(inconnu, 'Nouveau');
      expect(store.lastActionError, contains('« tutos » inconnue'));
      expect(du('c-inconnu').titleAdmin, isNull);
      // Cache local : la valeur brute est restée.
      expect(_store().loadContents().first.toJson()['category'], 'tutos');

      store.lastActionError = null;
      await store.updateContentTitle(du('c-mod'), 'Titre');
      expect(store.lastActionError, isNull);
      expect(du('c-mod').titleAdmin, 'Titre');
      expect(du('c-mod').category, ContentCategory.mods);
    });

    test('garde du contrôleur : MoD fermé, un ajout ou un passage en MoD '
        'part en Patch ; un contenu déjà MoD le reste ; ouvert, MoD '
        'part', () async {
      final StoreController store = StoreController(
        _store(contents: _contenus),
      );
      Content du(String id) => store.contents.firstWhere((c) => c.id == id);
      await store.addContent(
        gameId: 'g1',
        category: ContentCategory.mods,
        url: 'https://exemple.invalid/c',
      );
      expect(store.contents.last.category, ContentCategory.guides);
      await store.updateContent(
        du('c-mod'),
        titleAdmin: 'Titre',
        url: du('c-mod').url,
        category: ContentCategory.mods,
      );
      expect(du('c-mod').category, ContentCategory.mods);
      final String patchId = store.contents.last.id;
      await store.updateContent(
        du(patchId),
        titleAdmin: 'Titre',
        url: du(patchId).url,
        category: ContentCategory.mods,
      );
      expect(du(patchId).category, ContentCategory.guides);
      store.setCategorieModOuverte(true);
      await store.updateContent(
        du(patchId),
        titleAdmin: 'Titre',
        url: du(patchId).url,
        category: ContentCategory.mods,
      );
      expect(du(patchId).category, ContentCategory.mods);
    });

    test('dates d\'un contenu de catégorie inconnue refusées aussi', () async {
      final StoreController store = StoreController(
        _store(contents: _contenus),
      );
      final Content inconnu =
          store.contents.firstWhere((c) => c.id == 'c-inconnu');
      await store.updateContentDates(
        inconnu,
        publishedAt: DateTime.utc(2026, 1, 1),
      );
      expect(store.lastActionError, contains('« tutos » inconnue'));
      expect(
        store.contents.firstWhere((c) => c.id == 'c-inconnu').publishedAt,
        inconnu.publishedAt,
      );
    });

    test('production : aucune requête pour une catégorie inconnue', () async {
      await http.runWithClient(() async {
        final _FakeSync sync = _FakeSync();
        final StoreController store = StoreController(_store(), sync: sync);
        final Content inconnu = Content.fromJson(<String, dynamic>{
          'id': '00000000-0000-4000-8000-000000000001',
          'gameId': 'g1',
          'category': 'tutos',
          'url': 'https://exemple.invalid/a',
        });
        await store.updateContentTitle(inconnu, 'Nouveau');
        await store.updateContent(
          inconnu,
          titleAdmin: 'Nouveau',
          url: inconnu.url,
        );
        expect(sync.ecritures, 0);
        expect(store.lastActionError, contains('« tutos » inconnue'));
      }, () => _neutralHttp);
    });
  });

  group('Caches invalidés au premier démarrage', () {
    test('Store : contenus, marqueur et curseurs oubliés une seule fois', () {
      final Store s = _store();
      expect(s.saveContents(<Content>[]), isTrue);
      s.markContentsComplete();
      s.saveCursor('contents', '2026-11-01T00:00:00Z', DateTime.now());
      s.saveCursor('sug_analyzed', '2026-11-01T00:00:00Z', DateTime.now());
      s.saveCursor('games', '2026-11-01T00:00:00Z', DateTime.now());

      expect(s.invaliderCachesCategories(<String>['contents', 'sug_analyzed']),
          isTrue);
      expect(browserLocalStorage.containsKey('mgt_admin_contents'), isFalse);
      expect(s.contentsCacheComplete, isFalse);
      expect(s.loadCursor('contents'), isNull);
      expect(s.loadCursor('sug_analyzed'), isNull);
      expect(s.loadCursor('games'), isNotNull, reason: 'non demandé');

      s.saveCursor('contents', '2026-11-02T00:00:00Z', DateTime.now());
      expect(s.invaliderCachesCategories(<String>['contents']), isFalse);
      expect(s.loadCursor('contents'), isNotNull, reason: 'déjà fait');
    });

    test('StoreController en production : curseurs des contenus et des '
        'suggestions (sug_*) effacés au premier démarrage, pas au suivant',
        () async {
      await http.runWithClient(() async {
        final Store s = _store();
        for (final String n in <String>[
          'contents',
          'sug_new',
          'sug_analyzing',
          'sug_analyzed',
          'sug_scruteur',
          'sug_gtc',
        ]) {
          s.saveCursor(n, '2026-11-01T00:00:00Z', DateTime.now());
        }
        StoreController(s, sync: _FakeSync());
        for (final String n in <String>[
          'sug_new',
          'sug_analyzing',
          'sug_analyzed',
          'sug_scruteur',
          'sug_gtc',
        ]) {
          expect(s.loadCursor(n), isNull, reason: n);
        }
        expect(browserLocalStorage['mgt_admin_categories_v'], '4');

        s.saveCursor('sug_new', '2026-11-02T00:00:00Z', DateTime.now());
        StoreController(s, sync: _FakeSync());
        expect(s.loadCursor('sug_new'), isNotNull);
      }, () => _neutralHttp);
    });

    test('mode aperçu local (sans serveur) : rien n\'est oublié', () {
      final Store s = _store();
      s.saveCursor('sug_new', '2026-11-01T00:00:00Z', DateTime.now());
      StoreController(s);
      expect(s.loadCursor('sug_new'), isNotNull);
      expect(browserLocalStorage.containsKey('mgt_admin_categories_v'), isFalse);
    });
  });

  group('Interrupteur « Catégorie MoD ouverte »', () {
    test('éteint par défaut ; allumé = « true » ; éteint = clé retirée', () {
      final StoreController store = StoreController(_store());
      expect(store.categorieModOuverte, isFalse);
      store.setCategorieModOuverte(true);
      expect(browserLocalStorage['mgt_admin_categorie_mod_ouverte'], 'true');
      expect(StoreController(_store()).categorieModOuverte, isTrue);
      store.setCategorieModOuverte(false);
      expect(
        browserLocalStorage.containsKey('mgt_admin_categorie_mod_ouverte'),
        isFalse,
      );
      browserLocalStorage['mgt_admin_categorie_mod_ouverte'] = 'oui';
      expect(store.categorieModOuverte, isFalse);
    });

    testWidgets('dialogue de contenu : MoD proposé seulement si ouvert, ou '
        'pour un contenu déjà MoD', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final StoreController store = StoreController(_store());
      Future<List<String>> categoriesDu(Content? content) async {
        await tester.pumpWidget(
          ChangeNotifierProvider<StoreController>.value(
            value: store,
            child: MaterialApp(
              home: Scaffold(body: ContentEditDialog(content: content)),
            ),
          ),
        );
        await tester.pump();
        final Finder liste = find.byType(DropdownButtonFormField<ContentCategory>);
        await tester.tap(liste);
        await tester.pumpAndSettle();
        final List<String> vus = <String>[
          for (final ContentCategory c in ContentCategory.values)
            if (find.text(c.label).evaluate().isNotEmpty) c.label,
        ];
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();
        return vus;
      }

      expect(await categoriesDu(null), <String>['Guide', 'Patch', 'Links']);
      final Content mod = Content.fromJson(<String, dynamic>{
        'id': 'c-mod',
        'gameId': 'g1',
        'category': 'mods',
        'url': 'https://exemple.invalid/b',
        'publishedAt': '2026-10-01T00:00:00.000Z',
      });
      expect(await categoriesDu(mod), contains('MoD'));
      store.setCategorieModOuverte(true);
      expect(await categoriesDu(null), <String>[
        'Guide',
        'Patch',
        'MoD',
        'Links',
      ]);
    });
  });
}
