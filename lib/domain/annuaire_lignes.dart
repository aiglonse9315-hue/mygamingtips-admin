// Annuaire de sites tenu par le serveur (routes annuaire-lignes/*) : lignes
// de la liste, réponses des gestes, libellés et messages de l'écran.
// Règles pures, sans Flutter (essayées en VM).
//
// Tout texte venu du serveur (unité, dates, codes hors des listes connues,
// motifs) est NON FIABLE : l'écran l'affiche par UntrustedLine /
// UntrustedSelectable ou oneLinePreview, jamais comme lien ni mise en forme.
// Les dates restent du texte brut : jamais relues en date.

import 'moderation_text.dart' show oneLinePreview;

/// États d'une unité (filtre de la liste).
const List<String> kEtatsAnnuaire = <String>[
  'candidat',
  'a_verifier',
  'actif',
  'ignore',
];

/// Vue « Bannis » du filtre (P10 §79, choix 2191) : pas un état du serveur —
/// les unités ignorées par un humain, puis [kBannisDuProgramme].
const String kFiltreBannis = 'bannis';

/// Sites que le programme ne propose jamais, par famille : lecture seule (la
/// liste vit dans Vision2 ; un essai la compare à celle du serveur).
/// « google.* » : tous les pays.
const Map<String, List<String>> kBannisDuProgramme = <String, List<String>>{
  'site de vidéos (un autre robot, ou aucun)': <String>[
    'youtube.com', 'youtu.be', 'youtube-nocookie.com', 'bilibili.com',
    'bilibili.tv', 'b23.tv', 'rutube.ru', 'twitch.tv', 'tiktok.com',
    'vimeo.com', 'dailymotion.com', 'nicovideo.jp',
  ],
  'archive ou cache': <String>[
    'archive.org', 'archive.ph', 'archive.today', 'archive.is', 'archive.li',
    'archive.vn', 'archive.md', 'archive.fo', 'webcache.googleusercontent.com',
    'cachedview.nl', 'translate.goog', 'jina.ai',
  ],
  'site qui interdit les robots': <String>[
    'reddit.com', 'redd.it', 'zhihu.com', 'x.com', 'twitter.com',
    'instagram.com',
  ],
  'réseau social ou grande marque': <String>[
    'facebook.com', 'discord.com', 'discord.gg', 'pinterest.com', 'google.*',
    'apple.com', 'microsoft.com', 'cloudflare.com', 'gstatic.com', 'amazon.*',
    'mygamingtips.com',
  ],
};

/// Gestes de décision du panneau (« candidat » n'en est pas un).
const List<String> kGestesAnnuaire = <String>['actif', 'a_verifier', 'ignore'];

const List<String> _origines = <String>['auto', 'manuel', 'liste_fixe'];
const List<String> _interrogations = <String>['auto', 'aucune'];

/// Issues d'un geste rendues par le serveur (liste fermée).
const List<String> kIssuesGesteAnnuaire = <String>[
  'fait',
  'deja',
  'introuvable',
  'supprimee',
  'autre_version',
  'illisible',
  'refus',
];

/// Issue hors de la liste fermée (réponse inattendue).
const String kIssueInconnue = 'inconnue';

/// Taille d'une page de la liste.
const int kAnnuairePageSize = 50;

/// Bornes du serveur, en unités UTF-16 du texte saisi (avant la coupe des
/// bords) : recherche et saisie d'« Ajouter ».
const int kAnnuaireRechercheMax = 200;
const int kAnnuaireSaisieMax = 2048;

String? _texte(Map<String, dynamic> m, String k) {
  final Object? v = m[k];
  return v is String ? v : null;
}

int? _entier(Map<String, dynamic> m, String k) {
  final Object? v = m[k];
  if (v is int) return v;
  if (v is num && v.isFinite && v == v.truncateToDouble()) return v.toInt();
  return null;
}

/// Dernier verdict du juge (projection du serveur : la raison n'est jamais
/// rendue). Chaque champ peut être nul.
class VerdictAnnuaire {
  const VerdictAnnuaire({
    this.typeSite,
    this.confiance,
    this.pagesLues,
    this.pagesPositives,
    this.jugeLe,
  });

  final String? typeSite;

  /// Entre 0 et 1.
  final double? confiance;
  final int? pagesLues;
  final int? pagesPositives;

  /// Texte brut (non fiable).
  final String? jugeLe;

