// Écran « Annuaire de sites » : une seule vue (plus d'onglet « Protégés
// anti-bot » ni de « Re-tester »), « Supprimer » actif pour le compte
// principal seulement, unité non fiable rendue visible (ligne et
// confirmation), lignes en lecture seule, serveur pas encore à jour (aucun
// appel sans « Réessayer »), fin de session (dialogue fermé puis
// déconnexion). Faux serveur sans HTTP ; caractères spéciaux construits par
// String.fromCharCode.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';
import 'package:mgt_admin/state/annuaire_vue.dart';
import 'package:mgt_admin/ui/screens/annuaire_dialog.dart';

import 'support/annuaire_fixtures.dart';
import 'support/widget_fixtures.dart';

/// Compte les routes retirées (didPop et didRemove).
class _Retraits extends NavigatorObserver {
  int retraits = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => retraits++;

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => retraits++;
}

void main() {
  late FauxSyncAnnuaire sync;
  late int deconnexions;

  setUp(() {
    sync = FauxSyncAnnuaire();
    deconnexions = 0;
  });

  Future<DialogProbe<void>> ouvrir(
    WidgetTester tester, {
    List<LigneAnnuaire> lignes = const <LigneAnnuaire>[],
    bool principal = false,
    bool serveurAncien = false,
  }) async {
    sync.liste ??= (_, _, _) async => (lignes: lignes, total: lignes.length);
    final DialogProbe<void> p = await openDialog<void>(
      tester,
      (_) => AnnuaireDialog(
        creerVue: (VoidCallback fin) => AnnuaireVue(
          sync: sync,
          principal: principal,
          serveurAncien: serveurAncien,
          onSessionFinie: fin,
        ),
        deconnecter: () => deconnexions++,
      ),
    );
    await tester.pumpAndSettle();
    return p;
  }

  Finder bouton(String texte) => find.widgetWithText(OutlinedButton, texte);

  testWidgets('une seule vue : ni « Protégés anti-bot » ni « Re-tester » ; liste chargée à l\'ouverture', (
    WidgetTester tester,
  ) async {
    await ouvrir(tester, lignes: <LigneAnnuaire>[ligneFictive('a.example')]);
    expect(sync.appels, <String>['list null|null|0']);
    expect(find.textContaining('Protégés'), findsNothing);
    expect(find.textContaining('Re-tester'), findsNothing);
    expect(find.byType(TabBar), findsNothing);
    expect(bouton('Activer'), findsOneWidget);
    expect(bouton('Remettre à vérifier'), findsOneWidget);
    expect(bouton('Ignorer'), findsOneWidget);
    expect(find.text('page 1 / 1 · 1 unité(s)'), findsOneWidget);
  });

  testWidgets('geste « Ignorer » : unité exacte et état envoyés, message affiché', (WidgetTester tester) async {
    await ouvrir(tester, lignes: <LigneAnnuaire>[ligneFictive('a.example', etat: 'actif')]);
    expect(bouton('Activer'), findsNothing);
    await tester.tap(bouton('Ignorer'));
    await tester.pumpAndSettle();
    expect(sync.appels, contains('decide a.example ignore'));
    expect(find.text('Décision enregistrée : « a.example » → ignoré.'), findsOneWidget);
  });

  testWidgets('compte non principal : « Supprimer » désactivé et dit réservé', (WidgetTester tester) async {
    await ouvrir(tester, lignes: <LigneAnnuaire>[ligneFictive('a.example')]);
    expect(find.byKey(const Key('annuaire_supprimer')), findsOneWidget);
    expect(find.text('Supprimer (compte principal)'), findsOneWidget);
    final OutlinedButton b = tester.widget<OutlinedButton>(find.byKey(const Key('annuaire_supprimer')));
    expect(b.onPressed, isNull);
    expect(find.byTooltip('Réservé au compte principal'), findsOneWidget);
  });

  testWidgets('compte principal : confirmation qui montre l\'unité entière révélée, puis suppression', (
    WidgetTester tester,
  ) async {
    final String rlo = String.fromCharCode(0x202E);
    final String unite = 'a${rlo}b.example';
    await ouvrir(tester, principal: true, lignes: <LigneAnnuaire>[ligneFictive(unite)]);
    final OutlinedButton b = tester.widget<OutlinedButton>(find.byKey(const Key('annuaire_supprimer')));
    expect(b.onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('annuaire_supprimer')));
    await tester.pumpAndSettle();
    expect(shownText(tester, find.byKey(const Key('annuaire_confirmation_unite'))), 'a⟦U+202E⟧b.example');
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();
    expect(sync.appels, contains('delete $unite'));
  });

  testWidgets('unité non fiable : caractère de sens d\'écriture révélé, marque des majuscules', (
    WidgetTester tester,
  ) async {
    final String rlo = String.fromCharCode(0x202E);
    await ouvrir(tester, lignes: <LigneAnnuaire>[ligneFictive('Ab$rlo.example')]);
    expect(shownText(tester, find.byKey(const Key('annuaire_unite'))), 'Ab⟦U+202E⟧.example');
    expect(find.text('majuscules : introuvable par la recherche'), findsOneWidget);
  });

  testWidgets('autre version : aucun geste ; ligne illisible : aucune décision, suppression au principal', (
    WidgetTester tester,
  ) async {
    await ouvrir(tester, principal: true, lignes: <LigneAnnuaire>[
      ligneFictive('v.example', autreVersion: true),
      ligneFictive('i.example', origine: null),
    ]);
    expect(find.text('autre version de la ligne : lecture seule'), findsOneWidget);
    expect(find.text('ligne illisible : lecture seule'), findsOneWidget);
    expect(bouton('Activer'), findsNothing);
    expect(bouton('Ignorer'), findsNothing);
    expect(find.byKey(const Key('annuaire_supprimer')), findsOneWidget);
  });

  testWidgets('serveur marqué pas à jour : bandeau, AUCUN appel ; « Réessayer » charge', (WidgetTester tester) async {
    await ouvrir(tester, serveurAncien: true);
    expect(find.byKey(const Key('annuaire_serveur_ancien')), findsOneWidget);
    expect(find.text(kAnnuaireServeurPasAJour), findsOneWidget);
    expect(sync.appels, isEmpty);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(sync.appels, <String>['list null|null|0']);
    expect(find.byKey(const Key('annuaire_serveur_ancien')), findsNothing);
  });

  testWidgets('404 au chargement : bandeau du serveur pas à jour, gestes cachés', (WidgetTester tester) async {
    sync.liste = (_, _, _) async => throw const AdminApiException(404, 'Route inconnue : x');
    await ouvrir(tester);
    expect(find.byKey(const Key('annuaire_serveur_ancien')), findsOneWidget);
    expect(find.text('Ajouter'), findsNothing);
  });

  testWidgets('401 : dialogue fermé, puis déconnexion', (WidgetTester tester) async {
    sync.liste = (_, _, _) async => throw const AdminAuthException('Session expirée');
    final DialogProbe<void> p = await ouvrir(tester);
    expect(p.closed, isTrue);
    expect(find.byType(AnnuaireDialog), findsNothing);
    expect(deconnexions, 1);
  });

  testWidgets('401 d\'un geste, confirmation ouverte au-dessus : tout est fermé AVANT la déconnexion', (
    WidgetTester tester,
  ) async {
    setWindow(tester);
    final _Retraits obs = _Retraits();
    final List<int> retraitsVusALaDeconnexion = <int>[];
    sync.liste = (_, _, _) async => (lignes: <LigneAnnuaire>[ligneFictive('a.example')], total: 1);
    sync.geste = (_, _) async => throw const AdminAuthException('Session expirée');
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: <NavigatorObserver>[obs],
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AnnuaireDialog(
                creerVue: (VoidCallback fin) =>
                    AnnuaireVue(sync: sync, principal: true, onSessionFinie: fin),
                deconnecter: () => retraitsVusALaDeconnexion.add(obs.retraits),
              ),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('annuaire_supprimer')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();
    expect(sync.appels, contains('delete a.example'));
    expect(find.byType(AnnuaireDialog), findsNothing);
    // Confirmation (fermée par son bouton) puis dialogue (fermé par le 401) :
    // 2 retraits vus AU MOMENT de la déconnexion.
    expect(retraitsVusALaDeconnexion, <int>[2]);
  });

  testWidgets('unité aux caractères inhabituels (lettre non latine) : marque affichée', (WidgetTester tester) async {
    await ouvrir(tester, lignes: <LigneAnnuaire>[
      ligneFictive('ex${String.fromCharCode(0x0430)}mple.example'),
      ligneFictive('simple.example'),
    ]);
    expect(find.text('caractères inhabituels : lis l’unité de près avant un geste'), findsOneWidget);
  });

  testWidgets('ajout : saisie envoyée telle quelle, effacée après « fait », gardée après un refus', (
    WidgetTester tester,
  ) async {
    await ouvrir(tester);
    sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'refus', motif: 'video');
    await tester.enterText(find.byKey(const Key('annuaire_ajout')), 'video.example');
    await tester.tap(find.widgetWithText(FilledButton, 'Ajouter'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ajout refusé : site de vidéos'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('annuaire_ajout'))).controller!.text, 'video.example');
    sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'fait', unite: 'b.example');
    await tester.enterText(find.byKey(const Key('annuaire_ajout')), ' https://b.example/x');
    await tester.tap(find.widgetWithText(FilledButton, 'Ajouter'));
    await tester.pumpAndSettle();
    expect(sync.appels, contains('add  https://b.example/x'));
    expect(tester.widget<TextField>(find.byKey(const Key('annuaire_ajout'))).controller!.text, '');
    expect(find.text('Unité ajoutée : « b.example ».'), findsOneWidget);
  });

  testWidgets('recherche : bords coupés, page 1', (WidgetTester tester) async {
    await ouvrir(tester);
    await tester.enterText(find.byKey(const Key('annuaire_recherche')), '  wiki  ');
    await tester.tap(find.byTooltip('Chercher'));
    await tester.pumpAndSettle();
    expect(sync.appels.last, 'list null|wiki|0');
  });
}
