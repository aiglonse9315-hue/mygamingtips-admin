// Onglet « Lectures » de l'écran Modération (P10 A1174a ; conception
// tools/PLAN_VISION2_P10_CONCEPTION.md §70, choix 2091 ; réponse Q9 « A » du
// propriétaire, 06/12/2026) : `moderation/lectures-list` (pages de 50),
// comptes de joueurs qui touchent les limites de lecture de l'appli plusieurs
// jours (seuil et fenêtre lus du serveur) et suspensions en cours. Colonnes :
// Compte (pseudo, adresse ; texte brut révélé) · Jours · Refus · Limites ·
// Dernière · État · Actions.
//
// Actions (compte principal) : « Suspendre la lecture » (compte non
// suspendu) ou « Lever » (compte suspendu), chacune après confirmation ;
// ensuite : bilan, relecture de la page et de l'en-tête. La suspension est à
// part du bannissement des partages (silencieux), que l'onglet ne touche pas.
//
// Aucun Provider : testable en VM.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/supabase_sync.dart'
    show
        AdminAuthException,
        AdminForbiddenException,
        SupabaseSync,
        errorText,
        isUncertainFailure;
import '../../../domain/models/lectures_appli.dart';
import '../../../domain/moderation_actions.dart' show OutcomeTone;
import '../../../domain/moderation_screen_rules.dart';
import '../../../domain/moderation_text.dart';
import '../../widgets/moderation/moderation_ui.dart';
import 'moderation_common.dart';

class LecturesTab extends StatefulWidget {
  const LecturesTab({
    super.key,
    required this.sync,
    required this.onAuthError,
    this.onChanged,
    this.refreshSeq = 0,
  });

  final SupabaseSync sync;
  final VoidCallback onAuthError;

  /// Après une suspension ou une levée : relire l'en-tête.
  final VoidCallback? onChanged;
  final int refreshSeq;

  @override
  State<LecturesTab> createState() => _LecturesTabState();
}

class _LecturesTabState extends State<LecturesTab> {
  static const List<ModerationColumn> _columns = <ModerationColumn>[
    ModerationColumn('Compte', flex: 6),
    ModerationColumn('Jours', flex: 2),
    ModerationColumn('Refus', flex: 2),
    ModerationColumn('Limites', flex: 4),
    ModerationColumn('Dernière', flex: 3),
    ModerationColumn('État', flex: 3),
    ModerationColumn('Actions', flex: 4),
  ];

