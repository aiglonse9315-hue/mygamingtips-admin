// P10 L5 « Panneau » (conception P10 §27, choix 1421 à 1433) : provenance de
// la langue (choix 1423, 1424), lot limité aux validables (1425), codes de la
// validation au niveau du transport (1426), fusion des alias (1427), texte de
// la Sync totale (1428), plafonds des bots (modèle, routes, section ; 1421,
// 1422, 1429). Client HTTP simulé, fixtures neutres, aucun réseau.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/bots_plafonds.dart';
import 'package:mgt_admin/domain/game_alias_payload.dart';
import 'package:mgt_admin/domain/langue_insertion.dart';
import 'package:mgt_admin/domain/models/category.dart';
import 'package:mgt_admin/domain/models/content.dart';
import 'package:mgt_admin/domain/models/suggestion.dart';
import 'package:mgt_admin/domain/models/suggestion_author.dart';
import 'package:mgt_admin/domain/models/sync_status.dart';
import 'package:mgt_admin/domain/sentinelle_sections.dart';
import 'package:mgt_admin/domain/sync_totale_texte.dart';
import 'package:mgt_admin/ui/screens/moderation/bots_plafonds_section.dart';

import 'support/http_fixtures.dart';

const String _id = '11111111-2222-4333-8444-555555555555';
const String _gameId = '22222222-3333-4444-8555-666666666666';

AiRecommendation _ai(Map<String, Object?> json) =>
    AiRecommendation.fromJson(<String, dynamic>{
      'verdict': 'recommended',
      'confidence': 0.9,
      'reason': 'neutre',
      ...json,
    });

Suggestion _sug(Map<String, Object?> ai) => Suggestion(
  id: _id,
  url: 'https://www.youtube.com/watch?v=AAAAAAAAAAA',
  status: SuggestionStatus.pending,
  sharedAt: DateTime.utc(2026, 11, 20),
  author: const SuggestionAuthor(id: '', displayName: 'Vision'),
  aiRecommendation: _ai(ai),
);

Map<String, dynamic> _plafonds({int jeux = 200, int refus = 0}) =>
    <String, dynamic>{
      'jour': '2026-11-20',
      'types': <Object?>[
        <String, Object?>{
          'type': 'jeux',
          'plafond': jeux,
          'borne': 300,
          'ecrites': 3,
          'refus': refus,
          'alerte_le': null,
        },
        <String, Object?>{'type': 'effacements', 'plafond': 300, 'borne': 300},
        // Type neuf, inconnu de ce panneau, sans borne : lecture seule.
        <String, Object?>{'type': 'pochettes', 'plafond': 7},
        // Entrée mal formée : sautée.
        <String, Object?>{'type': 3, 'plafond': 'x'},
        'pas un objet',
      ],
      'champ_neuf': true,
    };

/// `SupabaseSync` factice des plafonds : [onGet] / [onSet] préparés par le
/// test (une exception est levée telle quelle).
class _PlafondsSync extends SupabaseSync {
  _PlafondsSync()
    : super(
        supabaseUrl: 'https://exemple.invalid',
        anonKey: 'anon',
        catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
        adminToken: testJwt(),
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );

  Object? Function() onGet = () => _plafonds();
  final List<(String, int)> sets = <(String, int)>[];
  int gets = 0;

  /// Échec imposé de `-set` (sinon réussite).
  Exception? setError;

  BotsPlafonds _rendre(Object? r) {
    if (r is Exception) throw r;
    return BotsPlafonds.fromJson(r! as Map<String, dynamic>)!;
  }

  @override
  Future<BotsPlafonds> fetchBotsPlafonds() async {
    gets++;
    return _rendre(onGet());
  }

  @override
  Future<BotsPlafonds> setBotPlafond(String type, int plafond) async {
    sets.add((type, plafond));
    final Exception? e = setError;
    if (e != null) throw e;
    return _rendre(_plafonds(jeux: plafond));
  }
}

