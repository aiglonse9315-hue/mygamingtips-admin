import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart' as ul;

import '../../core/i18n/app_languages.dart';
import '../../core/theme/colors.dart';
import '../../domain/categorie_preselection.dart';
import '../../domain/langue_insertion.dart';
import '../../domain/models/category.dart';
import '../../domain/models/game.dart';
import '../../domain/models/suggestion.dart';
import '../../domain/saisies_sentinelle.dart';
import '../../domain/sentinelle_sections.dart' show validableEnLot;
import '../../state/store_controller.dart';
import '../widgets/admin_data_table.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/stat_card.dart' show StatusBadge;
import '../widgets/suggestion_review_dialog.dart';

/// Écran Sentinelle : suggestions analysées par l'IA, réparties en 3
/// sections (règle de `domain/sentinelle_sections.dart`, lot L6 du 12/10).
///
/// 1. **99% sûr** (🟢) : verdict "recommended" + confiance > 0,95, toutes
///    plateformes et langues → bouton "1 clic". Sélection multiple possible
///    (checkbox) + boutons "Tout valider" et "Valider la sélection".
/// 2. **Attente 2ème passe** (🔵) : vidéos YouTube recommandées à 0,95 ou
///    moins, que la 2e passe de Sentinelle relira → mêmes possibilités que
///    « 99% sûr » (décision du propriétaire du 12/10) : "1 clic", sélection,
///    page, "Tout valider".
/// 3. **À vérifier** (🟡🔴) : tout le reste → l'admin vérifie le lien puis
///    ajoute manuellement ou rejette ; les « astuces courtes sans parole »
///    de la 2e passe en tête.
class SentinelleScreen extends StatefulWidget {
  const SentinelleScreen({super.key});

  @override
  State<SentinelleScreen> createState() => _SentinelleScreenState();
}

class _SentinelleScreenState extends State<SentinelleScreen> {
  /// IDs des suggestions sélectionnées (section 99% sûr).
  final Set<String> _selected = <String>{};

  /// IDs des suggestions sélectionnées (section « Attente 2ème passe » —
  /// décision du propriétaire du 12/10 : mêmes possibilités que « 99% sûr »,
  /// sélection, page et « Tout valider »).
  final Set<String> _awaitingSelected = <String>{};

  /// Section qui a lancé la validation en lot en cours (sa progression
  /// « X / N » s'affiche dans SON en-tête) ; null hors lot.
  _ValidateSection? _batchSection;

  /// Référence au store capturée SANS écoute au premier frame — nécessaire
  /// pour arrêter le polling dans [dispose] (où context.read n'est plus
  /// valide).
  StoreController? _storeRef;

  /// Modifications pas encore validées : tenues par le contrôleur et gardées
  /// dans ce navigateur (12/12/2026 — l'écran est détruit à chaque changement
  /// de menu).
  late final SaisiesSentinelle _saisies;

  void _enregistrer() =>
      context.read<StoreController>().enregistrerSaisiesSentinelle();

