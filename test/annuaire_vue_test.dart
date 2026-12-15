// Vue du dialogue de l'annuaire (AnnuaireVue) en VM : dernier chargement
// gagnant, rechargement aux derniers filtres, page vide, échec sans
// relance, gestes (un à la fois, rechargement, issue inconnue relue une
// fois), 404 (serveur pas encore à jour), 401. Faux serveur sans HTTP.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';
import 'package:mgt_admin/state/annuaire_vue.dart';

import 'support/annuaire_fixtures.dart';

PageAnnuaire _page(List<String> unites, int total) =>
    (lignes: unites.map(ligneFictive).toList(), total: total);

const AdminApiException _occupe = AdminApiException(
  503,
  'Service momentanément indisponible.',
  body: <String, dynamic>{'code': 'reessayer'},
);
const AdminApiException _pasAJour = AdminApiException(404, 'Route inconnue : x');

void main() {
  late FauxSyncAnnuaire sync;
  late int sessionsFinies;
  late List<int> totaux;
  late List<bool> marques;

  AnnuaireVue vue({bool principal = false, bool serveurAncien = false}) => AnnuaireVue(
    sync: sync,
    principal: principal,
    serveurAncien: serveurAncien,
    onSessionFinie: () => sessionsFinies++,
    onTotalSansFiltre: totaux.add,
    onServeurAncien: marques.add,
  );

  setUp(() {
    sync = FauxSyncAnnuaire();
    sessionsFinies = 0;
    totaux = <int>[];
    marques = <bool>[];
  });

  group('chargement', () {
    test('le dernier chargement demandé gagne (réponses en ordre inverse)', () async {
      final Completer<PageAnnuaire> a = Completer<PageAnnuaire>();
      final Completer<PageAnnuaire> b = Completer<PageAnnuaire>();
      final List<Completer<PageAnnuaire>> attente = <Completer<PageAnnuaire>>[a, b];
      sync.liste = (_, _, _) => attente.removeAt(0).future;
      final AnnuaireVue v = vue();
      final Future<void> f1 = v.charger(0);
      final Future<void> f2 = v.filtrer(etat: 'actif');
      b.complete(_page(<String>['b.example'], 1));
      await f2;
      expect(v.chargement, isFalse);
      a.complete(_page(<String>['a.example'], 1));
      await f1;
      expect(v.lignes.single.unite, 'b.example');
      expect(v.etat, 'actif');
      expect(v.chargement, isFalse);
    });

    test('filtrer : page 1, recherche aux bords coupés, vide = aucune ; recharger reprend les derniers', () async {
      final AnnuaireVue v = vue();
      await v.filtrer(etat: 'ignore', recherche: '  wiki ');
      await v.charger(2);
      await v.recharger();
      await v.filtrer(etat: null, recherche: '   ');
      expect(sync.appels, <String>[
        'list ignore|wiki|0',
        'list ignore|wiki|2',
        'list ignore|wiki|2',
        'list null|null|0',
      ]);
    });

    test('total transmis seulement sans filtre ni recherche', () async {
      sync.liste = (_, _, _) async => _page(<String>[], 42);
      final AnnuaireVue v = vue();
      await v.charger(0);
      await v.filtrer(etat: 'actif');
      await v.filtrer(recherche: 'x');
      expect(totaux, <int>[42]);
    });

    test('page vide alors que total > 0 : UNE relance sur la dernière page', () async {
      // 100 lignes : dernière page = 1 (pages 0 et 1 de 50), jamais 2.
      sync.liste = (_, _, int p) async => p == 1 ? _page(<String>['z.example'], 100) : _page(<String>[], 100);
      final AnnuaireVue v = vue();
      await v.charger(4);
      expect(sync.appels, <String>['list null|null|4', 'list null|null|1']);
      expect(v.page, 1);
      expect(v.lignes.single.unite, 'z.example');
      expect(v.chargement, isFalse);
      // Dernière page encore vide : pas de seconde relance.
      sync.liste = (_, _, _) async => _page(<String>[], 100);
      await v.charger(4);
      expect(sync.listes, 4);
    });

    test('page vide avec total 0, ou page 0 vide : aucune relance', () async {
      final AnnuaireVue v = vue();
      await v.charger(3);
      sync.liste = (_, _, _) async => _page(<String>[], 5);
      await v.charger(0);
      expect(sync.listes, 2);
    });

    test('échec de la liste : message, lignes gardées, jamais de relance', () async {
      sync.liste = (_, _, _) async => _page(<String>['a.example'], 1);
      final AnnuaireVue v = vue();
      await v.charger(0);
      sync.liste = (_, _, _) async => throw const AdminApiException(500, 'Erreur serveur (HTTP 500).');
      await v.recharger();
      expect(v.erreurListe, 'Liste non chargée (issue inconnue) : réessaie.');
      expect(v.lignes.single.unite, 'a.example');
      expect(sync.listes, 2);
      expect(v.chargement, isFalse);
    });

    test('503 « reessayer » de la liste : texte neutre', () async {
      sync.liste = (_, _, _) async => throw _occupe;
      final AnnuaireVue v = vue();
      await v.charger(0);
      expect(v.erreurListe, 'Le serveur est occupé : réessaie dans un instant.');
      expect(sync.listes, 1);
    });
  });

  group('serveur pas encore à jour (404)', () {
    test('404 : marque posée, lignes vidées ; un succès l\'efface', () async {
      sync.liste = (_, _, _) async => _page(<String>['a.example'], 1);
      final AnnuaireVue v = vue();
      await v.charger(0);
      sync.liste = (_, _, _) async => throw _pasAJour;
      await v.recharger();
      expect(v.serveurAncien, isTrue);
      expect(v.lignes, isEmpty);
      expect(v.erreurListe, isNull);
      expect(marques, <bool>[true]);
      sync.liste = (_, _, _) async => _page(<String>['a.example'], 1);
      await v.charger(0);
      expect(v.serveurAncien, isFalse);
      expect(marques, <bool>[true, false]);
    });

    test('marque déjà posée à l\'ouverture : aucun geste possible', () async {
      final AnnuaireVue v = vue(serveurAncien: true);
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(await v.ajouter('a.example'), isFalse);
      expect(sync.appels, isEmpty);
    });

    test('404 sur un geste : marque posée', () async {
      sync.geste = (_, _) async => throw _pasAJour;
      final AnnuaireVue v = vue();
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(v.serveurAncien, isTrue);
      expect(marques, <bool>[true]);
      expect(sync.listes, 0);
    });
  });

  group('session finie (401)', () {
    test('sur la liste puis sur un geste : rappel appelé une seule fois', () async {
      sync.liste = (_, _, _) async => throw const AdminAuthException('Session expirée');
      sync.geste = (_, _) async => throw const AdminAuthException('Session expirée');
      final AnnuaireVue v = vue();
      await v.charger(0);
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(sessionsFinies, 1);
      expect(v.gesteEnCours, isFalse);
    });
  });

  group('gestes', () {
    test('décision faite : corps exact puis UN rechargement aux derniers filtres', () async {
      final AnnuaireVue v = vue();
      await v.filtrer(etat: 'candidat');
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(sync.appels, <String>['list candidat|null|0', 'decide a.example actif', 'list candidat|null|0']);
      expect(v.message, 'Décision enregistrée : « a.example » → actif.');
      expect(v.messageErreur, isFalse);
    });

    test('deja : rechargement aussi ; après un rejeu, message du rejeu', () async {
      sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'deja', tentatives: 2);
      final AnnuaireVue v = vue();
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(sync.listes, 1);
      expect(v.message, startsWith('Geste sans doute déjà enregistré'));
    });

    test('ajout refusé : pas de rechargement, saisie gardée ; fait : saisie effaçable', () async {
      sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'refus', motif: 'video');
      final AnnuaireVue v = vue();
      expect(await v.ajouter('video.example'), isFalse);
      expect(sync.listes, 0);
      expect(v.message, 'Ajout refusé : site de vidéos, déjà banni par le programme.');
      expect(v.messageErreur, isTrue);
      sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'fait', unite: 'b.example');
      expect(await v.ajouter(' https://b.example/x '), isTrue);
      expect(sync.appels.last, 'list null|null|0');
      expect(sync.appels, contains('add  https://b.example/x '));
    });

    test('saisie vide : rien n\'est envoyé', () async {
      final AnnuaireVue v = vue();
      expect(await v.ajouter('   '), isFalse);
      expect(sync.appels, isEmpty);
    });

    test('issue inconnue (503) : message neutre et UN seul rechargement, même s\'il échoue', () async {
      sync.geste = (_, _) async => throw _occupe;
      sync.liste = (_, _, _) async => throw const AdminApiException(500, 'Erreur serveur (HTTP 500).');
      final AnnuaireVue v = vue();
      await v.supprimer(ligneFictive('a.example'));
      expect(sync.appels, <String>['delete a.example', 'list null|null|0']);
      expect(v.message, 'Le serveur est occupé : réessaie dans un instant. La liste est relue.');
      expect(v.erreurListe, 'Liste non chargée (issue inconnue) : réessaie.');
      expect(v.gesteEnCours, isFalse);
    });

    test('autre 4xx (429 de la passerelle) : issue inconnue, UN rechargement', () async {
      sync.geste = (_, _) async => throw const AdminApiException(429, 'Erreur serveur (HTTP 429).');
      final AnnuaireVue v = vue();
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(v.message, 'Issue inconnue : la liste est relue.');
      expect(sync.listes, 1);
    });

    test('404 d\'un geste en vol après la fermeture : rien au contrôleur', () async {
      final Completer<ReponseGesteAnnuaire> c = Completer<ReponseGesteAnnuaire>();
      sync.geste = (_, _) => c.future;
      final AnnuaireVue v = vue();
      final Future<void> f = v.decider(ligneFictive('a.example'), 'actif');
      v.dispose();
      c.completeError(_pasAJour);
      await f;
      expect(marques, isEmpty);
    });

    test('403 et 400 : message, aucun rechargement', () async {
      sync.geste = (_, _) async => throw const AdminForbiddenException('Accès réservé au compte principal.');
      final AnnuaireVue v = vue();
      await v.supprimer(ligneFictive('a.example'));
      expect(v.message, 'Accès refusé : Accès réservé au compte principal.');
      sync.geste = (_, _) async => throw const AdminApiException(400, 'unite invalide.');
      await v.decider(ligneFictive('a.example'), 'actif');
      expect(v.message, 'Demande refusée par le serveur : unite invalide.');
      expect(sync.listes, 0);
    });

    test('un geste à la fois (et aucun pendant un chargement)', () async {
      final Completer<ReponseGesteAnnuaire> c = Completer<ReponseGesteAnnuaire>();
      sync.geste = (_, _) => c.future;
      final AnnuaireVue v = vue();
      final Future<void> f = v.decider(ligneFictive('a.example'), 'actif');
      expect(v.gesteEnCours, isTrue);
      final Future<void> f2 = v.decider(ligneFictive('b.example'), 'ignore');
      final Future<bool> f3 = v.ajouter('c.example');
      expect(sync.appels.where((String a) => !a.startsWith('list')), <String>['decide a.example actif']);
      c.complete(const ReponseGesteAnnuaire(issue: 'fait'));
      await f;
      await f2;
      expect(await f3, isFalse);
      expect(sync.appels.where((String a) => !a.startsWith('list')), <String>['decide a.example actif']);
      final Completer<PageAnnuaire> l = Completer<PageAnnuaire>();
      sync.liste = (_, _, _) => l.future;
      final Future<void> g = v.charger(0);
      await v.decider(ligneFictive('a.example'), 'ignore');
      l.complete(_page(<String>[], 0));
      await g;
      expect(sync.appels.where((String a) => a.startsWith('decide')), hasLength(1));
    });

    test('rôle passé aux messages (supprimee d\'un ajout)', () async {
      sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'supprimee');
      final AnnuaireVue p = vue(principal: true);
      expect(await p.ajouter('a.example'), isFalse, reason: 'saisie gardée : le message dit de la refaire');
      expect(p.message, 'Unité supprimée entre-temps : refais « Ajouter ».');
      for (final String i in <String>['illisible', 'autre_version', 'zz']) {
        sync.geste = (_, _) async => ReponseGesteAnnuaire.fromJson(<String, dynamic>{'issue': i});
        expect(await p.ajouter('a.example'), isFalse, reason: i);
      }
      sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'deja');
      expect(await p.ajouter('a.example'), isTrue);
      sync.geste = (_, _) async => const ReponseGesteAnnuaire(issue: 'supprimee');
      final AnnuaireVue h = vue();
      await h.ajouter('a.example');
      expect(h.message, startsWith('Cette unité a été supprimée : seul le compte principal'));
    });

    test('vue jetée : plus aucune notification ni appel', () async {
      final Completer<PageAnnuaire> l = Completer<PageAnnuaire>();
      sync.liste = (_, _, _) => l.future;
      final AnnuaireVue v = vue();
      final Future<void> f = v.charger(0);
      v.dispose();
      l.complete(_page(<String>['a.example'], 1));
      await f;
      await v.charger(1);
      expect(sync.listes, 1);
      expect(totaux, isEmpty);
    });
  });
}