  LecturesPage? _data;
  int _page = 0;
  bool _loading = false;
  bool _forbidden = false;
  String? _error;
  int _loadSeq = 0;
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load(0));
    });
  }

  @override
  void didUpdateWidget(LecturesTab old) {
    super.didUpdateWidget(old);
    if (old.refreshSeq != widget.refreshSeq) unawaited(_load(_page));
  }

  Future<void> _load(int page) async {
    final int seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final LecturesPage p = await widget.sync.fetchLectures(
        page: page,
        pageSize: kLecturesPageSize,
      );
      if (!mounted || seq != _loadSeq) return;
      // Page au-delà de la fin (liste raccourcie : levée, fenêtre glissante) : la dernière page valide, toujours
      // plus petite (la relecture finit à la page 0).
      if (page > 0 && p.suspects.isEmpty) {
        final int derniere = p.total > 0 ? (p.total - 1) ~/ kLecturesPageSize : 0;
        unawaited(_load(derniere < page ? derniere : page - 1));
        return;
      }
      setState(() {
        _data = p;
        _page = page;
        _loading = false;
        _forbidden = false;
      });
    } on AdminAuthException {
      if (mounted && seq == _loadSeq) setState(() => _loading = false);
      widget.onAuthError();
    } on AdminForbiddenException {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _forbidden = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = errorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _onAction(LectureSuspect s) async {
    final bool lever = s.suspendu;
    final String compte = s.pseudo ?? s.email ?? s.userId;
    final bool ok = await confirmModerationAction(
      context,
      title: lever ? kLeverLectureTitle : kSuspendreLectureTitle,
      message: lever
          ? leverLectureMessage(oneLinePreview(compte, max: 60))
          : suspendreLectureMessage(oneLinePreview(compte, max: 60)),
      confirmLabel: lever ? 'Lever' : 'Suspendre la lecture',
      destructive: !lever,
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(s.userId));
    try {
      final String r = lever
          ? await widget.sync.leverLecture(s.userId)
          : await widget.sync.suspendreLecture(s.userId);
      if (!mounted) return;
      showModerationSnack(
        context,
        lever ? leverLectureBilan(r) : suspendreLectureBilan(r),
      );
      unawaited(_load(_page));
      widget.onChanged?.call();
    } on AdminAuthException {
      widget.onAuthError();
    } catch (e) {
      if (!mounted) return;
      showModerationSnack(context, errorText(e), tone: OutcomeTone.error);
      // Issue inconnue : l'écriture a pu aboutir — relire la page ET l'en-tête.
      if (isUncertainFailure(e)) {
        unawaited(_load(_page));
        widget.onChanged?.call();
      }
    } finally {
      if (mounted) setState(() => _busy.remove(s.userId));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_forbidden) return const ModerationForbiddenView();
    final ThemeData theme = Theme.of(context);
    final TextStyle small = theme.textTheme.bodySmall ?? const TextStyle();
    final String? error = _error;
    final LecturesPage? d = _data;
    return ListView(
      padding: const EdgeInsets.only(top: 16, bottom: 16),
      children: <Widget>[
        Text(
          lecturesHelp(d?.seuilJours ?? 3, d?.fenetreJours ?? 7),
          key: const Key('moderation-lectures-help'),
          style: small,
        ),
        const SizedBox(height: 12),
        if (error != null) ...<Widget>[
          ModerationErrorBanner(message: error, onRetry: () => _load(_page)),
          const SizedBox(height: 12),
        ],
        if (d == null && error == null)
          const ModerationLoadingView()
        else if (d != null && d.suspects.isEmpty)
          const ModerationEmptyView(
            icon: Icons.verified_user_outlined,
            message: kNoLecturesMessage,
            messageKey: Key('moderation-lectures-empty'),
          )
        else if (d != null) ...<Widget>[
          ModerationPaginationBar(
            page: _page,
            pageSize: kLecturesPageSize,
            total: d.total,
            loading: _loading,
            range: false,
            onPage: (int p) => unawaited(_load(p)),
          ),
          const SizedBox(height: 8),
          ModerationTable(
            key: const Key('moderation-lectures-table'),
            columns: _columns,
            minWidth: 1000,
            rowKeys: <Key>[
              for (final LectureSuspect s in d.suspects)
                ValueKey<String>('moderation-lecture-row-${s.userId}'),
            ],
            rows: <List<Widget>>[
              for (final LectureSuspect s in d.suspects) _row(s, d, small),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _row(LectureSuspect s, LecturesPage d, TextStyle small) {
    final bool busy = _busy.contains(s.userId);
    final String? pseudo = s.pseudo;
    final String? email = s.email;
    return <Widget>[
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Infobulles : la valeur entière (caractères invisibles révélés) et l'identifiant du compte.
          RevealedCell(
            oneLinePreview(pseudo ?? '—', max: 60),
            key: ValueKey<String>('moderation-lecture-pseudo-${s.userId}'),
            tooltip: pseudo == null ? null : revealInvisibles(pseudo).text,
          ),
          RevealedCell(
            email == null ? s.userId : oneLinePreview(email, max: 80),
            key: ValueKey<String>('moderation-lecture-email-${s.userId}'),
            monospace: email == null,
            tooltip: email == null ? s.userId : '${revealInvisibles(email).text}\n${s.userId}',
          ),
        ],
      ),
      Text('${s.jours} / ${d.fenetreJours}', style: small),
      Text('${s.refus}', style: small),
      Text(
        s.limites.isEmpty ? '—' : s.limites.map(limiteLectureLabel).join(', '),
        style: small,
      ),
      Text(formatModerationDate(s.derniere), style: small),
      Text(
        s.suspendu
            ? 'Suspendu le ${formatModerationDate(s.suspenduLe)}'
                  '${s.suspenduPar == null ? '' : ' par ${s.suspenduPar}'}'
            : 'Actif',
        key: ValueKey<String>('moderation-lecture-etat-${s.userId}'),
        style: small,
      ),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: <Widget>[
          OutlinedButton(
            key: ValueKey<String>(
              'moderation-lecture-${s.suspendu ? 'lever' : 'suspendre'}-${s.userId}',
            ),
            onPressed: busy ? null : () => unawaited(_onAction(s)),
            child: Text(s.suspendu ? 'Lever' : 'Suspendre la lecture'),
          ),
          if (busy) kButtonSpinner,
        ],
      ),
    ];
  }
}
