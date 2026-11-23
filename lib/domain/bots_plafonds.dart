// Pur (VM) — P10 L5 (conception P10 §5.3, choix 1421 et 1422) : plafonds du
// jour du compte des bots lus et réglés par le compte principal (routes
// `moderation/bots-plafonds-get` et `-set` de la v98, migration 0108).
//
// Lecture tolérante : une entrée mal formée est sautée, un type inconnu de ce
// panneau garde son nom (sans champ s'il n'a pas de borne), une clé inconnue
// est ignorée (choix 1429).
library;

/// Libellés des six types de 0108 (D1).
const Map<String, String> kLibellesPlafonds = <String, String>{
  'jeux': 'Jeux créés',
  'fiches': 'Fiches (éditeur ou date)',
  'alias': 'Alias',
  'traductions': 'Traductions',
  'chaines': 'Chaînes',
  'effacements': 'Effacements',
};

/// Bornes de 0108 : repli quand le serveur n'en rend pas.
const Map<String, int> kBornesPlafonds = <String, int>{
  'jeux': 300,
  'fiches': 2000,
  'alias': 2000,
  'traductions': 500,
  'chaines': 1000,
  'effacements': 300,
};

const String kPlafondZeroTexte = '0 coupe cette écriture pour les bots.';
const String kPlafondsPasAJour =
    'Serveur pas encore à jour : les plafonds des bots arrivent avec sa '
    'nouvelle version.';
const String kPlafondsReserves =
    'Plafonds des bots : réservés au compte principal.';
const String kHaussePlafondTitre = 'Relever le plafond ?';

/// Texte de la confirmation d'une hausse.
String haussePlafondTexte(String libelle, int avant, int apres) =>
    '$libelle : $avant → $apres par jour. Les bots pourront écrire plus '
    'chaque jour avant d’être refusés.';

/// Plafond d'un type, tel que lu.
class BotPlafond {
  const BotPlafond({
    required this.type,
    required this.plafond,
    this.borne,
    this.ecrites = 0,
    this.refus = 0,
  });

  final String type;
  final int plafond;

  /// Borne du réglage (serveur, sinon 0108) ; null = type inconnu sans
  /// borne : affiché sans champ.
  final int? borne;
  final int ecrites;
  final int refus;

  String get libelle => kLibellesPlafonds[type] ?? type;

  static int? _int(Object? v) => v is num && v.isFinite ? v.toInt() : null;

  /// Null si [raw] n'est pas un objet avec un `type` texte et un `plafond`
  /// nombre.
  static BotPlafond? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final Object? type = raw['type'];
    final int? plafond = _int(raw['plafond']);
    if (type is! String || type.isEmpty || plafond == null) return null;
    return BotPlafond(
      type: type,
      plafond: plafond,
      borne: _int(raw['borne']) ?? kBornesPlafonds[type],
      ecrites: _int(raw['ecrites']) ?? 0,
      refus: _int(raw['refus']) ?? 0,
    );
  }
}

/// Réponse des deux routes : jour UTC et plafonds par type.
class BotsPlafonds {
  const BotsPlafonds({this.jour, required this.types});

  final String? jour;
  final List<BotPlafond> types;

  /// Null si `types` n'est pas une liste (réponse illisible).
  static BotsPlafonds? fromJson(Map<String, dynamic> data) {
    final Object? types = data['types'];
    if (types is! List) return null;
    final Object? jour = data['jour'];
    return BotsPlafonds(
      jour: jour is String ? jour : null,
      types: <BotPlafond>[
        for (final Object? t in types) ?BotPlafond.tryParse(t),
      ],
    );
  }
}
