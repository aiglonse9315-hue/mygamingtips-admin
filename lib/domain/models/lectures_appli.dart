// Lectures de l'appli vues du panneau (P10 A1174a ; conception
// tools/PLAN_VISION2_P10_CONCEPTION.md §70 ; migration 0113, route
// `moderation/lectures-list` de la v100) : comptes suspects (une limite du
// COMPTE touchée au moins N jours sur les M derniers) et suspensions de
// lecture en cours (réponse Q9 « A » du propriétaire, 06/12/2026).
// Pseudo et adresse : texte brut d'un tiers, jamais interprété.
import 'package:flutter/foundation.dart';

String? _texte(Object? v) => v is String && v.isNotEmpty ? v : null;

int? _entier(Object? v) {
  if (v is int) return v;
  if (v is num && v.isFinite && v == v.roundToDouble()) return v.toInt();
  return null;
}

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// Un compte de l'onglet « Lectures ».
@immutable
class LectureSuspect {
  const LectureSuspect({
    required this.userId,
    this.pseudo,
    this.email,
    required this.jours,
    required this.refus,
    required this.limites,
    this.derniere,
    this.suspenduLe,
    this.suspenduPar,
  });

  final String userId;
  final String? pseudo;
  final String? email;

  /// Jours, dans la fenêtre, où une limite DU COMPTE a été touchée.
  final int jours;

  /// Demandes refusées dans la fenêtre (toutes limites).
  final int refus;

  /// Codes des limites touchées dans la fenêtre (minute, jour, jeux, ip).
  final List<String> limites;
  final DateTime? derniere;
  final DateTime? suspenduLe;
  final String? suspenduPar;

  bool get suspendu => suspenduLe != null;

  /// `null` si [j] n'est pas un objet ou n'a pas de `user_id` texte.
  static LectureSuspect? fromJson(Object? j) {
    if (j is! Map) return null;
    final String? id = _texte(j['user_id']);
    if (id == null) return null;
    final Object? l = j['limites'];
    return LectureSuspect(
      userId: id,
      pseudo: _texte(j['pseudo']),
      email: _texte(j['email']),
      jours: _entier(j['jours']) ?? 0,
      refus: _entier(j['refus']) ?? 0,
      limites: List<String>.unmodifiable(
        l is List ? l.whereType<String>() : const <String>[],
      ),
      derniere: _date(j['derniere']),
      suspenduLe: _date(j['suspendu_le']),
      suspenduPar: _texte(j['suspendu_par']),
    );
  }
}

/// Une page de l'onglet « Lectures ».
@immutable
class LecturesPage {
  const LecturesPage({
    required this.suspects,
    required this.total,
    required this.aTraiter,
    required this.fenetreJours,
    required this.seuilJours,
  });

  final List<LectureSuspect> suspects;
  final int total;

  /// Suspects pas encore suspendus (pastille de l'en-tête).
  final int aTraiter;
  final int fenetreJours;
  final int seuilJours;

  static LecturesPage fromJson(Map<String, dynamic> j) {
    final Object? raw = j['suspects'];
    final List<LectureSuspect> suspects = raw is List
        ? raw.map(LectureSuspect.fromJson).whereType<LectureSuspect>().toList()
        : <LectureSuspect>[];
    return LecturesPage(
      suspects: List<LectureSuspect>.unmodifiable(suspects),
      total: _entier(j['total']) ?? suspects.length,
      aTraiter: _entier(j['a_traiter']) ??
          suspects.where((LectureSuspect s) => !s.suspendu).length,
      fenetreJours: _entier(j['fenetre_jours']) ?? 7,
      seuilJours: _entier(j['seuil_jours']) ?? 3,
    );
  }
}
