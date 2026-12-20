import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart' as ul;

import '../../core/auth/auth_controller.dart';
import '../../core/i18n/app_languages.dart';
import '../../core/i18n/language_chip.dart';
import '../../core/theme/colors.dart';
import '../../domain/models/category.dart';
import '../../domain/models/content.dart';
import '../../domain/models/game.dart';
import '../../state/store_controller.dart';
import '../widgets/admin_data_table.dart';
import '../widgets/choix_date.dart';
import '../widgets/stat_card.dart' show StatusBadge;
import '../widgets/confirm_dialog.dart';

/// Gestion des contenus : liste filtrable + ajout manuel + édition titre + suppression.
class ContentsScreen extends StatefulWidget {
  const ContentsScreen({
    super.key,
    this.vises = const <String>{},
    this.onToutMontrer,
  });

  /// P10 C11 (conception P10 §80, choix 2228) : contenus à décider, envoyés
  /// par Vision2 (identifiants en minuscules) ; non vide : eux seuls, sous un
  /// bandeau.
  final Set<String> vises;

  /// « Tout montrer » du bandeau.
  final VoidCallback? onToutMontrer;

  @override
  State<ContentsScreen> createState() => _ContentsScreenState();
}

class _ContentsScreenState extends State<ContentsScreen> {
  String? _gameFilter; // null = tous
  /// Filtre catégorie : valeur stockée (`video`, `links`, `guides`, `mods`),
  /// null = toutes. §125 : ordre voulu par le propriétaire (« Tous »,
  /// « Vidéo », « Links », « Patch & MoD ») ; P10 L0c : « Guide », « Links »,
  /// « Patch », puis « MoD » (filtre de LECTURE : toujours proposé).
  String? _catFilter;
  static const List<ContentCategory> _categoryFilterOptions = [
    ContentCategory.video,
    ContentCategory.links,
    ContentCategory.guides,
    ContentCategory.mods,
  ];
  /// Filtre langue multi-sélection : codes MAJUSCULES actifs.
  /// Vide = toutes les langues (sauf cas « Sans langue » ci-dessous).
  Set<String> _activeLanguages = <String>{};
  /// Si vrai, inclut aussi les contenus sans langue (`videoLanguage` null).
  /// Cumulable avec [_activeLanguages].
  bool _showNoLanguage = false;
  String _search = '';
  final TextEditingController _searchCtrl = TextEditingController();

  // ── État du tri des colonnes ──
  /// Index de la colonne triée (null = tri par défaut publishedAt DESC).
  /// 0=Titre, 1=Jeu, 2=Catégorie, 3=Créé le, 4=Langue, 5=Checked.
  int? _sortColumnIndex;
  bool _sortAscending = false; // false = décroissant par défaut.

  // ── Pagination ──
  // 100 lignes/page (au lieu de 250) : le DataTable rendait 250 lignes × 8
  // colonnes de widgets à chaque rebuild — trop lourd pendant les resyncs.
  int _currentPage = 0;
  static const int _pageSize = 100;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final StoreController store = context.watch<StoreController>();
    final bool isOwner = context.watch<AuthController>().isOwner;

    List<Content> list = store.contents.where((c) => c.validated).toList();
    if (widget.vises.isNotEmpty) {
      list = list
          .where((c) => widget.vises.contains(c.id.toLowerCase()))
          .toList();
    }
    final int visesLa = list.length;