  static VerdictAnnuaire? fromJson(Object? o) {
    if (o is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(o);
    final Object? c = m['confidence'];
    return VerdictAnnuaire(
      typeSite: _texte(m, 'site_type'),
      confiance: c is num && c >= 0 && c <= 1 ? c.toDouble() : null,
      pagesLues: _entier(m, 'pages_lues'),
      pagesPositives: _entier(m, 'pages_positives'),
      jugeLe: _texte(m, 'juge_le'),
    );
  }
}

/// Une ligne de la liste (lecture champ par champ : un champ d'un autre type
/// est nul).
class LigneAnnuaire {
  const LigneAnnuaire({
    required this.unite,
    this.serveurLe,
    this.ecritPar,
    this.autreVersion = false,
    this.etat,
    this.origine,
    this.actifPar,
    this.interrogation,
    this.methode,
    this.pages,
    this.jeux,
    this.premiereVueLe,
    this.promuLe,
    this.decisionLe,
    this.modifieLe,
    this.verdict,
  });

  /// Unité exacte rendue par le serveur (renvoyée telle quelle aux gestes).
  final String unite;
  final String? serveurLe;
  final String? ecritPar;

  /// Ligne d'une autre version : lecture seule.
  final bool autreVersion;
  final String? etat;
  final String? origine;
  final String? actifPar;
  final String? interrogation;
  final String? methode;

  /// Nombre de pages prometteuses.
  final int? pages;

  /// Nombre de jeux vus.
  final int? jeux;
  final String? premiereVueLe;
  final String? promuLe;
  final String? decisionLe;
  final String? modifieLe;
  final VerdictAnnuaire? verdict;

  /// Élément non objet, ou sans `unite` texte non vide → null (sauté).
  static LigneAnnuaire? fromJson(Object? o) {
    if (o is! Map) return null;
    final Map<String, dynamic> m = Map<String, dynamic>.from(o);
    final String? unite = _texte(m, 'unite');
    if (unite == null || unite.isEmpty) return null;
    return LigneAnnuaire(
      unite: unite,
      serveurLe: _texte(m, 'serveur_le'),
      ecritPar: _texte(m, 'ecrit_par'),
      autreVersion: m['autre_version'] == true,
      etat: _texte(m, 'etat'),
      origine: _texte(m, 'origine'),
      actifPar: _texte(m, 'actif_par'),
      interrogation: _texte(m, 'interrogation'),
      methode: _texte(m, 'methode'),
      pages: _entier(m, 'pages'),
      jeux: _entier(m, 'jeux'),
      premiereVueLe: _texte(m, 'premiere_vue_le'),
      promuLe: _texte(m, 'promu_le'),
      decisionLe: _texte(m, 'decision_le'),
      modifieLe: _texte(m, 'modifie_le'),
      verdict: VerdictAnnuaire.fromJson(m['verdict']),
    );
  }

  /// P10 §79 (choix 2191) : ignorée par un humain — plus jamais proposée. Une
  /// unité ignorée par le Scruteur seul l'est encore.
  bool get ignoreeParHumain =>
      etat == 'ignore' && (origine == 'manuel' || origine == 'liste_fixe');

  /// Décisions possibles : état, origine et interrogation connus (sinon le
  /// serveur rendrait « illisible ») et pas d'une autre version.
  bool get decidable =>
      !autreVersion &&
      kEtatsAnnuaire.contains(etat) &&
      _origines.contains(origine) &&
      _interrogations.contains(interrogation);
}

/// Réponse 200 d'un geste.
class ReponseGesteAnnuaire {
  const ReponseGesteAnnuaire({
    required this.issue,
    this.motif,
    this.unite,
    this.levee = false,
    this.tentatives = 1,
  });

  /// Une de [kIssuesGesteAnnuaire], sinon [kIssueInconnue].
  final String issue;
  final String? motif;

  /// Unité calculée par le serveur (« Ajouter »).
  final String? unite;

  /// « Ajouter » du compte principal qui a levé une suppression.
  final bool levee;

  /// Nombre d'envois (plus d'un : réponse perdue puis renvoyée).
  final int tentatives;

