// P5 (lot L6) — écran Sentinelle du panneau : section « Attente 2ème
// passe » entre « 99% sûr » et « À vérifier », avec les mêmes possibilités
// que « 99% sûr » (décision du propriétaire du 12/10 : cases, case de la
// page, « Tout sélectionner », « Valider sélection », « Tout valider »),
// « 1 clic » par ligne, tri par « Confiance » ; total de l'en-tête ; badge
// « Astuce courte » en tête de « À vérifier ».
// 18/10 : colonne « Langue pour insertion (modifiable) » à la place de
// « Alias candidat » (case de l'alias déplacée sous le jeu), langue envoyée
// par le « 1 clic », le lot, le dialogue et les « Jeux à créer ».
//
// Possible en VM depuis que `SuggestionReviewDialog` vit dans
// `ui/widgets/suggestion_review_dialog.dart` (l'écran n'importe plus
// `suggestions_screen.dart`, qui dépendait alors de `dart:html` par
// `core/auth/auth_controller.dart` — plus le cas depuis P4d L3, le
// service d'authentification passant par `browserLocalStorage`).
// Contrôleur de PRODUCTION monté sur un
// `SupabaseSync` factice (données neutres, aucun réseau : toute autre
// requête reçoit une réponse vide d'un MockClient).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mgt_admin/data/local_storage.dart';
import 'package:mgt_admin/data/store.dart';
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/models/category.dart';
import 'package:mgt_admin/domain/models/content.dart';
import 'package:mgt_admin/domain/models/game.dart';
import 'package:mgt_admin/domain/models/game_alias.dart';
import 'package:mgt_admin/domain/models/suggestion.dart';
import 'package:mgt_admin/domain/models/suggestion_author.dart';
import 'package:mgt_admin/state/store_controller.dart';
import 'package:mgt_admin/ui/screens/games_screen.dart' show GameAliasesDialog;
import 'package:mgt_admin/ui/screens/sentinelle_screen.dart';
import 'package:provider/provider.dart';

import 'support/http_fixtures.dart' show testJwt;

const String _gameId = '22222222-3333-4444-8555-666666666666';

