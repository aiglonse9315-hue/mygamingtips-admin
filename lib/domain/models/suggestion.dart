import 'package:flutter/foundation.dart';

import '../langue_insertion.dart';
import 'suggestion_author.dart';

/// Statut de modération d'une suggestion utilisateur.
enum SuggestionStatus {
  pending,
  accepted,
  rejected;

  String get label {
    switch (this) {
      case SuggestionStatus.pending:
        return 'En attente';
      case SuggestionStatus.accepted:
        return 'Acceptée';
      case SuggestionStatus.rejected:
        return 'Refusée';
    }
  }
}

/// Une suggestion utilisateur partagée depuis l'app mobile, à modérer
/// par l'administrateur (version admin, sérialisable JSON).
///
/// [author] identifie le compte Google à l'origine de la suggestion : permet
/// à l'admin de consulter l'identité de l'auteur et de le bannir si besoin.
///
/// [aiRecommendation] contient le verdict de l'IA Sentinelle (nullable tant
/// que la suggestion n'a pas été analysée).
@immutable
class Suggestion {
  final String id;
  final String url;
  final String? sharedText;
  final SuggestionStatus status;
  final DateTime sharedAt;
  final SuggestionAuthor author;
  final AiRecommendation? aiRecommendation;
  final DateTime? sentinelleStartedAt;

  /// §127 — origine (colonne `source`, migration 0032) : [sourceUser]
  /// (partage depuis l'app), [sourceVision] ou [sourceScruteur] (bots).
  /// Filtres « Masquer Vision » / « Masquer Scruteur » du menu Suggestions.
  final String source;

  static const String sourceUser = 'user';
  static const String sourceVision = 'vision';
  static const String sourceScruteur = 'scruteur';

  const Suggestion({
    required this.id,
    required this.url,
    this.sharedText,
    required this.status,
    required this.sharedAt,
    required this.author,
    this.aiRecommendation,
    this.sentinelleStartedAt,
    this.source = sourceUser,
  });

  bool get isFromVision => source == sourceVision;
  bool get isFromScruteur => source == sourceScruteur;

  factory Suggestion.fromJson(Map<String, dynamic> json) {
    return Suggestion(
      id: json['id'] as String,
      url: json['url'] as String,
      sharedText: json['sharedText'] as String?,
      status: SuggestionStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => SuggestionStatus.pending,
      ),
      sharedAt: DateTime.tryParse(json['sharedAt'] as String? ?? '') ??
          DateTime.now(),
      author: SuggestionAuthor.fromJson(
          json['author'] as Map<String, dynamic>),
      aiRecommendation: json['aiRecommendation'] != null
          ? AiRecommendation.fromJson(
              json['aiRecommendation'] as Map<String, dynamic>)
          : null,
      sentinelleStartedAt: DateTime.tryParse(
          json['sentinelleStartedAt'] as String? ?? ''),
      source: _parseSource(json),
    );
  }

  /// `source` de la ligne ; à défaut (cache local d'avant §127), déduite
  /// du nom des bots (« Vision » / « Scruteur » — l'ancien filtre), sinon
  /// [sourceUser].
  static String _parseSource(Map<String, dynamic> json) {
    final Object? source = json['source'];
    if (source is String && source.isNotEmpty) return source;
    final Object? author = json['author'];
    final String name = author is Map
        ? (author['displayName']?.toString() ?? '').toLowerCase()
        : '';
    return name == sourceVision || name == sourceScruteur ? name : sourceUser;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'sharedText': sharedText,
        'status': status.name,
        'sharedAt': sharedAt.toIso8601String(),
        'author': author.toJson(),
        if (aiRecommendation != null) 'aiRecommendation': aiRecommendation!.toJson(),
        'source': source,
      };

  Suggestion copyWith({SuggestionStatus? status}) {
    return Suggestion(
      id: id,
      url: url,
      sharedText: sharedText,
      status: status ?? this.status,
      sharedAt: sharedAt,
      author: author,
      aiRecommendation: aiRecommendation,
      source: source,
    );
  }

  @override
  bool operator ==(Object other) => other is Suggestion && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Verdict possible de l'IA Sentinelle.