  static ReponseGesteAnnuaire fromJson(
    Map<String, dynamic> m, {
    int tentatives = 1,
  }) {
    final String? i = _texte(m, 'issue');
    return ReponseGesteAnnuaire(
      issue: i != null && kIssuesGesteAnnuaire.contains(i)
          ? i
          : kIssueInconnue,
      motif: _texte(m, 'motif'),
      unite: _texte(m, 'unite'),
      levee: m['levee'] == true,
      tentatives: tentatives,
    );
  }
}

enum GesteAnnuaire { decision, ajout, suppression }

// ─── Libellés ──────────────────────────────────────────────────────────────

/// Libellé connu d'un code, sinon null (l'écran montre alors le code en
/// texte non fiable).
String? etatLabel(String? code) => switch (code) {
  'candidat' => 'candidat',
  'a_verifier' => 'à vérifier',
  'actif' => 'actif',
  'ignore' => 'ignoré',
  _ => null,
};

String? origineLabel(String? code) => switch (code) {
  'auto' => 'découverte par le Scruteur',
  'manuel' => 'ajout humain',
  'liste_fixe' => 'liste fixe',
  _ => null,
};

String? actifParLabel(String? code) => switch (code) {
  'humain' => 'un humain',
  'regle' => 'la règle (promotion automatique)',
  _ => null,
};

String? interrogationLabel(String? code) => switch (code) {
  'auto' => 'automatique',
  'aucune' => 'aucune',
  _ => null,
};

String? voieLabel(String? code) => switch (code) {
  'wp_json' => 'WordPress (wp-json)',
  'mediawiki_api' => 'API MediaWiki',
  'internal_search' => 'recherche interne',
  'sitemap' => 'plan du site',
  'rss' => 'flux RSS',
  'home_check' => 'accueil seulement',
  'aucune' => 'aucune',
  _ => null,
};

String? typeSiteLabel(String? code) => switch (code) {
  'actus' => 'actualités',
  'esports' => 'e-sport',
  _ => null,
};

/// Libellé de [code], sinon le code brut, sinon « — ».
String _ou(String? Function(String?) label, String? code) =>
    label(code) ?? code ?? '—';

/// Libellé du filtre d'état (null = tous).
String filtreLabel(String? etat) => switch (etat) {
  null => 'Tous les états',
  'candidat' => 'Candidats',
  'a_verifier' => 'À vérifier',
  'actif' => 'Actifs',
  'ignore' => 'Ignorés',
  kFiltreBannis => 'Bannis',
  _ => etat,
};

/// Nom du bouton d'un geste de décision.
String gesteLabel(String etat) => switch (etat) {
  'actif' => 'Activer',
  'a_verifier' => 'Remettre à vérifier',
  'ignore' => 'Ignorer',
  _ => etat,
};

/// Unité qui n'est pas en minuscules : la recherche (en minuscules) ne la
/// trouve pas.
bool horsMinuscules(String unite) => unite != unite.toLowerCase();

final RegExp _hoteSimple = RegExp(r'^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$');

/// Lien pré-rempli d'« Ajouter un contenu » : seulement pour un nom d'hôte
/// simple (lettres minuscules, chiffres, points, tirets ; au moins un point).
/// Une unité avec « @ », « / », « : », « \ » ou un blanc pourrait ouvrir un
/// autre site que celui affiché : champ laissé vide.
String? lienPreRempli(String unite) =>
    _hoteSimple.hasMatch(unite) && unite.contains('.')
    ? 'https://$unite'
    : null;

/// Lignes de détail d'une ligne (textes non fiables compris : affichées par
/// UntrustedLine).
List<String> detailsLigne(LigneAnnuaire l) {
  if (l.autreVersion) {
    return <String>['autre version de la ligne : lecture seule'];
  }
  final List<String> d = <String>[
    if (!l.decidable) 'ligne illisible : lecture seule',
    'origine : ${_ou(origineLabel, l.origine)}',
    if (l.actifPar != null)
      'rendue active par ${_ou(actifParLabel, l.actifPar)}',
    'interrogation : ${_ou(interrogationLabel, l.interrogation)}'
        ' · voie : ${_ou(voieLabel, l.methode)}',
    '${l.pages ?? 0} page(s) prometteuse(s) · ${l.jeux ?? 0} jeu(x) vu(s)',
    <String>[
      if (l.premiereVueLe != null) 'vue le ${l.premiereVueLe}',
      if (l.promuLe != null) 'promue le ${l.promuLe}',
      if (l.decisionLe != null) 'décidée le ${l.decisionLe}',
      if (l.modifieLe != null) 'modifiée le ${l.modifieLe}',
    ].join(' · '),
    if (l.verdict != null) texteVerdict(l.verdict!),
  ];
  return d.where((String s) => s.isNotEmpty).toList();
}

/// « juge : type, confiance N %, X page(s) lue(s) dont Y positive(s), le
/// date » ; chaque morceau nul est omis.
String texteVerdict(VerdictAnnuaire v) {
  final List<String> m = <String>[
    if (v.typeSite != null) _ou(typeSiteLabel, v.typeSite),
    if (v.confiance != null) 'confiance ${(v.confiance! * 100).round()} %',
    if (v.pagesLues != null)
      '${v.pagesLues} page(s) lue(s)'
          '${v.pagesPositives == null ? '' : ' dont ${v.pagesPositives} positive(s)'}'
    else if (v.pagesPositives != null)
      '${v.pagesPositives} page(s) positive(s)',
    if (v.jugeLe != null) 'le ${v.jugeLe}',
  ];
  return m.isEmpty ? 'juge : verdict vide' : 'juge : ${m.join(', ')}';
}

// ─── Messages des gestes ───────────────────────────────────────────────────

String _u(String unite) => '« ${oneLinePreview(unite, max: 80)} »';

String _motif(String? motif) => switch (motif) {
  'adresse' => 'ce texte ne donne pas d’unité',
  // P10 §79 : ces quatre sont dans la vue « Bannis ».
  'exclu' => 'site déjà banni par le programme',
  'video' => 'site de vidéos, déjà banni par le programme',
  'archive' => 'site d’archives ou de cache, déjà banni par le programme',
  'interdit' => 'site interdit, déjà banni par le programme',
  'liste_fixe' => 'unité de la liste fixe : elle ne s’ajoute pas ici',
  null => 'motif non donné',
  _ => 'motif « ${oneLinePreview(motif, max: 60)} »',
};

/// Message d'un geste ([unite] : unité visée, ou saisie pour un ajout ;
/// [etat] : état demandé d'une décision ; [principal] : compte principal).
String messageGeste(
  GesteAnnuaire geste,
  ReponseGesteAnnuaire r, {
  required String unite,
  String? etat,
  required bool principal,
}) {
  // L'unité rendue par le serveur ne vaut que pour un ajout (calculée).
  final String cible = _u(geste == GesteAnnuaire.ajout ? r.unite ?? unite : unite);
  if (r.issue == 'deja' && r.tentatives > 1) {
    return 'Geste sans doute déjà enregistré (réponse perdue puis renvoyée) : '
        'la liste est relue.';
  }
  switch (r.issue) {
    case 'fait':
      return switch (geste) {
        GesteAnnuaire.decision =>
          'Décision enregistrée : $cible → ${_ou(etatLabel, etat)}.',
        GesteAnnuaire.ajout =>
          r.levee
              ? 'Unité rajoutée, suppression levée : $cible.'
              : 'Unité ajoutée : $cible.',
        GesteAnnuaire.suppression => 'Unité supprimée : $cible.',
      };
    case 'deja':
      return switch (geste) {
        GesteAnnuaire.decision =>
          'Rien à changer : l’unité est déjà dans cet état.',
        GesteAnnuaire.ajout => 'Rien à changer : l’unité est déjà active.',
        GesteAnnuaire.suppression => 'Déjà supprimée : $cible.',
      };
    case 'introuvable':
      return 'Unité introuvable : $cible.';
    case 'supprimee':
      if (geste == GesteAnnuaire.ajout) {
        return principal
            ? 'Unité supprimée entre-temps : refais « Ajouter ».'
            : 'Cette unité a été supprimée : seul le compte principal peut la '
                  'rajouter (« Ajouter »).';
      }
      return 'Cette unité a été supprimée entre-temps. Le compte principal '
          'peut la rajouter par « Ajouter ».';
    case 'autre_version':
      return 'Ligne d’une autre version : rien n’est changé.';
    case 'illisible':
      return 'Ligne illisible au serveur : rien n’est changé.';
    case 'refus':
      return 'Ajout refusé : ${_motif(r.motif)}.';
    default:
      return 'Réponse inattendue du serveur : la liste est relue.';
  }
}

/// Faut-il relire la liste après la réponse 200 [r] ? Toujours, sauf un refus
/// d'« Ajouter » (rien n'a changé au serveur, la saisie reste à corriger).
bool rechargerApres(GesteAnnuaire geste, ReponseGesteAnnuaire r) =>
    !(geste == GesteAnnuaire.ajout && r.issue == 'refus');
