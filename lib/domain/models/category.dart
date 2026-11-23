import 'package:flutter/material.dart';

/// Les quatre catégories du catalogue de chaque jeu.
///
/// P10 L0c (D2, D7, D10) : « Patch & MoD » est séparée en deux. Valeurs
/// stockées → libellés : `video` → « Guide » (affichage seul, D10),
/// `guides` → « Patch » (valeur gardée pour les anciennes versions),
/// `mods` → « MoD » (migration 0110), `links` → « Links ».
enum ContentCategory {
  video,
  guides,
  mods,
  links;

  /// Libellé affiché dans les onglets.
  String get label {
    switch (this) {
      case ContentCategory.video:
        return 'Guide';
      case ContentCategory.guides:
        return 'Patch';
      case ContentCategory.mods:
        return 'MoD';
      case ContentCategory.links:
        return 'Links';
    }
  }

  /// Icône associée (utilisée dans les onglets et cartes).
  IconData get icon {
    switch (this) {
      case ContentCategory.video:
        return Icons.smart_display_rounded;
      case ContentCategory.guides:
        return Icons.build_circle_rounded;
      case ContentCategory.mods:
        return Icons.extension_rounded;
      case ContentCategory.links:
        return Icons.link_rounded;
    }
  }

  /// Couleur sémantique constante (cohérence jour/nuit).
  Color get color {
    switch (this) {
      case ContentCategory.video:
        return const Color(0xFFFF2D55);
      case ContentCategory.guides:
        return const Color(0xFF34C759);
      case ContentCategory.mods:
        return const Color(0xFFAF52DE);
      case ContentCategory.links:
        return const Color(0xFF00A3FF);
    }
  }
}
