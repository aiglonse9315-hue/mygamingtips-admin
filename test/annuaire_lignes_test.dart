// Règles pures de l'annuaire (lecture d'une ligne et d'une réponse, libellés,
// messages des gestes, lien pré-rempli, marque des majuscules). Données
// fictives ; caractères spéciaux construits par String.fromCharCode.

import 'package:flutter_test/flutter_test.dart';
import 'package:mgt_admin/domain/annuaire_lignes.dart';

Map<String, dynamic> _ligne([Map<String, dynamic> extra = const {}]) =>
    <String, dynamic>{
      'unite': 'guides.example',
      'serveur_le': '2026-11-13 10:00:00.123456+00',
      'ecrit_par': 'panneau',
      'etat': 'candidat',
      'origine': 'auto',
      'actif_par': null,
      'interrogation': 'auto',
      'methode': 'rss',
      'pages': 12,
      'jeux': 3,
      'premiere_vue_le': '2026-11-01T08:00:00.000Z',
      'promu_le': null,
      'decision_le': null,
      'modifie_le': '2026-11-02T08:00:00.000Z',
      'verdict': <String, dynamic>{
        'site_type': 'actus',
        'confidence': 0.874,
        'pages_lues': 10,
        'pages_positives': 7,
        'juge_le': '2026-11-03T08:00:00.000Z',
      },
      ...extra,
    };

ReponseGesteAnnuaire _r(String issue, {String? motif, String? unite, bool levee = false, int tentatives = 1}) =>
    ReponseGesteAnnuaire.fromJson(<String, dynamic>{
      'ok': true,
      'issue': issue,
      'motif': ?motif,
      'unite': ?unite,
      if (levee) 'levee': true,
    }, tentatives: tentatives);

