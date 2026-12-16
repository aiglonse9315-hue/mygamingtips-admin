// Pur (VM) — P10 C11 (conception P10 §80, choix 2228) : contenus que « Décider »
// de Vision2 demande d'ouvrir, dans le fragment de l'adresse du panneau
// (`#contenus=<uuid>,<uuid>` : le navigateur ne l'envoie pas au serveur).
//
// Aucune dépendance dart:html ni Flutter UI : testé sur VM
// (`flutter test test/p10_c11_panneau_test.dart`).
library;

import 'ids.dart';

/// Contenus ouverts d'un coup au plus (même borne que Vision2).
const int kContenusVisesMax = 50;

/// Identifiants demandés par [adresse], en minuscules, sans doublon,
/// [kContenusVisesMax] au plus ; ce qui n'est pas un UUID est ignoré. Vide :
/// ouverture ordinaire du panneau.
Set<String> contenusVises(Uri adresse) {
  const String prefixe = 'contenus=';
  final String f = adresse.fragment;
  if (!f.startsWith(prefixe)) return const <String>{};
  return f
      .substring(prefixe.length)
      .split(',')
      .map((String x) => x.toLowerCase())
      .where(isUuid)
      .toSet()
      .take(kContenusVisesMax)
      .toSet();
}