Future<void> _pumpSection(WidgetTester tester, _PlafondsSync sync) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BotsPlafondsSection(sync: sync, onAuthError: () {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Provenance de la langue (choix 1423)', () {
    test('(L5-P1) règle pure : égale → provenance proposée, autre ou '
        '« Aucune » → admin, rien → absente', () {
      expect(
        provenanceDeLaLangue(
          envoyee: 'en',
          proposee: 'EN',
          provenanceProposee: kProvenanceAnalyse,
        ),
        kProvenanceAnalyse,
      );
      expect(
        provenanceDeLaLangue(
          envoyee: 'JA',
          proposee: 'EN',
          provenanceProposee: kProvenanceAnalyse,
        ),
        kProvenanceAdmin,
      );
      expect(
        provenanceDeLaLangue(
          envoyee: null,
          proposee: 'EN',
          provenanceProposee: kProvenanceWhisper,
        ),
        kProvenanceAdmin,
      );
      expect(provenanceDeLaLangue(envoyee: 'FR'), kProvenanceAdmin);
      expect(provenanceDeLaLangue(), isNull);
      // Codes hors des 12 : comme une absence, même avec une provenance.
      expect(
        provenanceDeLaLangue(
          envoyee: 'ESTONIAN',
          proposee: 'fr-FR',
          provenanceProposee: kProvenanceAnalyse,
        ),
        isNull,
      );
    });

    test('(L5-P2) provenance proposée : whisper (2e passe), analyse '
        '(Sentinelle, Scruteur), aucune', () {
      expect(
        _ai(<String, Object?>{
          'detected_language': 'EN',
          'revue_p5': <String, Object?>{'langue_averee': 'DE'},
        }).provenanceLangueProposee,
        kProvenanceWhisper,
      );
      expect(
        _ai(<String, Object?>{'detected_language': 'EN'})
            .provenanceLangueProposee,
        kProvenanceAnalyse,
      );
      expect(
        _ai(<String, Object?>{'youtube_language': 'fr'})
            .provenanceLangueProposee,
        kProvenanceAnalyse,
      );
      // Langue de la 2e passe hors des 12 : la suivante, analyse.
      expect(
        _ai(<String, Object?>{
          'detected_language': 'EN',
          'revue_p5': <String, Object?>{'langue_averee': 'ESTONIAN'},
        }).provenanceLangueProposee,
        kProvenanceAnalyse,
      );
      expect(_ai(<String, Object?>{}).provenanceLangueProposee, isNull);
    });
  });

  group('Lot (choix 1425)', () {
    test('(L5-L1) validableEnLot : recommandé, ni jeu à créer ni non '
        'vérifié', () {
      expect(validableEnLot(_sug(<String, Object?>{})), isTrue);
      expect(
        validableEnLot(_sug(<String, Object?>{'needs_game_creation': true})),
        isFalse,
      );
      expect(
        validableEnLot(_sug(<String, Object?>{'game_unverified': true})),
        isFalse,
      );
      expect(
        validableEnLot(_sug(<String, Object?>{'verdict': 'caution'})),
        isFalse,
      );
      expect(
        validableEnLot(
          Suggestion(
            id: _id,
            url: 'https://exemple.invalid/a',
            status: SuggestionStatus.pending,
            sharedAt: DateTime.utc(2026, 11, 20),
            author: const SuggestionAuthor(id: '', displayName: 'Vision'),
          ),
        ),
        isFalse,
      );
    });
  });

  group('Transport (choix 1423, 1424, 1426)', () {
    late List<http.Request> seen;
    setUp(() => seen = <http.Request>[]);

    test('(L5-T1) accept : video_language_source envoyée, absente si '
        'null', () async {
      await withMock(seen, (_) => jsonResponse(<String, dynamic>{'ok': true}),
          () async {
        final SupabaseSync s = fakeSync();
        await s.acceptSuggestion(
          suggestionId: _id,
          gameId: _gameId,
          category: ContentCategory.video,
          titleAdmin: 'Titre',
          videoLanguage: 'EN',
          videoLanguageSource: kProvenanceWhisper,
        );
        await s.acceptSuggestion(
          suggestionId: _id,
          gameId: _gameId,
          category: ContentCategory.video,
          titleAdmin: 'Titre',
        );
      });
      expect(isRoute(seen[0], 'suggestions/accept'), isTrue);
      final Map<String, dynamic> a = bodyOf(seen[0])! as Map<String, dynamic>;
      expect(a['video_language'], 'EN');
      expect(a['video_language_source'], 'whisper');
      final Map<String, dynamic> b = bodyOf(seen[1])! as Map<String, dynamic>;
      expect(b.containsKey('video_language_source'), isFalse);
      expect(b.containsKey('video_language'), isFalse);
    });

    test('(L5-T2) contents : clé video_language toujours, admin seulement '
        'quand la langue change', () async {
      final Content c = Content(
        id: 'c-1',
        gameId: _gameId,
        category: ContentCategory.video,
        url: 'https://exemple.invalid/v',
        validated: true,
        publishedAt: DateTime.utc(2026, 11, 20),
      );
      await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{
          'content': <String, dynamic>{
            'id': 'c-1',
            'game_id': _gameId,
            'category': 'video',
            'url': 'https://exemple.invalid/v',
            'validated': true,
          },
        }),
        () async {
          final SupabaseSync s = fakeSync();
          await s.upsertContent(c);
          await s.upsertContent(c, langueAdmin: true);
        },
      );
      final Map<String, dynamic> a = bodyOf(seen[0])! as Map<String, dynamic>;
      expect(a.containsKey('video_language'), isTrue);
      expect(a['video_language'], isNull);
      expect(a.containsKey('video_language_source'), isFalse);
      final Map<String, dynamic> b = bodyOf(seen[1])! as Map<String, dynamic>;
      expect(b['video_language_source'], 'admin');
      expect(b.containsKey('video_language'), isTrue);
    });

    test('(L5-T3) accept : 503 « reessayer » rejoué puis réussite ; 200 '
        '« deja_acceptee » = réussite ; 409 gardé avec son code', () async {
      int n = 0;
      await withMock(
        seen,
        (_) => ++n == 1
            ? jsonResponse(<String, dynamic>{
                'error': 'Service momentanément indisponible.',
                'code': 'reessayer',
              }, 503)
            : jsonResponse(<String, dynamic>{
                'ok': true,
                'deja_acceptee': true,
              }),
        () => fakeSync().acceptSuggestion(
          suggestionId: _id,
          gameId: _gameId,
          category: ContentCategory.video,
          titleAdmin: 'Titre',
        ),
      );
      expect(seen, hasLength(2));
      Object? erreur;
      await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{
          'error': 'La suggestion n\'est plus en attente : rien n\'est écrit.',
          'code': 'suggestion_non_en_attente',
        }, 409),
        () async {
          try {
            await fakeSync().acceptSuggestion(
              suggestionId: _id,
              gameId: _gameId,
              category: ContentCategory.video,
              titleAdmin: 'Titre',
            );
          } catch (e) {
            erreur = e;
          }
        },
      );
      expect(seen, hasLength(3)); // jamais rejoué
      expect(erreur, isA<AdminApiException>());
      expect((erreur! as AdminApiException).body['code'],
          'suggestion_non_en_attente');
    });

    test('(L5-T4) plafonds : routes et corps exacts ; 404 de la v97 '
        'gardé', () async {
      await withMock(seen, (_) => jsonResponse(_plafonds()), () async {
        final SupabaseSync s = fakeSync();
        final BotsPlafonds d = await s.fetchBotsPlafonds();
        expect(d.types.map((BotPlafond p) => p.type),
            <String>['jeux', 'effacements', 'pochettes']);
        await s.setBotPlafond('jeux', 250);
      });
      expect(isRoute(seen[0], 'moderation/bots-plafonds-get'), isTrue);
      expect(bodyOf(seen[0]), <String, dynamic>{});
      expect(isRoute(seen[1], 'moderation/bots-plafonds-set'), isTrue);
      expect(bodyOf(seen[1]), <String, dynamic>{'type': 'jeux', 'plafond': 250});
      Object? erreur;
      await withMock(
        seen,
        (_) => jsonResponse(<String, dynamic>{
          'error': 'Route inconnue : moderation/bots-plafonds-get',
        }, 404),
        () async {
          try {
            await fakeSync().fetchBotsPlafonds();
          } catch (e) {
            erreur = e;
          }
        },
      );
      expect(erreur, isA<AdminApiException>());
      expect((erreur! as AdminApiException).isNotFound, isTrue);
    });
  });

  group('Modèle des plafonds (choix 1421, 1429)', () {
    test('(L5-M1) lecture tolérante : entrée mal formée sautée, type inconnu '
        'gardé sans borne, repli des bornes de 0108', () {
      final BotsPlafonds d = BotsPlafonds.fromJson(_plafonds(refus: 2))!;
      expect(d.jour, '2026-11-20');
      expect(d.types, hasLength(3));
      expect(d.types[0].libelle, 'Jeux créés');
      expect(d.types[0].refus, 2);
      expect(d.types[2].libelle, 'pochettes');
      expect(d.types[2].borne, isNull);
      final BotPlafond sansBorne = BotPlafond.tryParse(<String, Object?>{
        'type': 'alias',
        'plafond': 500,
      })!;
      expect(sansBorne.borne, 2000);
      expect(BotsPlafonds.fromJson(<String, dynamic>{'types': 'x'}), isNull);
    });
  });

  group('Section « Plafonds des bots » (choix 1422)', () {
    testWidgets('(L5-S1) v97 (404) : « serveur pas encore à jour », aucun '
        'champ, aucun nouvel essai', (WidgetTester tester) async {
      final _PlafondsSync sync = _PlafondsSync()
        ..onGet = () => const AdminApiException(404, 'Route inconnue');
      await _pumpSection(tester, sync);
      expect(find.byKey(const Key('bots-plafonds-pas-a-jour')), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Réessayer'), findsNothing);
      expect(sync.gets, 1);
    });

    testWidgets('(L5-S2) valeurs, refus en rouge, type inconnu sans champ, '
        '« 0 » expliqué ; baisse sans confirmation', (WidgetTester tester) async {
      final _PlafondsSync sync = _PlafondsSync()
        ..onGet = () => _plafonds(refus: 4);
      await _pumpSection(tester, sync);
      expect(find.byKey(const ValueKey<String>('bots-plafond-refus-jeux')),
          findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('7 par jour'), findsOneWidget);
      final Finder champ =
          find.byKey(const ValueKey<String>('bots-plafond-champ-jeux'));
      await tester.enterText(champ, '0');
      await tester.pump();
      expect(find.text(kPlafondZeroTexte), findsOneWidget);
      await tester.tap(
          find.byKey(const ValueKey<String>('bots-plafond-enregistrer-jeux')));
      await tester.pumpAndSettle();
      expect(find.text(kHaussePlafondTitre), findsNothing);
      expect(sync.sets, <(String, int)>[('jeux', 0)]);
    });

    testWidgets('(L5-S3) hausse : confirmation, rien envoyé sur « Annuler », '
        'envoyée sur « Relever » ; hors borne refusée', (WidgetTester tester) async {
      final _PlafondsSync sync = _PlafondsSync();
      await _pumpSection(tester, sync);
      final Finder champ =
          find.byKey(const ValueKey<String>('bots-plafond-champ-jeux'));
      final Finder enregistrer =
          find.byKey(const ValueKey<String>('bots-plafond-enregistrer-jeux'));
      await tester.enterText(champ, '301');
      await tester.tap(enregistrer);
      await tester.pumpAndSettle();
      expect(find.text('Entier de 0 à 300 attendu.'), findsOneWidget);
      expect(sync.sets, isEmpty);
      await tester.enterText(champ, '250');
      await tester.tap(enregistrer);
      await tester.pumpAndSettle();
      expect(find.text(kHaussePlafondTitre), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(sync.sets, isEmpty);
      await tester.tap(enregistrer);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Relever'));
      await tester.pumpAndSettle();
      expect(sync.sets, <(String, int)>[('jeux', 250)]);
    });

    testWidgets('(L5-S5) relecture CRIT-5 : une saisie d\'un autre type est '
        'gardée après un enregistrement ; échec incertain puis relecture en '
        'échec → bandeau visible', (WidgetTester tester) async {
      final _PlafondsSync sync = _PlafondsSync();
      await _pumpSection(tester, sync);
      final Finder effacements =
          find.byKey(const ValueKey<String>('bots-plafond-champ-effacements'));
      await tester.enterText(effacements, '120');
      await tester.enterText(
          find.byKey(const ValueKey<String>('bots-plafond-champ-jeux')), '100');
      await tester.tap(
          find.byKey(const ValueKey<String>('bots-plafond-enregistrer-jeux')));
      await tester.pumpAndSettle();
      expect(sync.sets, <(String, int)>[('jeux', 100)]);
      expect(tester.widget<TextField>(effacements).controller!.text, '120');
      sync
        ..setError = const AdminApiException(503, 'Indisponible.')
        ..onGet = () => const AdminApiException(503, 'Relecture impossible.');
      await tester.enterText(
          find.byKey(const ValueKey<String>('bots-plafond-champ-jeux')), '50');
      await tester.tap(
          find.byKey(const ValueKey<String>('bots-plafond-enregistrer-jeux')));
      await tester.pumpAndSettle();
      expect(find.text('Relecture impossible.'), findsOneWidget);
      expect(find.byKey(const Key('bots-plafonds')), findsOneWidget);
    });

    testWidgets('(L13B2-S6) Z03-5 : « Actualiser » (refreshSeq) relit la '
        'section ; jour UTC affiché', (WidgetTester tester) async {
      final _PlafondsSync sync = _PlafondsSync();
      Future<void> pompe(int seq) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BotsPlafondsSection(
                  sync: sync,
                  onAuthError: () {},
                  refreshSeq: seq,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pompe(0);
      expect(sync.gets, 1);
      expect(find.text('Jour UTC du 2026-11-20'), findsOneWidget);
      await pompe(0);
      expect(sync.gets, 1, reason: 'même refreshSeq : aucune relecture');
      sync.onGet = () => _plafonds(refus: 2);
      await pompe(1);
      expect(sync.gets, 2);
      expect(find.byKey(const ValueKey<String>('bots-plafond-refus-jeux')),
          findsOneWidget);
      // « Pas à jour » (404) puis « réservé » (403) effacés par une lecture
      // réussie.
      sync.onGet = () => const AdminApiException(404, 'Route inconnue.');
      await pompe(2);
      expect(find.byKey(const Key('bots-plafonds-pas-a-jour')), findsOneWidget);
      sync.onGet = () => _plafonds();
      await pompe(3);
      expect(find.byKey(const Key('bots-plafonds-pas-a-jour')), findsNothing);
      expect(find.byKey(const Key('bots-plafonds')), findsOneWidget);
      sync.onGet = () => const AdminForbiddenException('Accès refusé (403)');
      await pompe(4);
      expect(find.byKey(const Key('bots-plafonds-reserve')), findsOneWidget);
      sync.onGet = () => _plafonds();
      await pompe(5);
      expect(find.byKey(const Key('bots-plafonds-reserve')), findsNothing);
      expect(find.byKey(const Key('bots-plafonds')), findsOneWidget);
    });

    testWidgets('(L5-S4) 403 : réservé au compte principal',
        (WidgetTester tester) async {
      final _PlafondsSync sync = _PlafondsSync()
        ..onGet = () => const AdminForbiddenException('Accès refusé (403)');
      await _pumpSection(tester, sync);
      expect(find.byKey(const Key('bots-plafonds-reserve')), findsOneWidget);
    });
  });

  group('Alias (choix 1427, Z10-74)', () {
    test('(L5-A1) un alias déjà envoyé se retire seul ; un alias envoyé '
        'entre-temps est gardé ; un ajout part', () {
      final ({List<String> aliases, int gardes}) f = fusionnerAlias(
        charges: <String>['D4', 'Diablo IV'],
        courants: <String>['Diablo IV', 'Diablo Quatre'],
        serveur: <String>['D4', 'Diablo IV', 'ディアブロ4'],
      );
      expect(f.aliases, <String>['Diablo IV', 'ディアブロ4', 'Diablo Quatre']);
      expect(f.gardes, 1);
      // Rien changé ici, rien d'envoyé entre-temps : liste du serveur.
      final ({List<String> aliases, int gardes}) g = fusionnerAlias(
        charges: <String>['D4'],
        courants: <String>['D4'],
        serveur: <String>['d4'],
      );
      expect(g.aliases, <String>['d4']);
      expect(g.gardes, 0);
      // Relecture CRIT-2 : effacé ailleurs → ne revient pas ; écriture
      // changée ici (même clé) → la forme courante.
      expect(
        fusionnerAlias(
          charges: <String>['Alpha', 'Bravo'],
          courants: <String>['Alpha', 'Bravo'],
          serveur: <String>['Alpha'],
        ).aliases,
        <String>['Alpha'],
      );
      expect(
        fusionnerAlias(
          charges: <String>['Pubg'],
          courants: <String>['PUBG'],
          serveur: <String>['Pubg'],
        ).aliases,
        <String>['PUBG'],
      );
    });
  });

  group('Sync totale (choix 1428)', () {
    final DateTime t0 = DateTime.utc(2026, 11, 20, 8);
    SyncStatusResult status({bool ack = false}) => SyncStatusResult(
      request: SyncRequestInfo(id: 1, scope: 'catalog', createdAt: t0),
      acks: ack
          ? <SyncAckInfo>[SyncAckInfo(machineId: 'm', ackedAt: t0)]
          : const <SyncAckInfo>[],
    );

    test('(L5-Y1) sans accusé : texte clair ; après 24 h : « jamais '
        'accusée » ; avec accusé ou sans demande : null', () {
      final a = syncTotaleEnAttente(
          status(), t0.add(const Duration(minutes: 5)))!;
      expect(a.texte, contains('pas encore accusée par Vision2'));
      expect(a.infobulle, contains('rien n\'est fait avant'));
      // P10 L13b2 (Z03-6) : lecture seulement une fois C2 allumé, 30 min.
      expect(a.infobulle, contains('Une fois C2 allumé'));
      expect(a.infobulle, contains('toutes les 30 min'));
      expect(a.expiree, isFalse);
      final b = syncTotaleEnAttente(status(), t0.add(const Duration(hours: 25)))!;
      expect(b.texte, contains('jamais accusée'));
      expect(b.texte, endsWith('redemandez-la une fois C2 allumé'));
      expect(b.infobulle, contains('Avant C2, Vision2 ne lit aucune demande'));
      expect(b.expiree, isTrue);
      expect(syncTotaleEnAttente(status(ack: true), t0), isNull);
      expect(syncTotaleEnAttente(null, t0), isNull);
      expect(syncTotaleEnAttente(const SyncStatusResult(), t0), isNull);
    });
  });
}