    // ── Filtres ──
    if (_gameFilter != null) {
      list = list.where((c) => c.gameId == _gameFilter).toList();
    }
    // Filtre catégorie : une seule catégorie (valeur stockée).
    if (_catFilter != null) {
      list = list.where((c) => c.category.name == _catFilter).toList();
    }
    // Filtre langue multi-sélection.
    // - Si _showNoLanguage est vrai, on inclut les contenus sans langue.
    // - Si _activeLanguages est vide ET !_showNoLanguage, on garde tout.
    // - Sinon, on ne garde que les contenus dont la langue est dans l'ensemble.
    if (_activeLanguages.isNotEmpty || _showNoLanguage) {
      list = list.where(passesLanguageFilter).toList();
    }
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      // P10 C13 (Q8 « A ») : le titre, ou un morceau de l'adresse telle
      // qu'en base (un lien collé en entier n'est trouvé que s'il est écrit
      // pareil).
      list = list
          .where((c) =>
              c.displayTitle.toLowerCase().contains(q) ||
              c.url.toLowerCase().contains(q))
          .toList();
    }

    // ── Tri par colonne ──
    _applySort(list, store);

    // ── Pagination locale : découpe la liste filtrée+triée en pages de 100 ──
    final totalPages = (list.length / _pageSize).ceil();
    // Page bornée ; une liste filtrée VIDE ramène à la page 0 (avant, une
    // recherche sans résultat depuis la page 2 levait une RangeError dans
    // `sublist`).
    _currentPage =
        totalPages == 0 ? 0 : _currentPage.clamp(0, totalPages - 1);
    final startIndex = _currentPage * _pageSize;
    final endIndex = startIndex + _pageSize > list.length
        ? list.length
        : startIndex + _pageSize;
    final pagedList = list.sublist(startIndex, endIndex);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Contenus du catalogue',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              FilledButton.icon(
                onPressed: () => _showContentDialog(context, null),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Ajouter un contenu'),
              ),
            ],
          ),
          // P10 L0c : interrupteur « Catégorie MoD ouverte » (compte
          // principal ; propre à ce navigateur ; éteint par défaut, allumé
          // en B4b quand le serveur accepte `mods`).
          if (isOwner)
            SwitchListTile(
              key: const ValueKey<String>('categorie_mod_ouverte'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Catégorie MoD ouverte'),
              subtitle: const Text(
                'Éteint : MoD n\'est pas proposé à l\'écriture, un MoD '
                'proposé est enregistré en Patch (« MoD plus tard »). À '
                'allumer seulement quand le serveur accepte MoD (B4b), dans '
                'chaque navigateur.',
              ),
              value: store.categorieModOuverte,
              onChanged: store.setCategorieModOuverte,
            ),
          if (widget.vises.isNotEmpty)
            _BandeauVises(
              demandes: widget.vises.length,
              la: visesLa,
              // Avant la première lecture, rien ne dit qu'un contenu manque.
              lu: store.sync == null ||
                  store.lastSyncFor(const {SyncDataset.contents}) != null,
              onToutMontrer: widget.onToutMontrer,
            ),
          const SizedBox(height: 16),
          // Barre de recherche
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() {
              _search = v;
              _currentPage = 0;
            }),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Rechercher un contenu (titre ou morceau d\'adresse)…',
              prefixIcon: const Icon(Icons.search_rounded),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 16),
          // Filtres
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _FilterChip(
                label: 'Jeu',
                value: _gameFilter == null
                    ? 'Tous'
                    : store.gameById(_gameFilter!)?.name ?? '—',
                items: store.games.map((g) => g.name).toList(),
                values: store.games.map((g) => g.id).toList(),
                selectedValue: _gameFilter,
                onChanged: (v) => setState(() {
                  _gameFilter = v;
                  _currentPage = 0;
                }),
              ),
              // Libellés = ceux de ContentCategory (une seule source) :
              // « Tous », « Guide », « Links », « Patch », « MoD ».
              _FilterChip(
                label: 'Catégorie',
                value: _categoryFilterOptions
                        .where((c) => c.name == _catFilter)
                        .firstOrNull
                        ?.label ??
                    'Tous',
                items: [for (final c in _categoryFilterOptions) c.label],
                values: [for (final c in _categoryFilterOptions) c.name],
                selectedValue: _catFilter,
                onChanged: (v) => setState(() {
                  _catFilter = v;
                  _currentPage = 0;
                }),
              ),
              // Filtre langue multi-sélection (dialogue avec checkboxes).
              _LanguageFilterButton(
                label: _languageFilterLabel,
                hasSelection:
                    _activeLanguages.isNotEmpty || _showNoLanguage,
                onTap: _showLanguageFilterDialog,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // ── Barre de pagination ──
          if (totalPages > 1) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.first_page_rounded),
                  onPressed: _currentPage > 0
                      ? () => setState(() => _currentPage = 0)
                      : null,
                  tooltip: 'Première page',
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: _currentPage > 0
                      ? () => setState(() => _currentPage--)
                      : null,
                  tooltip: 'Page précédente',
                ),
                const SizedBox(width: 8),
                Text(
                  'Page ${_currentPage + 1} / $totalPages'
                  ' (${startIndex + 1}-$endIndex sur ${list.length})',
                  style:
                      const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: _currentPage < totalPages - 1
                      ? () => setState(() => _currentPage++)
                      : null,
                  tooltip: 'Page suivante',
                ),
                IconButton(
                  icon: const Icon(Icons.last_page_rounded),
                  onPressed: _currentPage < totalPages - 1
                      ? () => setState(() => _currentPage = totalPages - 1)
                      : null,
                  tooltip: 'Dernière page',
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          AdminDataTable(
            columns: const [
              'Titre',
              'Jeu',
              'Catégorie',
              'Publié le',
              'Ajouté le',
              'Langue',
              'Checked',
              'Actions'
            ],
            sortColumnIndex: _sortColumnIndex,
            sortAscending: _sortAscending,
            nonSortableColumns: const ['Actions'],
            onSort: (colIdx) {
              setState(() {
                if (_sortColumnIndex == colIdx) {
                  // Même colonne : on inverse le sens.
                  _sortAscending = !_sortAscending;
                } else {
                  _sortColumnIndex = colIdx;
                  _sortAscending = true;
                }
              });
            },
            rows: pagedList
                .map((c) => [
                      Text(c.displayTitle,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13)),
                      Text(store.gameById(c.gameId)?.name ?? '—',
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.color)),
                      StatusBadge(
                          label: c.category.label, color: c.category.color),
                      Text(_formatDate(c.publishedAt),
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.color)),
                      // Date d'ajout dans la base (created_at).
                      Text(
                          c.createdAt != null
                              ? _formatDate(c.createdAt!)
                              : '—',
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.color)),
                      // Badge de langue (drapeau + code + couleur sémantique).
                      LanguageBadge(
                        languageCode: c.videoLanguage,
                        size: BadgeSize.small,
                      ),
                      // Indicateur "Checked" (vert = vérifié, rouge = non
                      // vérifié). Tooltip : distingue vérifié manuellement
                      // (l'admin — bot Check exclu) / par le bot / non vérifié.
                      Tooltip(
                        message: c.checkedAt != null
                            ? (c.manualCheck
                                ? 'Vérifié manuellement — exclu du bot Check'
                                : 'Vérifié par le bot Check')
                            : 'Non vérifié',
                        child: Icon(
                          c.checkedAt != null
                              ? (c.manualCheck
                                  ? Icons.verified_rounded
                                  : Icons.check_circle_rounded)
                              : Icons.radio_button_unchecked_rounded,
                          size: 16,
                          color: c.checkedAt != null
                              ? Colors.green
                              : Colors.red,
                        ),
                      ),
                      // P10 C11 (Q4) : fenêtre étroite, les boutons passent à la
                      // ligne ; « Supprimer » sortait du tableau.
                      Wrap(
                        children: [
                          // Check manuel : marque le contenu vérifié à la
                          // main → le bot Check ne le reprendra plus jamais
                          // (migration 0053). Inactif si déjà vérifié à la
                          // main ; P10 C11 (choix 2228) : permis après le bot,
                          // dont le « vérifié » n'empêche pas un robot de
                          // l'effacer.
                          IconButton(
                            tooltip: c.manualCheck
                                ? 'Déjà vérifié à la main'
                                : 'Marquer vérifié (manuel)',
                            icon: const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 20),
                            color: c.manualCheck
                                ? Colors.green.withValues(alpha: 0.4)
                                : Colors.green,
                            onPressed: c.manualCheck
                                ? null
                                : () => showDialog<void>(
                                      context: context,
                                      builder: (_) => ConfirmDialog(
                                        title: 'Marquer comme vérifié ?',
                                        message:
                                            '« ${c.displayTitle} » sera marqué vérifié manuellement. '
                                            'Le bot Check ne le reprendra plus (dates, doublons, langues), '
                                            'et aucun robot ne l\'effacera.',
                                        confirmLabel: 'Marquer vérifié',
                                        onConfirm: () =>
                                            store.markContentChecked(c),
                                      ),
                                    ),
                          ),
                          IconButton(
                            tooltip: 'Modifier le titre et l\'URL',
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: () => _showContentDialog(context, c),
                          ),
                          IconButton(
                            tooltip: 'Ouvrir l\'URL',
                            icon: const Icon(Icons.open_in_new_rounded,
                                size: 18),
                            onPressed: () async {
                              // P10 C11 : une adresse sans « https:// » s'ouvre
                              // aussi, comme dans Vision2.
                              final uri = Uri.parse(c.url.contains('://')
                                  ? c.url
                                  : 'https://${c.url.trim()}');
                              if (await ul.canLaunchUrl(uri)) {
                                await ul.launchUrl(uri,
                                    mode: ul.LaunchMode
                                        .externalApplication);
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'Supprimer',
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 20),
                            color: AppColors.categoryVideo,
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => ConfirmDialog(
                                title: 'Supprimer ce contenu ?',
                                message:
                                    '« ${c.displayTitle} » sera retiré du catalogue.',
                                confirmLabel: 'Supprimer',
                                destructive: true,
                                onConfirm: () =>
                                    store.deleteContent(c.id),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ])
                .toList(),
          ),
        ],
      ),
    );
  }

  /// Applique le tri sur [list] en place, selon la colonne et le sens choisis.
  /// Si aucune colonne n'est sélectionnée (_sortColumnIndex == null),
  /// tri par défaut : publishedAt décroissant (plus récent en premier).
  void _applySort(List<Content> list, StoreController store) {
    if (_sortColumnIndex == null) {
      // Tri par défaut : publishedAt décroissant.
      list.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
      return;
    }

    int compare(Content a, Content b) {
      int cmp;
      switch (_sortColumnIndex) {
        case 0: // Titre
          cmp = a.displayTitle
              .toLowerCase()
              .compareTo(b.displayTitle.toLowerCase());
          break;
        case 1: // Jeu
          final nameA = store.gameById(a.gameId)?.name ?? '';
          final nameB = store.gameById(b.gameId)?.name ?? '';
          cmp = nameA.toLowerCase().compareTo(nameB.toLowerCase());
          break;
        case 2: // Catégorie
          cmp = a.category.label.compareTo(b.category.label);
          break;
        case 3: // Publié le (publishedAt = date YouTube)
          cmp = a.publishedAt.compareTo(b.publishedAt);
          break;
        case 4: // Ajouté le (createdAt = date d'ajout en base)
          final createdA = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final createdB = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          cmp = createdA.compareTo(createdB);
          break;
        case 5: // Langue (null remonte en premier en ascendant)
          final langA = a.videoLanguage?.toUpperCase() ?? '';
          final langB = b.videoLanguage?.toUpperCase() ?? '';
          cmp = langA.compareTo(langB);
          break;
        case 6: // Checked (vérifiés en premier en ascendant)
          final checkedA = a.checkedAt != null ? 1 : 0;
          final checkedB = b.checkedAt != null ? 1 : 0;
          cmp = checkedA.compareTo(checkedB);
          break;
        default:
          cmp = 0;
      }
      return _sortAscending ? cmp : -cmp;
    }

    list.sort(compare);
  }

  void _showContentDialog(BuildContext context, Content? existing) {
    showDialog<void>(
      context: context,
      builder: (_) => ContentEditDialog(content: existing),
    );
  }

  /// Vrai si [c] passe le filtre de langue courant (multi-sélection).
  ///
  /// Règles (appelée uniquement quand un filtre est actif) :
  /// - contenu sans langue → gardé seulement si [_showNoLanguage] est vrai ;
  /// - contenu avec langue → gardé si sa langue est dans [_activeLanguages].
  ///   Donc si seule la case « Sans langue » est cochée, les contenus avec
  ///   langue sont exclus (comportement voulu).
  bool passesLanguageFilter(Content c) {
    final lang = c.videoLanguage?.toUpperCase();
    if (lang == null || lang.isEmpty) return _showNoLanguage;
    return _activeLanguages.contains(lang);
  }

  /// Ouvre un dialogue de multi-sélection des langues (12 entrées générées
  /// depuis [kSupportedLanguages] + 1 case « Sans langue »).
  Future<void> _showLanguageFilterDialog() async {
    // Copie de travail locale, appliquée à la fermeture.
    Set<String> tmpActive = Set<String>.of(_activeLanguages);
    bool tmpNoLang = _showNoLanguage;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateDialog) {
            return AlertDialog(
              title: const Text('Filtrer par langue'),
              content: SizedBox(
                width: 340,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Les 12 langues supportées.
                      for (final lang in kSupportedLanguages)
                        CheckboxListTile(
                          dense: true,
                          value: tmpActive.contains(lang.code),
                          onChanged: (v) {
                            setStateDialog(() {
                              if (v == true) {
                                tmpActive.add(lang.code);
                              } else {
                                tmpActive.remove(lang.code);
                              }
                            });
                          },
                          title: Text('${lang.flag} ${lang.label} '
                              '(${lang.code})'),
                        ),
                      const Divider(height: 16),
                      // Cas « Sans langue ».
                      CheckboxListTile(
                        dense: true,
                        value: tmpNoLang,
                        onChanged: (v) {
                          setStateDialog(() => tmpNoLang = v ?? false);
                        },
                        title: const Text('🔇 Sans langue'),
                        subtitle: const Text(
                            'Contenus sans langue associée',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    // Réinitialise le filtre.
                    setStateDialog(() {
                      tmpActive = <String>{};
                      tmpNoLang = false;
                    });
                  },
                  child: const Text('Tout réinitialiser'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Annuler'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Appliquer'),
                ),
              ],
            );
          },
        );
      },
    );

    // Applique la sélection à l'état du widget parent.
    setState(() {
      _activeLanguages = tmpActive;
      _showNoLanguage = tmpNoLang;
      _currentPage = 0; // reset pagination après changement de filtre.
    });
  }

  /// Libellé résumant l'état du filtre langue pour le chip.
  String get _languageFilterLabel {
    final hasLang = _activeLanguages.isNotEmpty;
    final hasNoLang = _showNoLanguage;
    if (!hasLang && !hasNoLang) return 'Toutes';
    // Construit le résumé : « FR, EN (+2) » si > 2 langues, + « +sans ».
    final codes = _activeLanguages.toList()..sort();
    final List<String> parts = <String>[];
    if (codes.length <= 2) {
      parts.addAll(codes);
    } else {
      parts
        ..addAll(codes.sublist(0, 2))
        ..add('+${codes.length - 2}');
    }
    if (hasNoLang) parts.add('∅');
    return parts.join(', ');
  }

  static String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// P10 C11 (choix 2228) : bandeau des contenus envoyés par Vision2.
