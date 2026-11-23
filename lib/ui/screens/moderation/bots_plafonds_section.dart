// Section « Plafonds des bots » de l'onglet « Réglages » de la Modération
// (P10 L5, conception P10 §5.3, choix 1421 et 1422) : valeur par type,
// écritures et refus du jour (refus en rouge), confirmation d'une hausse,
// « 0 » expliqué. 404 (v97) : « serveur pas encore à jour », sans nouvel
// essai ni geste ; 403 : réservé au compte principal ; 401 : déconnexion.
// Aucun Provider : testable en VM (`test/p10_l5_panneau_test.dart`).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, TextInputFormatter;

import '../../../data/supabase_sync.dart'
    show
        AdminApiException,
        AdminAuthException,
        AdminForbiddenException,
        SupabaseSync,
        errorText,
        isUncertainFailure;
import '../../../domain/bots_plafonds.dart';
import '../../../domain/moderation_actions.dart' show OutcomeTone;
import '../../../domain/moderation_screen_rules.dart'
    show kNothingChangedMessage, parseCeiling;
import '../../widgets/moderation/moderation_ui.dart';
import 'moderation_common.dart';

class BotsPlafondsSection extends StatefulWidget {
  const BotsPlafondsSection({
    super.key,
    required this.sync,
    required this.onAuthError,
    this.refreshSeq = 0,
  });

  final SupabaseSync sync;
  final VoidCallback onAuthError;

  /// « Actualiser » de l'onglet (P10 L13b2, Z03-5) : un changement relit la
  /// section.
  final int refreshSeq;

  @override
  State<BotsPlafondsSection> createState() => _BotsPlafondsSectionState();
}

class _BotsPlafondsSectionState extends State<BotsPlafondsSection> {
  BotsPlafonds? _data;
  String? _error;
  bool _pasAJour = false;
  bool _reserve = false;
  bool _busy = false;
  final Map<String, TextEditingController> _champs =
      <String, TextEditingController>{};
  final Map<String, String?> _erreurs = <String, String?>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void didUpdateWidget(covariant BotsPlafondsSection old) {
    super.didUpdateWidget(old);
    if (old.refreshSeq != widget.refreshSeq && !_busy) unawaited(_load());
  }