  @override
  void initState() {
    super.initState();
    _saisies = context.read<StoreController>().saisiesSentinelle;
    // F2 / AC3-AC4 (chantier Sentinelle) : démarre le polling léger du
    // board « Analyses en cours » tant que ce menu est ouvert (le shell
    // reconstruit l'écran à chaque changement de route → dispose garanti
    // à la sortie). Post-frame : context.read exige un arbre monté.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _storeRef = context.read<StoreController>();
      _storeRef!.startAnalyzingPolling();
    });
  }

  @override
  void dispose() {
    // Symétrique du start : si le post-frame n'a pas encore couru (dispose
    // immédiat), _storeRef est null et le polling n'a jamais démarré —
    // stopAnalyzingPolling est de toute façon idempotent.
    _storeRef?.stopAnalyzingPolling();
    super.dispose();
  }

  /// Validation EN LOT en cours (correctif 27/08/2026, appel EF groupé
  /// `suggestions/accept-batch`) : boutons « Tout valider » / « Valider
  /// sélection » désactivés et progression « X / N » affichée.
  bool _batchValidating = false;

  /// Progression de la validation en lot : validés / total.
  int _batchDone = 0;
  int _batchTotal = 0;

  /// Rejet EN LOT en cours (28/08/2026, appel EF groupé
  /// `suggestions/reject-batch`) : boutons « Tout supprimer » / « Rejeter la
  /// sélection » remplacés par la progression « X / N », tableau figé.
  bool _batchRejecting = false;

  /// Progression du rejet en lot : rejetés / total.
  int _batchRejectDone = 0;
  int _batchRejectTotal = 0;

  /// Section dont « Supprimer sélection » a lancé le rejet en lot en cours
  /// (progression dans SON en-tête) ; null : « À vérifier », ou hors lot.
  _ValidateSection? _rejectingSection;

  /// IDs des suggestions sélectionnées (section À vérifier).
  final Set<String> _toVerifySelected = <String>{};

  /// IDs des suggestions sélectionnées (section Jeux à créer).
  final Set<String> _gtcSelected = <String>{};

  /// Jeux modifiés par l'admin dans la colonne « Jeu IA » (section 99% sûr).
  /// Key = ID de suggestion, value = nom du jeu choisi dans le dropdown.
  /// Absent de la map = l'admin n'a pas changé le jeu proposé par l'IA
  /// (comportement historique conservé).
  Map<String, String> get _editedGames => _saisies.jeux;

  /// Enregistre le jeu choisi par l'admin pour une suggestion « 99% sûr ».
  void _setEditedGame(String suggestionId, String game) {
    setState(() {
      _editedGames[suggestionId] = game;
    });
    _enregistrer();
  }

  /// Catégories modifiées par l'admin dans la colonne « Catégorie »
  /// (section 99% sûr).
  /// Key = ID de suggestion, value = catégorie choisie dans le dropdown
  /// ('video' | 'guides' | 'mods' | 'links'). Absent de la map = l'admin n'a pas
  /// changé la présélection intelligente (voir [_smartCategoryFor]).
  Map<String, String> get _editedCategories => _saisies.categories;

  /// Enregistre la catégorie choisie par l'admin pour une suggestion
  /// « 99% sûr ».
  void _setEditedCategory(String suggestionId, String category) {
    setState(() {
      _editedCategories[suggestionId] = category;
    });
    _enregistrer();
  }

  /// Noms de jeu modifiés par l'admin dans la colonne « Jeu suggéré »
  /// (section « Jeux à créer »). Key = ID de suggestion, value = nom saisi.
  /// Absent de la map = l'admin n'a pas retouché la proposition de l'IA.
  Map<String, String> get _gtcEditedGames => _saisies.jeuxACreer;

  /// Enregistre le nom de jeu saisi par l'admin pour une suggestion
  /// « Jeux à créer ». Pas de setState : le TextField gère son propre
  /// affichage (évite un rebuild complet de l'écran à chaque frappe).
  void _setGtcEditedGame(String suggestionId, String game) {
    _gtcEditedGames[suggestionId] = game;
    _enregistrer();
  }

  /// Titres pour insertion modifiés par l'admin dans la colonne « Titre
  /// pour insertion » (section 99% sûr). Key = ID de suggestion, value =
  /// titre saisi. Absent de la map = l'admin n'a pas retouché le titre
  /// calculé (voir [StoreController.titleForInsertion]).
  Map<String, String> get _editedTitles => _saisies.titres;

  /// Enregistre le titre saisi par l'admin pour une suggestion « 99% sûr ».
  /// Pas de setState : le TextField gère son propre affichage (évite un
  /// rebuild complet de l'écran à chaque frappe).
  void _setEditedTitle(String suggestionId, String title) {
    _editedTitles[suggestionId] = title;
    _enregistrer();
  }

  /// Titres pour insertion modifiés par l'admin dans la section
  /// « À vérifier » (I-003 / R3, revue chantier Sentinelle). Key = ID de
  /// suggestion, value = titre saisi. Source de vérité remontée par
  /// [_ToVerifyTable] : la saisie survit à la purge des contrôleurs
  /// orphelins (I-002) et le texte affiché reste celui transmis au dialogue
  /// « Ajouter manuellement ».
  Map<String, String> get _toVerifyEditedTitles => _saisies.titresAVerifier;

  /// Enregistre le titre saisi par l'admin pour une suggestion
  /// « À vérifier ». Pas de setState : le TextField gère son propre état.
  void _setToVerifyEditedTitle(String suggestionId, String title) {
    _toVerifyEditedTitles[suggestionId] = title;
    _enregistrer();
  }

  /// D3.3 — Alias candidats DÉCOCHÉS par l'admin (key = suggestion ID).
  /// Un alias candidat est COCHÉ PAR DÉFAUT (créé à la validation) tant que
  /// l'admin ne l'a pas décoché — décoché = jamais créé (décision §70.7 :
  /// zéro alias anarchique). Source de vérité remontée par les cases
  /// d'alias candidat des boards (sous le jeu depuis le 18/10 ; pattern
  /// editedTitles).
  Set<String> get _aliasCandidateUnchecked => _saisies.aliasDecoches;

  /// Enregistre le choix de l'admin sur la case « Ajouter cet alias à la
  /// base à la validation ». setState : l'icône de la case dépend de cet
  /// état (contrairement aux TextField autonomes).
  void _setAliasCandidateChecked(String suggestionId, bool checked) {
    setState(() {
      if (checked) {
        _aliasCandidateUnchecked.remove(suggestionId);
      } else {
        _aliasCandidateUnchecked.add(suggestionId);
      }
    });
    _enregistrer();
  }

  /// Vrai si l'alias candidat de [s] doit être créé à la validation :
  /// candidat présent ET case non décochée (défaut = cochée).
  bool _isAliasCandidateChecked(Suggestion s) =>
      s.aiRecommendation?.aliasCandidate != null &&
      !_aliasCandidateUnchecked.contains(s.id);

  /// 18/10 — langues choisies par l'admin dans la colonne « Langue pour
  /// insertion (modifiable) » (key = suggestion ID). Une clé PRÉSENTE = choix
  /// de l'admin, la valeur null = « Aucune » (rien n'est envoyé) ; une clé
  /// absente = la proposition de l'analyse
  /// ([AiRecommendation.langueProposee]). Partagée par « 99% sûr »,
  /// « Attente 2ème passe », « À vérifier » et « Jeux à créer » (ids
  /// uniques).
  Map<String, String?> get _languesChoisies => _saisies.langues;

  /// Enregistre la langue choisie par l'admin ([code] null = « Aucune »).
  /// setState : la valeur affichée de la liste dépend de cet état.
  void _setLangueChoisie(String suggestionId, String? code) {
    setState(() {
      _languesChoisies[suggestionId] = code;
    });
    _enregistrer();
  }

  /// Titres pour insertion modifiés par l'admin (section « Jeux à créer »).
  /// Key = ID de suggestion, value = titre saisi. Absent de la map = titre
  /// calculé conservé.
  Map<String, String> get _gtcEditedTitles => _saisies.titresACreer;

  /// Enregistre le titre saisi par l'admin pour une suggestion
  /// « Jeux à créer ». Pas de setState : le TextField gère son propre état.
  void _setGtcEditedTitle(String suggestionId, String title) {
    _gtcEditedTitles[suggestionId] = title;
    _enregistrer();
  }

  /// Catégories modifiées par l'admin dans la colonne « Catégorie »
  /// (section « Jeux à créer »). Key = ID de suggestion, value =
  /// 'video' | 'guides' | 'mods' | 'links'. Absent de la map = présélection
  /// intelligente (voir [_smartCategoryFor]).
  Map<String, String> get _gtcEditedCategories => _saisies.categoriesACreer;

  /// Enregistre la catégorie choisie par l'admin pour une suggestion
  /// « Jeux à créer ».
  void _setGtcEditedCategory(String suggestionId, String category) {
    setState(() {
      _gtcEditedCategories[suggestionId] = category;
    });
    _enregistrer();
  }

  void _toggleGtcSelect(String id) {
    setState(() {
      if (_gtcSelected.contains(id)) {
        _gtcSelected.remove(id);
      } else {
        _gtcSelected.add(id);
      }
    });
  }

  void _selectAllGtc(List<Suggestion> gtc) {
    setState(() {
      if (_gtcSelected.length == gtc.length) {
        _gtcSelected.clear();
      } else {
        _gtcSelected.clear();
        _gtcSelected.addAll(gtc.map((s) => s.id));
      }
    });
  }

  /// Coche / décoche la ligne [id] dans [selection] (« 99% sûr » ou
  /// « Attente 2ème passe »).
  void _toggleIn(Set<String> selection, String id) {
    setState(() {
      if (!selection.remove(id)) selection.add(id);
    });
  }

  /// Toutes les lignes de [items] sont-elles cochées dans [selection] ?
  static bool _allSelected(Set<String> selection, List<Suggestion> items) =>
      items.isNotEmpty && items.every((s) => selection.contains(s.id));

  /// « Tout sélectionner / Tout désélectionner » (toutes les pages) d'une
  /// section.
  void _selectAllIn(Set<String> selection, List<Suggestion> items) {
    setState(() {
      final bool all = _allSelected(selection, items);
      selection.clear();
      if (!all) selection.addAll(items.map((s) => s.id));
    });
  }

  /// Sélectionne / désélectionne UNIQUEMENT les lignes de la page affichée
  /// d'une section (case d'en-tête de la colonne de sélection dans
  /// [_TrustedTable]). Contrairement à [_selectAllIn] qui couvre toutes les
  /// pages, les sélections faites sur les autres pages sont conservées.
  void _togglePageIn(
    Set<String> selection,
    List<String> pageIds,
    bool selectAll,
  ) {
    setState(() {
      if (selectAll) {
        selection.addAll(pageIds);
      } else {
        selection.removeAll(pageIds);
      }
    });
  }

  void _toggleVerifySelect(String id) {
    setState(() {
      if (_toVerifySelected.contains(id)) {
        _toVerifySelected.remove(id);
      } else {
        _toVerifySelected.add(id);
      }
    });
  }

  void _selectAllToVerify(List<Suggestion> toVerify) {
    setState(() {
      if (_toVerifySelected.length == toVerify.length) {
        _toVerifySelected.clear();
      } else {
        _toVerifySelected.clear();
        _toVerifySelected.addAll(toVerify.map((s) => s.id));
      }
    });
  }

  /// Débloque les suggestions stuck en "Analyse en cours" (> 10 min sans
  /// verdict — bot crashé/arrêté en pleine analyse). Elles redeviennent
  /// "nouvelles" dans le menu Suggestions et seront reprises par le bot.
  Future<void> _unlockStuck(BuildContext context, StoreController store) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Débloquer les analyses'),
        content: const Text(
          'Les suggestions en "Analyse en cours" depuis plus de 10 minutes '
          'sans verdict seront réinitialisées. Elles reviendront dans le menu '
          'Suggestions et seront reprises par le prochain cycle du bot.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Débloquer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final unlocked = await store.unlockStuckSuggestions();
    // Nettoyage (12/10) : c'est le contexte REÇU qui sert ensuite.
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          unlocked > 0
              ? '✅ $unlocked suggestion(s) débloquée(s)'
              : 'Aucune suggestion bloquée à débloquer.',
        ),
      ),
    );
  }

  /// Rejette toutes les suggestions "À vérifier" (ou seulement les sélectionnées).
  ///
  /// Correctif 28/08/2026 : passe par [StoreController.rejectSentinelleBatch]
  /// (1 appel EF par chunk de 100 + UNE sync finale) au lieu de N appels
  /// unitaires — même rapidité que le « Tout valider » (27/08/2026).
  Future<void> _rejectAllToVerify(List<Suggestion> toVerify) async {
    final toReject = _toVerifySelected.isNotEmpty
        ? toVerify.where((s) => _toVerifySelected.contains(s.id)).toList()
        : toVerify;
    await _runRejectBatch(toReject);
  }

  /// Valide toutes les suggestions d'une section (« 99% sûr » ou
  /// « Attente 2ème passe ») en une fois.
  ///
  /// Chaque suggestion est rattachée au jeu sélectionné dans la colonne
  /// « Jeu IA » (jeu édité par l'admin s'il y en a un, sinon celui de l'IA)
  /// et à la catégorie effective de la colonne « Catégorie » (choix de
  /// l'admin s'il y en a un, sinon la présélection intelligente, voir
  /// [_smartCategoryFor]).
  ///
  /// Correctif 27/08/2026 : passe par [StoreController.acceptSentinelleBatch]
  /// (1 appel EF par chunk de 100 + UNE sync finale) au lieu de N appels
  /// unitaires + N resyncs complets (~3 s/item → quasi-instantané).
  Future<void> _validateAll(
    _ValidateSection section,
    List<Suggestion> items,
  ) async {
    await _runBatch(section, items);
  }

  /// Valide uniquement les suggestions cochées d'une section.
  ///
  /// Comme [_validateAll], chaque suggestion utilise le jeu choisi par l'admin
  /// dans la colonne « Jeu IA » et la catégorie de la colonne « Catégorie »
  /// s'ils ont été modifiés.
  Future<void> _validateSelected(
    _ValidateSection section,
    List<Suggestion> items,
  ) async {
    final Set<String> selection = _selectionOf(section);
    final selected = items.where((s) => selection.contains(s.id)).toList();
    await _runBatch(section, selected);
  }

  /// Sélection d'une section validable en lot.
  Set<String> _selectionOf(_ValidateSection section) => switch (section) {
    _ValidateSection.sure => _selected,
    _ValidateSection.awaiting => _awaitingSelected,
  };

  /// Exécute la validation EN LOT d'un ensemble de suggestions (« 99% sûr »
  /// ou « Attente 2ème passe »).
  ///
  /// Les overrides (jeu / catégorie) sont RÉSOLUS AVANT l'appel, avec la
  /// même logique que le « 1 clic » unitaire : le jeu édité par l'admin
  /// prime sur celui de l'IA, et la catégorie est celle affichée dans le
  /// dropdown (voir [_smartCategoryFor] — la catégorie vue par l'admin est
  /// exactement celle qui sera insérée).
  ///
  /// Pendant l'opération : [_batchValidating] désactive les boutons et la
  /// progression « X / N » est affichée. À la fin (quel que soit le résultat)
  /// : la sélection est vidée et les overrides des lignes qui ont DISPARU de
  /// la liste sont purgés — les overrides des lignes restaurées après un
  /// échec partiel sont conservés pour permettre une nouvelle tentative.
  Future<void> _runBatch(
    _ValidateSection section,
    List<Suggestion> items,
  ) async {
    if (items.isEmpty || _batchValidating) return;
    final store = context.read<StoreController>();

    final gameOverrides = <String, String>{};
    final categoryOverrides = <String, String>{};
    final titleOverrides = <String, String>{};
    // D3.3/D3.4 — ids des suggestions dont l'alias candidat est COCHÉ
    // (défaut) : l'alias sera créé en best-effort après validation.
    final aliasCandidateCheckedIds = <String>{};
    // 18/10 — langue effective de chaque ligne (choix de l'admin, sinon
    // proposition) : celle affichée dans « Langue pour insertion ».
    final videoLanguages = <String, String?>{};
    for (final s in items) {
      final g = _editedGames[s.id];
      if (g != null && g.trim().isNotEmpty) gameOverrides[s.id] = g;
      categoryOverrides[s.id] = _smartCategoryFor(
        s,
        _editedCategories[s.id],
        modOuvert: store.categorieModOuverte,
      );
      final t = _editedTitles[s.id];
      if (t != null && t.trim().isNotEmpty) titleOverrides[s.id] = t;
      if (_isAliasCandidateChecked(s)) aliasCandidateCheckedIds.add(s.id);
      videoLanguages[s.id] = _langueEffective(s, _languesChoisies);
    }

    setState(() {
      _batchValidating = true;
      _batchSection = section;
      _batchDone = 0;
      _batchTotal = items.length;
    });
    try {
      await store.acceptSentinelleBatch(
        items,
        gameOverrides: gameOverrides,
        categoryOverrides: categoryOverrides,
        titleOverrides: titleOverrides,
        aliasCandidateCheckedIds: aliasCandidateCheckedIds,
        videoLanguages: videoLanguages,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _batchDone = done;
            _batchTotal = total;
          });
        },
      );
    } finally {
      if (mounted) {
        // Ids encore présents après la sync finale = échecs restaurés :
        // on CONSERVE leurs overrides pour la tentative suivante.
        final remaining = <String>{
          for (final s in store.sentinelleSuggestions) s.id,
          // Langues choisies dans « Jeux à créer » : même table.
          for (final s in store.gamesToCreate) s.id,
        };
        setState(() {
          _batchValidating = false;
          _batchSection = null;
          _batchDone = 0;
          _batchTotal = 0;
          // Sélection de la section du lot vidée ; dans l'autre, seuls les
          // ids disparus (validés) sont retirés.
          _selectionOf(section).clear();
          _selected.removeWhere((id) => !remaining.contains(id));
          _awaitingSelected.removeWhere((id) => !remaining.contains(id));
          _editedGames.removeWhere((id, _) => !remaining.contains(id));
          _editedCategories.removeWhere((id, _) => !remaining.contains(id));
          _editedTitles.removeWhere((id, _) => !remaining.contains(id));
          _aliasCandidateUnchecked.removeWhere((id) => !remaining.contains(id));
          _languesChoisies.removeWhere((id, _) => !remaining.contains(id));
        });
        _enregistrer();
      }
    }
  }

  /// Exécute le rejet EN LOT d'un ensemble de suggestions « À vérifier »
  /// (28/08/2026 — miroir de [_runBatch] pour le « Tout supprimer »).
  ///
  /// Pendant l'opération : [_batchRejecting] remplace les boutons par la
  /// progression « X / N » (tableau figé). À la fin (quel que soit le
  /// résultat) : la sélection est vidée ; les lignes en échec ont été
  /// restaurées par le store (rollback partiel) et restent visibles.
  ///
  /// [section] = lot lancé depuis « Attente 2ème passe » (21/11/2026) ou
  /// « 99% sûr » (12/12/2026) : même route, même effet (status 'rejected',
  /// lien gardé dans l'anti-doublons) ; c'est alors SA sélection qui est vidée.
  Future<void> _runRejectBatch(
    List<Suggestion> items, {
    _ValidateSection? section,
  }) async {
    if (items.isEmpty || _batchRejecting || _batchValidating) return;
    final store = context.read<StoreController>();

    setState(() {
      _batchRejecting = true;
      _rejectingSection = section;
      _batchRejectDone = 0;
      _batchRejectTotal = items.length;
    });
    try {
      await store.rejectSentinelleBatch(
        items,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _batchRejectDone = done;
            _batchRejectTotal = total;
          });
        },
      );
    } finally {
      if (mounted) {
        // Ids encore présents après la sync finale = échecs restaurés :
        // leurs overrides de titre sont CONSERVÉS (le texte affiché reste
        // celui qui sera transmis au dialogue) ; ceux des lignes disparues
        // sont purgés — miroir de [_runBatch] (I-003).
        final remaining = store.sentinelleToVerify.map((s) => s.id).toSet();
        setState(() {
          _batchRejecting = false;
          _rejectingSection = null;
          _batchRejectDone = 0;
          _batchRejectTotal = 0;
          (section == null ? _toVerifySelected : _selectionOf(section))
              .clear();
          _toVerifyEditedTitles.removeWhere(
            (id, _) => !remaining.contains(id),
          );
        });
        _enregistrer();
      }
    }
  }

  /// Boutons d'en-tête d'une section validable en lot (« 99% sûr » et,
  /// depuis la décision du propriétaire du 12/10, « Attente 2ème passe ») :
  /// « Tout sélectionner », « Valider sélection (N) » et « Tout valider » —
  /// remplacé par la progression « X / N » dans la section qui a lancé le
  /// lot. Pendant un lot (validation ou rejet), les boutons des deux
  /// sections sont désactivés (tableau figé).
  /// Relecture (F1) : boutons d'en-tête dans un [Wrap] aligné à droite —
  /// ils passent à la ligne au lieu de déborder (et d'être coupés) sur un
  /// écran de 1 366 à 1 440 px.
  Widget _actionsWrap(List<Widget> actions) => Expanded(
    child: Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 8,
      children: actions,
    ),
  );

  /// Progression « Validation en cours… X / N » d'un lot (« Suppression en
  /// cours… » pour un rejet en lot, [reject]).
  Widget _batchProgress(Color color, {bool reject = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      ),
      const SizedBox(width: 8),
      Text(
        reject
            ? 'Suppression en cours… $_batchRejectDone / $_batchRejectTotal'
            : 'Validation en cours… $_batchDone / $_batchTotal',
        style: TextStyle(fontSize: 12, color: color),
      ),
    ],
  );

  List<Widget> _validateActions(
    BuildContext context,
    _ValidateSection section,
    List<Suggestion> items,
  ) {
    final Set<String> selection = _selectionOf(section);
    final bool awaiting = section == _ValidateSection.awaiting;
    final Color color = awaiting ? AppColors.categoryLink : AppColors.neonGreen;
    final bool batchHere = _batchValidating && _batchSection == section;
    final bool rejectHere = _batchRejecting && _rejectingSection == section;
    if (items.isEmpty) {
      // Relecture (F5) : le lot retire ses lignes tout de suite (retrait
      // optimiste) — la section peut se vider, la progression reste.
      return <Widget>[
        if (batchHere) _batchProgress(color),
        if (rejectHere) _batchProgress(color, reject: true),
      ];
    }
    final bool all = _allSelected(selection, items);
    final int selectedCount = items
        .where((s) => selection.contains(s.id))
        .length;
    final String what = awaiting ? '« Attente 2ème passe »' : '"99% sûr"';
    // P10 L5 (choix 1425) : le lot ne prend que les lignes validables.
    final int validables = items.where(validableEnLot).length;
    final int selectedValidables = items
        .where((s) => selection.contains(s.id) && validableEnLot(s))
        .length;
    String resteNote(int n, int total) => n == total
        ? ''
        : ' ${total - n} ligne(s) resteront (non recommandée, jeu à créer ou '
            'jeu non vérifié) : à valider une par une.';
    // Relecture (F2) : une phrase à part, en fin de message.
    final String howNote = awaiting
        ? ' Elles n\'attendront pas la 2e passe de Sentinelle.'
        : '';
    return <Widget>[
      // Checkbox "Tout sélectionner / Tout désélectionner" (toutes pages).
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: InkWell(
          onTap: () => _selectAllIn(selection, items),
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  all
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 18,
                  color: all ? color : null,
                ),
                const SizedBox(width: 4),
                Text(
                  all ? 'Tout désélectionner' : 'Tout sélectionner',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
      // Bouton : valider la sélection
      if (selectedCount > 0 && !_batchValidating && !_batchRejecting)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton.icon(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ConfirmDialog(
                title: 'Valider $selectedValidables suggestion(s) ?',
                message:
                    'Les $selectedValidables suggestion(s) sélectionnée(s) '
                    'seront implémentées automatiquement avec le jeu '
                    'choisi dans la colonne « Jeu IA » et la catégorie '
                    'choisie dans la colonne « Catégorie » (ou leurs '
                    'valeurs intelligentes par défaut).$howNote'
                    '${resteNote(selectedValidables, selectedCount)}',
                confirmLabel: 'Valider la sélection',
                onConfirm: () => _validateSelected(section, items),
              ),
            ),
            icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
            label: Text('Valider sélection ($selectedCount)'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.neonCyan,
              foregroundColor: Colors.black,
            ),
          ),
        ),
      // Demandes du propriétaire (21/11/2026 « Attente 2ème passe »,
      // 12/12/2026 « 99% sûr ») : supprimer la sélection de la section —
      // même rejet en lot que « À vérifier ».
      if (selectedCount > 0 && !_batchValidating && !_batchRejecting)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton.icon(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ConfirmDialog(
                title: 'Supprimer $selectedCount suggestion(s) ?',
                message:
                    'Les $selectedCount suggestion(s) sélectionnée(s) seront '
                    'rejetées : elles quittent le panneau et leur lien reste '
                    'dans l\'anti-doublons (Vision ne les reproposera pas).',
                confirmLabel: 'Supprimer la sélection',
                destructive: true,
                onConfirm: () => _runRejectBatch(
                  items.where((s) => selection.contains(s.id)).toList(),
                  section: section,
                ),
              ),
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: Text('Supprimer sélection ($selectedCount)'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.categoryVideo,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      // Bouton : tout valider (remplacé par la progression « X / N » dans
      // la section qui a lancé le lot).
      if (batchHere)
        _batchProgress(color)
      else if (rejectHere)
        _batchProgress(color, reject: true)
      else
        FilledButton.icon(
          // Désactivé pendant un lot (rejet, ou validation de l'autre
          // section : tableau figé).
          onPressed: _batchRejecting || _batchValidating
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (_) => ConfirmDialog(
                    title: 'Valider toutes les suggestions ($validables) ?',
                    message:
                        'Les $validables suggestions $what seront '
                        'implémentées automatiquement avec le jeu choisi '
                        'dans la colonne « Jeu IA » et la catégorie choisie '
                        'dans la colonne « Catégorie » (ou leurs valeurs '
                        'intelligentes par défaut).$howNote'
                        '${resteNote(validables, items.length)}',
                    confirmLabel: 'Tout valider',
                    onConfirm: () => _validateAll(section, items),
                  ),
                ),
          icon: const Icon(Icons.done_all_rounded, size: 16),
          label: const Text('Tout valider'),
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.black,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final StoreController store = context.watch<StoreController>();
    final analyzing = store.sentinelleAnalyzing;
    final trusted = store.sentinelleTrusted;
    final awaiting = store.sentinelleAwaitingSecondPass;
    final toVerify = store.sentinelleToVerify;
    final gamesToCreate = store.gamesToCreate;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.neonCyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.smart_toy_rounded,
                  color: AppColors.neonCyan,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'Sentinelle — Analyses IA',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 12),
              Text(
                '${analyzing.length + trusted.length + awaiting.length + toVerify.length} suggestion(s)',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Suggestions en cours d\'analyse et analysées par l\'IA. '
            'L\'admin valide ou rejette — l\'IA ne décide jamais seule.',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          const SizedBox(height: 24),

          // Section 0 : Analyse en cours (Sentinelle travaille)
          Row(
            children: [
              _SectionHeader(
                icon: Icons.hourglass_top_rounded,
                color: AppColors.neonCyan,
                title: 'Analyse en cours',
                count: analyzing.length,
              ),
              const Spacer(),
              // Bouton "Débloquer" : reset les suggestions stuck (> 10 min
              // sans verdict). Elles redeviennent "nouvelles" dans Suggestions.
              if (analyzing.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => _unlockStuck(context, store),
                  icon: const Icon(Icons.lock_open_rounded, size: 16),
                  label: const Text('Débloquer les analyses bloquées'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.neonCyan,
                    side: const BorderSide(color: AppColors.neonCyan),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (analyzing.isEmpty)
            const _EmptyHint(text: 'Aucune analyse en cours.')
          else
            RepaintBoundary(child: _AnalyzingTable(suggestions: analyzing)),

          const SizedBox(height: 32),

          // Section 1 : 99% sûr (implémentable en 1 clic)
          Row(
            children: [
              _SectionHeader(
                icon: Icons.verified_rounded,
                color: AppColors.neonGreen,
                title: '99% sûr — Implémentable en 1 clic',
                count: trusted.length,
              ),
              const SizedBox(width: 12),
              _actionsWrap(
                _validateActions(context, _ValidateSection.sure, trusted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (trusted.isEmpty)
            const _EmptyHint(
              text: 'Aucune suggestion à haute confiance pour le moment.',
            )
          else
            RepaintBoundary(
              child: _TrustedTable(
                key: const ValueKey<String>('tableau_99_sur'),
                suggestions: trusted,
                selectedIds: _selected,
                onToggle: (String id) => _toggleIn(_selected, id),
                onTogglePageSelection: (List<String> ids, bool all) =>
                    _togglePageIn(_selected, ids, all),
                editedGames: _editedGames,
                onGameChanged: _setEditedGame,
                editedCategories: _editedCategories,
                onCategoryChanged: _setEditedCategory,
                editedTitles: _editedTitles,
                onTitleChanged: _setEditedTitle,
                aliasUncheckedIds: _aliasCandidateUnchecked,
                onAliasCandidateChanged: _setAliasCandidateChecked,
                languesChoisies: _languesChoisies,
                onLangueChanged: _setLangueChoisie,
              ),
            ),

          const SizedBox(height: 32),

          // Section 1 bis (P5, lot L6) : Attente 2ème passe — recommandés
          // YouTube ≤ 0,95 que la 2e passe de Sentinelle relira. Décision
          // du propriétaire du 12/10 : mêmes possibilités que « 99% sûr »
          // (cases, case de la page, « Tout sélectionner », « Valider
          // sélection », « Tout valider »). Les réglages de jeu, de catégorie
          // et de titre sont partagés avec « 99% sûr » (clés = id de
          // suggestion, uniques).
          Row(
            children: [
              _SectionHeader(
                icon: Icons.pending_actions_rounded,
                color: AppColors.categoryLink,
                title: 'Attente 2ème passe',
                count: awaiting.length,
              ),
              const SizedBox(width: 12),
              _actionsWrap(
                _validateActions(
                  context,
                  _ValidateSection.awaiting,
                  awaiting,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Recommandés YouTube à 95 % ou moins (toutes langues) : la 2e '
            'passe de Sentinelle relira le texte de la vidéo — 97 % → « 99% '
            'sûr », sinon → « À vérifier ». Tant qu\'elle tourne à blanc dans '
            'Vision2, rien ne quitte cette section tout seul : validation à '
            'l\'unité (« 1 clic »), par sélection ou « Tout valider ».',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          const SizedBox(height: 12),
          if (awaiting.isEmpty)
            const _EmptyHint(
              text: 'Aucun recommandé en attente de la 2e passe.',
            )
          else
            RepaintBoundary(
              child: _TrustedTable(
                key: const ValueKey<String>('tableau_attente_2e_passe'),
                suggestions: awaiting,
                selectedIds: _awaitingSelected,
                onToggle: (String id) => _toggleIn(_awaitingSelected, id),
                onTogglePageSelection: (List<String> ids, bool all) =>
                    _togglePageIn(_awaitingSelected, ids, all),
                accent: AppColors.categoryLink,
                confidenceIcon: Icons.pending_rounded,
                editedGames: _editedGames,
                onGameChanged: _setEditedGame,
                editedCategories: _editedCategories,
                onCategoryChanged: _setEditedCategory,
                editedTitles: _editedTitles,
                onTitleChanged: _setEditedTitle,
                aliasUncheckedIds: _aliasCandidateUnchecked,
                onAliasCandidateChanged: _setAliasCandidateChecked,
                languesChoisies: _languesChoisies,
                onLangueChanged: _setLangueChoisie,
              ),
            ),

          const SizedBox(height: 32),

          // Section 2 : À vérifier
          Row(
            children: [
              _SectionHeader(
                icon: Icons.visibility_rounded,
                color: AppColors.categoryVideo,
                title: 'À vérifier',
                count: toVerify.length,
              ),
              const Spacer(),
              if (toVerify.isNotEmpty) ...[
                // Checkbox tout sélectionner (À vérifier).
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: InkWell(
                    onTap: () => _selectAllToVerify(toVerify),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _toVerifySelected.length == toVerify.length
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 18,
                            color: _toVerifySelected.length == toVerify.length
                                ? AppColors.categoryVideo
                                : null,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _toVerifySelected.length == toVerify.length
                                ? 'Tout désélectionner'
                                : 'Tout sélectionner',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Bouton : rejeter la sélection (ou tout si rien de sélectionné).
                // Masqué pendant un rejet en lot, désactivé pendant une
                // validation en lot (tableau figé).
                if (_toVerifySelected.isNotEmpty && !_batchRejecting)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilledButton.icon(
                      onPressed: _batchValidating
                          ? null
                          : () => showDialog<void>(
                              context: context,
                              builder: (_) => ConfirmDialog(
                                title:
                                    'Rejeter ${_toVerifySelected.length} suggestion(s) ?',
                                message:
                                    'Les ${_toVerifySelected.length} suggestion(s) sélectionnée(s) seront rejetées.',
                                confirmLabel: 'Rejeter la sélection',
                                destructive: true,
                                onConfirm: () => _rejectAllToVerify(toVerify),
                              ),
                            ),
                      icon: const Icon(Icons.cancel_outlined, size: 16),
                      label: Text(
                        'Rejeter sélection (${_toVerifySelected.length})',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.black,
                      ),
                    ),
                  ),
                // Bouton : tout supprimer (rejet EN LOT, 28/08/2026) —
                // remplacé par la progression « X / N » pendant l'opération,
                // désactivé pendant une validation en lot (tableau figé).
                if (_batchRejecting && _rejectingSection == null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.categoryVideo,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Suppression en cours… $_batchRejectDone / $_batchRejectTotal',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.categoryVideo,
                        ),
                      ),
                    ],
                  )
                else
                  FilledButton.icon(
                    onPressed: _batchValidating || _batchRejecting
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            builder: (_) => ConfirmDialog(
                              title:
                                  'Supprimer toutes les suggestions (${toVerify.length}) ?',
                              message:
                                  'Les ${toVerify.length} suggestions "À vérifier" '
                                  'seront définitivement rejetées (action de masse '
                                  'irréversible depuis cet écran).',
                              confirmLabel: 'Tout supprimer',
                              destructive: true,
                              onConfirm: () => _rejectAllToVerify(toVerify),
                            ),
                          ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 16),
                    label: const Text('Tout supprimer'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.categoryVideo,
                      foregroundColor: Colors.white,
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (toVerify.isEmpty)
            const _EmptyHint(text: 'Aucune suggestion à vérifier. 🎉')
          else
            RepaintBoundary(
              child: _ToVerifyTable(
                suggestions: toVerify,
                editedTitles: _toVerifyEditedTitles,
                onTitleChanged: _setToVerifyEditedTitle,
                selectedIds: _toVerifySelected,
                onToggle: _toggleVerifySelect,
                aliasUncheckedIds: _aliasCandidateUnchecked,
                onAliasCandidateChanged: _setAliasCandidateChecked,
                languesChoisies: _languesChoisies,
                onLangueChanged: _setLangueChoisie,
              ),
            ),
          const SizedBox(height: 32),

          // Section 3 : Jeux à créer
          Row(
            children: [
              _SectionHeader(
                icon: Icons.auto_fix_high_rounded,
                color: AppColors.neonViolet,
                title: 'Jeux à créer',
                count: gamesToCreate.length,
              ),
              const Spacer(),
              if (gamesToCreate.isNotEmpty) ...[
                // Checkbox tout sélectionner.
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: InkWell(
                    onTap: () => _selectAllGtc(gamesToCreate),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _gtcSelected.length == gamesToCreate.length
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 18,
                            color: _gtcSelected.length == gamesToCreate.length
                                ? AppColors.neonViolet
                                : null,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _gtcSelected.length == gamesToCreate.length
                                ? 'Tout désélectionner'
                                : 'Tout sélectionner',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Bouton : valider la sélection
                if (_gtcSelected.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilledButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => ConfirmDialog(
                          title:
                              'Valider ${_gtcSelected.length} suggestion(s) ?',
                          message:
                              'Les jeux seront créés automatiquement avec le '
                              'nom indiqué dans la colonne « Jeu suggéré » et '
                              'la catégorie choisie dans la colonne '
                              '« Catégorie », puis le contenu ajouté.',
                          confirmLabel: 'Valider la sélection',
                          onConfirm: () {
                            final selected = gamesToCreate
                                .where((s) => _gtcSelected.contains(s.id))
                                .toList();
                            context
                                .read<StoreController>()
                                .acceptAllGamesToCreate(
                                  selected,
                                  gameNameOverrides: Map.of(_gtcEditedGames),
                                  categoryOverrides: {
                                    for (final s in selected)
                                      s.id: _smartCategoryFor(
                                        s,
                                        _gtcEditedCategories[s.id],
                                        modOuvert: _modOuvert(context),
                                      ),
                                  },
                                  titleOverrides: Map.of(_gtcEditedTitles),
                                  // 18/10 — langue affichée de chaque ligne
                                  // (choix de l'admin, sinon proposition).
                                  videoLanguages: {
                                    for (final s in selected)
                                      s.id: _langueEffective(
                                        s,
                                        _languesChoisies,
                                      ),
                                  },
                                );
                            // Saisies gardées : lignes non cochées, ou
                            // revenues après un échec.
                            setState(() => _gtcSelected.clear());
                          },
                        ),
                      ),
                      icon: const Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                      ),
                      label: Text('Valider sélection (${_gtcSelected.length})'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.neonCyan,
                        foregroundColor: Colors.black,
                      ),
                    ),
                  ),
                // Bouton : supprimer la sélection
                if (_gtcSelected.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilledButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => ConfirmDialog(
                          title: 'Supprimer ${_gtcSelected.length} entrée(s) ?',
                          message:
                              'Les suggestions sélectionnées seront rejetées '
                              'et retirées de la file « Jeux à créer ».',
                          confirmLabel: 'Supprimer',
                          destructive: true,
                          onConfirm: () {
                            final selected = gamesToCreate
                                .where((s) => _gtcSelected.contains(s.id))
                                .toList();
                            context
                                .read<StoreController>()
                                .rejectGamesToCreateBatch(selected);
                            setState(() => _gtcSelected.clear());
                          },
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Supprimer sélection'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.categoryVideo,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                // Bouton : tout accepter
                FilledButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ConfirmDialog(
                      title:
                          'Accepter toutes les suggestions (${gamesToCreate.length}) ?',
                      message:
                          'Tous les jeux seront créés automatiquement avec le '
                          'nom indiqué dans la colonne « Jeu suggéré » et la '
                          'catégorie choisie dans la colonne « Catégorie », '
                          'puis les contenus ajoutés.',
                      confirmLabel: 'Tout accepter',
                      onConfirm: () {
                        context
                            .read<StoreController>()
                            .acceptAllGamesToCreate(
                              gamesToCreate,
                              gameNameOverrides: Map.of(_gtcEditedGames),
                              categoryOverrides: {
                                for (final s in gamesToCreate)
                                  s.id: _smartCategoryFor(
                                    s,
                                    _gtcEditedCategories[s.id],
                                    modOuvert: _modOuvert(context),
                                  ),
                              },
                              titleOverrides: Map.of(_gtcEditedTitles),
                              // 18/10 — langue affichée de chaque ligne (choix
                              // de l'admin, sinon proposition).
                              videoLanguages: {
                                for (final s in gamesToCreate)
                                  s.id: _langueEffective(s, _languesChoisies),
                              },
                            );
                      },
                    ),
                  ),
                  icon: const Icon(Icons.done_all_rounded, size: 16),
                  label: const Text('Tout accepter'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.neonGreen,
                    foregroundColor: Colors.black,
                  ),
                ),
                const SizedBox(width: 8),
                // Bouton : tout supprimer
                IconButton(
                  tooltip: 'Tout supprimer',
                  icon: const Icon(Icons.delete_forever_rounded),
                  color: AppColors.categoryVideo,
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ConfirmDialog(
                      title:
                          'Supprimer toutes les entrées (${gamesToCreate.length}) ?',
                      message:
                          'Toutes les suggestions « Jeux à créer » seront '
                          'rejetées définitivement.',
                      confirmLabel: 'Tout supprimer',
                      destructive: true,
                      onConfirm: () {
                        context
                            .read<StoreController>()
                            .rejectGamesToCreateBatch(gamesToCreate);
                        setState(() => _gtcSelected.clear());
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (gamesToCreate.isEmpty)
            const _EmptyHint(text: 'Aucun jeu à créer pour le moment.')
          else
            RepaintBoundary(
              child: _GamesToCreateTable(
                suggestions: gamesToCreate,
                selectedIds: _gtcSelected,
                onToggle: _toggleGtcSelect,
                editedCategories: _gtcEditedCategories,
                onCategoryChanged: _setGtcEditedCategory,
                editedGames: _gtcEditedGames,
                onGameNameChanged: _setGtcEditedGame,
                editedTitles: _gtcEditedTitles,
                onTitleChanged: _setGtcEditedTitle,
                languesChoisies: _languesChoisies,
                onLangueChanged: _setLangueChoisie,
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tables
// ---------------------------------------------------------------------------

class _AnalyzingTable extends StatelessWidget {
  const _AnalyzingTable({required this.suggestions});
  final List<Suggestion> suggestions;

  @override
  Widget build(BuildContext context) {
    return AdminDataTable(
      columns: const ['Titre', 'URL', 'Auteur', 'Statut', 'Depuis'],
      rows: suggestions.map((s) {
        final since = s.sentinelleStartedAt;
        final elapsed = since != null
            ? DateTime.now().difference(since)
            : Duration.zero;
        return [
          Text(
            _cleanTitle(s),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          Container(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              s.url,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            s.author.displayName,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 6),
              Text(
                'En cours…',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.neonCyan,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Text(
            _formatElapsed(elapsed),
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
        ];
      }).toList(),
    );
  }
}

/// Tableau des recommandés validables en « 1 clic », avec sélection (case
/// par ligne, case de la page) : section « 99% sûr » et, depuis L6, section
/// « Attente 2ème passe » (mêmes possibilités : décision du propriétaire du
/// 12/10).
class _TrustedTable extends StatefulWidget {
  const _TrustedTable({
    super.key,
    required this.suggestions,
    required this.selectedIds,
    required this.onToggle,
    required this.onTogglePageSelection,
    this.accent = AppColors.neonGreen,
    this.confidenceIcon = Icons.check_circle_rounded,
    required this.editedGames,
    required this.onGameChanged,
    required this.editedCategories,
    required this.onCategoryChanged,
    required this.editedTitles,
    required this.onTitleChanged,
    required this.aliasUncheckedIds,
    required this.onAliasCandidateChanged,
    required this.languesChoisies,
    required this.onLangueChanged,
  });

  final List<Suggestion> suggestions;

  /// 18/10 — langues choisies par l'admin (source de vérité :
  /// [_SentinelleScreenState._languesChoisies] ; clé présente = choix, null
  /// = « Aucune »).
  final Map<String, String?> languesChoisies;

  /// 18/10 — remonte la langue choisie dans « Langue pour insertion »
  /// (null = « Aucune »).
  final void Function(String suggestionId, String? code) onLangueChanged;

  /// Sélection de la section (source de vérité : l'écran).
  final Set<String> selectedIds;
  final ValueChanged<String> onToggle;

  /// Callback de la case d'en-tête de la colonne de sélection : bascule la
  /// sélection des lignes de la PAGE AFFICHÉE uniquement. [pageIds] = ids de
  /// [_paged], [selectAll] = true pour sélectionner la page, false pour la
  /// désélectionner. Les sélections des autres pages sont conservées
  /// (contrairement au bouton « Tout sélectionner » du parent, qui couvre
  /// toutes les pages).
  final void Function(List<String> pageIds, bool selectAll)
      onTogglePageSelection;

  /// Couleur des cases cochées et de la confiance (vert « 99% sûr », bleu
  /// « Attente 2ème passe »).
  final Color accent;

  /// Icône de la confiance (validé « 99% sûr », en attente « Attente 2ème
  /// passe »).
  final IconData confidenceIcon;

  /// Jeux modifiés par l'admin dans la colonne « Jeu IA »
  /// (key = suggestion ID, value = nom du jeu). Voir [_editedGames] dans
  /// [_SentinelleScreenState], qui reste la source de vérité pour que les
  /// boutons « 1 clic », « Valider sélection » et « Tout valider » voient
  /// les mêmes valeurs.
  final Map<String, String> editedGames;

  /// Callback appelé quand l'admin change le jeu d'une suggestion.
  final void Function(String suggestionId, String game) onGameChanged;

  /// Catégories modifiées par l'admin dans la colonne « Catégorie »
  /// (key = suggestion ID, value = 'video' | 'guides' | 'mods' | 'links'). Voir
  /// [_editedCategories] dans [_SentinelleScreenState], qui reste la source
  /// de vérité pour que « 1 clic », « Valider sélection » et « Tout valider »
  /// voient les mêmes valeurs.
  final Map<String, String> editedCategories;

  /// Callback appelé quand l'admin change la catégorie d'une suggestion.
  final void Function(String suggestionId, String category) onCategoryChanged;

  /// Titres pour insertion modifiés par l'admin (key = suggestion ID).
  /// Source de vérité : [_SentinelleScreenState._editedTitles]. Sert à
  /// AMORCER un contrôleur recréé après purge (I-003 / R3) : sans cela, la
  /// ligne restaurée d'un échec partiel de lot affichait le titre CALCULÉ
  /// alors que l'ANCIEN override — conservé par le parent — aurait été
  /// appliqué à la validation.
  final Map<String, String> editedTitles;

  /// Callback appelé à chaque frappe dans le champ « Titre pour insertion »
  /// — remonte la saisie au parent ([_SentinelleScreenState._editedTitles])
  /// pour que « Valider sélection » et « Tout valider » utilisent le titre
  /// saisi, pas seulement le bouton « 1 clic » de la ligne.
  final void Function(String suggestionId, String title) onTitleChanged;

  /// D3.3 — ids des suggestions dont l'alias candidat a été DÉCOCHÉ par
  /// l'admin (source de vérité : [_SentinelleScreenState]). Un candidat
  /// absent de ce set est considéré COCHÉ (défaut).
  final Set<String> aliasUncheckedIds;

  /// D3.3 — remonte le choix de l'admin sur la case « Ajouter cet alias à
  /// la base à la validation » d'une ligne.
  final void Function(String suggestionId, bool checked) onAliasCandidateChanged;

  @override
  State<_TrustedTable> createState() => _TrustedTableState();
}

class _TrustedTableState extends State<_TrustedTable> {
  /// Tri local : index de colonne (null = tri par défaut = ordre d'origine).
  /// Colonne lue par son NOM ([_columns]) : « Confiance » ou « Vues ».
  int? _sortColumnIndex;

  static const String _colSelect = '☐';
  static const String _colConfidence = 'Confiance';
  static const String _colViews = 'Vues';

  /// Colonnes du tableau.
  List<String> get _columns => [
    _colSelect,
    'Titre',
    'Titre pour insertion (modifiable)',
    'Jeu IA (modifiable)',
    'Catégorie (modifiable)',
    _colConfidence,
    _colViews,
    // 18/10 — à la place de « Alias candidat » (index 7 avec la sélection) :
    // la case de l'alias est passée sous le jeu (« Jeu IA »).
    _colLangue,
    'Actions',
  ];
  bool _sortAscending = true;

  /// Contrôleurs de texte pour le champ « Titre pour insertion » éditable.
  /// Keyed par suggestion ID pour préserver la saisie entre les pages et
  /// les rebuilds (pattern identique à _GamesToCreateTable._gameNameControllers).
  final Map<String, TextEditingController> _titleControllers = {};

  /// Retourne le contrôleur du titre pour une suggestion, pré-rempli avec le
  /// titre calculé ([StoreController.titleForInsertion] : titre YouTube IA
  /// sinon texte partagé nettoyé) à la première utilisation.
  TextEditingController _titleControllerFor(Suggestion s, StoreController store) {
    return _titleControllers.putIfAbsent(
      s.id,
      // Règle 12/09/2026 : le jeu effectif (choix admin ?? proposition IA)
      // est passé pour que ses mentions soient retirées du titre pré-rempli.
      // I-003 / R3 : un override de titre CONSERVÉ par le parent (restauration
      // d'un échec partiel de lot) prime sur le pré-rempli calculé — sinon la
      // ligne afficherait le titre calculé alors que l'ancien override serait
      // appliqué à la validation (texte affiché == texte appliqué).
      () => TextEditingController(
        text: widget.editedTitles[s.id] ??
            store.titleForInsertion(
              s,
              gameName: widget.editedGames[s.id] ??
                  s.aiRecommendation?.suggestedGame,
            ),
      ),
    );
  }

  /// Révision du nettoyage déjà appliquée aux titres pré-remplis.
  int _seenCleaningRevision = -1;

  /// §123 — les références du nettoyage (alias de la base, noms traduits)
  /// arrivent APRÈS le premier affichage : les titres pré-remplis que
  /// l'admin n'a PAS modifiés sont recalculés (après la frame : pas de
  /// notification pendant le build) — texte affiché == texte appliqué.
  void _refreshUneditedTitles(StoreController store) {
    final int rev = store.titleCleaningRevision;
    if (rev == _seenCleaningRevision) return;
    final bool firstBuild = _seenCleaningRevision < 0;
    _seenCleaningRevision = rev;
    if (firstBuild || _titleControllers.isEmpty) return;
    final List<Suggestion> rows = widget.suggestions;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final s in rows) {
        final TextEditingController? c = _titleControllers[s.id];
        if (c == null || widget.editedTitles.containsKey(s.id)) continue;
        c.text = store.titleForInsertion(
          s,
          gameName: widget.editedGames[s.id] ??
              s.aiRecommendation?.suggestedGame,
        );
      }
    });
  }

  @override
  void dispose() {
    for (final c in _titleControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Purge des contrôleurs orphelins + cache catalogue (F4, chantier
  // Sentinelle) ──

  /// Supprime de la map les contrôleurs dont l'id n'est plus dans la liste
  /// courante du board (suggestions validées/rejetées) et les dispose.
  /// Appelé en tête de chaque build : sans cela, ils s'accumulaient jusqu'au
  /// dispose de l'écran. Les contrôleurs des lignes des AUTRES pages de
  /// pagination sont CONSERVÉS (la saisie survit à la navigation entre
  /// pages — comportement historique inchangé).
  void _purgeTitleControllers() {
    if (_titleControllers.isEmpty) return;
    final Set<String> liveIds = widget.suggestions.map((s) => s.id).toSet();
    final List<TextEditingController> orphans = <TextEditingController>[];
    for (final id in _titleControllers.keys
        .where((id) => !liveIds.contains(id))
        .toList()) {
      final TextEditingController? c = _titleControllers.remove(id);
      if (c != null) orphans.add(c);
    }
    if (orphans.isEmpty) return;
    // Dispose DIFFÉRÉ en post-frame : les TextField des lignes disparues ne
    // sont démontés qu'à la fin de CE build — disposer leurs contrôleurs
    // immédiatement ferait échouer leur removeListener (assert debug
    // « used after being disposed »).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in orphans) {
        c.dispose();
      }
    });
  }

  /// Cache catalogue (perf) : la liste triée des noms de jeux et les
  /// DropdownMenuItem PARTAGÉS par toutes les lignes ne sont reconstruits
  /// que lorsque le catalogue change. Détection par contenu (longueur +
  /// identité des éléments) : [StoreController.games] réassigne sa liste à
  /// chaque modification (jamais de mutation en place) et les [Game]
  /// inchangés conservent leur identité — une comparaison O(n) triviale
  /// remplace le re-tri + la recréation de ~166 items × 100 lignes à
  /// chaque rebuild.
  List<Game> _catalogSource = const <Game>[];
  List<String> _catalogNames = const <String>[];
  List<DropdownMenuItem<String>> _catalogItems =
      const <DropdownMenuItem<String>>[];

  /// Reconstruit le cache catalogue si [games] a changé (tête de build).
  void _refreshCatalogCache(List<Game> games) {
    if (games.length == _catalogSource.length) {
      bool same = true;
      for (int i = 0; i < games.length; i++) {
        if (!identical(games[i], _catalogSource[i])) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    _catalogSource = games;
    // Dédupliqué + tri alphabétique (DropdownButton exige des valeurs
    // uniques) — mêmes valeurs et même ordre qu'avant la mémorisation.
    _catalogNames = games.map((g) => g.name).toSet().toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    _catalogItems = _catalogNames
        .map(
          (name) => DropdownMenuItem<String>(
            value: name,
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        )
        .toList();
  }

  // ── Pagination (réplique du système de _ToVerifyTable) ──
  /// Nombre maximum de suggestions affichées par page. Au-delà, l'admin doit
  /// naviguer via les contrôles de pagination (ci-dessus + ci-dessous).
  static const int _pageSize = 100;

  /// Page courante (0-indexée). Remise à 0 lors d'un changement de tri pour
  /// éviter de se retrouver sur une page devenue vide.
  int _currentPage = 0;

  /// Tri la liste selon la colonne active. Retourne une nouvelle liste triée
  /// sans muter l'originale (le controller reste la source de vérité).
  List<Suggestion> get _sorted {
    if (_sortColumnIndex == null) return widget.suggestions;
    final list = List<Suggestion>.from(widget.suggestions);
    final List<String> columns = _columns;
    final int index = _sortColumnIndex!;
    final String? column =
        index >= 0 && index < columns.length ? columns[index] : null;
    int compare(Suggestion a, Suggestion b) {
      final ai = a.aiRecommendation!;
      final bi = b.aiRecommendation!;
      int cmp;
      switch (column) {
        case _colConfidence:
          cmp = ai.confidence.compareTo(bi.confidence);
          break;
        case _colViews:
          cmp = (ai.youtubeViews ?? 0).compareTo(bi.youtubeViews ?? 0);
          break;
        default:
          return 0;
      }
      return _sortAscending ? cmp : -cmp;
    }

    list.sort(compare);
    return list;
  }

  /// Nombre total de pages (au moins 1, même si la liste est vide).
  int get _totalPages => (_sorted.length / _pageSize).ceil().clamp(1, 999999);

  /// Page AFFICHÉE : [_currentPage] bornée à la dernière page existante.
  /// Revue L7-PAN-01 : la liste raccourcit sous le tableau (« Valider
  /// sélection » de la page, « 1 clic », rechargement) sans recréer son
  /// état ; sans borne, la dernière page disparue s'affichait VIDE, barre
  /// de pagination masquée (ou « Page 3 / 2 »).
  int get _shownPage => _currentPage.clamp(0, _totalPages - 1);

  @override
  void didUpdateWidget(covariant _TrustedTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // L7-PAN-01 : page recalée quand la liste raccourcit — elle ne revient
    // pas sur une page quittée si la liste regrandit ensuite.
    _currentPage = _shownPage;
  }

  /// Sous-liste correspondant à la page courante (100 lignes max).
  /// On découpe sur la liste *triée* pour garder la cohérence du tri.
  List<Suggestion> get _paged {
    final sorted = _sorted;
    final page = _shownPage;
    final start = page * _pageSize;
    final end = (page + 1) * _pageSize;
    return sorted.sublist(
      start.clamp(0, sorted.length),
      end.clamp(0, sorted.length),
    );
  }

  /// Navigue vers une page donnée en bornant sur les bornes valides.
  void _goToPage(int page) {
    setState(() => _currentPage = page.clamp(0, _totalPages - 1));
  }

  void _onSort(int columnIndex) {
    setState(() {
      // Reset pagination : un changement de tri réordonne toute la liste,
      // donc la page courante n'a plus de sens. On revient à la première.
      _currentPage = 0;
      if (_sortColumnIndex == columnIndex) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumnIndex = columnIndex;
        _sortAscending = true;
      }
    });
  }

  /// Construit la barre de pagination (même look que _ToVerifyTable).
  /// Affichée AU-DESSUS et EN-DESSOUS de la table pour une navigation
  /// bidirectionnelle.
  Widget _buildPagination(BuildContext context) {
    if (_totalPages <= 1) return const SizedBox.shrink();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Bouton précédent.
        IconButton(
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: _shownPage > 0
              ? () => _goToPage(_shownPage - 1)
              : null,
          tooltip: 'Page précédente',
        ),
        // Indicateur de page.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'Page ${_shownPage + 1} / $_totalPages',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).textTheme.bodyLarge?.color,
            ),
          ),
        ),
        // Bouton suivant.
        IconButton(
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: _shownPage < _totalPages - 1
              ? () => _goToPage(_shownPage + 1)
              : null,
          tooltip: 'Page suivante',
        ),
      ],
    );
  }

  /// Cellule « Jeu IA (modifiable) » : dropdown compact listant tous les jeux
  /// du catalogue, présélectionné sur la proposition de l'IA (ou sur le choix
  /// précédent de l'admin). Le jeu sélectionné est remonté via
  /// [widget.onGameChanged] puis utilisé à la validation.
  ///
  /// Si le jeu proposé par l'IA n'existe pas encore dans le catalogue, il est
  /// proposé en tête de liste avec le suffixe « — création » : à défaut de
  /// modification, le comportement historique de
  /// [StoreController.acceptOneClick] (création automatique du jeu) est
  /// conservé.
  Widget _buildGameSelector(
    BuildContext context,
    Suggestion s,
    List<String> catalogGameNames,
  ) {
    final ai = s.aiRecommendation!;
    final edited = widget.editedGames[s.id];
    final current = (edited != null && edited.trim().isNotEmpty)
        ? edited.trim()
        : ai.suggestedGame?.trim();
    final hasGame = current != null && current.isNotEmpty;
    final inCatalog = hasGame && catalogGameNames.contains(current);
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Tooltip(
      message: hasGame
          ? 'Jeu cible : « $current » — modifiable avant validation. S\'il '
                'n\'existe pas encore, il sera créé automatiquement.'
          : 'Aucun jeu identifié par l\'IA — choisis un jeu du catalogue '
                'avant de valider.',
      showDuration: const Duration(seconds: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: hasGame ? current : null,
          hint: Text('—', style: TextStyle(fontSize: 12, color: muted)),
          isExpanded: true,
          isDense: true,
          iconSize: 16,
          borderRadius: BorderRadius.circular(8),
          style: TextStyle(
            fontSize: 12,
            fontWeight: edited != null ? FontWeight.w700 : FontWeight.w500,
            color: edited != null ? AppColors.neonCyan : muted,
          ),
          items: [
            if (hasGame && !inCatalog)
              DropdownMenuItem<String>(
                value: current,
                child: Text(
                  '$current — création',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            // Items du catalogue MÉMORISÉS et partagés par toutes les lignes
            // (reconstruits uniquement quand store.games change — F4).
            ..._catalogItems,
          ],
          onChanged: (newGame) {
            if (newGame == null) return;
            widget.onGameChanged(s.id, newGame);
          },
        ),
      ),
    );
  }

  /// Cellule « Catégorie (modifiable) » : dropdown compact avec les 3
  /// catégories du catalogue (video / guides / links), présélectionné via
  /// [_smartCategoryFor] (choix de l'admin s'il y en a un, sinon logique
  /// URL : YouTube → video, page web → links). La catégorie choisie est
  /// remontée via [widget.onCategoryChanged] puis utilisée à la validation
  /// ([StoreController.acceptOneClick], paramètre `categoryOverride`).
  Widget _buildCategorySelector(BuildContext context, Suggestion s) {
    final bool modOuvert = _modOuvert(context);
    final options = _categoryOptions(modOuvert);
    final edited = widget.editedCategories[s.id];
    final current = _smartCategoryFor(s, edited, modOuvert: modOuvert);
    // Note de la présélection (« à vérifier », « MoD plus tard ») tant que
    // l'admin n'a rien choisi.
    final String note = options.contains(edited)
        ? ''
        : _preselection(s, modOuvert).note.texte;
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Tooltip(
      message:
          'Catégorie d\'insertion : « ${_categoryLabel(current)} »'
          '${note.isEmpty ? '' : ' ($note)'} — modifiable avant validation. '
          'Présélection : page web → Links, ou MoD si son titre parle d\'un '
          'mod ; vidéo (YouTube, bilibili, '
          'RUTUBE) → Guide, ou Patch / MoD si l\'IA l\'y a classée.',
      showDuration: const Duration(seconds: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: current,
          isExpanded: true,
          isDense: true,
          iconSize: 16,
          borderRadius: BorderRadius.circular(8),
          style: TextStyle(
            fontSize: 12,
            fontWeight: edited != null ? FontWeight.w700 : FontWeight.w500,
            color: edited != null ? AppColors.neonCyan : muted,
          ),
          items: options
              .map(
                (category) => DropdownMenuItem<String>(
                  value: category,
                  child: Text(
                    category == current && note.isNotEmpty
                        ? '${_categoryLabel(category)} · $note'
                        : _categoryLabel(category),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              )
              .toList(),
          onChanged: (newCategory) {
            if (newCategory == null) return;
            widget.onCategoryChanged(s.id, newCategory);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<StoreController>();
    // F4 : purge des contrôleurs orphelins (ids disparus du board) + cache
    // catalogue (recalcul uniquement si store.games a changé).
    _purgeTitleControllers();
    _refreshUneditedTitles(store);
    _refreshCatalogCache(store.games);
    final catalogGameNames = _catalogNames;
    // On ne construit que les lignes de la page courante (100 max) pour éviter
    // de matérialiser toute la liste et ralentir l'interface admin.
    final pageItems = _paged;
    // ── Case d'en-tête de la colonne de sélection (colonne 0) ──
    // Scopée à la PAGE AFFICHÉE : sélectionne / désélectionne uniquement les
    // lignes de [pageItems] (contrairement au bouton « Tout sélectionner »
    // du parent qui couvre toutes les pages). État tristate : cochée si
    // toute la page est sélectionnée, indéterminée (tiret) si une partie
    // seulement, décochée sinon.
    final Set<String> selectedIds = widget.selectedIds;
    final List<String> pageIds = pageItems.map((s) => s.id).toList();
    final int selectedOnPage = pageItems
        .where((s) => selectedIds.contains(s.id))
        .length;
    final bool allPageSelected =
        pageIds.isNotEmpty && selectedOnPage == pageIds.length;
    final bool somePageSelected = selectedOnPage > 0 && !allPageSelected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Pagination (haut) ──
        _buildPagination(context),
        // ── Tableau (page courante) ──
        AdminDataTable(
          columns: _columns,
          // En-tête interactif pour la colonne 0 : case « toute la page ».
          headerWidgets: {
            0: Tooltip(
                message: 'Sélectionner toute la page affichée',
                child: InkWell(
                  onTap: pageIds.isEmpty
                      ? null
                      : () => widget.onTogglePageSelection(
                            pageIds,
                            !allPageSelected,
                          ),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      allPageSelected
                          ? Icons.check_box_rounded
                          : somePageSelected
                              ? Icons.indeterminate_check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                      size: 18,
                      color: (allPageSelected || somePageSelected)
                          ? widget.accent
                          : Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ),
              ),
          },
          sortColumnIndex: _sortColumnIndex,
          sortAscending: _sortAscending,
          onSort: _onSort,
          // Colonnes non triables : la checkbox, le titre d'insertion, les actions.
          nonSortableColumns: const [
            _colSelect,
            'Titre',
            'Titre pour insertion (modifiable)',
            'Jeu IA (modifiable)',
            'Catégorie (modifiable)',
            _colLangue,
            'Actions',
          ],
          rows: pageItems.map((s) {
            final ai = s.aiRecommendation!;
            final isSelected = selectedIds.contains(s.id);
            final titleController = _titleControllerFor(s, store);
            return [
              // Checkbox de sélection (cliquable).
              InkWell(
                  onTap: () => widget.onToggle(s.id),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      isSelected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 18,
                      color: isSelected ? widget.accent : null,
                    ),
                  ),
                ),
              _titleCell(context, s),
              // Titre pour insertion (éditable) : pré-rempli avec le titre
              // calculé (titre YouTube IA sinon texte partagé nettoyé) —
              // c'est le titre enregistré en base (title_admin) à la
              // validation. Chaque frappe est remontée au parent pour que
              // « Valider sélection » / « Tout valider » utilisent la saisie.
              Tooltip(
                message:
                    'Titre pour insertion : c\'est le titre qui sera '
                    'enregistré pour le contenu validé — modifiable avant '
                    'validation. Pré-rempli avec le titre YouTube ou le '
                    'texte partagé nettoyé.',
                showDuration: const Duration(seconds: 6),
                child: SizedBox(
                  width: 220,
                  child: TextField(
                    controller: titleController,
                    onChanged: (text) => widget.onTitleChanged(s.id, text),
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      hintText: 'Titre pour insertion',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              // Jeu IA : dropdown présélectionné sur la proposition de l'IA.
              // L'admin peut changer le jeu avant de valider — la sélection
              // est mémorisée dans [_SentinelleScreenState._editedGames] et
              // utilisée par « 1 clic » / « Valider sélection » / « Tout
              // valider » (voir [StoreController.acceptOneClick]).
              // D3.3 (déplacé le 18/10, colonne « Alias candidat » retirée) :
              // sous le jeu, la case « Ajouter cet alias à la base à la
              // validation » (cochée par défaut) quand l'assistant borné a
              // rattaché le contenu sous un nom nouveau.
              ai.aliasCandidate == null
                  ? _buildGameSelector(context, s, catalogGameNames)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildGameSelector(context, s, catalogGameNames),
                        const SizedBox(height: 4),
                        _AliasCandidateCell(
                          candidate: ai.aliasCandidate,
                          checked: !widget.aliasUncheckedIds.contains(s.id),
                          onChanged: (checked) =>
                              widget.onAliasCandidateChanged(s.id, checked),
                        ),
                      ],
                    ),
              // Catégorie : dropdown présélectionné intelligemment (YouTube →
              // video, page web → links, choix de l'admin prioritaire). Corrige
              // les erreurs de l'IA avant validation — la sélection est
              // mémorisée dans [_SentinelleScreenState._editedCategories] et
              // utilisée par « 1 clic » / « Valider sélection » / « Tout
              // valider » (voir [StoreController.acceptOneClick]).
              _buildCategorySelector(context, s),
              // L6 : la raison de l'IA en infobulle (pourquoi 90 % et pas
              // 100 % : utile pour valider un contenu en attente).
              Tooltip(
                message: ai.reason.isEmpty ? 'Pas de raison.' : ai.reason,
                showDuration: const Duration(seconds: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.confidenceIcon,
                      color: widget.accent,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${(ai.confidence * 100).round()}%',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: widget.accent,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _formatViews(ai.youtubeViews),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
              // 18/10 — langue pour insertion (modifiable) : choix de
              // l'admin, sinon proposition de l'analyse ; c'est elle qui est
              // envoyée par « 1 clic » / « Valider sélection » / « Tout
              // valider ».
              _LangueInsertionCell(
                suggestion: s,
                languesChoisies: widget.languesChoisies,
                onChanged: (code) => widget.onLangueChanged(s.id, code),
              ),
              // Nettoyage (12/10) : Wrap — « 1 clic » + lien + rejet
              // passent sur 2 lignes au lieu de déborder (55 à 126 px de
              // trop mesurés de 1 920 à 1 280 px de large : la croix de rejet
              // était coupée au bord droit du tableau).
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => store.acceptOneClick(
                      s,
                      gameOverride: widget.editedGames[s.id],
                      categoryOverride: _smartCategoryFor(
                        s,
                        widget.editedCategories[s.id],
                        modOuvert: _modOuvert(context),
                      ),
                      titleOverride: titleController.text,
                      // D3.4 — l'alias candidat n'est créé QUE si la case
                      // est cochée (défaut) au moment du clic.
                      aliasCandidateChecked: ai.aliasCandidate != null &&
                          !widget.aliasUncheckedIds.contains(s.id),
                      // 18/10 — la langue affichée dans la ligne.
                      videoLanguage: _langueEffective(
                        s,
                        widget.languesChoisies,
                      ),
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 16),
                    label: const Text('1 clic'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.neonGreen,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Vérifier le lien',
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    onPressed: () => _openUrl(s.url),
                  ),
                  IconButton(
                    tooltip: 'Rejeter',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: AppColors.categoryVideo,
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => ConfirmDialog(
                        title: 'Rejeter cette suggestion ?',
                        message:
                            '« ${_cleanTitle(s)} » sera marquée comme rejetée.',
                        confirmLabel: 'Rejeter',
                        destructive: true,
                        onConfirm: () => store.rejectSentinelle(s),
                      ),
                    ),
                  ),
                ],
              ),
            ];
          }).toList(),
        ),
        // ── Pagination (bas) ──
        _buildPagination(context),
      ],
    );
  }
}

class _ToVerifyTable extends StatefulWidget {
  const _ToVerifyTable({
    required this.suggestions,
    required this.editedTitles,
    required this.onTitleChanged,
    required this.aliasUncheckedIds,
    required this.onAliasCandidateChanged,
    required this.languesChoisies,
    required this.onLangueChanged,
    this.selectedIds,
    this.onToggle,
  });

  final List<Suggestion> suggestions;

  /// 18/10 — langues choisies par l'admin (source de vérité :
  /// [_SentinelleScreenState._languesChoisies]) ; la langue affichée est
  /// transmise au dialogue « Ajouter manuellement ».
  final Map<String, String?> languesChoisies;

  /// 18/10 — remonte la langue choisie dans « Langue pour insertion »
  /// (null = « Aucune »).
  final void Function(String suggestionId, String? code) onLangueChanged;

  /// Titres pour insertion modifiés par l'admin (key = suggestion ID).
  /// Source de vérité : [_SentinelleScreenState._toVerifyEditedTitles].
  /// Sert à AMORCER un contrôleur recréé après purge (I-003 / R3) : le
  /// texte affiché reste identique au texte transmis au dialogue
  /// « Ajouter manuellement ».
  final Map<String, String> editedTitles;

  /// Callback appelé à chaque frappe dans le champ « Titre pour insertion »
  /// — remonte la saisie au parent pour qu'elle survive à la purge des
  /// contrôleurs orphelins (I-002 + I-003).
  final void Function(String suggestionId, String title) onTitleChanged;

  /// D3.3 — ids des suggestions dont l'alias candidat a été DÉCOCHÉ par
  /// l'admin (source de vérité : [_SentinelleScreenState]). Un candidat
  /// absent de ce set est considéré COCHÉ (défaut).
  final Set<String> aliasUncheckedIds;

  /// D3.3 — remonte le choix de l'admin sur la case « Ajouter cet alias à
  /// la base à la validation » d'une ligne.
  final void Function(String suggestionId, bool checked) onAliasCandidateChanged;

  final Set<String>? selectedIds;
  final ValueChanged<String>? onToggle;

  @override
  State<_ToVerifyTable> createState() => _ToVerifyTableState();
}

class _ToVerifyTableState extends State<_ToVerifyTable> {
  static const int _pageSize = 100;
  int _currentPage = 0;

  /// Contrôleurs de texte pour le champ « Titre pour insertion » éditable.
  /// Keyed par suggestion ID pour préserver la saisie entre les pages et
  /// les rebuilds (pattern identique à _GamesToCreateTable._gameNameControllers).
  final Map<String, TextEditingController> _titleControllers = {};

  /// Retourne le contrôleur du titre pour une suggestion, pré-rempli avec le
  /// titre calculé ([StoreController.titleForInsertion] : titre YouTube IA
  /// sinon texte partagé nettoyé) à la première utilisation.
  TextEditingController _titleControllerFor(Suggestion s, StoreController store) {
    return _titleControllers.putIfAbsent(
      s.id,
      // Règle 12/09/2026 : le jeu proposé par l'IA (pas d'override dans ce
      // tableau) est passé pour retirer ses mentions du titre pré-rempli.
      // I-003 / R3 : un override de titre CONSERVÉ par le parent (saisie
      // remontée via onTitleChanged) prime sur le pré-rempli calculé — le
      // texte affiché reste celui transmis au dialogue « Ajouter
      // manuellement », même après purge + recréation du contrôleur.
      () => TextEditingController(
        text: widget.editedTitles[s.id] ??
            store.titleForInsertion(
              s,
              gameName: s.aiRecommendation?.suggestedGame,
            ),
      ),
    );
  }

  /// Révision du nettoyage déjà appliquée aux titres pré-remplis.
  int _seenCleaningRevision = -1;

  /// §123 — même règle que [_TrustedTableState._refreshUneditedTitles] :
  /// titres pré-remplis NON modifiés recalculés quand les alias de la base
  /// ou les noms traduits arrivent.
  void _refreshUneditedTitles(StoreController store) {
    final int rev = store.titleCleaningRevision;
    if (rev == _seenCleaningRevision) return;
    final bool firstBuild = _seenCleaningRevision < 0;
    _seenCleaningRevision = rev;
    if (firstBuild || _titleControllers.isEmpty) return;
    final List<Suggestion> rows = widget.suggestions;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final s in rows) {
        final TextEditingController? c = _titleControllers[s.id];
        if (c == null || widget.editedTitles.containsKey(s.id)) continue;
        c.text = store.titleForInsertion(
          s,
          gameName: s.aiRecommendation?.suggestedGame,
        );
      }
    });
  }

  @override
  void dispose() {
    for (final c in _titleControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Supprime de la map les contrôleurs dont l'id n'est plus dans la liste
  /// courante du board (suggestions validées/rejetées) et les dispose.
  /// Appelé en tête de chaque build (I-002 / R2, revue chantier Sentinelle) :
  /// même pattern d'accumulation que les deux autres boards — sans purge,
  /// les contrôleurs s'accumulaient jusqu'au dispose de l'écran. Les
  /// contrôleurs des lignes des AUTRES pages de pagination sont CONSERVÉS
  /// (la saisie survit à la navigation entre pages).
  void _purgeTitleControllers() {
    if (_titleControllers.isEmpty) return;
    final Set<String> liveIds = widget.suggestions.map((s) => s.id).toSet();
    final List<TextEditingController> orphans = <TextEditingController>[];
    for (final id in _titleControllers.keys
        .where((id) => !liveIds.contains(id))
        .toList()) {
      final TextEditingController? c = _titleControllers.remove(id);
      if (c != null) orphans.add(c);
    }
    if (orphans.isEmpty) return;
    // Dispose DIFFÉRÉ en post-frame : les TextField des lignes disparues ne
    // sont démontés qu'à la fin de CE build — disposer leurs contrôleurs
    // immédiatement ferait échouer leur removeListener (assert debug
    // « used after being disposed »).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in orphans) {
        c.dispose();
      }
    });
  }

  /// Filtre : null = tout, AiVerdict.caution = uniquement "À vérifier".
  AiVerdict? _verdictFilter;

  /// Liste filtrée par verdict IA.
  List<Suggestion> get _filtered {
    if (_verdictFilter == null) return widget.suggestions;
    return widget.suggestions
        .where((s) => s.aiRecommendation?.verdict == _verdictFilter)
        .toList();
  }

  int get _totalPages => (_filtered.length / _pageSize).ceil().clamp(1, 999999);

  /// Page AFFICHÉE, bornée à la dernière page existante (revue L7-PAN-01 :
  /// même règle que [_TrustedTableState._shownPage]).
  int get _shownPage => _currentPage.clamp(0, _totalPages - 1);

  @override
  void didUpdateWidget(covariant _ToVerifyTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // L7-PAN-01 : page recalée quand la liste raccourcit.
    _currentPage = _shownPage;
  }

  List<Suggestion> get _page {
    final page = _shownPage;
    final start = page * _pageSize;
    final end = (page + 1) * _pageSize;
    return _filtered.sublist(
      start.clamp(0, _filtered.length),
      end.clamp(0, _filtered.length),
    );
  }

  void _goToPage(int page) {
    setState(() => _currentPage = page.clamp(0, _totalPages - 1));
  }

  void _toggleVerdictFilter() {
    setState(() {
      _verdictFilter = _verdictFilter == AiVerdict.caution
          ? null
          : AiVerdict.caution;
      _currentPage = 0;
    });
  }

  /// Construit une ligne du tableau.
  List<Widget> _buildRow(
    BuildContext context,
    StoreController store,
    Suggestion s,
  ) {
    final ai = s.aiRecommendation;
    final isReject = ai?.verdict == AiVerdict.reject;
    final isSelected = widget.selectedIds?.contains(s.id) ?? false;
    final hasCheckbox = widget.selectedIds != null && widget.onToggle != null;
    final titleController = _titleControllerFor(s, store);
    final aliasCandidate = ai?.aliasCandidate;
    // D3.3/D3.4 — état de la case de l'alias candidat (cochée par défaut),
    // transmis au dialogue « Ajouter manuellement ».
    final aliasChecked =
        aliasCandidate != null && !widget.aliasUncheckedIds.contains(s.id);
    // Titre pour insertion (éditable) : pré-rempli avec le titre calculé
    // (titre YouTube IA sinon texte partagé nettoyé). La saisie est
    // transmise au dialogue « Ajouter manuellement » comme titre initial —
    // c'est le titre enregistré en base (title_admin) à la validation.
    final Widget titleField = Tooltip(
      message:
          'Titre pour insertion : c\'est le titre qui sera enregistré '
          'pour le contenu validé — modifiable avant validation. '
          'Pré-rempli avec le titre YouTube ou le texte partagé nettoyé.',
      showDuration: const Duration(seconds: 6),
      child: SizedBox(
        width: 220,
        child: TextField(
          controller: titleController,
          // I-003 / R3 : chaque frappe est remontée au parent pour que la
          // saisie survive à la purge des contrôleurs orphelins (I-002).
          onChanged: (text) => widget.onTitleChanged(s.id, text),
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 6,
            ),
            hintText: 'Titre pour insertion',
          ),
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
    return [
      if (hasCheckbox)
        InkWell(
          onTap: () => widget.onToggle!(s.id),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(
              isSelected
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 18,
              color: isSelected ? AppColors.categoryVideo : null,
            ),
          ),
        ),
      _titleCell(context, s),
      // D3.3 (déplacé le 18/10, colonne « Alias candidat » retirée ; ce
      // tableau n'a pas de colonne « Jeu IA ») : la case de l'alias candidat
      // passe sous le titre pour insertion, seulement quand il existe.
      aliasCandidate == null
          ? titleField
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                titleField,
                const SizedBox(height: 4),
                _AliasCandidateCell(
                  candidate: aliasCandidate,
                  checked: aliasChecked,
                  onChanged: (checked) =>
                      widget.onAliasCandidateChanged(s.id, checked),
                ),
              ],
            ),
      ai == null
          ? const Text('—')
          : (ai.revueP5?.isShortTip ?? false)
          // P5 (L6) : « astuce courte sans parole » de la 2e passe — montrée
          // en tête de la section (décision du propriétaire du 12/10).
          ? const Tooltip(
              key: ValueKey<String>('badge_astuce_courte'),
              message:
                  'Analyse vidéo (2e passe) : astuce courte sans parole '
                  '(titre et vues pertinents) — à vérifier en premier.',
              child: StatusBadge(
                label: 'Astuce courte',
                color: AppColors.categoryLink,
              ),
            )
          : StatusBadge(
              label: ai.verdict.label,
              color: isReject ? AppColors.categoryVideo : AppColors.plusGold,
            ),
      Tooltip(
        message: ai?.reason ?? 'Pas d\'analyse.',
        showDuration: const Duration(seconds: 10),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(12),
        textStyle: const TextStyle(fontSize: 12, color: Colors.white),
        decoration: BoxDecoration(
          color: Colors.grey[900],
          borderRadius: BorderRadius.circular(6),
        ),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 250),
          child: Text(
            ai?.reason ?? 'Pas d\'analyse.',
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      Text(
        ai != null ? '${(ai.confidence * 100).round()}%' : '—',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: isReject ? AppColors.categoryVideo : AppColors.plusGold,
        ),
      ),
      // 18/10 — langue pour insertion (modifiable), transmise au dialogue
      // « Ajouter manuellement » comme valeur initiale.
      _LangueInsertionCell(
        suggestion: s,
        languesChoisies: widget.languesChoisies,
        onChanged: (code) => widget.onLangueChanged(s.id, code),
      ),
      // Nettoyage (12/10) : Wrap — les boutons passent à la ligne au lieu
      // de déborder (jusqu'à 29 px de trop sous ~1 160 px de large).
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: 'Vérifier le lien',
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            onPressed: () => _openUrl(s.url),
          ),
          IconButton(
            tooltip: 'Ajouter manuellement',
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => SuggestionReviewDialog(
                suggestion: s,
                initialTitle: titleController.text,
                // D3.3/D3.4 — l'état de la case « alias » de la ligne est
                // transmis au dialogue : l'alias n'est créé QUE s'il est
                // coché (défaut) au moment de la validation.
                aliasCandidateChecked: ai?.aliasCandidate != null &&
                    !widget.aliasUncheckedIds.contains(s.id),
                // 18/10 — la langue affichée dans la ligne, modifiable dans
                // le dialogue.
                initialVideoLanguage: _langueEffective(
                  s,
                  widget.languesChoisies,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Rejeter',
            icon: const Icon(Icons.close_rounded, size: 20),
            color: AppColors.categoryVideo,
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ConfirmDialog(
                title: 'Rejeter cette suggestion ?',
                message: '« ${_cleanTitle(s)} » sera marquée comme rejetée.',
                confirmLabel: 'Rejeter',
                destructive: true,
                onConfirm: () => store.rejectSentinelle(s),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<StoreController>();
    // I-002 / R2 : purge des contrôleurs orphelins (ids disparus du board) —
    // même règle que _TrustedTable / _GamesToCreateTable (F4).
    _purgeTitleControllers();
    _refreshUneditedTitles(store);
    final hasCheckbox = widget.selectedIds != null && widget.onToggle != null;
    final pageItems = _page;
    final totalFiltered = _filtered.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Barre d'outils : filtre verdict + compteur ──
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              // Bouton filtre : "À vérifier" (caution) uniquement.
              FilterChip(
                label: const Text('Verdict « À vérifier » uniquement'),
                selected: _verdictFilter == AiVerdict.caution,
                onSelected: (_) => _toggleVerdictFilter(),
                selectedColor: AppColors.plusGold.withValues(alpha: 0.3),
                checkmarkColor: AppColors.plusGold,
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: _verdictFilter == AiVerdict.caution
                      ? FontWeight.w800
                      : FontWeight.w500,
                  color: _verdictFilter == AiVerdict.caution
                      ? AppColors.plusGold
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$totalFiltered résultat(s)'
                '${_verdictFilter != null ? " (filtré)" : ""}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
        ),
        // ── Tableau (page courante) ──
        AdminDataTable(
          columns: hasCheckbox
              ? const [
                  '☐',
                  'Titre',
                  'Titre pour insertion (modifiable)',
                  'Verdict IA',
                  'Raison',
                  'Confiance',
                  // 18/10 — à la place de « Alias candidat ».
                  _colLangue,
                  'Actions',
                ]
              : const [
                  'Titre',
                  'Titre pour insertion (modifiable)',
                  'Verdict IA',
                  'Raison',
                  'Confiance',
                  _colLangue,
                  'Actions',
                ],
          rows: pageItems.map((s) => _buildRow(context, store, s)).toList(),
        ),
        // ── Pagination ──
        if (_totalPages > 1) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Bouton précédent.
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: _shownPage > 0
                    ? () => _goToPage(_shownPage - 1)
                    : null,
                tooltip: 'Page précédente',
              ),
              // Indicateur de page.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Page ${_shownPage + 1} / $_totalPages',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).textTheme.bodyLarge?.color,
                  ),
                ),
              ),
              // Bouton suivant.
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: _shownPage < _totalPages - 1
                    ? () => _goToPage(_shownPage + 1)
                    : null,
                tooltip: 'Page suivante',
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// D3.3 — Case de l'alias candidat des boards Sentinelle : étiquette
/// « 🏷️ Alias : ‹alias› → ‹jeu› » + case COCHÉE PAR DÉFAUT (« Ajouter cet
/// alias à la base à la validation »). Décochée = l'alias ne sera JAMAIS
/// créé (décision §70.7 : zéro alias anarchique). L'état est remonté au
/// parent via [onChanged] (pattern editedTitles).
///
/// Depuis le 18/10, plus de colonne « Alias candidat » (la place sert à la
/// langue pour insertion) : la case s'affiche SOUS le jeu de la cellule
/// « Jeu IA (modifiable) » (« 99% sûr », « Attente 2ème passe ») ou sous le
/// titre pour insertion (« À vérifier », sans colonne de jeu), seulement
/// quand un candidat existe. Quand [candidate] est null, rien n'est affiché.
class _AliasCandidateCell extends StatelessWidget {
  const _AliasCandidateCell({
    required this.candidate,
    required this.checked,
    required this.onChanged,
  });

  /// L'alias candidat lu depuis le jsonb ai_recommendation (null = rien à
  /// afficher).
  final AiAliasCandidate? candidate;

  /// État de la case (cochée par défaut tant que l'admin n'a pas décoché).
  final bool checked;

  /// Remonte le basculement de la case au parent.
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final candidate = this.candidate;
    if (candidate == null) return const SizedBox.shrink();
    return Tooltip(
      message: 'L\'assistant a rattaché ce contenu à « ${candidate.game} » '
          'alors que le nom suggéré d\'origine était « ${candidate.alias} ».\n\n'
          'Case cochée (défaut) : l\'alias « ${candidate.alias} » sera ajouté '
          'aux alias de « ${candidate.game} » à la validation — les prochains '
          'contenus matcheront directement.\n'
          'Décochez pour ne JAMAIS créer cet alias.',
      showDuration: const Duration(seconds: 8),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(12),
      textStyle: const TextStyle(fontSize: 12, color: Colors.white),
      decoration: BoxDecoration(
        color: Colors.grey[900],
        borderRadius: BorderRadius.circular(6),
      ),
      child: InkWell(
        onTap: () => onChanged(!checked),
        borderRadius: BorderRadius.circular(4),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 210),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                checked
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 16,
                color: checked ? AppColors.neonCyan : null,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '🏷️ ${candidate.alias} → ${candidate.game}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: checked ? AppColors.neonCyan : null,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 18/10 — en-tête de la colonne de la langue pour insertion (« 99% sûr »,
/// « Attente 2ème passe », « À vérifier » : au rang de l'ancienne colonne
/// « Alias candidat » ; « Jeux à créer » : avant « Actions »). Non triable.
const String _colLangue = 'Langue pour insertion (modifiable)';

/// Valeur de « Aucune » dans la liste de la langue (pas de langue envoyée).
const String _kAucuneLangue = '';

/// Langue effective d'une ligne, envoyée au serveur à la validation : le
/// choix de l'admin s'il existe dans [choisies] (null = « Aucune »), sinon
/// la proposition de l'analyse ([AiRecommendation.langueProposee]). Toujours
/// l'un des 12 codes ou null ([langueInsertion]).
String? _langueEffective(Suggestion s, Map<String, String?> choisies) =>
    langueInsertion(
      choisie: choisies.containsKey(s.id),
      choix: choisies[s.id],
      proposee: s.aiRecommendation?.langueProposee,
    );

/// Éléments de la liste de la langue, PARTAGÉS par toutes les lignes :
/// « Aucune » puis les 12 codes avec leur drapeau.
final List<DropdownMenuItem<String>> _langueItems = <DropdownMenuItem<String>>[
  const DropdownMenuItem<String>(
    value: _kAucuneLangue,
    child: Text('Aucune', style: TextStyle(fontSize: 12)),
  ),
  for (final AppLanguage langue in kSupportedLanguages)
    DropdownMenuItem<String>(
      value: langue.code,
      child: Text(
        '${langue.flag} ${langue.code}',
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
    ),
];

/// 18/10 — Cellule « Langue pour insertion (modifiable) » : petite liste
/// déroulante (« Aucune » + les 12 codes), dans le style des cellules « Jeu
/// IA » et « Catégorie ». Valeur affichée = choix de l'admin s'il existe,
/// sinon la proposition de l'analyse ; c'est exactement la langue envoyée à
/// la validation ([_langueEffective]). Infobulle : l'origine de la valeur.
class _LangueInsertionCell extends StatelessWidget {
  const _LangueInsertionCell({
    required this.suggestion,
    required this.languesChoisies,
    required this.onChanged,
  });

  final Suggestion suggestion;

  /// Langues choisies par l'admin (source de vérité : l'écran).
  final Map<String, String?> languesChoisies;

  /// Remonte le choix de l'admin (null = « Aucune »).
  final ValueChanged<String?> onChanged;

  /// Origine de la valeur affichée, en français (infobulle).
  static String _origine(AiRecommendation? ai, {required bool choisie}) {
    if (choisie) return 'Choisie à la main';
    return switch (ai?.origineLangueProposee) {
      AiRecommendation.origineDeuxiemePasse => 'Langue entendue (2e passe)',
      AiRecommendation.origineGemma => 'Proposée par Sentinelle (Gemma)',
      AiRecommendation.origineSentinelle => 'Proposée par Sentinelle',
      _ => 'Aucune langue proposée',
    };
  }

  @override
  Widget build(BuildContext context) {
    final ai = suggestion.aiRecommendation;
    final bool choisie = languesChoisies.containsKey(suggestion.id);
    final String? langue = _langueEffective(suggestion, languesChoisies);
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Tooltip(
      message:
          '${_origine(ai, choisie: choisie)}.\n'
          'Langue enregistrée avec le contenu validé — modifiable avant '
          'validation. « Aucune » : contenu sans langue.',
      showDuration: const Duration(seconds: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: ValueKey<String>('langue_insertion_${suggestion.id}'),
          value: langue ?? _kAucuneLangue,
          isExpanded: true,
          isDense: true,
          iconSize: 16,
          borderRadius: BorderRadius.circular(8),
          style: TextStyle(
            fontSize: 12,
            fontWeight: choisie ? FontWeight.w700 : FontWeight.w500,
            color: choisie ? AppColors.neonCyan : muted,
          ),
          items: _langueItems,
          onChanged: (code) {
            if (code == null) return;
            onChanged(code == _kAucuneLangue ? null : code);
          },
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.color,
    required this.title,
    required this.count,
  });

  final IconData icon;
  final Color color;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).canvasColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).textTheme.bodySmall?.color,
          ),
        ),
      ),
    );
  }
}

void _openUrl(String url) async {
  final uri = Uri.parse(url);
  if (await ul.canLaunchUrl(uri)) {
    await ul.launchUrl(uri, mode: ul.LaunchMode.externalApplication);
  }
}

String _cleanTitle(Suggestion s) {
  final shared = s.sharedText;
  if (shared != null && shared.trim().isNotEmpty) {
    final cleaned = shared.replaceAll(RegExp(r'https?://[^\s]+'), '').trim();
    return cleaned.isEmpty ? shared : cleaned;
  }
  return s.url;
}

/// Cellule « Titre » des tableaux de revue : titre + (§119) le jeu que
/// Vision cherchait quand il a trouvé le contenu — repère les recherches qui
/// ramènent du hors-sujet (« 🔎 Vision cherchait : Raft · RU »).
Widget _titleCell(BuildContext context, Suggestion s) {
  final title = Text(
    _cleanTitle(s),
    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
  );
  final search = s.aiRecommendation?.visionSearchLabel;
  if (search == null) return title;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      title,
      const SizedBox(height: 2),
      Text(
        search,
        style: TextStyle(
          fontSize: 11,
          color: Theme.of(context).textTheme.bodySmall?.color,
        ),
      ),
    ],
  );
}

/// Catégorie effective d'insertion pour une suggestion « 99% sûr ».
///
/// Priorité :
/// 1. Catégorie explicitement choisie par l'admin dans la colonne
///    « Catégorie » ([editedCategory], voir
///    [_SentinelleScreenState._editedCategories]) si elle est valide.
/// 2. Présélection intelligente fondée sur l'URL, qui corrige les erreurs
///    fréquentes de l'IA :
///    - URL YouTube → 'video' (une vidéo YouTube est toujours une vidéo,
///      même si l'IA a proposé 'links') ;
///    - page web (non-YouTube) → 'links', sauf si l'IA a proposé 'guides'
///      (page de guide légitime, plus spécifique que 'links').
///
/// ⚠️ Cette fonction est utilisée À LA FOIS pour la valeur affichée dans le
/// dropdown et pour le `categoryOverride` passé à
/// [StoreController.acceptOneClick] : la catégorie vue par l'admin est
/// exactement celle qui sera insérée, même sans modification manuelle.
///
/// P10 L0c : la présélection est celle de [preselectionCategorie] (une seule
/// fonction pour les tableaux, le dialogue de revue et le contrôleur) ; MoD
/// n'est proposé que si l'interrupteur « Catégorie MoD ouverte » est allumé
/// ([modOuvert]) — sinon un choix MoD gardé est ignoré.
String _smartCategoryFor(
  Suggestion s,
  String? editedCategory, {
  required bool modOuvert,
}) {
  if (_categoryOptions(modOuvert).contains(editedCategory)) {
    return editedCategory!;
  }
  return _preselection(s, modOuvert).categorie.name;
}

/// Présélection de la ligne [s] (P10 L0c).
({ContentCategory categorie, NotePreselection note}) _preselection(
  Suggestion s,
  bool modOuvert,
) => preselectionCategorie(
  s.aiRecommendation,
  estVideo: StoreController.isVideoPlatformUrl(s.url),
  modOuvert: modOuvert,
);

/// Valeurs proposées par les colonnes « Catégorie » (MoD si ouvert).
List<String> _categoryOptions(bool modOuvert) => <String>[
  for (final ContentCategory c in ContentCategory.values)
    if (modOuvert || c != ContentCategory.mods) c.name,
];

/// Interrupteur « Catégorie MoD ouverte » du contrôleur.
bool _modOuvert(BuildContext context) =>
    context.read<StoreController>().categorieModOuverte;

/// Libellé affiché d'une catégorie (valeur stockée → écran), celui de
/// [ContentCategory] (D10 : « Guide », « Patch », « MoD », « Links »).
String _categoryLabel(String category) =>
    ContentCategory.values
        .where((ContentCategory c) => c.name == category)
        .firstOrNull
        ?.label ??
    category;

String _formatViews(int? views) {
  if (views == null) return '—';
  if (views >= 1000000) return '${(views / 1000000).toStringAsFixed(1)}M';
  if (views >= 1000) return '${(views / 1000).toStringAsFixed(1)}k';
  return views.toString();
}

String _formatElapsed(Duration d) {
  if (d.inMinutes > 0) return '${d.inMinutes} min';
  return '${d.inSeconds} s';
}

// ---------------------------------------------------------------------------
// Table « Jeux à créer »
// ---------------------------------------------------------------------------

/// Tableau des suggestions marquées « Jeux à créer » : le jeu n'existe pas
/// dans la base mais la vidéo est un tuto/guide valide. L'admin crée le jeu
/// (nom pré-rempli par l'IA, modifiable) puis le contenu est ajouté.
///
/// Comme dans la section « 99% sûr », le nom du jeu (champ texte) et la
/// catégorie (dropdown) sont modifiables avant validation — les valeurs
/// éditées sont remontées à [_SentinelleScreenState] via [onGameNameChanged]
/// et [onCategoryChanged], puis utilisées par « Créer », « Valider
/// sélection » et « Tout accepter » (voir
/// [StoreController.acceptGameToCreate] et
/// [StoreController.acceptAllGamesToCreate]).
class _GamesToCreateTable extends StatefulWidget {
  const _GamesToCreateTable({
    required this.suggestions,
    required this.selectedIds,
    required this.onToggle,
    required this.editedCategories,
    required this.onCategoryChanged,
    required this.editedGames,
    required this.onGameNameChanged,
    required this.editedTitles,
    required this.onTitleChanged,
    required this.languesChoisies,
    required this.onLangueChanged,
  });

  final List<Suggestion> suggestions;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggle;

  /// 18/10 — langues choisies par l'admin (source de vérité :
  /// [_SentinelleScreenState._languesChoisies]). Colonne « Langue pour
  /// insertion (modifiable) » : « Créer », « Valider sélection » et « Tout
  /// accepter » envoient la langue affichée (le choix s'il existe, sinon la
  /// proposition de l'analyse).
  final Map<String, String?> languesChoisies;

  /// 18/10 — remonte la langue choisie dans « Langue pour insertion »
  /// (null = « Aucune »).
  final void Function(String suggestionId, String? code) onLangueChanged;

  /// Catégories modifiées par l'admin (key = suggestion ID, value =
  /// 'video' | 'guides' | 'mods' | 'links'). Source de vérité :
  /// [_SentinelleScreenState._gtcEditedCategories].
  final Map<String, String> editedCategories;

  /// Callback appelé quand l'admin change la catégorie d'une suggestion.
  final void Function(String suggestionId, String category) onCategoryChanged;

  /// Noms de jeu modifiés par l'admin (key = suggestion ID) : amorcent le
  /// champ « nom du jeu ».
  final Map<String, String> editedGames;

  /// Callback appelé à chaque frappe dans le champ « nom du jeu » — remonte
  /// la saisie au parent pour que les validations par lot l'utilisent.
  final void Function(String suggestionId, String gameName) onGameNameChanged;

  /// Titres pour insertion modifiés par l'admin (key = suggestion ID).
  /// Source de vérité : [_SentinelleScreenState._gtcEditedTitles]. Sert à
  /// AMORCER un contrôleur recréé après purge (I-003 / R3) — texte affiché
  /// == texte appliqué à la validation.
  final Map<String, String> editedTitles;

  /// Callback appelé à chaque frappe dans le champ « Titre pour insertion »
  /// — remonte la saisie au parent ([_SentinelleScreenState._gtcEditedTitles])
  /// pour que « Valider sélection » et « Tout accepter » utilisent le titre
  /// saisi, pas seulement le bouton « Créer » de la ligne.
  final void Function(String suggestionId, String title) onTitleChanged;

  @override
  State<_GamesToCreateTable> createState() => _GamesToCreateTableState();
}

class _GamesToCreateTableState extends State<_GamesToCreateTable> {
  static const int _pageSize = 50;
  int _currentPage = 0;

  /// Contrôleurs de texte pour le champ « nom du jeu » éditable.
  /// Keyed par suggestion ID pour préserver la saisie entre les pages.
  final Map<String, TextEditingController> _gameNameControllers = {};

  /// Contrôleurs de texte pour le champ « Titre pour insertion » éditable.
  /// Keyed par suggestion ID pour préserver la saisie entre les pages.
  final Map<String, TextEditingController> _titleControllers = {};

  TextEditingController _controllerFor(Suggestion s) {
    final ai = s.aiRecommendation;
    final suggested = ai?.suggestedGame ?? '';
    return _gameNameControllers.putIfAbsent(
      s.id,
      () => TextEditingController(text: widget.editedGames[s.id] ?? suggested),
    );
  }

  /// Retourne le contrôleur du titre pour une suggestion, pré-rempli avec le
  /// titre calculé ([StoreController.titleForInsertion] : titre YouTube IA
  /// sinon texte partagé nettoyé) à la première utilisation.
  TextEditingController _titleControllerFor(Suggestion s, StoreController store) {
    return _titleControllers.putIfAbsent(
      s.id,
      // Règle 12/09/2026 : le nom de jeu effectif (champ éditable, pré-rempli
      // par l'IA) est passé pour retirer ses mentions du titre pré-rempli.
      // I-003 / R3 : un override de titre CONSERVÉ par le parent (restauration
      // d'un échec partiel) prime sur le pré-rempli calculé — texte affiché
      // == texte appliqué à la validation.
      () {
        final gameText = _controllerFor(s).text.trim();
        return TextEditingController(
          text: widget.editedTitles[s.id] ??
              store.titleForInsertion(
                s,
                gameName: gameText.isNotEmpty
                    ? gameText
                    : s.aiRecommendation?.suggestedGame,
              ),
        );
      },
    );
  }

  /// Supprime de la map les contrôleurs dont l'id n'est plus dans la liste
  /// courante du board (suggestions créées/rejetées) et les dispose.
  /// Appelé en tête de chaque build (F4, chantier Sentinelle) : sans cela,
  /// ils s'accumulaient jusqu'au dispose de l'écran. Même règle que
  /// [_TrustedTableState] : les contrôleurs des AUTRES pages de pagination
  /// sont conservés (saisie préservée entre les pages).
  void _purgeControllers() {
    if (_gameNameControllers.isEmpty && _titleControllers.isEmpty) return;
    final Set<String> liveIds = widget.suggestions.map((s) => s.id).toSet();
    final List<TextEditingController> orphans = <TextEditingController>[];
    for (final map in <Map<String, TextEditingController>>[
      _gameNameControllers,
      _titleControllers,
    ]) {
      for (final id in map.keys
          .where((id) => !liveIds.contains(id))
          .toList()) {
        final TextEditingController? c = map.remove(id);
        if (c != null) orphans.add(c);
      }
    }
    if (orphans.isEmpty) return;
    // Dispose DIFFÉRÉ en post-frame : les TextField des lignes disparues ne
    // sont démontés qu'à la fin de CE build — disposer leurs contrôleurs
    // immédiatement ferait échouer leur removeListener (assert debug
    // « used after being disposed »).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in orphans) {
        c.dispose();
      }
    });
  }

  @override
  void dispose() {
    for (final c in _gameNameControllers.values) {
      c.dispose();
    }
    for (final c in _titleControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get _totalPages =>
      (widget.suggestions.length / _pageSize).ceil().clamp(1, 999999);

  /// Page AFFICHÉE, bornée à la dernière page existante (revue L7-PAN-01 :
  /// même règle que [_TrustedTableState._shownPage]).
  int get _shownPage => _currentPage.clamp(0, _totalPages - 1);

  @override
  void didUpdateWidget(covariant _GamesToCreateTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // L7-PAN-01 : page recalée quand la liste raccourcit.
    _currentPage = _shownPage;
  }

  List<Suggestion> get _page {
    final page = _shownPage;
    final start = page * _pageSize;
    final end = (page + 1) * _pageSize;
    return widget.suggestions.sublist(
      start.clamp(0, widget.suggestions.length),
      end.clamp(0, widget.suggestions.length),
    );
  }

  void _goToPage(int page) {
    setState(() => _currentPage = page.clamp(0, _totalPages - 1));
  }

  /// Cellule « Catégorie (modifiable) » : dropdown compact avec les 3
  /// catégories du catalogue (video / guides / links), présélectionné via
  /// [_smartCategoryFor] (choix de l'admin s'il y en a un, sinon logique
  /// URL : YouTube → video, page web → links). Même comportement que la
  /// section « 99% sûr » : la catégorie affichée est exactement celle qui
  /// sera insérée à la validation.
  Widget _buildCategorySelector(BuildContext context, Suggestion s) {
    final bool modOuvert = _modOuvert(context);
    final options = _categoryOptions(modOuvert);
    final edited = widget.editedCategories[s.id];
    final current = _smartCategoryFor(s, edited, modOuvert: modOuvert);
    // Note de la présélection (« à vérifier », « MoD plus tard ») tant que
    // l'admin n'a rien choisi.
    final String note = options.contains(edited)
        ? ''
        : _preselection(s, modOuvert).note.texte;
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Tooltip(
      message:
          'Catégorie d\'insertion : « ${_categoryLabel(current)} »'
          '${note.isEmpty ? '' : ' ($note)'} — modifiable avant validation. '
          'Présélection : page web → Links, ou MoD si son titre parle d\'un '
          'mod ; vidéo (YouTube, bilibili, '
          'RUTUBE) → Guide, ou Patch / MoD si l\'IA l\'y a classée.',
      showDuration: const Duration(seconds: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: current,
          isExpanded: true,
          isDense: true,
          iconSize: 16,
          borderRadius: BorderRadius.circular(8),
          style: TextStyle(
            fontSize: 12,
            fontWeight: edited != null ? FontWeight.w700 : FontWeight.w500,
            color: edited != null ? AppColors.neonCyan : muted,
          ),
          items: options
              .map(
                (category) => DropdownMenuItem<String>(
                  value: category,
                  child: Text(
                    category == current && note.isNotEmpty
                        ? '${_categoryLabel(category)} · $note'
                        : _categoryLabel(category),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              )
              .toList(),
          onChanged: (newCategory) {
            if (newCategory == null) return;
            widget.onCategoryChanged(s.id, newCategory);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<StoreController>();
    // F4 : purge des contrôleurs orphelins (ids disparus du board).
    _purgeControllers();
    final pageItems = _page;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.suggestions.length} résultat(s)',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).textTheme.bodySmall?.color,
          ),
        ),
        const SizedBox(height: 8),
        AdminDataTable(
          columns: const [
            '☐',
            'Titre',
            'Titre pour insertion (modifiable)',
            'Jeu suggéré (modifiable)',
            'Catégorie (modifiable)',
            'Vues',
            // 18/10 — une ligne peut n'exister que dans ce tableau : la
            // langue envoyée y est affichée et modifiable (pas de tri ici).
            _colLangue,
            'Actions',
          ],
          rows: pageItems.map((s) {
            final ai = s.aiRecommendation;
            final isSelected = widget.selectedIds.contains(s.id);
            final controller = _controllerFor(s);
            final titleController = _titleControllerFor(s, store);
            return [
              // Checkbox.
              InkWell(
                onTap: () => widget.onToggle(s.id),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    isSelected
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 18,
                    color: isSelected ? AppColors.neonViolet : null,
                  ),
                ),
              ),
              // Titre.
              Tooltip(
                message: ai?.youtubeTitle ?? _cleanTitle(s),
                showDuration: const Duration(seconds: 8),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    ai?.youtubeTitle ?? _cleanTitle(s),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: ai?.youtubeTitle != null
                          ? AppColors.neonCyan
                          : null,
                    ),
                  ),
                ),
              ),
              // Titre pour insertion (éditable) : pré-rempli avec le titre
              // calculé (titre YouTube IA sinon texte partagé nettoyé) —
              // c'est le titre enregistré en base (title_admin) à la
              // validation. Chaque frappe est remontée au parent pour que
              // « Valider sélection » / « Tout accepter » utilisent la saisie.
              Tooltip(
                message:
                    'Titre pour insertion : c\'est le titre qui sera '
                    'enregistré pour le contenu validé — modifiable avant '
                    'validation. Pré-rempli avec le titre YouTube ou le '
                    'texte partagé nettoyé.',
                showDuration: const Duration(seconds: 6),
                child: SizedBox(
                  width: 220,
                  child: TextField(
                    controller: titleController,
                    onChanged: (text) => widget.onTitleChanged(s.id, text),
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      hintText: 'Titre pour insertion',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              // Nom du jeu (éditable, pré-rempli par l'IA). Chaque frappe
              // est remontée au parent pour que « Valider sélection » et
              // « Tout accepter » utilisent le nom saisi — pas seulement le
              // bouton « Créer » de la ligne.
              SizedBox(
                width: 180,
                child: TextField(
                  controller: controller,
                  onChanged: (text) => widget.onGameNameChanged(s.id, text),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    hintText: 'Nom du jeu',
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              // Catégorie : dropdown présélectionné intelligemment (YouTube →
              // video, page web → links), choix de l'admin prioritaire.
              _buildCategorySelector(context, s),
              // Vues.
              Text(
                _formatViews(ai?.youtubeViews),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
              // 18/10 — langue pour insertion (modifiable), envoyée par
              // « Créer », « Valider sélection » et « Tout accepter ».
              _LangueInsertionCell(
                suggestion: s,
                languesChoisies: widget.languesChoisies,
                onChanged: (code) => widget.onLangueChanged(s.id, code),
              ),
              // Actions : Créer + Ajouter, Voir le lien, Supprimer.
              // Nettoyage (12/10) : Wrap — passent à la ligne au lieu de
              // déborder (37 à 83 px de trop sous ~1 320 px de large).
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => store.acceptGameToCreate(
                      s,
                      controller.text,
                      categoryOverride: _smartCategoryFor(
                        s,
                        widget.editedCategories[s.id],
                        modOuvert: _modOuvert(context),
                      ),
                      titleOverride: titleController.text,
                      // 18/10 — langue effective (choix, sinon proposition).
                      videoLanguage: _langueEffective(
                        s,
                        widget.languesChoisies,
                      ),
                    ),
                    icon: const Icon(Icons.add_circle_rounded, size: 16),
                    label: const Text('Créer'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.neonGreen,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Voir le lien',
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    onPressed: () => _openUrl(s.url),
                  ),
                  IconButton(
                    tooltip: 'Supprimer',
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    color: AppColors.categoryVideo,
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => ConfirmDialog(
                        title: 'Supprimer cette entrée ?',
                        message:
                            '« ${_cleanTitle(s)} » sera retirée de la file.',
                        confirmLabel: 'Supprimer',
                        destructive: true,
                        onConfirm: () => store.rejectGameToCreate(s),
                      ),
                    ),
                  ),
                ],
              ),
            ];
          }).toList(),
        ),
        // Pagination.
        if (_totalPages > 1) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: _shownPage > 0
                    ? () => _goToPage(_shownPage - 1)
                    : null,
                tooltip: 'Page précédente',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Page ${_shownPage + 1} / $_totalPages',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).textTheme.bodyLarge?.color,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: _shownPage < _totalPages - 1
                    ? () => _goToPage(_shownPage + 1)
                    : null,
                tooltip: 'Page suivante',
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Sections validables en lot de l'écran Sentinelle.
enum _ValidateSection {
  /// « 99% sûr — Implémentable en 1 clic ».
  sure,

  /// « Attente 2ème passe » (décision du propriétaire du 12/10).
  awaiting,
}
