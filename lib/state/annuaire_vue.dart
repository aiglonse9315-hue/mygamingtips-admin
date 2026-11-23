// État du dialogue « Annuaire de sites » : créé à chaque ouverture, jeté à
// la fermeture (la liste est relue à chaque ouverture ; rien ne reste d'un
// compte à l'autre).
//
// Règles :
//   - le DERNIER chargement demandé gagne (une réponse plus ancienne est
//     ignorée) ; un rechargement reprend les derniers filtre, recherche et
//     page demandés ;
//   - un chargement en échec ne se relance jamais tout seul (« Réessayer ») ;
//   - un geste à la fois ; toute réponse 200 d'un geste relit la liste (sauf
//     un refus d'« Ajouter ») ; un geste d'issue inconnue la relit UNE fois ;
//   - 404 (serveur pas encore à jour) : liste vidée, gestes cachés ;
//   - 401 : [onSessionFinie] (le dialogue se ferme puis déconnecte).

import 'package:flutter/foundation.dart';

import '../data/supabase_sync.dart';
import '../domain/annuaire_lignes.dart';
import '../domain/moderation_text.dart' show oneLinePreview;

/// Texte de l'état « serveur pas encore à jour » (404 des routes).
const String kAnnuaireServeurPasAJour =
    'Le serveur n’est pas encore à jour : cet écran attend sa nouvelle '
    'version. Les autres écrans marchent.';

class AnnuaireVue extends ChangeNotifier {
  AnnuaireVue({
    required this.sync,
    required this.principal,
    required this.onSessionFinie,
    this.serveurAncien = false,
    this.onTotalSansFiltre,
    this.onServeurAncien,
  });

  final SupabaseSync sync;

  /// Compte principal (seul à pouvoir supprimer ; le serveur revérifie).
  final bool principal;

  /// 401 : appelé une seule fois.
  final VoidCallback onSessionFinie;

  /// Total d'un chargement sans filtre ni recherche (bouton d'en-tête).
  final void Function(int total)? onTotalSansFiltre;

  /// Marque « serveur pas encore à jour » posée (true) ou effacée (false).
  final void Function(bool ancien)? onServeurAncien;

  List<LigneAnnuaire> lignes = const <LigneAnnuaire>[];
  int total = 0;

  /// Dernière page demandée (0 = première).
  int page = 0;

  /// Derniers filtre d'état et recherche demandés (null = aucun).
  String? etat;
  String? recherche;

  bool chargement = false;
  bool gesteEnCours = false;

  /// 404 des routes : serveur pas encore à jour.
  bool serveurAncien;

  /// Échec du dernier chargement (bouton « Réessayer »).
  String? erreurListe;

  /// Message du dernier geste.
  String? message;
  bool messageErreur = false;

  int _seq = 0;
  bool _fini = false;
  bool _sessionFinie = false;

  bool get occupe => chargement || gesteEnCours;

  int get pages => total == 0 ? 1 : (total + kAnnuairePageSize - 1) ~/ kAnnuairePageSize;

  void _notifier() {
    if (!_fini) notifyListeners();
  }

  void _finSession() {
    if (_sessionFinie || _fini) return;
    _sessionFinie = true;
    onSessionFinie();
  }

  /// Nouveau filtre et nouvelle recherche (bords coupés, vide = aucune) :
  /// repart de la première page.
  Future<void> filtrer({String? etat, String? recherche}) {
    final String? r = recherche?.trim();
    this.etat = etat;
    this.recherche = r == null || r.isEmpty ? null : r;
    return charger(0);
  }

  /// Relit la vue courante (derniers filtre, recherche et page demandés).
  Future<void> recharger() => charger(page);

  /// Charge la page [p]. Page vide alors que `total > 0` : UNE relance sur
  /// la dernière page.
  Future<void> charger(int p, {bool relance = false}) async {
    if (_fini) return;
    final int seq = ++_seq;
    page = p;
    chargement = true;
    erreurListe = null;
    _notifier();
    try {
      final r = await sync.fetchAnnuaireLignes(
        etat: etat,
        recherche: recherche,
        page: p,
      );
      if (seq != _seq || _fini) return;
      if (r.lignes.isEmpty && r.total > 0 && p > 0 && !relance) {
        await charger((r.total - 1) ~/ kAnnuairePageSize, relance: true);
        return;
      }
      lignes = r.lignes;
      total = r.total;
      if (serveurAncien) {
        serveurAncien = false;
        onServeurAncien?.call(false);
      }
      if (etat == null && recherche == null) onTotalSansFiltre?.call(total);
    } on AdminAuthException {
      if (seq == _seq) _finSession();
    } catch (e) {
      if (seq != _seq || _fini) return;
      if (_estServeurAncien(e)) {
        _poserServeurAncien();
      } else {
        erreurListe = texteErreurAnnuaire(e, liste: true);
      }
    } finally {
      if (seq == _seq) {
        chargement = false;
        _notifier();
      }
    }
  }

