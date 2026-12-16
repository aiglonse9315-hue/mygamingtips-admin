// P10 C11 « Refresh : suppressions », volet panneau (conception P10 §80, choix
// 2227 et 2228 ; Q4 du propriétaire) : contenus nommés dans l'adresse par
// « Décider » de Vision2, « Contenus » ouvert sur eux seuls, « Marquer vérifié
// (manuel) » permis après le bot, « Enregistrer et marquer vérifié » seulement
// si l'enregistrement réussit. Serveur factice, aucun réseau.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mgt_admin/core/auth/auth_controller.dart';
import 'package:mgt_admin/core/auth/auth_service.dart';
import 'package:mgt_admin/data/local_storage.dart';
import 'package:mgt_admin/data/store.dart';
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/contenus_vises.dart';
import 'package:mgt_admin/domain/models/category.dart';
import 'package:mgt_admin/domain/models/content.dart';
import 'package:mgt_admin/state/store_controller.dart';
import 'package:mgt_admin/ui/screens/contents_screen.dart';
import 'package:provider/provider.dart';

import 'support/http_fixtures.dart' show testJwt;

const String _a = '00000000-0000-4000-8000-00000000000a';
const String _b = '00000000-0000-4000-8000-00000000000b';
const String _c = '00000000-0000-4000-8000-00000000000c';
const String _parti = '00000000-0000-4000-8000-00000000000d';

String _ligne(String id, String titre, {bool bot = false, bool main = false}) =>
    '{"id":"$id","gameId":"g1","category":"video","titleAdmin":"$titre",'
    '"url":"https://exemple.invalid/$id","validated":true,'
    '"publishedAt":"2026-10-01T00:00:00.000Z"'
    '${bot || main ? ',"checkedAt":"2026-12-01T00:00:00.000Z"' : ''}'
    '${main ? ',"manualCheck":true' : ''}}';

Store _store() => Store(
  gamesSeed: '[{"id":"g1","name":"Jeu Un"}]',
  contentsSeed:
      '[${_ligne(_a, 'Titre A')},${_ligne(_b, 'Titre B', bot: true)},'
      '${_ligne(_c, 'Titre C', main: true)}]',
  suggestionsSeed: '[]',
  bannedSeed: '[]',
  plusSeed: '[]',
);

/// Contrôleur en aperçu local qui note les gestes du dialogue ; [fait] :
/// réponse de l'enregistrement.
class _StoreNote extends StoreController {
  _StoreNote(this.fait) : super(_store());

  final bool fait;
  final List<String> appels = <String>[];

  @override
  Future<bool> updateContent(
    Content content, {
    required String titleAdmin,
    required String url,
    ContentCategory? category,
    DateTime? publishedAt,
    String? gameId,
    String? videoLanguage,
  }) async {
    appels.add('modifie $titleAdmin');
    return fait;
  }

  @override
  Future<void> markContentChecked(Content content) async =>
      appels.add('verifie ${content.id}');
}