class _BandeauVises extends StatelessWidget {
  const _BandeauVises({
    required this.demandes,
    required this.la,
    required this.lu,
    required this.onToutMontrer,
  });

  final int demandes;

  /// Contenus demandés encore au catalogue.
  final int la;

  /// Le catalogue a été lu depuis l'ouverture.
  final bool lu;
  final VoidCallback? onToutMontrer;

  @override
  Widget build(BuildContext context) => Card(
        key: const Key('contenus-vises'),
        margin: const EdgeInsets.only(top: 12),
        child: ListTile(
          title: Text(
            'Contenus à regarder, envoyés par Vision2 : $demandes'
            '${lu && la < demandes ? ' — absents du catalogue : ${demandes - la}' : ''}',
          ),
          subtitle: const Text(
            'Ouvrez la page, puis supprimez le contenu, modifiez-le, ou '
            'marquez-le vérifié (seul ce choix le protège des robots). Rien '
            'n\'est compté dans leurs plafonds.',
          ),
          trailing: TextButton(
            onPressed: onToutMontrer,
            child: const Text('Tout montrer'),
          ),
        ),
      );
}

/// Menu déroulant de filtre stylé.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.value,
    required this.items,
    required this.values,
    required this.selectedValue,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> items;
  final List<String> values;
  final String? selectedValue;
  final ValueChanged<String?> onChanged;

  /// Valeur sentinel représentant "Tous" (aucun filtre).
  /// ⚠️ On ne peut pas utiliser `null` comme valeur de PopupMenuItem car
  /// Flutter interprète `onSelected(null)` comme "pas de sélection" et ne
  /// déclenche pas le callback. On utilise donc une chaîne sentinel.
  static const String _allValue = '__all__';

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).canvasColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label : ',
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                  fontWeight: FontWeight.w700)),
          PopupMenuButton<String>(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(value,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700)),
                const Icon(Icons.arrow_drop_down_rounded, size: 18),
              ],
            ),
            onSelected: (v) {
              // La valeur sentinel "__all__" est convertie en null (= pas de filtre).
              onChanged(v == _allValue ? null : v);
            },
            itemBuilder: (_) => [
              const PopupMenuItem<String>(
                  value: _allValue, child: Text('Tous')),
              ...List.generate(items.length,
                  (i) => PopupMenuItem(value: values[i], child: Text(items[i]))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bouton de filtre langue multi-sélection, visuellement cohérent avec
/// [_FilterChip] mais qui ouvre un dialogue (cases à cocher) au lieu d'un
/// popup mono-sélection.
class _LanguageFilterButton extends StatelessWidget {
  const _LanguageFilterButton({
    required this.label,
    required this.hasSelection,
    required this.onTap,
  });

  /// Texte résumant la sélection courante (ex: « Toutes », « FR, EN », « +2 »).
  final String label;

  /// Vrai si au moins une langue (ou « Sans langue ») est sélectionnée —
  /// met en évidence le chip visuellement.
  final bool hasSelection;

  /// Appelé au tap : ouvre le dialogue de multi-sélection.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).canvasColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: hasSelection
                ? accent.withValues(alpha: 0.6)
                : Theme.of(context).dividerColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Langue : ',
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                    fontWeight: FontWeight.w700)),
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: hasSelection ? accent : null)),
            const Icon(Icons.tune_rounded, size: 16),
          ],
        ),
      ),
    );
  }
}

