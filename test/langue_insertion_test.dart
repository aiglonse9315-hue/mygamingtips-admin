// 18/10 — langue pour insertion du menu Sentinelle : correspondance EXACTE
// avec les 12 codes (jamais par préfixe), ordre de la langue proposée
// (2e passe, puis Sentinelle 2, puis youtube_language), origine affichée en
// infobulle, aller-retour du cache local et choix « Aucune » de l'admin.
//
// Pur (VM), données neutres.

import 'package:flutter_test/flutter_test.dart';
import 'package:mgt_admin/domain/langue_insertion.dart';
import 'package:mgt_admin/domain/models/suggestion.dart';

AiRecommendation _ai(Map<String, Object?> extra) =>
    AiRecommendation.fromJson(<String, dynamic>{
      'verdict': 'recommended',
      'confidence': 0.9,
      'reason': 'neutre',
      ...extra,
    });

void main() {
  group('langueDes12', () {
    test('code exact, minuscules et espaces → code canonique', () {
      expect(langueDes12('FR'), 'FR');
      expect(langueDes12('ja'), 'JA');
      expect(langueDes12('  Ko  '), 'KO');
      for (final String code in <String>[
        'FR',
        'EN',
        'ES',
        'PT',
        'DE',
        'IT',
        'RU',
        'JA',
        'ZH',
        'KO',
        'AR',
        'HI',
      ]) {
        expect(langueDes12(code), code);
      }
    });

    test('hors des 12 → null (jamais par préfixe)', () {
      expect(langueDes12('ESTONIAN'), isNull);
      expect(langueDes12('french'), isNull);
      expect(langueDes12('fr-FR'), isNull);
      expect(langueDes12('NL'), isNull);
      expect(langueDes12(''), isNull);
      expect(langueDes12('   '), isNull);
      expect(langueDes12(null), isNull);
    });
  });

  group('langueInsertion', () {
    test('sans choix : la proposition, passée par langueDes12', () {
      expect(langueInsertion(choisie: false, proposee: 'en'), 'EN');
      expect(langueInsertion(choisie: false, proposee: 'ESTONIAN'), isNull);
      expect(langueInsertion(choisie: false), isNull);
      // Une valeur de choix sans « choisie » est ignorée.
      expect(
        langueInsertion(choisie: false, choix: 'JA', proposee: 'EN'),
        'EN',
      );
    });

    test('choix de l\'admin prioritaire ; « Aucune » (null) = null même si '
        'une proposition existe', () {
      expect(langueInsertion(choisie: true, choix: 'JA', proposee: 'EN'), 'JA');
      expect(
        langueInsertion(choisie: true, choix: null, proposee: 'EN'),
        isNull,
      );
      expect(
        langueInsertion(choisie: true, choix: 'xx', proposee: 'EN'),
        isNull,
      );
    });
  });

  group('AiRecommendation.langueProposee / origineLangueProposee', () {
    test('langue_averee (2e passe) prioritaire', () {
      final AiRecommendation ai = _ai(<String, Object?>{
        'revue_p5': <String, Object?>{'etat': 'analyse', 'langue_averee': 'ru'},
        'detected_language': 'EN',
        'language_source': 'gemma',
        'youtube_language': 'FR',
      });
      expect(ai.revueP5?.langueAveree, 'ru');
      expect(ai.langueProposee, 'RU');
      expect(ai.origineLangueProposee, AiRecommendation.origineDeuxiemePasse);
    });

    test('puis detected_language (Gemma ou règles), puis youtube_language', () {
      final AiRecommendation gemma = _ai(<String, Object?>{
        'detected_language': 'ko',
        'language_source': 'gemma',
        'youtube_language': 'EN',
      });
      expect(gemma.langueProposee, 'KO');
      expect(gemma.origineLangueProposee, AiRecommendation.origineGemma);

      final AiRecommendation regles = _ai(<String, Object?>{
        'detected_language': 'DE',
        'youtube_language': 'EN',
      });
      expect(regles.langueProposee, 'DE');
      expect(regles.origineLangueProposee, AiRecommendation.origineSentinelle);

      final AiRecommendation youtube = _ai(<String, Object?>{
        'youtube_language': 'it',
      });
      expect(youtube.langueProposee, 'IT');
      expect(youtube.origineLangueProposee, AiRecommendation.origineSentinelle);
    });

    test('code hors des 12 ignoré au profit du suivant', () {
      final AiRecommendation ai = _ai(<String, Object?>{
        'revue_p5': <String, Object?>{'langue_averee': 'ESTONIAN'},
        'detected_language': 'xx',
        'language_source': 'gemma',
        'youtube_language': 'PT',
      });
      expect(ai.langueProposee, 'PT');
      expect(ai.origineLangueProposee, AiRecommendation.origineSentinelle);
    });

    test('aucune langue reconnue → null', () {
      expect(_ai(<String, Object?>{}).langueProposee, isNull);
      expect(_ai(<String, Object?>{}).origineLangueProposee, isNull);
      final AiRecommendation ai = _ai(<String, Object?>{
        'detected_language': 'ESTONIAN',
        'youtube_language': '',
      });
      expect(ai.langueProposee, isNull);
      expect(ai.origineLangueProposee, isNull);
    });
  });

  group('aller-retour toJson / fromJson (cache local)', () {
    void allerRetour(Map<String, Object?> extra) {
      final AiRecommendation avant = _ai(extra);
      final AiRecommendation apres = AiRecommendation.fromJson(avant.toJson());
      expect(apres.youtubeLanguage, avant.youtubeLanguage);
      expect(apres.detectedLanguage, avant.detectedLanguage);
      expect(apres.languageSource, avant.languageSource);
      expect(apres.revueP5?.langueAveree, avant.revueP5?.langueAveree);
      expect(apres.langueProposee, avant.langueProposee);
      expect(apres.origineLangueProposee, avant.origineLangueProposee);
    }

    test('mêmes valeurs ; youtubeLanguage inchangé', () {
      // Scruteur : seule detected_language → youtubeLanguage la lit (repli).
      final AiRecommendation scruteur = _ai(<String, Object?>{
        'detected_language': 'ES',
      });
      expect(scruteur.youtubeLanguage, 'ES');
      expect(scruteur.detectedLanguage, 'ES');
      allerRetour(<String, Object?>{'detected_language': 'ES'});

      // Les deux clés : youtube_language reste prioritaire pour
      // youtubeLanguage, detected_language pour la proposition.
      final AiRecommendation deux = _ai(<String, Object?>{
        'youtube_language': 'EN',
        'detected_language': 'FR',
        'language_source': 'gemma',
      });
      expect(deux.youtubeLanguage, 'EN');
      expect(deux.langueProposee, 'FR');
      allerRetour(<String, Object?>{
        'youtube_language': 'EN',
        'detected_language': 'FR',
        'language_source': 'gemma',
      });

      allerRetour(<String, Object?>{
        'revue_p5': <String, Object?>{'etat': 'analyse', 'langue_averee': 'HI'},
        'youtube_language': 'EN',
      });
      allerRetour(<String, Object?>{'youtube_language': 'ja'});
      allerRetour(<String, Object?>{});
    });

    test('clés absentes : rien d\'écrit', () {
      final Map<String, dynamic> json = _ai(<String, Object?>{}).toJson();
      expect(json.containsKey('detected_language'), isFalse);
      expect(json.containsKey('language_source'), isFalse);
      expect(json.containsKey('youtube_language'), isFalse);
      final Map<String, dynamic> revue = AiRevueP5.tryParse(<String, Object?>{
        'etat': 'analyse',
        'langue_averee': '',
      })!.toJson();
      expect(revue.containsKey('langue_averee'), isFalse);
    });
  });
}
