// Pur (VM) — langue enregistrée avec un contenu validé depuis le menu
// Sentinelle (`contents.video_language`, 18/10/2026).
//
// La contrainte CHECK de la base n'accepte que NULL ou l'un des 12 codes de
// `kSupportedLanguages` : un code hors liste ferait échouer tout un lot de
// validation. La correspondance est donc EXACTE (espaces retirés, majuscules,
// puis appartenance aux 12) — jamais par préfixe comme
// `normalizeLanguageCode` (« ESTONIAN » y donnerait ES).
//
// Testé sur VM (`flutter test test/langue_insertion_test.dart`).
library;

import '../core/i18n/app_languages.dart';

/// Les 12 codes acceptés par la base (FR, EN, ES, PT, DE, IT, RU, JA, ZH,
/// KO, AR, HI).
final Set<String> _codesDes12 = <String>{
  for (final AppLanguage langue in kSupportedLanguages) langue.code,
};

/// Code canonique (majuscules) si [code], une fois les espaces retirés et
/// passé en majuscules, est EXACTEMENT l'un des 12 codes ; sinon null
/// (null, vide, « ESTONIAN », « fr-FR »…).
String? langueDes12(String? code) {
  if (code == null) return null;
  final String candidat = code.trim().toUpperCase();
  return _codesDes12.contains(candidat) ? candidat : null;
}

/// Langue effective envoyée au serveur à la validation d'une ligne :
/// - [choisie] (l'admin a choisi dans la liste) : son [choix], où null veut
///   dire « Aucune » — rien n'est envoyé, même si une proposition existe ;
/// - sinon la [proposee] (proposition de Sentinelle ou de la 2e passe).
///
/// Dans les deux cas, la valeur passe par [langueDes12] : un code hors des
/// 12 donne null.
String? langueInsertion({
  required bool choisie,
  String? choix,
  String? proposee,
}) => langueDes12(choisie ? choix : proposee);

/// P10 L5 (choix 1181 et 1423) — provenances de la langue envoyées au
/// serveur (`video_language_source`, migration 0109).
const String kProvenanceAdmin = 'admin';
const String kProvenanceWhisper = 'whisper';
const String kProvenanceAnalyse = 'analyse';

/// Provenance de la langue [envoyee] à la validation : `admin` si elle
/// diffère de la langue [proposee] (« Aucune » comprise, point (c)) ;
/// sinon [provenanceProposee] (null s'il n'y a ni langue ni proposition :
/// clé absente). Les deux langues passent par [langueDes12].
String? provenanceDeLaLangue({
  String? envoyee,
  String? proposee,
  String? provenanceProposee,
}) {
  final String? proposeeDes12 = langueDes12(proposee);
  if (langueDes12(envoyee) != proposeeDes12) return kProvenanceAdmin;
  return proposeeDes12 == null ? null : provenanceProposee;
}