enum AiVerdict {
  recommended,
  caution,
  reject;

  String get label {
    switch (this) {
      case AiVerdict.recommended:
        return 'Recommandé';
      case AiVerdict.caution:
        return 'À vérifier';
      case AiVerdict.reject:
        return 'Risqué';
    }
  }
}

/// Alias candidat proposé par l'assistant de rattachement D3.1 (Hermes
/// borné) quand un contenu hors catalogue a été rattaché à un jeu existant
/// sous un nom NOUVEAU (abréviation, acronyme, nom de DLC...). Affiché dans
/// le panneau Sentinelle avec une case cochée par défaut : à la validation,
/// l'alias est ajouté à la base (décochable → jamais créé).
@immutable
class AiAliasCandidate {
  /// Alias proposé (= le nom de jeu suggéré d'origine par le 1er LLM, avant
  /// rattachement assisté — ex. « SF: Shattered Space »).
  final String alias;

  /// Nom canonique du jeu du catalogue auquel l'alias serait rattaché.
  final String game;

  const AiAliasCandidate({required this.alias, required this.game});

  factory AiAliasCandidate.fromJson(Map<String, dynamic> json) {
    return AiAliasCandidate(
      alias: json['alias']?.toString() ?? '',
      game: json['game']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'alias': alias, 'game': game};
}

/// P5 (lot L6) — clé `revue_p5` de la recommandation : état de la 2e passe
/// de Sentinelle (texte de la vidéo, Whisper), écrite par Vision2 à partir
/// de P10 (`p5RevueJson` du cœur : `etat`, `version`, `at`, `source`,
/// `motif`, `langue_origine`, `langues_disponibles`, `avant {verdict,
/// confiance}`). Lecture TOLÉRANTE : une valeur d'un autre type est ignorée.
/// Aucun texte ni extrait de la vidéo n'y figure.
@immutable
class AiRevueP5 {
  /// États de la FILE de la 2e passe (contenu pas encore jugé) — les autres
  /// états (`analyse`, `sans_parole`, `sans_parole_court`,
  /// `audio_indisponible`, `texte_inutilisable`, `trop_long`,
  /// `echec_outil`, `retire`) sont des états de fin (`P5Etat` du cœur).
  static const Set<String> pendingStates = {'a_faire', 'audio', 'transcrit'};

  /// Motif « astuce courte sans parole (titre et vues pertinents) » : ces
  /// contenus sont montrés EN PREMIER dans « À vérifier » (décision du
  /// propriétaire du 12/10, option A).
  static const String motifShortTip = 'astuce_courte';

  final String? etat;
  final String? motif;
  final String? version;
  final String? at;
  final String? source;
  final String? langueOrigine;
  final List<String> languesDisponibles;
  final String? avantVerdict;
  final double? avantConfiance;

  /// Clé `langue_averee` : langue ENTENDUE à la 2e passe (un des 12 codes,
  /// écrite par le cœur). Texte non vide, brut ; prioritaire pour la langue
  /// proposée à l'insertion ([AiRecommendation.langueProposee]).
  final String? langueAveree;

  const AiRevueP5({
    this.etat,
    this.motif,
    this.version,
    this.at,
    this.source,
    this.langueOrigine,
    this.languesDisponibles = const <String>[],
    this.avantVerdict,
    this.avantConfiance,
    this.langueAveree,
  });

  /// Lecture défensive de la clé `revue_p5` ; null si elle n'est pas un
  /// objet.
  static AiRevueP5? tryParse(Object? raw) {
    if (raw is! Map) return null;
    String? s(Object? v) => v is String && v.isNotEmpty ? v : null;
    final Object? avant = raw['avant'];
    final Object? langues = raw['langues_disponibles'];
    final Object? confiance = avant is Map ? avant['confiance'] : null;
    return AiRevueP5(
      etat: s(raw['etat']),
      motif: s(raw['motif']),
      version: s(raw['version']),
      at: s(raw['at']),
      source: s(raw['source']),
      langueOrigine: s(raw['langue_origine']),
      languesDisponibles: langues is List
          ? List<String>.unmodifiable(langues.whereType<String>())
          : const <String>[],
      avantVerdict: avant is Map ? s(avant['verdict']) : null,
      avantConfiance: confiance is num ? confiance.toDouble() : null,
      langueAveree: s(raw['langue_averee']),
    );
  }

