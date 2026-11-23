// Aide des essais de l'annuaire : un SupabaseSync factice dont les quatre
// méthodes de l'annuaire sont remplacées (aucune requête HTTP) et qui note
// chaque appel. Unités fictives, aucun secret.

import 'package:mgt_admin/data/supabase_sync.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';

import 'http_fixtures.dart' show testJwt;

typedef PageAnnuaire = ({List<LigneAnnuaire> lignes, int total});

/// Ligne fictive lisible.
LigneAnnuaire ligneFictive(
  String unite, {
  String etat = 'candidat',
  bool autreVersion = false,
  String? origine = 'auto',
}) => LigneAnnuaire(
  unite: unite,
  etat: autreVersion ? null : etat,
  origine: autreVersion ? null : origine,
  interrogation: autreVersion ? null : 'auto',
  autreVersion: autreVersion,
  pages: 1,
  jeux: 0,
);

class FauxSyncAnnuaire extends SupabaseSync {
  FauxSyncAnnuaire({this.liste, this.geste})
    : super(
        supabaseUrl: 'https://exemple.invalid',
        anonKey: 'anon',
        catalogEndpoint: 'https://exemple.invalid/functions/v1/admin-catalog',
        adminToken: testJwt(),
        retryDelays: const <Duration>[],
      );

  /// Réponse de la liste (défaut : vide).
  Future<PageAnnuaire> Function(String? etat, String? recherche, int page)?
  liste;

  /// Réponse d'un geste ([route] : decide, add, delete ; [arg] : unité ou
  /// saisie) (défaut : fait).
  Future<ReponseGesteAnnuaire> Function(String route, String arg)? geste;

  /// Appels notés : « list etat|recherche|page », « decide unité état »,
  /// « add saisie », « delete unité ».
  final List<String> appels = <String>[];

  int get listes => appels.where((String a) => a.startsWith('list')).length;

  @override
  Future<PageAnnuaire> fetchAnnuaireLignes({
    String? etat,
    String? recherche,
    int page = 0,
    int pageSize = kAnnuairePageSize,
  }) {
    appels.add('list $etat|$recherche|$page');
    return liste?.call(etat, recherche, page) ??
        Future<PageAnnuaire>.value((lignes: const <LigneAnnuaire>[], total: 0));
  }

  Future<ReponseGesteAnnuaire> _g(String route, String arg) =>
      geste?.call(route, arg) ??
      Future<ReponseGesteAnnuaire>.value(
        const ReponseGesteAnnuaire(issue: 'fait'),
      );

  @override
  Future<ReponseGesteAnnuaire> decideAnnuaire(String unite, String etat) {
    appels.add('decide $unite $etat');
    return _g('decide', unite);
  }

  @override
  Future<ReponseGesteAnnuaire> addAnnuaire(String saisie) {
    appels.add('add $saisie');
    return _g('add', saisie);
  }

  @override
  Future<ReponseGesteAnnuaire> deleteAnnuaire(String unite) {
    appels.add('delete $unite');
    return _g('delete', unite);
  }
}