void main() {
  group('LigneAnnuaire.fromJson', () {
    test('ligne complète lue champ par champ', () {
      final LigneAnnuaire l = LigneAnnuaire.fromJson(_ligne())!;
      expect(l.unite, 'guides.example');
      expect(l.etat, 'candidat');
      expect(l.pages, 12);
      expect(l.jeux, 3);
      expect(l.verdict!.confiance, closeTo(0.874, 1e-9));
      expect(l.verdict!.pagesPositives, 7);
      expect(l.decidable, isTrue);
      expect(l.autreVersion, isFalse);
    });

    test('élément non objet, unité absente, vide ou non texte → sauté', () {
      expect(LigneAnnuaire.fromJson('x'), isNull);
      expect(LigneAnnuaire.fromJson(null), isNull);
      expect(LigneAnnuaire.fromJson(<String, dynamic>{'etat': 'actif'}), isNull);
      expect(LigneAnnuaire.fromJson(_ligne(<String, dynamic>{'unite': ''})), isNull);
      expect(LigneAnnuaire.fromJson(_ligne(<String, dynamic>{'unite': 5})), isNull);
    });

    test('champ d\'un autre type → nul (jamais d\'exception)', () {
      final LigneAnnuaire l = LigneAnnuaire.fromJson(_ligne(<String, dynamic>{
        'pages': '12',
        'jeux': 1.5,
        'methode': 7,
        'verdict': <String, dynamic>{'confidence': 1.5, 'pages_lues': 'x'},
      }))!;
      expect(l.pages, isNull);
      expect(l.jeux, isNull);
      expect(l.methode, isNull);
      expect(l.verdict!.confiance, isNull);
      expect(l.verdict!.pagesLues, isNull);
      expect(LigneAnnuaire.fromJson(_ligne(<String, dynamic>{'verdict': 'x'}))!.verdict, isNull);
    });

    test('autre version : lecture seule, aucune décision', () {
      final LigneAnnuaire l = LigneAnnuaire.fromJson(<String, dynamic>{
        'unite': 'v2.example',
        'serveur_le': 'x',
        'ecrit_par': 'bots',
        'autre_version': true,
      })!;
      expect(l.autreVersion, isTrue);
      expect(l.decidable, isFalse);
      expect(detailsLigne(l), <String>['autre version de la ligne : lecture seule']);
    });

    test('état, origine ou interrogation nul ou inconnu → pas de décision', () {
      for (final String k in <String>['etat', 'origine', 'interrogation']) {
        expect(LigneAnnuaire.fromJson(_ligne(<String, dynamic>{k: null}))!.decidable, isFalse, reason: k);
        expect(LigneAnnuaire.fromJson(_ligne(<String, dynamic>{k: 'zzz'}))!.decidable, isFalse, reason: k);
      }
      expect(detailsLigne(LigneAnnuaire.fromJson(_ligne(<String, dynamic>{'etat': null}))!).first,
          'ligne illisible : lecture seule');
    });
  });

  group('ReponseGesteAnnuaire.fromJson', () {
    test('issues de la liste fermée gardées, autre → inconnue', () {
      for (final String i in kIssuesGesteAnnuaire) {
        expect(_r(i).issue, i);
      }
      expect(_r('acceptee').issue, kIssueInconnue);
      expect(ReponseGesteAnnuaire.fromJson(<String, dynamic>{'ok': true}).issue, kIssueInconnue);
      expect(ReponseGesteAnnuaire.fromJson(<String, dynamic>{'issue': 3}).issue, kIssueInconnue);
    });

    test('levee seulement si vrai booléen', () {
      expect(_r('fait', levee: true).levee, isTrue);
      expect(ReponseGesteAnnuaire.fromJson(<String, dynamic>{'issue': 'fait', 'levee': 'true'}).levee, isFalse);
    });
  });

  group('libellés et détails', () {
    test('détails : origine, voie, pages, jeux, dates brutes, verdict', () {
      final List<String> d = detailsLigne(LigneAnnuaire.fromJson(_ligne())!);
      expect(d, <String>[
        'origine : découverte par le Scruteur',
        'interrogation : automatique · voie : flux RSS',
        '12 page(s) prometteuse(s) · 3 jeu(x) vu(s)',
        'vue le 2026-11-01T08:00:00.000Z · modifiée le 2026-11-02T08:00:00.000Z',
        'juge : actualités, confiance 87 %, 10 page(s) lue(s) dont 7 positive(s), le 2026-11-03T08:00:00.000Z',
      ]);
    });

    test('code inconnu → code brut ; actif par → libellé', () {
      final List<String> d = detailsLigne(LigneAnnuaire.fromJson(
          _ligne(<String, dynamic>{'methode': 'zz_voie', 'etat': 'actif', 'actif_par': 'regle'}))!);
      expect(d, contains('rendue active par la règle (promotion automatique)'));
      expect(d, contains('interrogation : automatique · voie : zz_voie'));
    });

    test('verdict partiel : morceaux nuls omis', () {
      expect(texteVerdict(const VerdictAnnuaire()), 'juge : verdict vide');
      expect(texteVerdict(const VerdictAnnuaire(confiance: 0.5)), 'juge : confiance 50 %');
      expect(texteVerdict(const VerdictAnnuaire(pagesPositives: 2)), 'juge : 2 page(s) positive(s)');
      expect(texteVerdict(const VerdictAnnuaire(typeSite: 'wiki', pagesLues: 4)), 'juge : wiki, 4 page(s) lue(s)');
    });

    test('gestes : Activer, Remettre à vérifier, Ignorer ; filtres', () {
      expect(kGestesAnnuaire.map(gesteLabel).toList(), <String>['Activer', 'Remettre à vérifier', 'Ignorer']);
      expect(filtreLabel(null), 'Tous les états');
      expect(kEtatsAnnuaire.map(filtreLabel).toList(), <String>['Candidats', 'À vérifier', 'Actifs', 'Ignorés']);
    });

    test('marque des majuscules', () {
      expect(horsMinuscules('guides.example'), isFalse);
      expect(horsMinuscules('Guides.example'), isTrue);
      expect(horsMinuscules('ÉCOLE.example'), isTrue);
    });
  });

  group('lien pré-rempli', () {
    test('nom d\'hôte simple → https://', () {
      expect(lienPreRempli('guides.example'), 'https://guides.example');
      expect(lienPreRempli('wiki.jeu-2.example'), 'https://wiki.jeu-2.example');
      expect(lienPreRempli('xn--bcher-kva.example'), 'https://xn--bcher-kva.example');
    });

    test('tout autre caractère, sans point, bords → vide', () {
      for (final String u in <String>[
        'a.example@b.example',
        'a.example/chemin',
        'a.example:8080',
        r'b.example\.fandom.com',
        'a .example',
        'a.example.',
        '.a.example',
        '-a.example',
        'localhost',
        'A.example',
        'é.example',
        'a.example${String.fromCharCode(0x202E)}',
      ]) {
        expect(lienPreRempli(u), isNull, reason: u);
      }
    });
  });

  group('messages des gestes', () {
    String m(GesteAnnuaire g, ReponseGesteAnnuaire r, {bool principal = false, String? etat}) =>
        messageGeste(g, r, unite: 'guides.example', etat: etat, principal: principal);

    test('fait', () {
      expect(m(GesteAnnuaire.decision, _r('fait'), etat: 'a_verifier'),
          'Décision enregistrée : « guides.example » → à vérifier.');
      expect(m(GesteAnnuaire.ajout, _r('fait', unite: 'calc.example')), 'Unité ajoutée : « calc.example ».');
      expect(m(GesteAnnuaire.ajout, _r('fait', unite: 'calc.example', levee: true), principal: true),
          'Unité rajoutée, suppression levée : « calc.example ».');
      expect(m(GesteAnnuaire.suppression, _r('fait')), 'Unité supprimée : « guides.example ».');
    });

    test('deja selon le geste, et après un rejeu', () {
      expect(m(GesteAnnuaire.decision, _r('deja')), 'Rien à changer : l’unité est déjà dans cet état.');
      expect(m(GesteAnnuaire.ajout, _r('deja')), 'Rien à changer : l’unité est déjà active.');
      expect(m(GesteAnnuaire.suppression, _r('deja')), 'Déjà supprimée : « guides.example ».');
      for (final GesteAnnuaire g in GesteAnnuaire.values) {
        expect(m(g, _r('deja', tentatives: 2)),
            'Geste sans doute déjà enregistré (réponse perdue puis renvoyée) : la liste est relue.');
      }
      expect(m(GesteAnnuaire.decision, _r('fait', tentatives: 2), etat: 'actif'), startsWith('Décision enregistrée'));
    });

    test('supprimee selon le geste et le rôle', () {
      expect(m(GesteAnnuaire.ajout, _r('supprimee')),
          'Cette unité a été supprimée : seul le compte principal peut la rajouter (« Ajouter »).');
      expect(m(GesteAnnuaire.ajout, _r('supprimee'), principal: true),
          'Unité supprimée entre-temps : refais « Ajouter ».');
      for (final bool p in <bool>[true, false]) {
        expect(m(GesteAnnuaire.decision, _r('supprimee'), principal: p),
            'Cette unité a été supprimée entre-temps. Le compte principal peut la rajouter par « Ajouter ».');
      }
    });

    test('refus : motifs connus, inconnu en texte révélé', () {
      // P10 §79 : la vue « Bannis » montre ces sites.
      expect(m(GesteAnnuaire.ajout, _r('refus', motif: 'video')),
          'Ajout refusé : site de vidéos, déjà banni par le programme.');
      expect(m(GesteAnnuaire.ajout, _r('refus', motif: 'liste_fixe')),
          'Ajout refusé : unité de la liste fixe : elle ne s’ajoute pas ici.');
      expect(m(GesteAnnuaire.ajout, _r('refus')), 'Ajout refusé : motif non donné.');
      final String rlo = String.fromCharCode(0x202E);
      expect(m(GesteAnnuaire.ajout, _r('refus', motif: 'x${rlo}y')), 'Ajout refusé : motif « x⟦U+202E⟧y ».');
    });

    test('unité non fiable révélée et coupée dans un message', () {
      final String rlo = String.fromCharCode(0x202E);
      expect(m(GesteAnnuaire.ajout, _r('fait', unite: 'a$rlo.example')), 'Unité ajoutée : « a⟦U+202E⟧.example ».');
      final String longue = m(GesteAnnuaire.ajout, _r('fait', unite: '${'a' * 300}.example'));
      expect(longue.runes.length, lessThan(120));
      expect(longue, contains('…'));
    });

    test('unité rendue par le serveur : prise pour un ajout seulement', () {
      expect(m(GesteAnnuaire.decision, _r('fait', unite: 'autre.example'), etat: 'actif'),
          'Décision enregistrée : « guides.example » → actif.');
      expect(m(GesteAnnuaire.suppression, _r('fait', unite: 'autre.example')), 'Unité supprimée : « guides.example ».');
    });

    test('autres issues', () {
      expect(m(GesteAnnuaire.decision, _r('introuvable')), 'Unité introuvable : « guides.example ».');
      expect(m(GesteAnnuaire.decision, _r('autre_version')), 'Ligne d’une autre version : rien n’est changé.');
      expect(m(GesteAnnuaire.decision, _r('illisible')), 'Ligne illisible au serveur : rien n’est changé.');
      expect(m(GesteAnnuaire.decision, _r('zz')), 'Réponse inattendue du serveur : la liste est relue.');
    });

    test('rechargement : toujours, sauf un refus d\'ajout', () {
      for (final GesteAnnuaire g in GesteAnnuaire.values) {
        for (final String i in <String>[...kIssuesGesteAnnuaire, kIssueInconnue]) {
          expect(rechargerApres(g, _r(i)), !(g == GesteAnnuaire.ajout && i == 'refus'), reason: '$g $i');
        }
      }
    });
  });
}
