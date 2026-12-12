// Pur (VM) — demande du propriétaire du 12/12/2026 : modifications faites dans
// les tableaux du menu Sentinelle (jeu, catégorie, titre, langue, alias) et
// PAS ENCORE validées. Elles vivaient dans l'écran et disparaissaient au
// changement de menu ; elles sont tenues par `StoreController` et gardées dans
// ce navigateur (`Store.saveSaisiesSentinelle`).

/// Clés de toutes les tables : id de suggestion. Un id absent = aucune
/// modification (la proposition de l'analyse s'applique).
class SaisiesSentinelle {
  SaisiesSentinelle();

  /// « 99% sûr » et « Attente 2ème passe ».
  final Map<String, String> jeux = <String, String>{};
  final Map<String, String> categories = <String, String>{};
  final Map<String, String> titres = <String, String>{};

  /// « À vérifier ».
  final Map<String, String> titresAVerifier = <String, String>{};

  /// « Jeux à créer ».
  final Map<String, String> jeuxACreer = <String, String>{};
  final Map<String, String> categoriesACreer = <String, String>{};
  final Map<String, String> titresACreer = <String, String>{};

  /// Toutes les sections ; valeur null = « Aucune » choisie.
  final Map<String, String?> langues = <String, String?>{};
  final Set<String> aliasDecoches = <String>{};

  Map<String, Map<String, String?>> get _tables =>
      <String, Map<String, String?>>{
        'jeux': jeux,
        'categories': categories,
        'titres': titres,
        'titres_a_verifier': titresAVerifier,
        'jeux_a_creer': jeuxACreer,
        'categories_a_creer': categoriesACreer,
        'titres_a_creer': titresACreer,
        'langues': langues,
      };

  /// Lecture tolérante : une valeur d'une autre forme est ignorée.
  factory SaisiesSentinelle.fromJson(Object? raw) {
    final SaisiesSentinelle s = SaisiesSentinelle();
    if (raw is! Map) return s;
    s._tables.forEach((String nom, Map<String, String?> table) {
      final Object? lue = raw[nom];
      if (lue is! Map) return;
      lue.forEach((Object? id, Object? v) {
        if (v is String || (v == null && nom == 'langues')) {
          table['$id'] = v as String?;
        }
      });
    });
    final Object? alias = raw['alias_decoches'];
    if (alias is List) s.aliasDecoches.addAll(alias.whereType<String>());
    return s;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    ..._tables,
    'alias_decoches': aliasDecoches.toList(),
  };

  /// Oublie les modifications des suggestions hors de [ids] (traitées).
  void garder(Set<String> ids) {
    for (final Map<String, String?> table in _tables.values) {
      table.removeWhere((String id, _) => !ids.contains(id));
    }
    aliasDecoches.removeWhere((String id) => !ids.contains(id));
  }
}