class _Sync extends SupabaseSync {
  _Sync(this.analyzed, [this.gamesToCreate = const <Suggestion>[]])
    : super(
        supabaseUrl: 'https://exemple.invalid',
        anonKey: 'anon',
        catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
        adminToken: testJwt(),
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

  List<Suggestion> analyzed;

  /// Lignes « Jeux à créer » (mode `games-to-create`).
  List<Suggestion> gamesToCreate;

  @override
  Future<({List<Suggestion> items, DateTime? maxUpdatedAt})>
  fetchGamesToCreate({int page = 0, int pageSize = 500, String? since}) async => (
    items: page == 0 ? List<Suggestion>.of(gamesToCreate) : <Suggestion>[],
    maxUpdatedAt: null,
  );

  /// Lots `suggestions/accept-batch` reçus (ids) ; chaque lot attend que le
  /// test complète [pending].
  final List<List<String>> batches = <List<String>>[];
  Completer<Map<String, dynamic>>? pending;

  /// Jeu du catalogue (« Jeu neutre », jeu suggéré des lignes) : le lot le
  /// retrouve sans en créer.
  @override
  Future<({List<Game> items, DateTime? maxUpdatedAt})> fetchGames({
    int page = 0,
    int pageSize = 1000,
    String? since,
  }) async => (
    items: page == 0
        ? <Game>[
            Game(
              id: _gameId,
              name: 'Jeu neutre',
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          ]
        : <Game>[],
    maxUpdatedAt: null,
  );

  /// 18/10 — éléments complets reçus par `suggestions/accept-batch`.
  final List<Map<String, dynamic>> batchItems = <Map<String, dynamic>>[];

  /// 18/10 — validations unitaires (`suggestions/accept` : « 1 clic »,
  /// dialogue, « Jeux à créer ») : id → `video_language` reçu.
  final Map<String, String?> acceptedLanguages = <String, String?>{};

  /// 12/12/2026 — validations unitaires : id → titre reçu.
  final Map<String, String> acceptedTitles = <String, String>{};

  /// P10 L0c — validations unitaires : id → catégorie reçue.
  final Map<String, String> acceptedCategories = <String, String>{};

  /// 18/10 — alias écrits par `games/aliases/set` (alias candidats cochés).
  final List<String> aliasesSet = <String>[];

  @override
  Future<void> acceptSuggestion({
    required String suggestionId,
    required String gameId,
    required ContentCategory category,
    required String titleAdmin,
    bool isVideo = false,
    DateTime? publishedAt,
    String? videoLanguage,
    String? videoLanguageSource,
  }) async {
    acceptedLanguages[suggestionId] = videoLanguage;
    acceptedCategories[suggestionId] = category.name;
    acceptedTitles[suggestionId] = titleAdmin;
    // Acceptée : le serveur ne la renvoie plus.
    analyzed = analyzed.where((s) => s.id != suggestionId).toList();
    gamesToCreate = gamesToCreate.where((s) => s.id != suggestionId).toList();
  }

  /// P10 L5 (Z10-74) — alias rendus par `games/aliases/list`, une liste par
  /// lecture (ouverture puis relecture à l'enregistrement).
  final List<List<String>> aliasReads = <List<String>>[];

  @override
  Future<List<GameAlias>> fetchGameAliases(String gameId) async => <GameAlias>[
    for (final String a in aliasReads.removeAt(0))
      GameAlias(id: a, alias: a, aliasNorm: a.toLowerCase()),
  ];

  @override
  Future<int> setGameAliases(
    String gameId,
    List<Map<String, String>> aliases,
  ) async {
    aliasesSet.addAll(
      aliases.map((Map<String, String> a) => a['alias'] ?? ''),
    );
    return aliases.length;
  }

  @override
  Future<Map<String, dynamic>> acceptSuggestionsBatch(
    List<Map<String, dynamic>> items,
  ) {
    final List<String> ids = items.map((m) => m['id'] as String).toList();
    batches.add(ids);
    batchItems.addAll(items);
    pending = Completer<Map<String, dynamic>>();
    return pending!.future.then((Map<String, dynamic> r) {
      // 18/10 : seuls les ids de `ok` quittent le « serveur » (un id en
      // `failed` y reste, comme après un échec partiel réel).
      final Set<String> ok = <String>{
        for (final Object? id in r['ok'] as List? ?? <Object?>[]) '$id',
      };
      analyzed = analyzed.where((s) => !ok.contains(s.id)).toList();
      return r;
    });
  }

  /// 21/11/2026 — lots `suggestions/reject-batch` reçus (ids) ; chaque lot
  /// attend que le test complète [pendingReject].
  final List<List<String>> rejectBatches = <List<String>>[];
  Completer<Map<String, dynamic>>? pendingReject;

  @override
  Future<Map<String, dynamic>> rejectSuggestionsBatch(List<String> ids) {
    rejectBatches.add(ids);
    pendingReject = Completer<Map<String, dynamic>>();
    return pendingReject!.future.then((Map<String, dynamic> r) {
      final Set<String> ok = <String>{
        for (final Object? id in r['ok'] as List? ?? <Object?>[]) '$id',
      };
      analyzed = analyzed.where((s) => !ok.contains(s.id)).toList();
      return r;
    });
  }

  @override
  Future<({List<Content> items, DateTime? maxUpdatedAt})> fetchContents({
    int page = 0,
    int pageSize = 1000,
    String? since,
  }) async => (items: <Content>[], maxUpdatedAt: null);

  @override
  Future<int> fetchTableCount(String table, {String? filter}) async =>
      table == 'games' ? 1 : 0;

  @override
  Future<({List<Suggestion> items, DateTime? maxUpdatedAt})>
  fetchSentinelleSuggestions({
    int page = 0,
    int pageSize = 500,
    String? since,
  }) async => (
    items: page == 0 ? List<Suggestion>.of(analyzed) : <Suggestion>[],
    maxUpdatedAt: null,
  );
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

int _seq = 0;

Suggestion _analyzed(
  String url,
  String title, {
  String verdict = 'recommended',
  double confidence = 0.9,
  Map<String, Object?>? revue,
  bool needsGameCreation = false,
  Map<String, Object?> ai = const <String, Object?>{},
}) {
  _seq++;
  return Suggestion(
    id: '33333333-4444-4555-8666-${_seq.toString().padLeft(12, '0')}',
    url: url,
    sharedText: title,
    status: SuggestionStatus.pending,
    sharedAt: DateTime.utc(2026, 10, 12),
    author: const SuggestionAuthor(id: '', displayName: 'Vision'),
    source: Suggestion.sourceVision,
    aiRecommendation: AiRecommendation.fromJson(<String, dynamic>{
      'verdict': verdict,
      'confidence': confidence,
      'reason': 'Raison neutre',
      'youtube_title': title,
      'suggested_game': 'Jeu neutre',
      'suggested_category': 'video',
      'revue_p5': ?revue,
      if (needsGameCreation) 'needs_game_creation': true,
      ...ai,
    }),
  );
}

/// Monte l'écran sur un contrôleur dont la liste « analysées » vaut [rows].
Future<StoreController> _mount(
  WidgetTester tester,
  List<Suggestion> rows, {
  List<Suggestion> gamesToCreate = const <Suggestion>[],
  Size size = const Size(2400, 4000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  browserLocalStorage.clear();
  late StoreController store;
  await tester.runAsync(() async {
    await http.runWithClient(() async {
      store = StoreController(
        Store(
          gamesSeed: '[]',
          contentsSeed: '[]',
          suggestionsSeed: '[]',
          bannedSeed: '[]',
          plusSeed: '[]',
        ),
        sync: _Sync(rows, gamesToCreate),
      );
      await store.ensureDatasets(<SyncDataset>{
        SyncDataset.sentinelleAnalyzed,
      });
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }, () => _neutralHttp);
  });
  await tester.pumpWidget(
    ChangeNotifierProvider<StoreController>.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: SentinelleScreen())),
    ),
  );
  await tester.pump();
  return store;
}

/// Démonte l'écran (arrête le polling « Analyses en cours »).
Future<void> _unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

/// Recharge les 5 modes de suggestions depuis le faux serveur (sync
/// COMPLÈTE : ses listes REMPLACENT les listes locales, comme
/// « Actualiser ») ; les tableaux gardent leur état.
Future<void> _resync(WidgetTester tester, StoreController store) async {
  await tester.runAsync(() async {
    await http.runWithClient(() async {
      await store.syncFromSupabase(
        datasets: <SyncDataset>{SyncDataset.sentinelleAnalyzed},
        forceFull: true,
      );
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }, () => _neutralHttp);
  });
  await tester.pump();
}

/// Clique [button] après l'avoir amené à l'écran (la barre de pagination de
/// « À vérifier » et des « Jeux à créer » est SOUS le tableau ; le défilement
/// peut sortir les en-têtes de l'écran).
Future<void> _tapVisible(WidgetTester tester, Finder button) async {
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
}

const ValueKey<String> _kWait = ValueKey<String>('tableau_attente_2e_passe');
const ValueKey<String> _kSure = ValueKey<String>('tableau_99_sur');

/// 18/10 — en-tête de la colonne de la langue pour insertion.
const String _colLangue = 'Langue pour insertion (modifiable)';

/// Liste « Langue pour insertion » de la ligne [s].
Finder _langueDe(Suggestion s) =>
    find.byKey(ValueKey<String>('langue_insertion_${s.id}'));

/// Valeur affichée par la liste de la ligne [s] ('' = « Aucune »).
String? _langueAffichee(WidgetTester tester, Suggestion s) =>
    tester.widget<DropdownButton<String>>(_langueDe(s)).value;

/// Infobulle (origine) de la cellule de langue de la ligne [s].
String _origineAffichee(WidgetTester tester, Suggestion s) => tester
    .widget<Tooltip>(
      find.ancestor(of: _langueDe(s), matching: find.byType(Tooltip)).first,
    )
    .message!;

/// Ligne de tableau (Row des cellules, 7 colonnes ou plus) qui contient [f].
Finder _ligne(Finder f) => find
    .ancestor(
      of: f,
      matching: find.byWidgetPredicate(
        (Widget w) => w is Row && w.children.length >= 7,
      ),
    )
    .first;

/// Ouvre la liste [liste] et choisit l'élément [libelle] (« Aucune »,
/// « 🇯🇵 JA »…) ; l'élément du menu ouvert est le DERNIER trouvé.
Future<void> _choisir(
  WidgetTester tester,
  Finder liste,
  String libelle,
) async {
  await tester.ensureVisible(liste);
  await tester.pump();
  await tester.tap(liste);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.text(libelle).last);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Exécute [clic] avec le client HTTP neutre (les écritures qu'il lance en
/// restent dans la zone) puis les laisse finir.
Future<void> _cliquer(
  WidgetTester tester,
  Future<void> Function() clic,
) async {
  await http.runWithClient(() async {
    await clic();
    for (int i = 0; i < 20; i++) {
      await tester.pump();
    }
  }, () => _neutralHttp);
  await tester.runAsync(() async {
    for (int i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  });
  await tester.pump();
}

void main() {
  testWidgets('trois sections dans l\'ordre, total de l\'en-tête, « Attente '
      '2ème passe » avec cases et « Tout valider », « 1 clic » par ligne, '
      '« Astuce courte » en tête de « À vérifier »', (
    WidgetTester tester,
  ) async {
    final StoreController store = await _mount(tester, <Suggestion>[
      _analyzed('https://www.jeuxvideo.com/news/1.htm', 'Page web 90'),
      _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAAA', 'Video 90'),
      _analyzed('https://youtu.be/BBBBBBBBBBB', 'Video 95', confidence: 0.95),
      _analyzed(
        'https://www.youtube.com/watch?v=CCCCCCCCCCC',
        'Video 100',
        confidence: 1.0,
      ),
      _analyzed(
        'https://www.youtube.com/watch?v=DDDDDDDDDDD',
        'Astuce sans parole',
        verdict: 'caution',
        confidence: 0.0,
        revue: const <String, Object?>{
          'etat': 'sans_parole_court',
          'motif': 'astuce_courte',
        },
      ),
    ]);
    expect(store.sentinelleTrusted, hasLength(1));
    expect(store.sentinelleAwaitingSecondPass, hasLength(2));
    expect(store.sentinelleToVerify, hasLength(2));

    // Total : 0 en cours + 1 + 2 + 2.
    expect(find.text('5 suggestion(s)'), findsOneWidget);
    final double ySure = tester
        .getTopLeft(find.text('99% sûr — Implémentable en 1 clic'))
        .dy;
    final double yWait = tester.getTopLeft(find.text('Attente 2ème passe')).dy;
    final double yCheck = tester.getTopLeft(find.text('À vérifier').first).dy;
    expect(ySure < yWait && yWait < yCheck, isTrue);

    final Finder wait = find.byKey(_kWait);
    final Finder sure = find.byKey(_kSure);
    expect(wait, findsOneWidget);
    expect(sure, findsOneWidget);
    Finder inWait(Finder f) => find.descendant(of: wait, matching: f);
    Finder inSure(Finder f) => find.descendant(of: sure, matching: f);
    // « Attente » : 2 lignes, « 1 clic » sur chacune ; cases : en-tête de
    // page + 1 par ligne (le libellé « ☐ » est remplacé par la case).
    expect(inWait(find.text('1 clic')), findsNWidgets(2));
    expect(inWait(find.text('☐')), findsNothing);
    expect(
      inWait(find.byIcon(Icons.check_box_outline_blank_rounded)),
      findsNWidgets(3),
    );
    // Titre affiché deux fois par ligne (cellule + champ d'insertion).
    expect(inWait(find.text('Video 90')), findsWidgets);
    expect(inWait(find.text('Video 95')), findsWidgets);
    expect(inWait(find.text('Video 100')), findsNothing);
    // « 99% sûr » : colonne de sélection gardée (en-tête + 1 ligne).
    expect(inSure(find.text('☐')), findsNothing); // en-tête remplacé
    expect(
      inSure(find.byIcon(Icons.check_box_outline_blank_rounded)),
      findsNWidgets(2),
    );
    expect(inSure(find.text('Video 100')), findsWidgets);
    // « Tout valider » : « 99% sûr » ET « Attente 2ème passe ».
    expect(find.text('Tout valider'), findsNWidgets(2));
    // Badge « Astuce courte » sur la seule ligne concernée.
    expect(
      find.byKey(const ValueKey<String>('badge_astuce_courte')),
      findsOneWidget,
    );

    await _unmount(tester);
  });

  testWidgets('« Attente 2ème passe » : sélection propre à la section (case '
      'de ligne, case de la page, « Tout sélectionner »), « Valider '
      'sélection (N) » dans SON en-tête, « Tout valider » avec un message '
      "qui dit qu'elles n'attendront pas la 2e passe", (
    WidgetTester tester,
  ) async {
    await _mount(tester, <Suggestion>[
      _analyzed(
        'https://www.youtube.com/watch?v=CCCCCCCCCCC',
        'Video 100',
        confidence: 1.0,
      ),
      _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAAA', 'Video 90'),
      _analyzed('https://youtu.be/BBBBBBBBBBB', 'Video 95', confidence: 0.95),
    ]);
    final Finder wait = find.byKey(_kWait);
    Finder inWait(Finder f) => find.descendant(of: wait, matching: f);
    final double yWait = tester.getTopLeft(find.text('Attente 2ème passe')).dy;
    final double yWaitTable = tester.getTopLeft(wait).dy;
    bool inWaitHeader(Finder f) {
      final double y = tester.getTopLeft(f).dy;
      return y >= yWait - 4 && y < yWaitTable;
    }

    expect(find.textContaining('Valider sélection'), findsNothing);
    // Case de la 1re ligne de « Attente » (index 0 = case de la page).
    await tester.tap(
      inWait(find.byIcon(Icons.check_box_outline_blank_rounded)).at(1),
    );
    await tester.pump();
    expect(find.text('Valider sélection (1)'), findsOneWidget);
    expect(inWaitHeader(find.text('Valider sélection (1)')), isTrue);
    // Case de la page : toute la page de « Attente » (2 lignes), rien
    // dans « 99% sûr ».
    await tester.tap(
      inWait(find.byTooltip('Sélectionner toute la page affichée')),
    );
    await tester.pump();
    expect(find.text('Valider sélection (2)'), findsOneWidget);
    expect(inWaitHeader(find.text('Valider sélection (2)')), isTrue);
    expect(
      inWait(find.byIcon(Icons.check_box_outline_blank_rounded)),
      findsNothing,
    );
    // Relecture (F6) : rien de coché dans « 99% sûr » (case de la page +
    // sa ligne toujours vides).
    expect(
      find.descendant(
        of: find.byKey(_kSure),
        matching: find.byIcon(Icons.check_box_outline_blank_rounded),
      ),
      findsNWidgets(2),
    );
    // « Tout désélectionner » de la section « Attente » (2e en-tête).
    expect(find.text('Tout désélectionner'), findsOneWidget);
    expect(inWaitHeader(find.text('Tout désélectionner')), isTrue);
    await tester.tap(find.text('Tout désélectionner'));
    await tester.pump();
    expect(find.textContaining('Valider sélection'), findsNothing);
    // « Tout valider » de « Attente » : dialogue de confirmation propre.
    final Finder allButtons = find.text('Tout valider');
    expect(allButtons, findsNWidgets(2));
    // Relecture (F1) : boutons d'en-tête dans un Wrap (passent à la ligne
    // sur un écran étroit au lieu de déborder), dans les deux sections.
    for (int i = 0; i < 2; i++) {
      expect(
        find.ancestor(of: allButtons.at(i), matching: find.byType(Wrap)),
        findsOneWidget,
      );
    }
    await tester.tap(allButtons.at(1));
    await tester.pump();
    expect(find.text('Valider toutes les suggestions (2) ?'), findsOneWidget);
    expect(
      find.textContaining("n'attendront pas la 2e passe de Sentinelle"),
      findsOneWidget,
    );
    await tester.tap(find.text('Annuler'));
    await tester.pump();
    expect(find.text('Valider toutes les suggestions (2) ?'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('lot lancé depuis « Attente 2ème passe » : seules ses lignes '
      'cochées partent, progression dans SON en-tête (même section vidée), '
      'autre section désactivée, sélection de « 99% sûr » gardée', (
    WidgetTester tester,
  ) async {
    final List<Suggestion> rows = <Suggestion>[
      _analyzed(
        'https://www.youtube.com/watch?v=SSSSSSSSSS1',
        'Sure 1',
        confidence: 1.0,
      ),
      _analyzed(
        'https://www.youtube.com/watch?v=SSSSSSSSSS2',
        'Sure 2',
        confidence: 1.0,
      ),
      _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAA1', 'Wait 1'),
    ];
    final StoreController store = await _mount(tester, rows);
    final _Sync sync = store.sync! as _Sync;
    expect(store.games, isNotEmpty);
    final Finder wait = find.byKey(_kWait);
    final Finder sure = find.byKey(_kSure);
    // 1 ligne cochée dans chaque section.
    await tester.tap(
      find
          .descendant(
            of: sure,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          )
          .at(1),
    );
    await tester.pump();
    await tester.tap(
      find
          .descendant(
            of: wait,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          )
          .at(1),
    );
    await tester.pump();
    expect(find.text('Valider sélection (1)'), findsNWidgets(2));
    final double yWaitTitle = tester
        .getTopLeft(find.text('Attente 2ème passe'))
        .dy;

    await http.runWithClient(() async {
      // 2e bouton = celui de « Attente » (ordre de l'arbre).
      await tester.tap(find.text('Valider sélection (1)').at(1));
      await tester.pump();
      expect(find.text('Valider 1 suggestion(s) ?'), findsOneWidget);
      await tester.tap(find.text('Valider la sélection'));
      await tester.pump();
      await tester.pump();
    }, () => _neutralHttp);

    // Seule la ligne de « Attente » est envoyée.
    expect(sync.batches, <List<String>>[
      <String>[rows[2].id],
    ]);
    // Pendant le lot : « Attente » est vide (retrait optimiste) mais sa
    // progression reste affichée dans SON en-tête ; « Valider sélection »
    // masqué partout ; « Tout valider » de « 99% sûr » désactivé.
    final Finder progress = find.textContaining('Validation en cours');
    expect(progress, findsOneWidget);
    expect(
      (tester.getTopLeft(progress).dy - yWaitTitle).abs() < 40,
      isTrue,
    );
    expect(find.textContaining('Valider sélection'), findsNothing);
    final FilledButton sureAll = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Tout valider'),
        matching: find.byWidgetPredicate((Widget w) => w is FilledButton),
      ),
    );
    expect(sureAll.onPressed, isNull);

    await http.runWithClient(() async {
      sync.pending!.complete(<String, dynamic>{
        'ok': sync.batches.single,
        'failed': <Object?>[],
      });
      for (int i = 0; i < 20; i++) {
        await tester.pump();
      }
    }, () => _neutralHttp);
    await tester.runAsync(() async {
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });
    await tester.pump();

    expect(store.sentinelleAwaitingSecondPass, isEmpty);
    expect(store.sentinelleTrusted, hasLength(2));
    expect(find.textContaining('Validation en cours'), findsNothing);
    // Sélection de « 99% sûr » gardée (sa ligne cochée), celle de
    // « Attente » vidée.
    expect(find.text('Valider sélection (1)'), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('21/11 : « Supprimer sélection (N) » dans l\'en-tête de '
      '« Attente 2ème passe » — confirmation, rejet en lot des lignes '
      'cochées, progression dans SON en-tête, « 99% sûr » intact', (
    WidgetTester tester,
  ) async {
    final List<Suggestion> rows = <Suggestion>[
      _analyzed(
        'https://www.youtube.com/watch?v=SSSSSSSSSS1',
        'Sure 1',
        confidence: 1.0,
      ),
      _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAA1', 'Wait 1'),
      _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAA2', 'Wait 2'),
    ];
    final StoreController store = await _mount(tester, rows);
    final _Sync sync = store.sync! as _Sync;
    final Finder wait = find.byKey(_kWait);
    final Finder sure = find.byKey(_kSure);
    final double yWait = tester.getTopLeft(find.text('Attente 2ème passe')).dy;
    final double yWaitTable = tester.getTopLeft(wait).dy;

    // Rien de coché : pas de bouton. Une ligne cochée dans « 99% sûr » :
    // son bouton à elle (12/12/2026), avant celui de « Attente ».
    expect(find.textContaining('Supprimer sélection ('), findsNothing);
    await tester.tap(
      find
          .descendant(
            of: sure,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          )
          .at(1),
    );
    await tester.pump();
    expect(find.text('Supprimer sélection (1)'), findsOneWidget);
    // 1re ligne de « Attente » cochée (index 0 = case de la page).
    await tester.tap(
      find
          .descendant(
            of: wait,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          )
          .at(1),
    );
    await tester.pump();
    expect(find.text('Supprimer sélection (1)'), findsNWidgets(2));
    final Finder button = find.text('Supprimer sélection (1)').last;
    final double yButton = tester.getTopLeft(button).dy;
    expect(yButton >= yWait - 4 && yButton < yWaitTable, isTrue);

    // Annuler : rien ne part.
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Supprimer 1 suggestion(s) ?'), findsOneWidget);
    expect(find.textContaining("reste dans l'anti-doublons"), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pump();
    expect(sync.rejectBatches, isEmpty);

    await http.runWithClient(() async {
      await tester.tap(button);
      await tester.pump();
      await tester.tap(find.text('Supprimer la sélection'));
      await tester.pump();
      await tester.pump();
    }, () => _neutralHttp);

    // Seule la ligne cochée de « Attente » part, par le rejet en lot.
    expect(sync.rejectBatches, <List<String>>[
      <String>[rows[1].id],
    ]);
    expect(sync.batches, isEmpty);
    // Pendant le rejet : progression dans l'en-tête de « Attente », aucun
    // bouton de lot actif.
    final Finder progress = find.textContaining('Suppression en cours');
    expect(progress, findsOneWidget);
    expect((tester.getTopLeft(progress).dy - yWait).abs() < 40, isTrue);
    expect(find.textContaining('Supprimer sélection ('), findsNothing);
    expect(find.textContaining('Valider sélection'), findsNothing);
    for (final FilledButton b in tester.widgetList<FilledButton>(
      find.ancestor(
        of: find.text('Tout valider'),
        matching: find.byWidgetPredicate((Widget w) => w is FilledButton),
      ),
    )) {
      expect(b.onPressed, isNull);
    }

    await http.runWithClient(() async {
      sync.pendingReject!.complete(<String, dynamic>{
        'ok': sync.rejectBatches.single,
        'failed': <Object?>[],
      });
      for (int i = 0; i < 20; i++) {
        await tester.pump();
      }
    }, () => _neutralHttp);
    await tester.runAsync(() async {
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });
    await tester.pump();

    expect(
      store.sentinelleAwaitingSecondPass.map((Suggestion s) => s.id),
      <String>[rows[2].id],
    );
    expect(store.sentinelleTrusted, hasLength(1));
    expect(find.textContaining('Suppression en cours'), findsNothing);
    // Sélection de « Attente » vidée, celle de « 99% sûr » gardée.
    expect(find.text('Supprimer sélection (1)'), findsOneWidget);
    expect(find.text('Valider sélection (1)'), findsOneWidget);

    // 12/12/2026 : « Supprimer sélection » de « 99% sûr ».
    await http.runWithClient(() async {
      await tester.tap(find.text('Supprimer sélection (1)'));
      await tester.pump();
      await tester.tap(find.text('Supprimer la sélection'));
      await tester.pump();
      await tester.pump();
    }, () => _neutralHttp);
    expect(sync.rejectBatches.last, <String>[rows[0].id]);
    expect(find.textContaining('Suppression en cours'), findsOneWidget);
    await _cliquer(tester, () async {
      sync.pendingReject!.complete(<String, dynamic>{
        'ok': sync.rejectBatches.last,
        'failed': <Object?>[],
      });
    });
    expect(store.sentinelleTrusted, isEmpty);
    expect(store.sentinelleAwaitingSecondPass, hasLength(1));
    expect(find.textContaining('Suppression en cours'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('12/12/2026 : modifications des tableaux gardées au changement '
      'de page, au changement de menu et au rechargement du panneau ; '
      'oubliées une fois la ligne traitée', (WidgetTester tester) async {
    final List<Suggestion> rows = <Suggestion>[
      for (int i = 1; i <= 101; i++)
        _analyzed(
          'https://exemple.invalid/page-$i',
          'Page $i',
          confidence: 1.0,
        ),
    ];
    final Suggestion s = rows.first;
    final StoreController store = await _mount(tester, rows);
    final _Sync sync = store.sync! as _Sync;
    Finder liste() => find.descendant(
      of: _ligne(_langueDe(s)),
      matching: find.byWidgetPredicate(
        (Widget w) => w is DropdownButton<String> && w.value != null,
      ),
    );
    // Colonnes : jeu, catégorie, langue.
    String? categorie() =>
        tester.widget<DropdownButton<String>>(liste().at(1)).value;
    Finder titre() => find
        .descendant(of: _ligne(_langueDe(s)), matching: find.byType(TextField))
        .first;
    String? texte() => tester.widget<TextField>(titre()).controller!.text;
    void verifier() {
      expect(categorie(), 'video');
      expect(texte(), 'Titre saisi');
      expect(_langueAffichee(tester, s), 'JA');
    }

    expect(categorie(), 'links');
    await _choisir(tester, liste().at(1), 'Guide');
    await _choisir(tester, _langueDe(s), '🇯🇵 JA');
    await tester.enterText(titre(), 'Titre saisi');
    await tester.pump();
    verifier();

    // Page suivante puis retour.
    await _tapVisible(tester, find.byTooltip('Page suivante').first);
    expect(_langueDe(s), findsNothing);
    await _tapVisible(tester, find.byTooltip('Page précédente').first);
    verifier();

    // Autre menu : l'écran est détruit puis recréé.
    await _unmount(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider<StoreController>.value(
        value: store,
        child: const MaterialApp(home: Scaffold(body: SentinelleScreen())),
      ),
    );
    await tester.pump();
    verifier();

    // Rechargement du panneau : relues du navigateur.
    Store relu() => Store(
      gamesSeed: '[]',
      contentsSeed: '[]',
      suggestionsSeed: '[]',
      bannedSeed: '[]',
      plusSeed: '[]',
    );
    expect(relu().loadSaisiesSentinelle().categories, <String, String>{
      s.id: 'video',
    });
    expect(relu().loadSaisiesSentinelle().langues, <String, String?>{
      s.id: 'JA',
    });

    // Ligne traitée ailleurs, deux listes relues : modifications oubliées à
    // l'enregistrement suivant.
    sync.analyzed = rows.sublist(1);
    await _resync(tester, store);
    store.enregistrerSaisiesSentinelle();
    expect(relu().loadSaisiesSentinelle().categories, isEmpty);
    expect(store.saisiesSentinelle.titres, isEmpty);

    await _unmount(tester);
  });

  testWidgets('12/12/2026 : « Jeux à créer », « Tout accepter » envoie le '
      'titre modifié de CHAQUE ligne (avant : effacés après la 1re)', (
    WidgetTester tester,
  ) async {
    final List<Suggestion> rows = <Suggestion>[
      for (int i = 1; i <= 2; i++)
        _analyzed(
          'https://www.youtube.com/watch?v=GGGGGGGGGG$i',
          'Gtc $i',
          needsGameCreation: true,
        ),
    ];
    final StoreController store = await _mount(
      tester,
      const <Suggestion>[],
      gamesToCreate: rows,
    );
    for (final Suggestion s in rows) {
      await tester.enterText(
        find
            .descendant(
              of: _ligne(_langueDe(s)),
              matching: find.byType(TextField),
            )
            .first,
        'Titre ${s.url.substring(s.url.length - 1)}',
      );
    }
    await tester.pump();
    await _tapVisible(tester, find.text('Tout accepter'));
    await _cliquer(tester, () => tester.tap(find.text('Tout accepter').last));
    expect((store.sync! as _Sync).acceptedTitles, <String, String>{
      rows[0].id: 'Titre 1',
      rows[1].id: 'Titre 2',
    });
    await _unmount(tester);
  });

  testWidgets('écran étroit (1 136 px de contenu = écran de 1 366 px moins le '
      'menu de 230 px) : aucun débordement dans les 4 tableaux ni dans les '
      'en-têtes, lignes cochées comprises', (WidgetTester tester) async {
    // Un débordement (RenderFlex overflowed) fait échouer le test.
    await _mount(
      tester,
      <Suggestion>[
        _analyzed(
          'https://www.youtube.com/watch?v=SSSSSSSSSS1',
          'Sure 1',
          confidence: 1.0,
        ),
        _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAA1', 'Wait 1'),
        _analyzed(
          'https://www.jeuxvideo.com/news/1.htm',
          'Verify 1',
          verdict: 'caution',
          confidence: 0.5,
        ),
      ],
      gamesToCreate: <Suggestion>[
        _analyzed(
          'https://www.youtube.com/watch?v=GGGGGGGGGG1',
          'Gtc 1',
          confidence: 1.0,
          needsGameCreation: true,
        ),
      ],
      size: const Size(1136, 5000),
    );
    expect(find.text('Gtc 1'), findsWidgets);
    expect(find.text('Verify 1'), findsWidgets);
    for (final ValueKey<String> key in <ValueKey<String>>[_kSure, _kWait]) {
      await tester.tap(
        find
            .descendant(
              of: find.byKey(key),
              matching: find.byIcon(Icons.check_box_outline_blank_rounded),
            )
            .at(1),
      );
      await tester.pump();
    }
    expect(find.text('Valider sélection (1)'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await _unmount(tester);
  });

  testWidgets('tri par « Confiance » dans « Attente 2ème passe » (colonne '
      'lue par son nom)', (
    WidgetTester tester,
  ) async {
    await _mount(tester, <Suggestion>[
      _analyzed('https://www.youtube.com/watch?v=AAAAAAAAAAA', 'Haut', confidence: 0.95),
      _analyzed('https://www.youtube.com/watch?v=BBBBBBBBBBB', 'Bas', confidence: 0.5),
      _analyzed('https://www.youtube.com/watch?v=CCCCCCCCCCC', 'Milieu', confidence: 0.8),
    ]);
    final Finder wait = find.byKey(_kWait);
    // Le titre figure dans la cellule « Titre » ET dans le champ « Titre
    // pour insertion » : la 1re occurrence suffit pour l'ordre des lignes.
    double y(String t) => tester
        .getTopLeft(find.descendant(of: wait, matching: find.text(t)).first)
        .dy;
    // Ordre du serveur d'abord.
    expect(y('Haut') < y('Bas') && y('Bas') < y('Milieu'), isTrue);
    // 1er clic : confiance croissante.
    await tester.tap(
      find.descendant(of: wait, matching: find.text('Confiance')),
    );
    await tester.pump();
    expect(y('Bas') < y('Milieu') && y('Milieu') < y('Haut'), isTrue);
    // 2e clic : décroissante.
    await tester.tap(
      find.descendant(of: wait, matching: find.text('Confiance')),
    );
    await tester.pump();
    expect(y('Haut') < y('Milieu') && y('Milieu') < y('Bas'), isTrue);

    await _unmount(tester);
  });

  testWidgets('L7 L7-PAN-01 « Attente 2ème passe » : 150 lignes, page 2, '
      'case de la page + « Valider sélection (50) » → les 100 lignes '
      'restantes (page 1) restent affichées, pas un tableau vide ; la page '
      'recalée ne revient pas sur la page 2 quand la liste regrandit', (
    WidgetTester tester,
  ) async {
    String titre(int i) => 'Wait ${i.toString().padLeft(3, '0')}';
    Suggestion ligne(int i) => _analyzed(
      'https://www.youtube.com/watch?v=W${i.toString().padLeft(10, '0')}',
      titre(i),
    );
    final List<Suggestion> rows = <Suggestion>[
      for (int i = 1; i <= 150; i++) ligne(i),
    ];
    final StoreController store = await _mount(tester, rows);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleAwaitingSecondPass, hasLength(150));
    final Finder wait = find.byKey(_kWait);
    Finder inWait(Finder f) => find.descendant(of: wait, matching: f);

    // Page 2 (barre du haut) : les 50 dernières lignes.
    expect(inWait(find.text('Page 1 / 2')), findsNWidgets(2));
    await _tapVisible(
      tester,
      inWait(find.byTooltip('Page suivante')).first,
    );
    expect(inWait(find.text('Page 2 / 2')), findsNWidgets(2));
    expect(inWait(find.text('1 clic')), findsNWidgets(50));
    expect(inWait(find.text(titre(101))), findsWidgets);
    expect(inWait(find.text(titre(1))), findsNothing);

    // Case de la page puis « Valider sélection (50) » (§171 du 12/10).
    await _tapVisible(
      tester,
      inWait(find.byTooltip('Sélectionner toute la page affichée')),
    );
    await http.runWithClient(() async {
      await _tapVisible(tester, find.text('Valider sélection (50)'));
      expect(find.text('Valider 50 suggestion(s) ?'), findsOneWidget);
      await tester.tap(find.text('Valider la sélection'));
      await tester.pump();
      await tester.pump();
    }, () => _neutralHttp);
    expect(
      sync.batches.single.toSet(),
      <String>{for (final s in rows.sublist(100)) s.id},
    );

    // 100 lignes, une seule page : la page 1, sans barre (avant : page 2
    // gardée → `sublist(100, 100)`, tableau vide, aucun bouton pour revenir).
    void pageUneAffichee() {
      expect(store.sentinelleAwaitingSecondPass, hasLength(100));
      expect(inWait(find.text('1 clic')), findsNWidgets(100));
      expect(inWait(find.text(titre(1))), findsWidgets);
      expect(inWait(find.text(titre(100))), findsWidgets);
      expect(inWait(find.byTooltip('Page suivante')), findsNothing);
      expect(inWait(find.textContaining(RegExp(r'^Page \d'))), findsNothing);
    }

    // Pendant le lot (retrait optimiste), puis après.
    pageUneAffichee();
    await http.runWithClient(() async {
      sync.pending!.complete(<String, dynamic>{
        'ok': sync.batches.single,
        'failed': <Object?>[],
      });
      for (int i = 0; i < 20; i++) {
        await tester.pump();
      }
    }, () => _neutralHttp);
    await tester.runAsync(() async {
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });
    await tester.pump();
    pageUneAffichee();

    // La liste regrandit (10 nouvelles lignes au rechargement) : la page
    // RECALÉE reste la 1re, pas de retour sur la page 2 quittée.
    sync.analyzed = <Suggestion>[
      ...rows.sublist(0, 100),
      for (int i = 151; i <= 160; i++) ligne(i),
    ];
    await _resync(tester, store);
    expect(store.sentinelleAwaitingSecondPass, hasLength(110));
    expect(inWait(find.text('Page 1 / 2')), findsNWidgets(2));
    expect(inWait(find.text(titre(1))), findsWidgets);
    expect(inWait(find.text(titre(151))), findsNothing);

    await _unmount(tester);
  });

  testWidgets('L7 L7-PAN-01 « À vérifier » (page 3 / 3 → 2 pages) et « Jeux '
      'à créer » (page 2 / 2 → 1 page) : la liste raccourcit sous le '
      'tableau → la dernière page existante est affichée, pas une page vide', (
    WidgetTester tester,
  ) async {
    String verif(int i) => 'Verify ${i.toString().padLeft(3, '0')}';
    String gtc(int i) => 'Gtc ${i.toString().padLeft(2, '0')}';
    final List<Suggestion> aVerifier = <Suggestion>[
      for (int i = 1; i <= 250; i++)
        _analyzed(
          'https://www.jeuxvideo.com/news/$i.htm',
          verif(i),
          verdict: 'caution',
          confidence: 0.5,
        ),
    ];
    final List<Suggestion> jeux = <Suggestion>[
      for (int i = 1; i <= 51; i++)
        _analyzed(
          'https://www.youtube.com/watch?v=G${i.toString().padLeft(10, '0')}',
          gtc(i),
          confidence: 1.0,
          needsGameCreation: true,
        ),
    ];
    final StoreController store = await _mount(
      tester,
      aVerifier,
      gamesToCreate: jeux,
    );
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleToVerify, hasLength(250));
    expect(store.gamesToCreate, hasLength(51));
    // Une barre (sous le tableau) par tableau : « À vérifier » puis « Jeux
    // à créer » (ordre de l'écran).
    Finder suivante() => find.byTooltip('Page suivante');
    expect(suivante(), findsNWidgets(2));
    await _tapVisible(tester, suivante().first);
    await _tapVisible(tester, suivante().first);
    expect(find.text('Page 3 / 3'), findsOneWidget);
    expect(find.text(verif(201)), findsWidgets);
    await _tapVisible(tester, suivante().last);
    expect(find.text('Page 2 / 2'), findsOneWidget);
    expect(find.text('Créer'), findsOneWidget);
    expect(find.text(gtc(51)), findsWidgets);

    // Listes raccourcies au rechargement : 150 « À vérifier », 50 jeux.
    sync.analyzed = aVerifier.sublist(0, 150);
    sync.gamesToCreate = jeux.sublist(0, 50);
    await _resync(tester, store);
    expect(store.sentinelleToVerify, hasLength(150));
    expect(store.gamesToCreate, hasLength(50));
    // « À vérifier » : la page 2, dernière existante (avant : « Page 3 / 2 »
    // et un tableau vide).
    expect(find.text('Page 3 / 2'), findsNothing);
    expect(find.text('Page 2 / 2'), findsOneWidget);
    expect(find.text(verif(101)), findsWidgets);
    expect(find.text(verif(150)), findsWidgets);
    // « Jeux à créer » : une seule page → ses 50 lignes, sans barre.
    expect(find.text('Créer'), findsNWidgets(50));
    expect(find.text(gtc(1)), findsWidgets);
    expect(suivante(), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('18/10 (T18-A) : plus de colonne « Alias candidat » ; '
      '« Langue pour insertion (modifiable) » à son rang dans les tableaux ; '
      'la case de l\'alias reste (sous le jeu, ou sous le titre pour '
      'insertion dans « À vérifier »), cochée par défaut, décochable, '
      'appliquée au « 1 clic »', (
    WidgetTester tester,
  ) async {
    Map<String, Object?> alias(String a) => <String, Object?>{
      'alias_candidate': <String, Object?>{'alias': a, 'game': 'Jeu neutre'},
    };
    final Suggestion alpha = _analyzed(
      'https://www.youtube.com/watch?v=AAAAAAAAAA1',
      'Alpha',
      confidence: 1.0,
      ai: alias('JN Alpha'),
    );
    final Suggestion beta = _analyzed(
      'https://www.youtube.com/watch?v=BBBBBBBBBB1',
      'Beta',
      ai: alias('JN Beta'),
    );
    final Suggestion verif = _analyzed(
      'https://www.jeuxvideo.com/news/1.htm',
      'Verif',
      verdict: 'caution',
      confidence: 0.5,
      ai: alias('JN Web'),
    );
    final StoreController store = await _mount(tester, <Suggestion>[
      alpha,
      beta,
      verif,
    ]);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleTrusted, hasLength(1));
    expect(store.sentinelleAwaitingSecondPass, hasLength(1));
    expect(store.sentinelleToVerify, hasLength(1));

    // En-têtes : « Alias candidat » nulle part, la langue dans les trois
    // tableaux (« 99% sûr », « Attente 2ème passe », « À vérifier »).
    expect(find.text('Alias candidat'), findsNothing);
    expect(find.text(_colLangue), findsNWidgets(3));
    final Finder sure = find.byKey(_kSure);
    final Finder wait = find.byKey(_kWait);
    Finder inSure(Finder f) => find.descendant(of: sure, matching: f);
    Finder inWait(Finder f) => find.descendant(of: wait, matching: f);
    expect(inSure(find.text(_colLangue)), findsOneWidget);
    expect(inWait(find.text(_colLangue)), findsOneWidget);
    double x(Finder f) => tester.getTopLeft(f).dx;
    // Au rang de l'ancienne colonne : après « Vues », avant « Actions »…
    expect(
      x(inSure(find.text('Vues'))) < x(inSure(find.text(_colLangue))),
      isTrue,
    );
    expect(
      x(inSure(find.text(_colLangue))) < x(inSure(find.text('Actions'))),
      isTrue,
    );
    // … et, dans « À vérifier » (3e tableau), après « Confiance ».
    final Finder langueVerif = find.text(_colLangue).last;
    expect(x(find.text('Confiance').last) < x(langueVerif), isTrue);
    expect(x(langueVerif) < x(find.text('Actions').last), isTrue);

    // Case de l'alias : dans la colonne « Jeu IA (modifiable) ».
    final Finder caseAlpha = find.text('🏷️ JN Alpha → Jeu neutre');
    expect(inSure(caseAlpha), findsOneWidget);
    expect(x(caseAlpha) > x(inSure(find.text('Jeu IA (modifiable)'))), isTrue);
    expect(
      x(caseAlpha) < x(inSure(find.text('Catégorie (modifiable)'))),
      isTrue,
    );
    // « À vérifier » (pas de colonne de jeu) : sous le titre pour insertion.
    final Finder caseWeb = find.text('🏷️ JN Web → Jeu neutre');
    expect(caseWeb, findsOneWidget);
    expect(
      x(caseWeb) > x(find.text('Titre pour insertion (modifiable)').last),
      isTrue,
    );
    expect(x(caseWeb) < x(find.text('Verdict IA')), isTrue);

    // Cochée par défaut : vides = case de la page + case de la ligne.
    Finder videsWait() =>
        inWait(find.byIcon(Icons.check_box_outline_blank_rounded));
    expect(videsWait(), findsNWidgets(2));
    final Finder caseBeta = find.text('🏷️ JN Beta → Jeu neutre');
    await tester.tap(caseBeta);
    await tester.pump();
    expect(videsWait(), findsNWidgets(3));
    await tester.tap(caseBeta);
    await tester.pump();
    expect(videsWait(), findsNWidgets(2));
    await tester.tap(caseBeta); // décochée pour le « 1 clic »
    await tester.pump();
    expect(videsWait(), findsNWidgets(3));

    // « 1 clic » : l'alias coché (Alpha) est créé, le décoché (Beta) non.
    await _cliquer(tester, () => tester.tap(inSure(find.text('1 clic'))));
    await _cliquer(tester, () => tester.tap(inWait(find.text('1 clic'))));
    expect(
      sync.acceptedLanguages.keys,
      containsAll(<String>[alpha.id, beta.id]),
    );
    expect(sync.aliasesSet, contains('JN Alpha'));
    expect(sync.aliasesSet, isNot(contains('JN Beta')));

    await _unmount(tester);
  });

  testWidgets('18/10 (T18-B) : langue pour insertion — proposition affichée '
      'avec son origine ; un changement est envoyé par le « 1 clic » et par '
      'le lot ; « Aucune » et un code hors des 12 n\'envoient pas de '
      'video_language', (
    WidgetTester tester,
  ) async {
    // « 99% sûr » (validés au « 1 clic »).
    final Suggestion s1 = _analyzed(
      'https://www.youtube.com/watch?v=SSSSSSSSSS1',
      'Sure 1',
      confidence: 1.0,
      ai: const <String, Object?>{'detected_language': 'EN'},
    );
    final Suggestion s2 = _analyzed(
      'https://www.youtube.com/watch?v=SSSSSSSSSS2',
      'Sure 2',
      confidence: 1.0,
      ai: const <String, Object?>{
        'detected_language': 'fr',
        'language_source': 'gemma',
      },
    );
    final Suggestion s3 = _analyzed(
      'https://www.youtube.com/watch?v=SSSSSSSSSS3',
      'Sure 3',
      confidence: 1.0,
      revue: const <String, Object?>{'etat': 'analyse', 'langue_averee': 'KO'},
      ai: const <String, Object?>{'detected_language': 'EN'},
    );
    final Suggestion s4 = _analyzed(
      'https://www.youtube.com/watch?v=SSSSSSSSSS4',
      'Sure 4',
      confidence: 1.0,
      ai: const <String, Object?>{'detected_language': 'ESTONIAN'},
    );
    // « Attente 2ème passe » (validés en lot).
    final Suggestion w1 = _analyzed(
      'https://www.youtube.com/watch?v=WWWWWWWWWW1',
      'Wait 1',
      ai: const <String, Object?>{'detected_language': 'DE'},
    );
    final Suggestion w2 = _analyzed(
      'https://www.youtube.com/watch?v=WWWWWWWWWW2',
      'Wait 2',
      ai: const <String, Object?>{'youtube_language': 'EN'},
    );
    final Suggestion w3 = _analyzed(
      'https://www.youtube.com/watch?v=WWWWWWWWWW3',
      'Wait 3',
      ai: const <String, Object?>{'detected_language': 'ESTONIAN'},
    );
    final Suggestion w4 = _analyzed(
      'https://www.youtube.com/watch?v=WWWWWWWWWW4',
      'Wait 4',
      ai: const <String, Object?>{'detected_language': 'RU'},
    );
    final StoreController store = await _mount(tester, <Suggestion>[
      s1,
      s2,
      s3,
      s4,
      w1,
      w2,
      w3,
      w4,
    ]);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleTrusted, hasLength(4));
    expect(store.sentinelleAwaitingSecondPass, hasLength(4));

    // Proposition affichée ('' = « Aucune ») et son origine.
    expect(_langueAffichee(tester, s1), 'EN');
    expect(
      _origineAffichee(tester, s1),
      startsWith('Proposée par Sentinelle.'),
    );
    expect(_langueAffichee(tester, s2), 'FR');
    expect(
      _origineAffichee(tester, s2),
      startsWith('Proposée par Sentinelle (Gemma).'),
    );
    expect(_langueAffichee(tester, s3), 'KO');
    expect(
      _origineAffichee(tester, s3),
      startsWith('Langue entendue (2e passe).'),
    );
    expect(_langueAffichee(tester, s4), '');
    expect(_origineAffichee(tester, s4), startsWith('Aucune langue proposée.'));
    expect(_langueAffichee(tester, w2), 'EN');

    // Choix de l'admin dans la liste.
    await _choisir(tester, _langueDe(s1), '🇯🇵 JA');
    expect(_langueAffichee(tester, s1), 'JA');
    expect(_origineAffichee(tester, s1), startsWith('Choisie à la main.'));
    await _choisir(tester, _langueDe(s2), 'Aucune');
    expect(_langueAffichee(tester, s2), '');
    await _choisir(tester, _langueDe(w2), '🇰🇷 KO');
    await _choisir(tester, _langueDe(w4), 'Aucune');
    expect(_langueAffichee(tester, w2), 'KO');
    expect(_langueAffichee(tester, w4), '');

    // « 1 clic » de chaque ligne de « 99% sûr ».
    Finder unClic(Suggestion s) => find.descendant(
      of: find
          .ancestor(
            of: _langueDe(s),
            matching: find.byWidgetPredicate(
              (Widget w) => w is Row && w.children.length >= 7,
            ),
          )
          .first,
      matching: find.text('1 clic'),
    );
    for (final Suggestion s in <Suggestion>[s1, s2, s3, s4]) {
      await _cliquer(tester, () async {
        await tester.ensureVisible(unClic(s));
        await tester.pump();
        await tester.tap(unClic(s));
      });
    }
    expect(sync.acceptedLanguages, <String, String?>{
      s1.id: 'JA', // changée
      s2.id: null, // « Aucune »
      s3.id: 'KO', // 2e passe
      s4.id: null, // hors des 12
    });

    // Lot : « Tout valider » de « Attente 2ème passe » (seul restant).
    await http.runWithClient(() async {
      await _tapVisible(tester, find.text('Tout valider'));
      expect(find.text('Valider toutes les suggestions (4) ?'), findsOneWidget);
      await tester.tap(find.text('Tout valider').last);
      await tester.pump();
      await tester.pump();
    }, () => _neutralHttp);
    expect(sync.batches.single.toSet(), <String>{w1.id, w2.id, w3.id, w4.id});
    await _cliquer(tester, () async {
      sync.pending!.complete(<String, dynamic>{
        'ok': sync.batches.single,
        'failed': <Object?>[],
      });
    });
    final Map<String, Map<String, dynamic>> parId =
        <String, Map<String, dynamic>>{
          for (final Map<String, dynamic> m in sync.batchItems)
            m['id'] as String: m,
        };
    expect(parId[w1.id]!['video_language'], 'DE'); // proposition
    expect(parId[w2.id]!['video_language'], 'KO'); // changée
    expect(parId[w3.id]!.containsKey('video_language'), isFalse); // hors 12
    expect(parId[w4.id]!.containsKey('video_language'), isFalse); // Aucune

    await _unmount(tester);
  });

  testWidgets('18/10 (T18-C) : « Ajouter manuellement » — le dialogue '
      'reprend la langue AFFICHÉE de la ligne (choisie ou proposée), elle y '
      'est modifiable et c\'est elle qui est envoyée ; « Aucune » (dans le '
      'tableau ou dans le dialogue) et un code hors des 12 n\'envoient rien', (
    WidgetTester tester,
  ) async {
    // Toutes en « À vérifier » : verdict « à vérifier », 50 %, page web.
    Suggestion verif(int i, Map<String, Object?> ai) => _analyzed(
      'https://www.jeuxvideo.com/news/$i.htm',
      'Verif $i',
      verdict: 'caution',
      confidence: 0.5,
      ai: ai,
    );
    const Map<String, Object?> en = <String, Object?>{
      'detected_language': 'EN',
    };
    final Suggestion v1 = verif(1, en); // tableau → FR, dialogue → IT
    final Suggestion v2 = verif(2, const <String, Object?>{
      'detected_language': 'ESTONIAN',
    });
    final Suggestion v3 = verif(3, en); // non retouchée
    final Suggestion v4 = verif(4, en); // « Aucune » dans le tableau
    final Suggestion v5 = verif(5, en); // « Aucune » dans le dialogue
    final StoreController store = await _mount(tester, <Suggestion>[
      v1,
      v2,
      v3,
      v4,
      v5,
    ]);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleToVerify, hasLength(5));
    const ValueKey<String> kDialogue = ValueKey<String>(
      'dialogue_langue_insertion',
    );
    String? langueDuDialogue() =>
        tester.state<FormFieldState<String>>(find.byKey(kDialogue)).value;
    Future<void> ouvrir(Suggestion s) async {
      await _tapVisible(
        tester,
        find.descendant(
          of: _ligne(_langueDe(s)),
          matching: find.byTooltip('Ajouter manuellement'),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Valider la suggestion'), findsOneWidget);
    }

    Future<void> valider() async {
      await _cliquer(tester, () => tester.tap(find.text('Valider et ajouter')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Valider la suggestion'), findsNothing);
    }

    // v1 : FR choisie dans le tableau, reprise par le dialogue, changée
    // dans le dialogue (IT) → IT envoyée.
    await _choisir(tester, _langueDe(v1), '🇫🇷 FR');
    await ouvrir(v1);
    expect(langueDuDialogue(), 'FR');
    await _choisir(tester, find.byKey(kDialogue), '🇮🇹 IT — Italiano');
    expect(langueDuDialogue(), 'IT');
    await valider();

    // v2 : code hors des 12 → « Aucune » dans le dialogue → rien envoyé.
    await ouvrir(v2);
    expect(langueDuDialogue(), '');
    await valider();

    // (a) v3 NON retouchée : le dialogue s'ouvre sur la proposition (EN)
    // et l'envoie.
    expect(_langueAffichee(tester, v3), 'EN');
    await ouvrir(v3);
    expect(langueDuDialogue(), 'EN');
    await valider();

    // (b) v4 mise sur « Aucune » dans le tableau : le dialogue s'ouvre sur
    // « Aucune » et n'envoie rien.
    await _choisir(tester, _langueDe(v4), 'Aucune');
    expect(_langueAffichee(tester, v4), '');
    await ouvrir(v4);
    expect(langueDuDialogue(), '');
    await valider();

    // (c) v5 mise sur « Aucune » DANS le dialogue : rien envoyé.
    await ouvrir(v5);
    expect(langueDuDialogue(), 'EN');
    await _choisir(tester, find.byKey(kDialogue), 'Aucune');
    expect(langueDuDialogue(), '');
    await valider();

    expect(sync.acceptedLanguages, <String, String?>{
      v1.id: 'IT',
      v2.id: null,
      v3.id: 'EN',
      v4.id: null,
      v5.id: null,
    });

    await _unmount(tester);
  });

  testWidgets('18/10 (T18-E) : le dialogue « Ajouter manuellement » défile '
      'dans une fenêtre de 1 280 × 560 px (aucun débordement)', (
    WidgetTester tester,
  ) async {
    final Suggestion v = _analyzed(
      'https://www.jeuxvideo.com/news/1.htm',
      'Verif 1',
      verdict: 'caution',
      confidence: 0.5,
      ai: const <String, Object?>{'detected_language': 'EN'},
    );
    await _mount(tester, <Suggestion>[v], size: const Size(1280, 560));
    expect(tester.takeException(), isNull);
    await _tapVisible(tester, find.byTooltip('Ajouter manuellement'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Valider la suggestion'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('dialogue_langue_insertion')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    // Les boutons du dialogue restent à l'écran (ils ne défilent pas).
    expect(tester.getCenter(find.text('Valider et ajouter')).dy < 560, isTrue);
    await tester.tap(find.text('Annuler'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Valider la suggestion'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('18/10 (T18-F) : « À vérifier » — la case d\'alias (sous le '
      'titre pour insertion) décochée n\'écrit pas l\'alias à « Ajouter '
      'manuellement » ; celle restée cochée (décochée puis recochée) '
      'l\'écrit', (WidgetTester tester) async {
    Suggestion verif(int i, String alias) => _analyzed(
      'https://www.jeuxvideo.com/news/$i.htm',
      'Verif $i',
      verdict: 'caution',
      confidence: 0.5,
      ai: <String, Object?>{
        'alias_candidate': <String, Object?>{
          'alias': alias,
          'game': 'Jeu neutre',
        },
      },
    );
    final Suggestion a1 = verif(1, 'JN Un');
    final Suggestion a2 = verif(2, 'JN Deux');
    final StoreController store = await _mount(tester, <Suggestion>[a1, a2]);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleToVerify, hasLength(2));
    Finder caseAlias(String alias) => find.text('🏷️ $alias → Jeu neutre');
    bool cochee(String alias) => find
        .descendant(
          of: find
              .ancestor(of: caseAlias(alias), matching: find.byType(InkWell))
              .first,
          matching: find.byIcon(Icons.check_box_rounded),
        )
        .evaluate()
        .isNotEmpty;

    // Cochées par défaut ; JN Un décochée, JN Deux décochée puis recochée.
    expect(cochee('JN Un') && cochee('JN Deux'), isTrue);
    await _tapVisible(tester, caseAlias('JN Un'));
    await _tapVisible(tester, caseAlias('JN Deux'));
    await _tapVisible(tester, caseAlias('JN Deux'));
    expect(cochee('JN Un'), isFalse);
    expect(cochee('JN Deux'), isTrue);

    // Les deux validées par « Ajouter manuellement ».
    for (final Suggestion s in <Suggestion>[a1, a2]) {
      await _tapVisible(
        tester,
        find.descendant(
          of: _ligne(_langueDe(s)),
          matching: find.byTooltip('Ajouter manuellement'),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await _cliquer(tester, () => tester.tap(find.text('Valider et ajouter')));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(sync.acceptedLanguages.keys, containsAll(<String>[a1.id, a2.id]));
    expect(sync.aliasesSet, contains('JN Deux'));
    expect(sync.aliasesSet, isNot(contains('JN Un')));

    await _unmount(tester);
  });

  testWidgets('18/10 (T18-G) : lot en échec partiel — la ligne restaurée '
      'garde sa langue choisie à la main (« Choisie à la main »), renvoyée '
      'à la 2e tentative', (WidgetTester tester) async {
    final Suggestion w1 = _analyzed(
      'https://www.youtube.com/watch?v=WWWWWWWWWW1',
      'Wait 1',
      ai: const <String, Object?>{'detected_language': 'DE'},
    );
    final Suggestion w2 = _analyzed(
      'https://www.youtube.com/watch?v=WWWWWWWWWW2',
      'Wait 2',
      ai: const <String, Object?>{'detected_language': 'EN'},
    );
    final StoreController store = await _mount(tester, <Suggestion>[w1, w2]);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleAwaitingSecondPass, hasLength(2));
    await _choisir(tester, _langueDe(w2), '🇯🇵 JA');
    expect(_langueAffichee(tester, w2), 'JA');

    Future<void> toutValider(int n) async {
      await http.runWithClient(() async {
        await _tapVisible(tester, find.text('Tout valider'));
        expect(
          find.text('Valider toutes les suggestions ($n) ?'),
          findsOneWidget,
        );
        await tester.tap(find.text('Tout valider').last);
        await tester.pump();
        await tester.pump();
      }, () => _neutralHttp);
    }

    // 1re tentative : w1 validée, w2 en échec (restaurée par le store).
    await toutValider(2);
    expect(sync.batches.single.toSet(), <String>{w1.id, w2.id});
    await _cliquer(tester, () async {
      sync.pending!.complete(<String, dynamic>{
        'ok': <String>[w1.id],
        'failed': <Object?>[
          <String, Object?>{'id': w2.id, 'error': 'panne neutre'},
        ],
      });
    });
    expect(find.textContaining('Validation en cours'), findsNothing);
    expect(
      store.sentinelleAwaitingSecondPass.map((Suggestion s) => s.id),
      <String>[w2.id],
    );
    // La ligne restaurée garde la langue choisie.
    expect(_langueAffichee(tester, w2), 'JA');
    expect(_origineAffichee(tester, w2), startsWith('Choisie à la main.'));

    // 2e tentative : la langue choisie est renvoyée.
    sync.batchItems.clear();
    await toutValider(1);
    expect(sync.batches, hasLength(2));
    expect(sync.batches.last, <String>[w2.id]);
    expect(sync.batchItems.single['video_language'], 'JA');
    await _cliquer(tester, () async {
      sync.pending!.complete(<String, dynamic>{
        'ok': <String>[w2.id],
        'failed': <Object?>[],
      });
    });
    expect(store.sentinelleAwaitingSecondPass, isEmpty);

    await _unmount(tester);
  });

  testWidgets('P10 L0c : avis MoD (category_v 3, categorie_fine « mod ») — '
      'MoD fermé : « Patch · MoD plus tard » affiché et `guides` envoyé ; '
      'MoD ouvert : « MoD » affiché et `mods` envoyé ; avis sans '
      'categorie_fine : « Patch · à vérifier »', (WidgetTester tester) async {
    const Map<String, Object?> avisMod = <String, Object?>{
      'suggested_category': 'guides',
      'category_v': 3,
      'categorie_fine': 'mod',
    };
    Future<void> toutValider(_Sync sync, int n) async {
      await http.runWithClient(() async {
        await _tapVisible(tester, find.text('Tout valider'));
        await tester.tap(find.text('Tout valider').last);
        await tester.pump();
        await tester.pump();
      }, () => _neutralHttp);
      expect(sync.batches.single, hasLength(n));
      await _cliquer(tester, () async {
        sync.pending!.complete(<String, dynamic>{
          'ok': sync.batches.single,
          'failed': <Object?>[],
        });
      });
    }

    // MoD fermé (défaut).
    final Suggestion ferme = _analyzed(
      'https://www.youtube.com/watch?v=MMMMMMMMMM1',
      'Mod 1',
      ai: avisMod,
    );
    final Suggestion aVerifier = _analyzed(
      'https://www.youtube.com/watch?v=MMMMMMMMMM2',
      'Patch ?',
      ai: const <String, Object?>{
        'suggested_category': 'guides',
        'category_v': 3,
      },
    );
    StoreController store = await _mount(
      tester,
      <Suggestion>[ferme, aVerifier],
    );
    expect(store.categorieModOuverte, isFalse);
    expect(find.text('Patch · MoD plus tard'), findsOneWidget);
    expect(find.text('Patch · à vérifier'), findsOneWidget);
    await toutValider(store.sync! as _Sync, 2);
    final Map<String, String> envoyees = <String, String>{
      for (final Map<String, dynamic> m in (store.sync! as _Sync).batchItems)
        m['id'] as String: m['category'] as String,
    };
    expect(envoyees, <String, String>{
      ferme.id: 'guides',
      aVerifier.id: 'guides',
    });
    await _unmount(tester);

    // MoD ouvert.
    final Suggestion ouvert = _analyzed(
      'https://www.youtube.com/watch?v=MMMMMMMMMM3',
      'Mod 3',
      ai: avisMod,
    );
    store = await _mount(tester, <Suggestion>[ouvert]);
    store.setCategorieModOuverte(true);
    await tester.pump();
    expect(find.text('Patch · MoD plus tard'), findsNothing);
    expect(find.text('MoD'), findsWidgets);
    await toutValider(store.sync! as _Sync, 1);
    expect(
      (store.sync! as _Sync).batchItems.single['category'],
      'mods',
    );
    await _unmount(tester);
  });

  testWidgets('P10 L0c : dialogue « Ajouter manuellement » — avis MoD : '
      'MoD fermé → Patch présélectionné (« MoD plus tard »), MoD absent de '
      'la liste, `guides` envoyé ; MoD ouvert → MoD présélectionné et '
      'envoyé', (WidgetTester tester) async {
    Suggestion verif(int i) => _analyzed(
      'https://www.youtube.com/watch?v=VVVVVVVVVV$i',
      'Verif $i',
      verdict: 'caution',
      confidence: 0.5,
      ai: const <String, Object?>{
        'suggested_category': 'guides',
        'category_v': 3,
        'categorie_fine': 'mod',
      },
    );
    final Suggestion v1 = verif(1);
    final Suggestion v2 = verif(2);
    final StoreController store = await _mount(tester, <Suggestion>[v1, v2]);
    final _Sync sync = store.sync! as _Sync;
    expect(store.sentinelleToVerify, hasLength(2));
    final Finder categorie = find.byType(
      DropdownButtonFormField<ContentCategory>,
    );
    Future<void> ouvrir(Suggestion s) async {
      await _tapVisible(
        tester,
        find.descendant(
          of: _ligne(_langueDe(s)),
          matching: find.byTooltip('Ajouter manuellement'),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Valider la suggestion'), findsOneWidget);
    }

    Future<void> valider() async {
      await _cliquer(tester, () => tester.tap(find.text('Valider et ajouter')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Valider la suggestion'), findsNothing);
    }

    ContentCategory? choisie() =>
        tester.state<FormFieldState<ContentCategory>>(categorie).value;

    // MoD fermé.
    await ouvrir(v1);
    expect(choisie(), ContentCategory.guides);
    expect(find.text('Présélection : MoD plus tard'), findsOneWidget);
    await tester.ensureVisible(categorie);
    await tester.tap(categorie);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('MoD'), findsNothing);
    expect(find.text('Links'), findsWidgets);
    await tester.tap(find.text('Patch').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await valider();

    // MoD ouvert.
    store.setCategorieModOuverte(true);
    await tester.pump();
    await ouvrir(v2);
    expect(choisie(), ContentCategory.mods);
    expect(find.textContaining('Présélection :'), findsNothing);
    await valider();

    expect(sync.acceptedCategories, <String, String>{
      v1.id: 'guides',
      v2.id: 'mods',
    });
    await _unmount(tester);
  });

  testWidgets('P10 L0c : contrôleur — un choix `mods` (valeur gardée, '
      'lot) ou, sans choix, un avis MoD part en `guides` tant que MoD est '
      'fermé, en `mods` sinon', (
    WidgetTester tester,
  ) async {
    Suggestion jeu(int i) => _analyzed(
      'https://www.youtube.com/watch?v=GGGGGGGGGG$i',
      'Jeu $i',
      needsGameCreation: true,
      ai: const <String, Object?>{
        'suggested_category': 'guides',
        'category_v': 3,
        'categorie_fine': 'mod',
      },
    );
    final Suggestion g1 = jeu(1);
    final Suggestion g2 = jeu(2);
    final Suggestion g3 = jeu(3);
    final Suggestion g4 = jeu(4);
    final StoreController store = await _mount(
      tester,
      const <Suggestion>[],
      gamesToCreate: <Suggestion>[g1, g2, g3, g4],
    );
    final _Sync sync = store.sync! as _Sync;
    Future<void> accepter(Suggestion s, {bool choix = true}) =>
        tester.runAsync(
          () => http.runWithClient(
            () => store.acceptAllGamesToCreate(
              <Suggestion>[s],
              gameNameOverrides: <String, String>{s.id: 'Jeu neutre'},
              categoryOverrides: choix
                  ? <String, String>{s.id: 'mods'}
                  : null,
            ),
            () => _neutralHttp,
          ),
        );
    await accepter(g1);
    await accepter(g3, choix: false);
    store.setCategorieModOuverte(true);
    await accepter(g2);
    await accepter(g4, choix: false);
    expect(sync.acceptedCategories, <String, String>{
      g1.id: 'guides',
      g3.id: 'guides',
      g2.id: 'mods',
      g4.id: 'mods',
    });
    await _unmount(tester);
  });

  testWidgets('18/10 (T18-D) : « Jeux à créer » — colonne « Langue pour '
      'insertion (modifiable) » avant « Actions » ; « Créer », « Valider '
      'sélection » et « Tout accepter » envoient la langue affichée '
      '(proposée ou choisie ; « Aucune » = rien)', (WidgetTester tester) async {
    Suggestion jeu(
      int i, {
      Map<String, Object?>? revue,
      Map<String, Object?> ai = const <String, Object?>{},
    }) => _analyzed(
      'https://www.youtube.com/watch?v=GGGGGGGGGG$i',
      'Gtc $i',
      confidence: 1.0,
      needsGameCreation: true,
      revue: revue,
      ai: ai,
    );
    // « Créer » : proposition (g1), « Aucune » choisie (g4).
    final Suggestion g1 = jeu(1, ai: const <String, Object?>{
      'detected_language': 'ko',
    });
    final Suggestion g4 = jeu(4, ai: const <String, Object?>{
      'detected_language': 'EN',
    });
    // « Valider sélection » : IT choisie (g5), proposition (g6).
    final Suggestion g5 = jeu(5, ai: const <String, Object?>{
      'detected_language': 'DE',
    });
    final Suggestion g6 = jeu(6, ai: const <String, Object?>{
      'detected_language': 'PT',
    });
    // « Tout accepter » : langue de la 2e passe (g2), aucune (g3).
    final Suggestion g2 = jeu(
      2,
      revue: const <String, Object?>{'etat': 'analyse', 'langue_averee': 'JA'},
      ai: const <String, Object?>{'detected_language': 'EN'},
    );
    final Suggestion g3 = jeu(3);
    final StoreController store = await _mount(
      tester,
      const <Suggestion>[],
      gamesToCreate: <Suggestion>[g1, g4, g5, g6, g2, g3],
    );
    final _Sync sync = store.sync! as _Sync;
    expect(store.gamesToCreate, hasLength(6));

    // En-tête (seul tableau affiché) : après « Vues », avant « Actions ».
    expect(find.text(_colLangue), findsOneWidget);
    double x(Finder f) => tester.getTopLeft(f).dx;
    expect(x(find.text('Vues')) < x(find.text(_colLangue)), isTrue);
    expect(x(find.text(_colLangue)) < x(find.text('Actions')), isTrue);
    expect(_langueAffichee(tester, g1), 'KO');
    expect(_langueAffichee(tester, g2), 'JA');
    expect(_langueAffichee(tester, g3), '');

    Finder dansLigne(Suggestion s, Finder f) =>
        find.descendant(of: _ligne(_langueDe(s)), matching: f);
    Future<void> creer(Suggestion s) => _cliquer(tester, () async {
      await tester.ensureVisible(dansLigne(s, find.text('Créer')));
      await tester.pump();
      await tester.tap(dansLigne(s, find.text('Créer')));
    });

    // « Créer » : g1 (proposition), puis g4 mise sur « Aucune ».
    await creer(g1);
    await _choisir(tester, _langueDe(g4), 'Aucune');
    expect(_langueAffichee(tester, g4), '');
    expect(_origineAffichee(tester, g4), startsWith('Choisie à la main.'));
    await creer(g4);
    expect(sync.acceptedLanguages, <String, String?>{
      g1.id: 'KO',
      g4.id: null,
    });

    // « Valider sélection (2) » : g5 (IT choisie) et g6 (proposition).
    await _choisir(tester, _langueDe(g5), '🇮🇹 IT');
    for (final Suggestion s in <Suggestion>[g5, g6]) {
      await _tapVisible(
        tester,
        dansLigne(s, find.byIcon(Icons.check_box_outline_blank_rounded)),
      );
    }
    await _tapVisible(tester, find.text('Valider sélection (2)'));
    expect(find.text('Valider 2 suggestion(s) ?'), findsOneWidget);
    await _cliquer(tester, () => tester.tap(find.text('Valider la sélection')));
    expect(sync.acceptedLanguages, <String, String?>{
      g1.id: 'KO',
      g4.id: null,
      g5.id: 'IT',
      g6.id: 'PT',
    });

    // « Tout accepter » : les deux restantes.
    await _tapVisible(tester, find.text('Tout accepter'));
    expect(find.text('Accepter toutes les suggestions (2) ?'), findsOneWidget);
    await _cliquer(tester, () => tester.tap(find.text('Tout accepter').last));
    expect(sync.acceptedLanguages, <String, String?>{
      g1.id: 'KO',
      g4.id: null,
      g5.id: 'IT',
      g6.id: 'PT',
      g2.id: 'JA',
      g3.id: null,
    });

    await _unmount(tester);
  });

  testWidgets('(L5-A2) dialogue Alias : un alias déjà envoyé se retire seul, '
      'celui envoyé entre-temps par Vision2 reste (Z10-74)', (
    WidgetTester tester,
  ) async {
    browserLocalStorage.clear();
    final _Sync sync = _Sync(const <Suggestion>[])
      ..aliasReads.addAll(<List<String>>[
        <String>['D4', 'Diablo IV'],
        <String>['D4', 'Diablo IV', 'Diablo Quatre'],
      ]);
    late StoreController store;
    await tester.runAsync(() async {
      await http.runWithClient(() async {
        store = StoreController(
          Store(
            gamesSeed: '[]',
            contentsSeed: '[]',
            suggestionsSeed: '[]',
            bannedSeed: '[]',
            plusSeed: '[]',
          ),
          sync: sync,
        );
        for (int i = 0; i < 30; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }, () => _neutralHttp);
    });
    final Game jeu = Game(
      id: _gameId,
      name: 'Jeu neutre',
      createdAt: DateTime.utc(2026, 1, 1),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<StoreController>.value(
        value: store,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext ctx) => TextButton(
                onPressed: () => showDialog<void>(
                  context: ctx,
                  builder: (_) => GameAliasesDialog(game: jeu),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('2 alias'), findsOneWidget);
    // Retire « D4 » (croix de sa puce), puis enregistre.
    tester.widget<InputChip>(find.widgetWithText(InputChip, 'D4')).onDeleted!();
    await tester.pump();
    await tester.tap(find.text('Sauvegarder'));
    await tester.pumpAndSettle();
    expect(sync.aliasReads, isEmpty); // relu à l'enregistrement
    expect(sync.aliasesSet, <String>['Diablo IV', 'Diablo Quatre']);
    expect(find.textContaining('1 alias envoyé(s) entre-temps gardé(s)'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