  /// Le contenu est dans la file de la 2e passe (pas encore jugé).
  bool get isPending => etat != null && pendingStates.contains(etat);

  /// Issue « astuce courte sans parole » de la 2e passe.
  bool get isShortTip => motif == motifShortTip;

  Map<String, dynamic> toJson() => {
    'etat': ?etat,
    'motif': ?motif,
    'version': ?version,
    'at': ?at,
    'source': ?source,
    'langue_origine': ?langueOrigine,
    if (languesDisponibles.isNotEmpty)
      'langues_disponibles': languesDisponibles,
    if (avantVerdict != null || avantConfiance != null)
      'avant': {'verdict': ?avantVerdict, 'confiance': ?avantConfiance},
    'langue_averee': ?langueAveree,
  };
}

/// Recommandation de l'IA Sentinelle sur une suggestion.
///
/// L'IA analyse l'URL, la pertinence gaming, le contenu inapproprié, et les
/// vues YouTube. Elle propose aussi un jeu et une catégorie. **L'IA ne valide
/// jamais seule** : c'est l'admin qui décide.
@immutable
class AiRecommendation {
  final AiVerdict verdict;
  final double confidence;

  /// L7 (revue L7-DEC-07) — faux quand la clé `confidence` est absente ou
  /// n'est pas un nombre (ancienne écriture, ligne réparée à la main) :
  /// [confidence] vaut alors 0,0 pour l'affichage et le tri, mais un tel
  /// recommandé n'entre jamais dans la 2e passe (`p5CandidateClassOf` du
  /// cœur) : il reste dans « À vérifier ».
  final bool hasConfidence;
  final String reason;
  final String? suggestedGame;
  final String? suggestedCategory;
  final int? youtubeViews;
  final int? youtubeLikes;
  final String? youtubeTitle;


  /// Date de publication lue par Sentinelle, quelle que soit la plateforme
  /// (nom gardé d'avant P10 §79 : [_datePublication]).
  final DateTime? youtubePublishedAt;
  final DateTime? analyzedAt;

  /// Vrai quand Sentinelle a détecté que le jeu suggéré n'existe pas dans la
  /// base mais que la vidéo est un tuto/guide valide. L'admin peut créer le
  /// jeu depuis le tableau « Jeux à créer ».
  final bool needsGameCreation;

  /// P5 (L6) — clé `game_unverified` : jeu proposé non vérifié dans le
  /// catalogue (« jeu fantôme » des passes s2-4 / s2-5). Un tel contenu
  /// n'entre jamais dans la 2e passe (`p5CandidateClassOf` du cœur) : il
  /// reste dans « À vérifier ».
  final bool gameUnverified;

  /// Code langue YouTube détecté par Sentinelle (ex : 'FR', 'EN', 'JA').
  /// Depuis L6 (12/10), la langue ne décide plus de la section du panneau
  /// (fin des seuils 0,90 FR / EN et 0,95) : elle sert à `video_language`.
  final String? youtubeLanguage;

  /// Clé `detected_language` BRUTE (18/10) : langue écrite par Sentinelle 2
  /// (un des 12 codes, ou absente). Distincte de [youtubeLanguage] (qui la
  /// lit en repli et sert au menu Scruteur) : elle passe AVANT
  /// `youtube_language` dans [langueProposee].
  final String? detectedLanguage;

  /// Clé `language_source` BRUTE : 'gemma' quand Gemma a décidé la langue
  /// (sinon les règles de Sentinelle 2). Sert à l'infobulle d'origine.
  final String? languageSource;

  /// P5 (L6) — état de la 2e passe (clé `revue_p5`, écrite à partir de
  /// P10) ; null quand elle est absente ou illisible.
  final AiRevueP5? revueP5;