/// Dialog d'ajout / édition d'un contenu.
class ContentEditDialog extends StatefulWidget {
  const ContentEditDialog({
    super.key,
    this.content,
    this.initialUrl,
    this.initialCategory,
    this.initialGameId,
  });
  final Content? content;

  /// Pré-remplissage OPTIONNEL (ajout uniquement) — utilisé par l'annuaire
  /// du menu Scruteur (bouton « Ajouter un contenu » d'un domaine découvert,
  /// plan Scruteur V3 §4.4). Ignoré dès qu'un [content] est fourni (édition :
  /// les valeurs existantes priment). Sans ces paramètres, le comportement
  /// est STRICTEMENT identique à avant leur introduction.
  final String? initialUrl;
  final ContentCategory? initialCategory;
  final String? initialGameId;

  @override
  State<ContentEditDialog> createState() => _ContentEditDialogState();
}

class _ContentEditDialogState extends State<ContentEditDialog> {
  late final TextEditingController _url;
  late final TextEditingController _title;
  late final TextEditingController _image;
  String? _gameId;
  ContentCategory _category = ContentCategory.video;
  DateTime? _publishedAt;
  DateTime? _createdAt;
  String? _videoLanguage;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(
        text: widget.content?.url ?? widget.initialUrl ?? '');
    _title = TextEditingController(
        text: widget.content?.titleAdmin ?? widget.content?.titleSource ?? '');
    _image = TextEditingController(text: widget.content?.imageUrl ?? '');
    _gameId = widget.content?.gameId ?? widget.initialGameId;
    _category = widget.content?.category ??
        widget.initialCategory ??
        ContentCategory.video;
    _publishedAt = widget.content?.publishedAt;
    _createdAt = widget.content?.createdAt;
    _videoLanguage = widget.content?.videoLanguage;
  }

  @override
  void dispose() {
    _url.dispose();
    _title.dispose();
    _image.dispose();
    super.dispose();
  }

  /// P10 L0c : catégories des listes d'écriture — MoD seulement si
  /// l'interrupteur « Catégorie MoD ouverte » est allumé, ou si c'est déjà la
  /// catégorie du contenu modifié.
  List<ContentCategory> _categoriesProposees(StoreController store) => [
    for (final ContentCategory c in ContentCategory.values)
      if (c != ContentCategory.mods ||
          store.categorieModOuverte ||
          widget.content?.category == ContentCategory.mods)
        c,
  ];

  /// Langue de la vidéo (12 langues + « Aucune » = null) : ajout et
  /// modification.
  Widget _langueField() => DropdownButtonFormField<String>(
        key: const Key('content-langue'),
        initialValue: _videoLanguage,
        decoration: const InputDecoration(labelText: 'Langue vidéo'),
        items: [
          const DropdownMenuItem<String>(value: null, child: Text('Aucune')),
          ...kSupportedLanguages.map(
            (lang) => DropdownMenuItem<String>(
              value: lang.code,
              child: Text('${lang.flag} ${lang.label} (${lang.code})'),
            ),
          ),
        ],
        onChanged: (v) => setState(() => _videoLanguage = v),
      );

  /// [verifier] (P10 C11, choix 2228) : marque aussi le contenu vérifié à la
  /// main, seulement si la modification est enregistrée.
  Future<void> _save({bool verifier = false}) async {
    final StoreController store = context.read<StoreController>();
    final String url = _url.text.trim();
    if (url.isEmpty || _gameId == null) return;

    final List<Future<bool>> ecritures = <Future<bool>>[];
    if (widget.content == null) {
      store.addContent(
        gameId: _gameId!,
        category: _category,
        url: url,
        titleAdmin: _title.text,
        imageUrl: _image.text,
        videoLanguage: _videoLanguage,
      );
    } else {
      // Édition : met à jour le titre, l'URL, le jeu et la catégorie.
      // Les dates passent par updateContentDates ci-dessous (flag manuel).
      ecritures.add(store.updateContent(
        widget.content!,
        titleAdmin: _title.text,
        url: url,
        category: _category,
        gameId: _gameId,
        videoLanguage: _videoLanguage,
      ));
      // Dates saisies MANUELLEMENT : persistance dédiée (contents/update-date
      // avec manual:true → manual_date=true, le bot Check n'y touchera plus).
      // Avant le 28/08, la date modifiée ici était silencieusement perdue
      // (jamais envoyée au serveur).
      final orig = widget.content!;
      final pubChanged =
          _publishedAt != null && _publishedAt != orig.publishedAt;
      final creChanged = _createdAt != null && _createdAt != orig.createdAt;
      if (pubChanged || creChanged) {
        ecritures.add(store.updateContentDates(
          orig,
          publishedAt: pubChanged ? _publishedAt : null,
          createdAt: creChanged ? _createdAt : null,
        ));
      }
    }
    Navigator.pop(context);
    if (verifier && !(await Future.wait(ecritures)).contains(false)) {
      await store.markContentChecked(widget.content!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final StoreController store = context.read<StoreController>();
    final bool edit = widget.content != null;
    final List<Game> games = store.games;

    return AlertDialog(
      title: Text(edit
          ? 'Modifier le contenu'
          : 'Ajouter un contenu (Guide, Patch, MoD, Links)'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (games.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Ajoutez d\'abord au moins un jeu.',
                  style: TextStyle(color: AppColors.categoryVideo, fontSize: 13),
                ),
              ),
            // En édition, on peut changer le titre, l'URL et la catégorie.
            if (edit) ...[
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                  labelText: 'Titre administrateur *',
                  helperText: 'C\'est ce titre que verront les utilisateurs.'),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _url,
                decoration: const InputDecoration(
                  labelText: 'URL *',
                  helperText: 'Lien YouTube (vidéo) ou page web'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ContentCategory>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Catégorie'),
                items: _categoriesProposees(store)
                    .map((c) => DropdownMenuItem(
                          value: c,
                          child: Row(children: [
                            Icon(c.icon, size: 18, color: c.color),
                            const SizedBox(width: 8),
                            Text(c.label),
                          ]),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _category = v ?? _category),
              ),
              const SizedBox(height: 12),
              // Date « Publié le » (date YouTube/site source, modifiable
              // manuellement — la saisie pose manual_date=true, le bot
              // Check ne la recherchera plus).
              InkWell(
                onTap: () async {
                  final picked = await choisirDate(
                    context: context,
                    initialDate: _publishedAt ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) {
                    setState(() => _publishedAt = picked);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Publié le (date source)',
                    helperText:
                        'Date saisie manuellement : le bot Check n\'y touchera plus.',
                    suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                  ),
                  child: Text(
                    _publishedAt != null
                        ? '${_publishedAt!.day.toString().padLeft(2, '0')}/${_publishedAt!.month.toString().padLeft(2, '0')}/${_publishedAt!.year}'
                        : 'Non définie',
                    style: TextStyle(
                      fontSize: 14,
                      color: _publishedAt != null
                          ? null
                          : Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Date « Ajouté le » (date d'insertion dans la base).
              InkWell(
                onTap: () async {
                  final picked = await choisirDate(
                    context: context,
                    initialDate: _createdAt ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) {
                    setState(() => _createdAt = picked);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Ajouté le (base de données)',
                    helperText:
                        'Date saisie manuellement : le bot Check n\'y touchera plus.',
                    suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                  ),
                  child: Text(
                    _createdAt != null
                        ? '${_createdAt!.day.toString().padLeft(2, '0')}/${_createdAt!.month.toString().padLeft(2, '0')}/${_createdAt!.year}'
                        : 'Non définie',
                    style: TextStyle(
                      fontSize: 14,
                      color: _createdAt != null
                          ? null
                          : Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Jeu (modifiable en édition pour déplacer le contenu).
              DropdownButtonFormField<String>(
                initialValue: _gameId,
                decoration: const InputDecoration(labelText: 'Jeu'),
                items: games
                    .map((g) => DropdownMenuItem(
                          value: g.id,
                          child: Text(g.name),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _gameId = v),
              ),
              const SizedBox(height: 12),
              _langueField(),
            ] else ...[
              DropdownButtonFormField<String>(
                initialValue: _gameId,
                decoration: const InputDecoration(labelText: 'Jeu *'),
                items: games
                    .map((g) => DropdownMenuItem(
                          value: g.id,
                          child: Text(g.name),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _gameId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ContentCategory>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Catégorie *'),
                items: _categoriesProposees(store)
                    .map((c) => DropdownMenuItem(
                          value: c,
                          child: Row(children: [
                            Icon(c.icon, size: 18, color: c.color),
                            const SizedBox(width: 8),
                            Text(c.label),
                          ]),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _category = v ?? _category),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _url,
                decoration: const InputDecoration(
                    labelText: 'URL *',
                    helperText: 'Lien YouTube (vidéo) ou page web'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                    labelText: 'Titre administrateur *',
                    helperText: 'Titre affiché dans l\'app mobile'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _image,
                decoration: const InputDecoration(
                    labelText: 'URL image d\'aperçu (optionnel)',
                    helperText: 'Sinon, extraction auto pour YouTube'),
              ),
              // P10 L5 (choix 1424) : langue à l'ajout manuel.
              const SizedBox(height: 12),
              _langueField(),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        if (edit && !widget.content!.manualCheck)
          OutlinedButton(
            key: const Key('contenu-enregistrer-verifie'),
            onPressed: () => _save(verifier: true),
            child: const Text('Enregistrer et marquer vérifié'),
          ),
        FilledButton(
          onPressed: _save,
          child: Text(edit ? 'Enregistrer' : 'Ajouter'),
        ),
      ],
    );
  }
}