  void _poserServeurAncien() {
    if (_fini) return;
    lignes = const <LigneAnnuaire>[];
    total = 0;
    if (!serveurAncien) {
      serveurAncien = true;
      onServeurAncien?.call(true);
    }
  }

  Future<void> decider(LigneAnnuaire l, String nouvelEtat) => _geste(
    GesteAnnuaire.decision,
    l.unite,
    () => sync.decideAnnuaire(l.unite, nouvelEtat),
    etat: nouvelEtat,
  );

  /// Ajout ; rend vrai si la saisie peut être effacée (`fait` ou `deja`
  /// seulement). Saisie vide : rien n'est envoyé.
  Future<bool> ajouter(String saisie) async {
    if (saisie.trim().isEmpty) return false;
    final ReponseGesteAnnuaire? r = await _geste(
      GesteAnnuaire.ajout,
      saisie,
      () => sync.addAnnuaire(saisie),
    );
    return r != null && (r.issue == 'fait' || r.issue == 'deja');
  }

  Future<void> supprimer(LigneAnnuaire l) => _geste(
    GesteAnnuaire.suppression,
    l.unite,
    () => sync.deleteAnnuaire(l.unite),
  );

  Future<ReponseGesteAnnuaire?> _geste(
    GesteAnnuaire geste,
    String unite,
    Future<ReponseGesteAnnuaire> Function() appel, {
    String? etat,
  }) async {
    if (_fini || occupe || serveurAncien) return null;
    gesteEnCours = true;
    message = null;
    _notifier();
    ReponseGesteAnnuaire? r;
    bool relire = false;
    try {
      r = await appel();
      message = messageGeste(
        geste,
        r,
        unite: unite,
        etat: etat,
        principal: principal,
      );
      messageErreur = r.issue != 'fait' && r.issue != 'deja';
      relire = rechargerApres(geste, r);
    } on AdminAuthException {
      gesteEnCours = false;
      _finSession();
      return null;
    } catch (e) {
      if (_estServeurAncien(e)) {
        _poserServeurAncien();
      } else {
        message = texteErreurAnnuaire(e, liste: false);
        messageErreur = true;
        // Refus net (403, 400) : rien n'a changé. Toute autre erreur : issue
        // inconnue, la liste est relue une fois.
        relire = !(e is AdminForbiddenException ||
            (e is AdminApiException && e.statusCode == 400));
      }
    }
    gesteEnCours = false;
    _notifier();
    if (relire) await recharger();
    return r;
  }

  @override
  void dispose() {
    _fini = true;
    super.dispose();
  }
}

bool _estServeurAncien(Object e) => e is AdminApiException && e.isNotFound;

/// 503 au corps `code: "reessayer"` (reconnu par le statut et le code).
bool estOccupe(Object e) =>
    e is AdminApiException &&
    e.statusCode == 503 &&
    e.body['code'] == 'reessayer';

/// Texte d'une erreur d'appel (jamais le jeton, le corps envoyé ni
/// l'adresse : une coupure réseau n'est jamais recopiée).
String texteErreurAnnuaire(Object e, {required bool liste}) {
  final String suite = liste ? '' : ' La liste est relue.';
  if (e is AdminForbiddenException) {
    return 'Accès refusé : ${oneLinePreview(e.message, max: 200)}';
  }
  if (_estServeurAncien(e)) return kAnnuaireServeurPasAJour;
  if (estOccupe(e)) {
    return 'Le serveur est occupé : réessaie dans un instant.$suite';
  }
  if (e is AdminApiException && e.statusCode == 400) {
    return 'Demande refusée par le serveur : '
        '${oneLinePreview(e.message, max: 200)}';
  }
  return liste
      ? 'Liste non chargée (issue inconnue) : réessaie.'
      : 'Issue inconnue : la liste est relue.';
}