  /// D3.2 — alias candidat proposé par l'assistant de rattachement borné
  /// (clé `alias_candidate` du jsonb ai_recommendation, fusionné par l'EF —
  /// aucune migration). Null quand le contenu a été rattaché trivialement ou
  /// n'a pas pu être rattaché.
  final AiAliasCandidate? aliasCandidate;

  /// §119 — jeu que Vision CHERCHAIT quand il a trouvé ce contenu (clés
  /// `target_game`, `search_language`, `found_via` écrites à l'insertion) :
  /// repère les recherches qui ramènent du hors-sujet. Null = inconnu
  /// (contenus d'avant §119, liens du Scruteur, suggestions des joueurs).
  final String? targetGame;
  final String? searchLanguage;

  /// 'search' (recherche générique) | 'trusted_channel' (chaîne de confiance).
  final String? foundVia;

  /// §123 : titre PROPOSÉ par Sentinelle pour toutes les plateformes (nettoyé
  /// avec les alias distants et les noms traduits ; domaine du site pour une
  /// page web). Null = analyse d'avant §123.
  final String? proposedTitle;

  /// §123 : version des règles de catégorie de l'analyse (null = avant
  /// §123). À partir de 2, « guides » sur une vidéo = « Patch & MoD » ;
  /// avant, c'était un « guide écrit » souvent mal attribué (bilibili).
  final int? categoryVersion;

  /// P10 L0c (choix 1196) : catégorie fine d'un avis `guides` de
  /// `category_v` 3 et plus (clé `categorie_fine` : 'patch' | 'mod', ou
  /// absente) ; lue telle quelle (texte), interprétée par la présélection.
  final String? categorieFine;

  /// Clé `patch_mod_hint` gardée brute (`{term, family}` de Sentinelle 2) :
  /// sa famille sert aux avis `category_v` 2, d'avant la séparation.
  final Map<String, dynamic>? patchModHint;

  /// Famille de [patchModHint] ('patch' | 'mod'), null si absente.
  String? get familleIndice => _rawString(patchModHint?['family']);

  /// §125 : nom de la chaîne (clés `youtube_channel` / `bili_channel` /
  /// `rutube_channel` écrites par Sentinelle) — retiré du titre
  /// d'insertion quand il en est détaché. Null = inconnu (page web…).
  final String? channelName;

  const AiRecommendation({
    required this.verdict,
    required this.confidence,
    this.hasConfidence = true,
    required this.reason,
    this.suggestedGame,
    this.suggestedCategory,
    this.youtubeViews,
    this.youtubeLikes,
    this.youtubeTitle,
    this.youtubePublishedAt,
    this.analyzedAt,
    this.needsGameCreation = false,
    this.gameUnverified = false,
    this.youtubeLanguage,
    this.detectedLanguage,
    this.languageSource,
    this.revueP5,
    this.aliasCandidate,
    this.targetGame,
    this.searchLanguage,
    this.foundVia,
    this.proposedTitle,
    this.categoryVersion,
    this.categorieFine,
    this.patchModHint,
    this.channelName,
  });

  /// Origines de [langueProposee] (infobulle du menu Sentinelle).
  static const String origineDeuxiemePasse = 'deuxieme_passe';
  static const String origineGemma = 'gemma';
  static const String origineSentinelle = 'sentinelle';

  /// Langue proposée pour l'insertion (menu Sentinelle, 18/10) : la
  /// première valeur reconnue parmi la langue entendue à la 2e passe
  /// (`revue_p5.langue_averee`), puis [detectedLanguage], puis
  /// [youtubeLanguage]. Correspondance EXACTE avec les 12 codes
  /// ([langueDes12]) : un code hors liste est ignoré au profit du suivant.
  /// Code canonique (majuscules) ou null.
  String? get langueProposee {
    for (final String? code in <String?>[
      revueP5?.langueAveree,
      detectedLanguage,
      youtubeLanguage,
    ]) {
      final String? langue = langueDes12(code);
      if (langue != null) return langue;
    }
    return null;
  }