  @override
  void dispose() {
    for (final TextEditingController c in _champs.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Remplace les plafonds affichés. Relecture L5 (CRIT-5) : un champ n'est
  /// réécrit que s'il est neuf, non modifié (texte = ancien plafond) ou celui
  /// du type [enregistre] — une saisie en cours ailleurs est gardée.
  void _apply(BotsPlafonds d, {String? enregistre}) {
    final Map<String, int> anciens = <String, int>{
      for (final BotPlafond p in _data?.types ?? const <BotPlafond>[])
        p.type: p.plafond,
    };
    _data = d;
    _error = null;
    // P10 L13b2 (Z03-5) : une lecture réussie efface un « pas à jour » ou un
    // « réservé » d'avant (EF déployée, compte changé, Actualiser).
    _pasAJour = false;
    _reserve = false;
    for (final BotPlafond p in d.types) {
      final TextEditingController? champ = _champs[p.type];
      if (champ == null) {
        _champs[p.type] = TextEditingController(text: '${p.plafond}');
      } else if (p.type == enregistre ||
          champ.text.trim() == '${anciens[p.type]}') {
        champ.text = '${p.plafond}';
        _erreurs[p.type] = null;
      }
    }
  }

  /// Traite un échec commun ; rend vrai s'il est traité (état posé).
  bool _echec(Object e) {
    if (e is AdminAuthException) {
      widget.onAuthError();
      return true;
    }
    if (e is AdminForbiddenException) {
      setState(() => _reserve = true);
      return true;
    }
    if (e is AdminApiException && e.isNotFound) {
      setState(() => _pasAJour = true);
      return true;
    }
    return false;
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final BotsPlafonds d = await widget.sync.fetchBotsPlafonds();
      if (mounted) setState(() => _apply(d));
    } catch (e) {
      if (!mounted) return;
      if (!_echec(e)) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(BotPlafond p) async {
    final int? borne = p.borne;
    if (_busy || borne == null) return;
    final ({int? value, String? error}) lu = parseCeiling(
      _champs[p.type]?.text ?? '',
      max: borne,
    );
    setState(() => _erreurs[p.type] = lu.error);
    final int? valeur = lu.value;
    if (valeur == null) return;
    if (valeur == p.plafond) {
      showModerationSnack(context, kNothingChangedMessage, tone: OutcomeTone.info);
      return;
    }
    if (valeur > p.plafond) {
      final bool ok = await confirmModerationAction(
        context,
        title: kHaussePlafondTitre,
        message: haussePlafondTexte(p.libelle, p.plafond, valeur),
        confirmLabel: 'Relever',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final BotsPlafonds d = await widget.sync.setBotPlafond(p.type, valeur);
      if (!mounted) return;
      setState(() => _apply(d, enregistre: p.type));
      showModerationSnack(context, '${p.libelle} : plafond enregistré.');
    } catch (e) {
      if (!mounted || _echec(e)) return;
      showModerationSnack(context, errorText(e), tone: OutcomeTone.error);
      // Relecture L5 (CRIT-5) : attendue, gestes désactivés jusqu'à sa fin.
      if (isUncertainFailure(e)) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle small =
        Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    if (_pasAJour) {
      return Text(kPlafondsPasAJour,
          key: const Key('bots-plafonds-pas-a-jour'), style: small);
    }
    if (_reserve) {
      return Text(kPlafondsReserves,
          key: const Key('bots-plafonds-reserve'), style: small);
    }
    final BotsPlafonds? d = _data;
    final String? error = _error;
    if (d == null) {
      if (error != null) {
        return ModerationErrorBanner(message: error, onRetry: _load);
      }
      return const Align(alignment: Alignment.centerLeft, child: kButtonSpinner);
    }
    return Column(
      key: const Key('bots-plafonds'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Relecture L5 (CRIT-5) : une relecture en échec reste visible.
        if (error != null) ModerationErrorBanner(message: error, onRetry: _load),
        if (d.jour != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Jour UTC du ${d.jour}',
                key: const Key('bots-plafonds-jour'), style: small),
          ),
        for (final BotPlafond p in d.types) _ligne(p, small),
      ],
    );
  }

  Widget _ligne(BotPlafond p, TextStyle small) {
    final TextEditingController? champ = _champs[p.type];
    final int? borne = p.borne;
    final String? erreur = _erreurs[p.type];
    final bool zero = champ != null && champ.text.trim() == '0';
    return Padding(
      key: ValueKey<String>('bots-plafond-${p.type}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          SizedBox(width: 190, child: Text(p.libelle)),
          if (borne == null || champ == null)
            Text('${p.plafond} par jour', style: small)
          else ...<Widget>[
            SizedBox(
              width: 160,
              child: TextField(
                key: ValueKey<String>('bots-plafond-champ-${p.type}'),
                controller: champ,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  isDense: true,
                  labelText: '0 à $borne par jour',
                  errorText: erreur,
                  helperText: erreur == null && zero ? kPlafondZeroTexte : null,
                  helperStyle: TextStyle(color: Colors.orange.shade700),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            OutlinedButton(
              key: ValueKey<String>('bots-plafond-enregistrer-${p.type}'),
              onPressed: _busy ? null : () => unawaited(_save(p)),
              child: const Text('Enregistrer'),
            ),
          ],
          Text('Aujourd’hui : ${p.ecrites} écrite(s)', style: small),
          if (p.refus > 0)
            Text(
              '${p.refus} refus',
              key: ValueKey<String>('bots-plafond-refus-${p.type}'),
              style: small.copyWith(
                color: ModerationColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}
