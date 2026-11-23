// Rejeu de réponses RÉELLES du serveur de l'annuaire, enregistrées par un
// contrôle d'un serveur local (fichier JSON hors dépôt, sans jeton) : chaque
// échange est rejoué par SupabaseSync (client HTTP simulé), qui doit envoyer
// EXACTEMENT le corps enregistré et lire chaque réponse sans perte ; le 404
// d'une route inconnue doit donner l'état « serveur pas encore à jour ».
// Sauté sans la variable MGT_RETOUR_ANNUAIRE_BANC (donc hors intégration
// continue).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';
import 'package:mgt_admin/state/annuaire_vue.dart';

import 'support/http_fixtures.dart';

void main() {
  final String? chemin = Platform.environment['MGT_RETOUR_ANNUAIRE_BANC'];

  test(
    'réponses réelles rejouées : corps identiques, lecture sans perte, 404 → serveur pas à jour',
    () async {
      final Map<String, dynamic> retour =
          jsonDecode(File(chemin!).readAsStringSync()) as Map<String, dynamic>;
      final List<dynamic> echanges = retour['echanges'] as List<dynamic>;
      final Set<String> vus = <String>{};
      for (final dynamic e in echanges) {
        final String nom = e['nom'] as String;
        final String route = e['route'] as String;
        final Map<String, dynamic> corps = Map<String, dynamic>.from(e['corps'] as Map);
        final int s = e['s'] as int;
        final Object? j = e['j'];
        final List<http.Request> seen = <http.Request>[];
        Future<Object?> appel() => switch (route) {
          'annuaire-lignes/decide' => fakeSync().decideAnnuaire(corps['unite'] as String, corps['etat'] as String),
          'annuaire-lignes/add' => fakeSync().addAnnuaire(corps['saisie'] as String),
          'annuaire-lignes/delete' => fakeSync().deleteAnnuaire(corps['unite'] as String),
          // list, et la route inconnue (corps de la liste) : lecture de la liste.
          _ => fakeSync().fetchAnnuaireLignes(
            etat: corps['etat'] as String?,
            recherche: corps['recherche'] as String?,
            page: corps['page'] as int,
          ),
        };
        Object? res;
        Object? err;
        try {
          res = await withMock(seen, (_) => jsonResponse(j, s), appel);
        } catch (x) {
          err = x;
        }
        expect(bodyOf(seen.first), corps, reason: '$nom : corps envoyé = corps du contrôle');
        final Map<String, dynamic> m = j is Map ? Map<String, dynamic>.from(j) : <String, dynamic>{};
        if (s == 200 && route == 'annuaire-lignes/list') {
          final ({List<LigneAnnuaire> lignes, int total}) p = res! as ({List<LigneAnnuaire> lignes, int total});
          expect(p.lignes, hasLength((m['lignes'] as List<dynamic>).length), reason: '$nom : aucune ligne sautée');
          expect(p.total, m['total'], reason: nom);
          expect(p.lignes.every((LigneAnnuaire l) => l.decidable), isTrue, reason: '$nom : lignes lisibles');
          vus.add('list');
        } else if (s == 200) {
          final ReponseGesteAnnuaire r = res! as ReponseGesteAnnuaire;
          expect(r.issue, m['issue'], reason: nom);
          expect(r.issue, isNot(kIssueInconnue), reason: nom);
          expect(r.levee, m['levee'] == true, reason: nom);
          expect(r.unite, m['unite'], reason: nom);
          final String texte = messageGeste(
            GesteAnnuaire.decision,
            r,
            unite: 'x',
            principal: true,
          );
          expect(texte, isNot(startsWith('Réponse inattendue')), reason: nom);
          vus.add(r.levee ? 'levee' : r.issue);
        } else if (s == 403) {
          expect(err, isA<AdminForbiddenException>(), reason: nom);
          expect(texteErreurAnnuaire(err!, liste: false), 'Accès refusé : Accès réservé au compte principal.');
          vus.add('403');
        } else if (s == 400) {
          expect(err, isA<AdminApiException>().having((AdminApiException x) => x.statusCode, 'statut', 400), reason: nom);
          vus.add('400');
        } else if (s == 404) {
          expect(err, isA<AdminApiException>().having((AdminApiException x) => x.isNotFound, '404', isTrue), reason: nom);
          final bool ancien = await withMock(<http.Request>[], (_) => jsonResponse(j, s), () async {
            final AnnuaireVue v = AnnuaireVue(sync: fakeSync(), principal: false, onSessionFinie: () {});
            await v.charger(0);
            return v.serveurAncien && v.lignes.isEmpty;
          });
          expect(ancien, isTrue, reason: '$nom : état « serveur pas encore à jour »');
          vus.add('404');
        } else {
          fail('$nom : statut inattendu $s');
        }
      }
      expect(vus, containsAll(<String>[
        'list', 'fait', 'deja', 'supprimee', 'levee', 'refus', 'introuvable', '403', '400', '404',
      ]));
    },
    skip: chemin == null
        ? 'MGT_RETOUR_ANNUAIRE_BANC absente : essai au banc local seulement'
        : false,
  );
}