/// `SupabaseSync` factice : deux contenus au serveur ; note les lectures et
/// les écritures ; [refus] fait échouer une modification.
class _FakeSync extends SupabaseSync {
  _FakeSync()
    : super(
        supabaseUrl: 'https://exemple.invalid',
        anonKey: 'anon',
        catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
        adminToken: testJwt(),
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

  bool refus = false;
  List<Content> serveur = <Content>[_contenu(_a), _contenu(_b)];

  /// Curseur de chaque lecture des contenus (null : tout relu).
  final List<String?> lectures = <String?>[];

  @override
  Future<Content> upsertContent(
    Content content, {
    bool langueAdmin = false,
  }) async {
    if (refus) throw const AdminApiException(400, 'Refusé.');
    return content;
  }

  @override
  Future<void> updateContentDates(
    String id, {
    DateTime? publishedAt,
    DateTime? createdAt,
  }) async {
    if (refus) throw const AdminApiException(400, 'Refusé.');
  }

  /// Adresses effacées, comme au journal du serveur (jamais l'identifiant).
  final Set<String> retraits = <String>{};

  @override
  Future<void> deleteContent(String id) async {
    retraits.add(serveur.firstWhere((Content c) => c.id == id).url);
    serveur = serveur.where((Content c) => c.id != id).toList();
  }

  @override
  Future<({List<Content> items, DateTime? maxUpdatedAt})> fetchContents({
    int page = 0,
    int pageSize = 1000,
    String? since,
  }) async {
    lectures.add(since);
    return (
      items: since == null && page == 0 ? serveur : <Content>[],
      maxUpdatedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<({Set<String> removedUrls, DateTime? maxCreatedAt})>
  fetchRemovedContentUrls({String? since}) async =>
      (removedUrls: retraits, maxCreatedAt: null);

  /// Compte des contenus en échec (−1, comme le vrai client).
  bool sansCompte = false;

  @override
  Future<int> fetchTableCount(String table, {String? filter}) async =>
      table != 'contents' ? 0 : (sansCompte ? -1 : serveur.length);
}

Content _contenu(String id) => Content.fromJson(<String, dynamic>{
  'id': id,
  'gameId': 'g1',
  'category': 'video',
  'titleAdmin': 'Titre $id',
  'url': 'https://exemple.invalid/$id',
  'validated': true,
});

final MockClient _neutre = MockClient(
  (http.Request r) async => http.Response(
    r.method == 'GET' || r.method == 'HEAD' ? '[]' : '{}',
    200,
    headers: const <String, String>{'content-type': 'application/json'},
  ),
);

Future<StoreController> _monter(
  WidgetTester t, {
  Set<String> vises = const <String>{},
  VoidCallback? onToutMontrer,
  Widget? ecran,
  StoreController? controleur,
  double largeur = 2000,
}) async {
  t.view.physicalSize = Size(largeur, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final StoreController store = controleur ?? StoreController(_store());
  await t.pumpWidget(
    MultiProvider(
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider<AuthController>(
          create: (_) => AuthController(AuthService(endpoint: '')),
        ),
        ChangeNotifierProvider<StoreController>.value(value: store),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ecran ??
              ContentsScreen(vises: vises, onToutMontrer: onToutMontrer),
        ),
      ),
    ),
  );
  await t.pump();
  return store;
}

void main() {
  setUp(browserLocalStorage.clear);

  test('(C11-P1) contenus nommés dans l\'adresse : uuid valides, en '
      'minuscules, sans doublon, 50 au plus ; tout autre fragment : ouverture '
      'ordinaire', () {
    Set<String> lus(String f) =>
        contenusVises(Uri.parse('https://exemple.invalid/mgt/$f'));
    expect(lus('#contenus=$_a,$_b'), <String>{_a, _b});
    expect(lus('#contenus=${_a.toUpperCase()},$_a,$_b,x,,javascript:1'),
        <String>{_a, _b});
    for (final String f in <String>[
      '', '#', '#/', '#/contents', '#contenus', '#contenus=', //
      '#contenus=1,2', '#autre=$_a', '?contenus=$_a', '#CONTENUS=$_a',
    ]) {
      expect(lus(f), isEmpty, reason: f);
    }
    final String beaucoup = <String>[
      for (int i = 0; i < 80; i++)
        '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
    ].join(',');
    expect(lus('#contenus=$beaucoup'), hasLength(kContenusVisesMax));
  });

  testWidgets('(C11-P2) « Contenus » sur les seuls contenus envoyés, sous un '
      'bandeau qui dit ceux qui n\'y sont plus ; « Tout montrer » ; sans '
      'demande : rien ne change', (WidgetTester t) async {
    int tout = 0;
    await _monter(
      t,
      vises: <String>{_a, _c, _parti},
      onToutMontrer: () => tout++,
    );
    expect(find.text('Titre A'), findsOneWidget);
    expect(find.text('Titre C'), findsOneWidget);
    expect(find.text('Titre B'), findsNothing);
    expect(
      find.text('Contenus à regarder, envoyés par Vision2 : 3 — absents du '
          'catalogue : 1'),
      findsOneWidget,
    );
    await t.tap(find.text('Tout montrer'));
    expect(tout, 1);

    await _monter(t);
    expect(find.byKey(const Key('contenus-vises')), findsNothing);
    expect(find.text('Titre B'), findsOneWidget);
  });

  testWidgets('(C11-P7) fenêtre étroite : les quatre boutons d\'un contenu '
      'restent dans le tableau, « Supprimer » compris', (WidgetTester t) async {
    await _monter(t, vises: <String>{_a}, largeur: 1000);
    for (final String b in <String>[
      'Marquer vérifié (manuel)', 'Modifier le titre et l\'URL', //
      'Ouvrir l\'URL', 'Supprimer',
    ]) {
      expect(t.getRect(find.byTooltip(b)).right, lessThan(1000 - 24),
          reason: b);
    }
    await t.tap(find.byTooltip('Supprimer'));
    await t.pump();
    expect(find.text('Supprimer ce contenu ?'), findsOneWidget);
  });

  test('(C11-P6) épingles de source (dart:html : l\'écran du panneau ne se '
      'compile pas en VM) : adresse lue avant Flutter ; panneau ouvert sur '
      '« Contenus » si elle nomme des contenus ; « Tout montrer » ou tout menu '
      'oublie la demande', () {
    String plat(String f) =>
        File(f).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
    final String main = plat('lib/main.dart');
    expect(main.indexOf('contenusVises(Uri.base)'), greaterThan(0));
    expect(main.indexOf('contenusVises(Uri.base)'),
        lessThan(main.indexOf('WidgetsFlutterBinding.ensureInitialized();')));
    expect(main, contains('MgtAdminApp(contenusVises: vises)'));
    expect(plat('lib/app.dart'),
        contains('AdminShell(contenusVises: contenusVises)'));
    final String shell = plat('lib/ui/screens/admin_shell.dart');
    expect(shell, contains("_route = _vises.isEmpty ? '/dashboard' : '/contents'"));
    expect(shell, contains("vises: _vises, onToutMontrer: () => _go('/contents')"));
    expect(shell, contains('_moderationFocus = null; _vises = const <String>{}; });'));
  });

  testWidgets('(C11-P3) « Marquer vérifié (manuel) » : permis pour un contenu '
      'pas vérifié ou vérifié par le bot, éteint une fois vérifié à la main',
      (WidgetTester t) async {
    final StoreController store = await _monter(t);
    expect(find.byTooltip('Marquer vérifié (manuel)'), findsNWidgets(2));
    expect(find.byTooltip('Déjà vérifié à la main'), findsOneWidget);
    expect(
      t.widget<IconButton>(find.ancestor(
        of: find.byTooltip('Déjà vérifié à la main'),
        matching: find.byType(IconButton),
      ).first).onPressed,
      isNull,
    );
    // Celui du bot (Titre B).
    Content b() => store.contents.firstWhere((Content c) => c.id == _b);
    expect((b().checkedAt != null, b().manualCheck), (true, false));
    final Finder boutons = find.byTooltip('Marquer vérifié (manuel)');
    final double yB = t.getCenter(find.text('Titre B')).dy;
    final int i = <int>[0, 1].firstWhere(
      (int i) => (t.getCenter(boutons.at(i)).dy - yB).abs() < 5,
    );
    await t.tap(boutons.at(i));
    await t.pumpAndSettle();
    expect(find.textContaining('aucun robot ne l\'effacera'), findsOneWidget);
    await t.tap(find.text('Marquer vérifié'));
    await t.pumpAndSettle();
    expect(b().manualCheck, isTrue);
  });

  testWidgets('(C11-P4) « Enregistrer et marquer vérifié » : la modification, '
      'puis le verrou ; enregistrement refusé : jamais marqué ; « Enregistrer » '
      'seul : pas de verrou ; contenu déjà vérifié à la main : bouton absent',
      (WidgetTester t) async {
    final Content a = _contenu(_a);
    Future<_StoreNote> ouvrir(Content c, {bool fait = true}) async {
      final _StoreNote store = _StoreNote(fait);
      await _monter(
        t,
        controleur: store,
        ecran: Builder(
          builder: (BuildContext ctx) => TextButton(
            onPressed: () => showDialog<void>(
              context: ctx,
              builder: (_) => ContentEditDialog(content: c),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      );
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      return store;
    }

    Future<List<String>> jouer(Finder bouton, {bool fait = true}) async {
      final _StoreNote store = await ouvrir(a, fait: fait);
      await t.enterText(find.byType(TextField).first, 'Titre neuf');
      await t.tap(bouton);
      await t.pumpAndSettle();
      return store.appels;
    }

    final Finder verifie = find.byKey(const Key('contenu-enregistrer-verifie'));
    expect(await jouer(verifie), <String>['modifie Titre neuf', 'verifie $_a']);
    expect(await jouer(verifie, fait: false), <String>['modifie Titre neuf']);
    expect(await jouer(find.text('Enregistrer')), <String>['modifie Titre neuf']);
    await ouvrir(a.copyWith(manualCheck: true));
    expect(verifie, findsNothing);
    expect(find.text('Enregistrer'), findsOneWidget);
  });

  test('(C11-P5) une modification ou une date refusée par le serveur rend '
      'faux ; une suppression ne relit que les changements, jamais tout le '
      'catalogue, sauf si un autre contenu au même lien partait avec',
      () async {
    await http.runWithClient(() async {
      final _FakeSync sync = _FakeSync();
      final StoreController store = StoreController(_store(), sync: sync);
      await store.syncFromSupabase(datasets: const <SyncDataset>{SyncDataset.contents});
      expect(store.contents.map((Content c) => c.id), <String>[_a, _b]);
      final Content a = store.contents.first;
      final DateTime jour = DateTime.utc(2026, 12, 1);
      expect(await store.updateContent(a, titleAdmin: 'T', url: a.url), isTrue);
      expect(await store.updateContentDates(a, publishedAt: jour), isTrue);
      sync.refus = true;
      expect(await store.updateContent(a, titleAdmin: 'U', url: a.url), isFalse);
      expect(await store.updateContentDates(a, publishedAt: jour), isFalse);
      expect(store.contents.first.titleAdmin, 'T');

      expect(sync.lectures, <String?>[null]);
      await store.deleteContent(_a);
      expect(store.contents.map((Content c) => c.id), <String>[_b]);
      expect(sync.lectures.length, greaterThan(1));
      expect(sync.lectures.skip(1), everyElement(isNotNull));

      // Même lien dans deux jeux : celui qui reste ne quitte pas la liste, même
      // si le compte du serveur échoue.
      for (final bool sansCompte in <bool>[false, true]) {
        sync
          ..retraits.clear()
          ..sansCompte = sansCompte
          ..serveur = <Content>[
            _contenu(_b),
            Content.fromJson(
              <String, dynamic>{..._contenu(_b).toJson(), 'id': _c},
            ),
          ];
        await store.syncFromSupabase(
          datasets: const <SyncDataset>{SyncDataset.contents},
          forceFull: true,
        );
        expect(store.contents, hasLength(2));
        await store.deleteContent(_b);
        expect(store.contents.map((Content c) => c.id), <String>[_c]);
      }
    }, () => _neutre);
  });
}
