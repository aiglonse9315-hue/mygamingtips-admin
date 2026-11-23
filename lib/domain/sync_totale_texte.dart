// Pur (VM) — P10 L5 (choix 1428) : texte du badge « Sync totale » tant que
// l'accusé de Vision2 n'est pas arrivé (le badge le dit au lieu de disparaître
// après 24 h). P10 L13b2 (Z03-6) : Vision2 lit les demandes seul (L10a, par
// défaut toutes les 30 min) une fois les constantes de C2 allumées, jamais
// avant ; le panneau ne sait pas si C2 l'est : le texte le dit.
library;

import 'models/sync_status.dart';

String _hhmm(DateTime dt) {
  final DateTime l = dt.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

String _jjmm(DateTime dt) {
  final DateTime l = dt.toLocal();
  return '${l.day.toString().padLeft(2, '0')}/'
      '${l.month.toString().padLeft(2, '0')}';
}

/// Texte et infobulle du badge d'une demande SANS accusé ; null s'il y a un
/// accusé ou aucune demande (le badge vert garde sa règle).
({String texte, String infobulle, bool expiree})? syncTotaleEnAttente(
  SyncStatusResult? status,
  DateTime maintenant,
) {
  final SyncRequestInfo? req = status?.request;
  if (req == null || status!.acks.isNotEmpty) return null;
  final String par = req.requestedBy != null ? ' par ${req.requestedBy}' : '';
  if (maintenant.difference(req.createdAt) > const Duration(hours: 24)) {
    return (
      texte: 'Sync du ${_jjmm(req.createdAt)} jamais accusée — redemandez-la '
          'une fois C2 allumé',
      infobulle: 'Demande posée$par le ${_jjmm(req.createdAt)} à '
          '${_hhmm(req.createdAt)}, sans accusé de Vision2 en 24 h : elle '
          'n\'est plus relue. Rien n\'a été synchronisé. Avant C2, Vision2 ne '
          'lit aucune demande.',
      expiree: true,
    );
  }
  return (
    texte: 'Sync demandée à ${_hhmm(req.createdAt)} — pas encore accusée par '
        'Vision2',
    infobulle: 'Demande posée$par à ${_hhmm(req.createdAt)}. Une fois C2 '
        'allumé, Vision2 lit les demandes (par défaut toutes les 30 min), fait '
        'la Sync puis l\'accuse ici ; rien n\'est fait avant. Avant C2, il ne '
        'les lit pas. Statut relu toutes les 60 s.',
    expiree: false,
  );
}