  /// P10 L5 (choix 1423) — provenance serveur de [langueProposee] :
  /// `whisper` (2e passe), `analyse` (Sentinelle ou Scruteur), null sans
  /// proposition.
  String? get provenanceLangueProposee {
    if (langueDes12(revueP5?.langueAveree) != null) return kProvenanceWhisper;
    return langueProposee == null ? null : kProvenanceAnalyse;
  }

  /// Origine de [langueProposee] : [origineDeuxiemePasse], [origineGemma]
  /// (elle vient de [detectedLanguage] et `language_source` vaut 'gemma'),
  /// [origineSentinelle], ou null (aucune langue proposée).
  String? get origineLangueProposee {
    if (langueDes12(revueP5?.langueAveree) != null) {
      return origineDeuxiemePasse;
    }
    if (langueDes12(detectedLanguage) != null) {
      return languageSource == 'gemma' ? origineGemma : origineSentinelle;
    }
    if (langueDes12(youtubeLanguage) != null) return origineSentinelle;
    return null;
  }

  /// « 🔎 Vision cherchait : Raft · RU » (+ « · chaîne de confiance »), null
  /// si le jeu cherché est inconnu.
  String? get visionSearchLabel {
    final game = targetGame?.trim();
    if (game == null || game.isEmpty) return null;
    return '🔎 Vision cherchait : ${[
      game,
      ?searchLanguage,
      if (foundVia == 'trusted_channel') 'chaîne de confiance',
    ].join(' · ')}';
  }

  /// P10 §79 (choix 2200) : Sentinelle range la date sous la clé de la
  /// plateforme ; seule celle de YouTube était lue, et une page web, RUTUBE ou
  /// bilibili validés prenaient la date du jour.
  static DateTime? _datePublication(Map<String, dynamic> json) {
    for (final String cle in const <String>[
      'youtube_published_at',
      'rutube_published_at',
      'bili_published_at',
      'web_published_at',
    ]) {
      final Object? v = json[cle];
      final DateTime? d = v is String ? DateTime.tryParse(v) : null;
      if (d == null) continue;
      // Sans fuseau : lue en UTC, comme Check, jamais à l'heure du PC.
      return d.isUtc
          ? d
          : DateTime.utc(d.year, d.month, d.day, d.hour, d.minute, d.second);
    }
    return null;
  }

  factory AiRecommendation.fromJson(Map<String, dynamic> json) {
    // L7-DEC-07 : seul un nombre est une confiance lue (comme le cœur).
    final Object? confidence = json['confidence'];
    return AiRecommendation(
      verdict: AiVerdict.values.firstWhere(
        (e) => e.name == (json['verdict'] as String? ?? 'caution'),
        orElse: () => AiVerdict.caution,
      ),
      confidence: confidence is num ? confidence.toDouble() : 0.0,
      hasConfidence: confidence is num,
      // Chantier B (fix revue I-001) : les suggestions purgées au ban portent
      // leur motif dans `reject_reason` SANS clé `reason` ni verdict IA —
      // fallback pour que le board « Refusées » affiche le vrai motif au lieu
      // d'un tooltip vide. `reason` reste prioritaire quand il existe.
      reason: _parseReason(json),
      suggestedGame: json['suggested_game'] as String?,
      suggestedCategory: json['suggested_category'] as String?,
      youtubeViews: json['youtube_views'] as int?,
      youtubeLikes: json['youtube_likes'] as int?,
      youtubeTitle: json['youtube_title'] as String?,
      youtubePublishedAt: _datePublication(json),
      analyzedAt: DateTime.tryParse(json['analyzed_at'] as String? ?? ''),
      needsGameCreation: json['needs_game_creation'] as bool? ?? false,
      // L6 : seul `true` compte (comme `p5CandidateClassOf` du cœur).
      gameUnverified: json['game_unverified'] == true,
      // Langue détectée : Sentinelle utilise 'youtube_language', le Scruteur
      // utilise 'detected_language'. On lit les deux (youtube prioritaire)
      // pour qu'un même champ serve à video_language.
      youtubeLanguage:
          (json['youtube_language'] as String?) ?? (json['detected_language'] as String?),
      // 18/10 : clés brutes de Sentinelle 2, gardées à part (langue proposée
      // pour l'insertion et son origine) ; [youtubeLanguage] est inchangé.
      detectedLanguage: _rawString(json['detected_language']),
      languageSource: _rawString(json['language_source']),
      revueP5: AiRevueP5.tryParse(json['revue_p5']),
      // D3.2 — alias candidat (rattachement assisté) : lu depuis la clé
      // `alias_candidate` du jsonb. Entrées vides → null (défensif).
      aliasCandidate: _parseAliasCandidate(json['alias_candidate']),
      targetGame: json['target_game'] as String?,
      searchLanguage: json['search_language'] as String?,
      foundVia: json['found_via'] as String?,
      proposedTitle: json['proposed_title'] as String?,
      categoryVersion: (json['category_v'] as num?)?.toInt(),
      categorieFine: _rawString(json['categorie_fine']),
      patchModHint: json['patch_mod_hint'] is Map
          ? Map<String, dynamic>.from(json['patch_mod_hint'] as Map)
          : null,
      channelName: (json['youtube_channel'] ??
              json['bili_channel'] ??
              json['rutube_channel'])
          ?.toString(),
    );
  }

  /// Motif affiché : `reason` (analyse Sentinelle) en priorité ; à défaut
  /// `reject_reason` (purge au ban, chantier B — pas de verdict IA). Jamais
  /// null : chaîne vide si les deux clés sont absentes/vides.
  static String _parseReason(Map<String, dynamic> json) {
    final reason = json['reason'] as String?;
    if (reason != null && reason.isNotEmpty) return reason;
    return json['reject_reason'] as String? ?? '';
  }

  /// Valeur brute d'une clé texte ; null si elle est absente ou d'un autre
  /// type (lecture tolérante).
  static String? _rawString(Object? raw) => raw is String ? raw : null;

  /// Parse défensif de la clé `alias_candidate` du jsonb ai_recommendation :
  /// null si absente, mal formée, ou avec alias/game vides.
  static AiAliasCandidate? _parseAliasCandidate(Object? raw) {
    if (raw is! Map) return null;
    final candidate =
        AiAliasCandidate.fromJson(Map<String, dynamic>.from(raw));
    if (candidate.alias.isEmpty || candidate.game.isEmpty) return null;
    return candidate;
  }

  Map<String, dynamic> toJson() => {
        'verdict': verdict.name,
        // L7-DEC-07 : une confiance non lue reste absente (cache local).
        if (hasConfidence) 'confidence': confidence,
        'reason': reason,
        if (suggestedGame != null) 'suggested_game': suggestedGame,
        if (suggestedCategory != null) 'suggested_category': suggestedCategory,
        if (youtubeViews != null) 'youtube_views': youtubeViews,
        if (youtubeLikes != null) 'youtube_likes': youtubeLikes,
        if (youtubeTitle != null) 'youtube_title': youtubeTitle,
        if (youtubePublishedAt != null)
          'youtube_published_at': youtubePublishedAt!.toIso8601String(),
        if (analyzedAt != null) 'analyzed_at': analyzedAt!.toIso8601String(),
        if (needsGameCreation) 'needs_game_creation': true,
        if (gameUnverified) 'game_unverified': true,
        if (youtubeLanguage != null) 'youtube_language': youtubeLanguage,
        // Relues telles quelles par fromJson (cache local) : `youtube_language`
        // reste la première clé lue pour [youtubeLanguage].
        'detected_language': ?detectedLanguage,
        'language_source': ?languageSource,
        if (revueP5 != null) 'revue_p5': revueP5!.toJson(),
        if (aliasCandidate != null) 'alias_candidate': aliasCandidate!.toJson(),
        'target_game': ?targetGame,
        'search_language': ?searchLanguage,
        'found_via': ?foundVia,
        'proposed_title': ?proposedTitle,
        'category_v': ?categoryVersion,
        'categorie_fine': ?categorieFine,
        'patch_mod_hint': ?patchModHint,
        // Relu par fromJson (première clé lue) : copie locale seulement.
        'youtube_channel': ?channelName,
      };
}
