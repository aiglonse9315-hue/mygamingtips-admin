// ============================================================================
// Dialogue « Annuaire de sites » (menu Scruteur) — routes annuaire-lignes/*
// ============================================================================
// Une seule vue : ajout d'une unité, filtre d'état et recherche, liste
// paginée (50 par page), gestes par ligne (Activer, Remettre à vérifier,
// Ignorer ; Supprimer réservé au compte principal ; Ajouter un contenu).
// L'état vit dans une AnnuaireVue créée à l'ouverture et jetée à la
// fermeture. Textes venus du serveur (unité, dates, codes inconnus) : NON
// FIABLES, affichés par UntrustedSelectable / UntrustedLine, jamais comme
// lien ni mise en forme.
// ============================================================================

import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../../domain/annuaire_lignes.dart';
import '../../domain/models/category.dart';
import '../../state/annuaire_vue.dart';
import '../widgets/moderation/moderation_ui.dart'
    show UntrustedLine, UntrustedSelectable;
import 'contents_screen.dart' show ContentEditDialog;

class AnnuaireDialog extends StatefulWidget {
  const AnnuaireDialog({
    super.key,
    required this.creerVue,
    required this.deconnecter,
  });

  /// Fabrique la vue ; reçoit le rappel de fin de session (401).
  final AnnuaireVue Function(VoidCallback onSessionFinie) creerVue;

  /// Déconnexion, appelée APRÈS la fermeture du dialogue.
  final VoidCallback deconnecter;

  @override
  State<AnnuaireDialog> createState() => _AnnuaireDialogState();
}

class _AnnuaireDialogState extends State<AnnuaireDialog> {
  late final AnnuaireVue _vue;
  final TextEditingController _ajout = TextEditingController();
  final TextEditingController _recherche = TextEditingController();

  @override
  void initState() {
    super.initState();
    _vue = widget.creerVue(_sessionFinie);
    _vue.addListener(_rafraichir);
    // Serveur marqué « pas encore à jour » : aucun appel sans « Réessayer ».
    if (!_vue.serveurAncien) _vue.charger(0);
  }

  void _rafraichir() {
    if (mounted) setState(() {});
  }

  /// 401 : ferme ce dialogue (et ce qui est ouvert au-dessus), PUIS
  /// déconnecte.
  void _sessionFinie() {
    if (mounted) {
      final ModalRoute<Object?>? route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        final NavigatorState nav = Navigator.of(context);
        nav.popUntil((Route<dynamic> r) => r == route);
        if (route.isCurrent) nav.pop();
      }
    }
    widget.deconnecter();
  }

  @override
  void dispose() {
    _vue.removeListener(_rafraichir);
    _vue.dispose();
    _ajout.dispose();
    _recherche.dispose();
    super.dispose();
  }

  Future<void> _ajouter() async {
    final String saisie = _ajout.text;
    final bool ok = _vue.bannis
        ? await _vue.bannir(saisie)
        : await _vue.ajouter(saisie);
    if (ok && mounted && _ajout.text == saisie) {
      _ajout.clear();
    }
  }

  void _chercher() =>
      _vue.filtrer(etat: _vue.etat, recherche: _recherche.text);

  void _ajouterContenu(LigneAnnuaire l) {
    showDialog<void>(
      context: context,
      builder: (_) => ContentEditDialog(
        initialUrl: lienPreRempli(l.unite),
        initialCategory: ContentCategory.links,
      ),
    );
  }

  Future<void> _supprimer(LigneAnnuaire l) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Supprimer cette unité ?'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              UntrustedSelectable(
                l.unite,
                key: const Key('annuaire_confirmation_unite'),
                fontSize: 13,
              ),
              const SizedBox(height: 12),
              const Text(
                'L’unité sera marquée supprimée au serveur. Les bots ne la '
                'recréent pas ; elle revient seulement par « Ajouter » du '
                'compte principal, ou par une décision prise dans Vision2 '
                'après cette suppression.',
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok == true) await _vue.supprimer(l);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('📂 Annuaire de sites'),
      content: SizedBox(
        width: 760,
        height: 600,
        child: _vue.serveurAncien ? _serveurAncien() : _contenu(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }

  Widget _serveurAncien() => Center(
    key: const Key('annuaire_serveur_ancien'),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(Icons.update_rounded, size: 32, color: Colors.orange),
        const SizedBox(height: 12),
        const Text(kAnnuaireServeurPasAJour, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _vue.chargement ? null : () => _vue.charger(0),
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Réessayer'),
        ),
      ],
    ),
  );

  Widget _contenu() {
    final bool occupe = _vue.occupe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const Key('annuaire_ajout'),
                controller: _ajout,
                maxLength: kAnnuaireSaisieMax,
                decoration: InputDecoration(
                  labelText: _vue.bannis
                      ? 'Bannir un site (exemple.com)'
                      : 'Ajouter une unité (exemple.com)',
                  isDense: true,
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: occupe ? null : (_) => _ajouter(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: occupe ? null : _ajouter,
              icon: Icon(
                _vue.bannis ? Icons.block_rounded : Icons.add_rounded,
                size: 18,
              ),
              label: Text(_vue.bannis ? 'Bannir' : 'Ajouter'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            DropdownButton<String?>(
              key: const Key('annuaire_filtre'),
              value: _vue.etat,
              onChanged: occupe
                  ? null
                  : (String? e) =>
                        _vue.filtrer(etat: e, recherche: _recherche.text),
              items: <DropdownMenuItem<String?>>[
                for (final String? e in <String?>[
                  null,
                  ...kEtatsAnnuaire,
                  kFiltreBannis,
                ])
                  DropdownMenuItem<String?>(
                    value: e,
                    child: Text(filtreLabel(e)),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const Key('annuaire_recherche'),
                controller: _recherche,
                maxLength: kAnnuaireRechercheMax,
                decoration: const InputDecoration(
                  labelText: 'Chercher dans l’unité',
                  isDense: true,
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: occupe ? null : (_) => _chercher(),
              ),
            ),
            IconButton(
              tooltip: 'Chercher',
              onPressed: occupe ? null : _chercher,
              icon: const Icon(Icons.search_rounded),
            ),
          ],
        ),
        if (_vue.message != null) _bandeau(_vue.message!, _vue.messageErreur),
        if (_vue.erreurListe != null)
          Row(
            children: <Widget>[
              Expanded(child: _bandeau(_vue.erreurListe!, true)),
              TextButton.icon(
                onPressed: occupe ? null : _vue.recharger,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        const SizedBox(height: 8),
        Expanded(child: _liste(occupe)),
        _pagination(occupe),
      ],
    );
  }

  Widget _bandeau(String texte, bool erreur) {
    final Color c = erreur ? Colors.red : AppColors.neonGreen;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      // Le message peut contenir l'unité (déjà passée par oneLinePreview).
      child: Text(texte, key: const Key('annuaire_message')),
    );
  }

  Widget _liste(bool occupe) {
    if (_vue.chargement && _vue.lignes.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_vue.bannis) return _listeBannis(occupe);
    if (_vue.lignes.isEmpty) {
      return Center(
        child: Text(
          _vue.erreurListe != null ? '' : 'Aucune unité dans cette vue.',
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }
    return ListView.separated(
      itemCount: _vue.lignes.length,
      separatorBuilder: (_, _) =>
          Divider(height: 1, color: Colors.grey.withValues(alpha: 0.15)),
      itemBuilder: (_, int i) {
        // Ligne capturée à l'affichage : un geste vise toujours la ligne vue.
        final LigneAnnuaire l = _vue.lignes[i];
        return _tuile(l, occupe);
      },
    );
  }

  Widget _tuile(LigneAnnuaire l, bool occupe) => AnnuaireLigneTile(
    ligne: l,
    principal: _vue.principal,
    occupe: occupe,
    onDecider: (String e) => _vue.decider(l, e),
    onSupprimer: () => _supprimer(l),
    onAjouterContenu: () => _ajouterContenu(l),
  );

  /// Vue « Bannis » (P10 §79, choix 2191) : les sites ignorés par un humain,
  /// puis la liste du programme, en lecture seule.
  Widget _listeBannis(bool occupe) {
    const TextStyle titre = TextStyle(fontWeight: FontWeight.bold);
    const TextStyle petit = TextStyle(fontSize: 12, color: Colors.grey);
    return ListView(
      key: const Key('annuaire_bannis'),
      children: <Widget>[
        const Text(
          'Le Scruteur ne propose jamais ces sites (les vidéos passent par '
          'Vision). Un changement fait ici arrive dans Vision2 après « Synchro '
          'annuaire ».',
          style: petit,
        ),
        const SizedBox(height: 8),
        Text('Tes sites ignorés (${_vue.total})', style: titre),
        if (_vue.lignes.isEmpty && _vue.erreurListe == null)
          const Text('Aucun site ignoré dans cette vue.', style: petit),
        for (final LigneAnnuaire l in _vue.lignes) _tuile(l, occupe),
        const SizedBox(height: 12),
        const Text('Liste du programme (lecture seule)', style: titre),
        for (final MapEntry<String, List<String>> f
            in kBannisDuProgramme.entries)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SelectableText('${f.key} : ${f.value.join(', ')}'),
          ),
      ],
    );
  }

  Widget _pagination(bool occupe) {
    if (_vue.total == 0) return const SizedBox(height: 40);
    return SizedBox(
      height: 40,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          IconButton(
            tooltip: 'Page précédente',
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: _vue.page > 0 && !occupe
                ? () => _vue.charger(_vue.page - 1)
                : null,
          ),
          Text(
            'page ${_vue.page + 1} / ${_vue.pages} · ${_vue.total} unité(s)',
            key: const Key('annuaire_pagination'),
            style: const TextStyle(fontSize: 12),
          ),
          IconButton(
            tooltip: 'Page suivante',
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: _vue.page < _vue.pages - 1 && !occupe
                ? () => _vue.charger(_vue.page + 1)
                : null,
          ),
        ],
      ),
    );
  }
}

/// Une ligne de l'annuaire : état, unité entière (texte non fiable),
/// détails, gestes.
class AnnuaireLigneTile extends StatelessWidget {
  const AnnuaireLigneTile({
    super.key,
    required this.ligne,
    required this.principal,
    required this.occupe,
    required this.onDecider,
    required this.onSupprimer,
    required this.onAjouterContenu,
  });

  final LigneAnnuaire ligne;
  final bool principal;
  final bool occupe;
  final void Function(String etat) onDecider;
  final VoidCallback onSupprimer;
  final VoidCallback onAjouterContenu;

  @override
  Widget build(BuildContext context) {
    final LigneAnnuaire l = ligne;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _badgeEtat(l),
              const SizedBox(width: 8),
              Expanded(
                child: UntrustedSelectable(
                  l.unite,
                  key: const Key('annuaire_unite'),
                  fontSize: 13,
                ),
              ),
            ],
          ),
          if (horsMinuscules(l.unite))
            const Text(
              'majuscules : introuvable par la recherche',
              style: TextStyle(fontSize: 11, color: Colors.orange),
            )
          else if (lienPreRempli(l.unite) == null)
            const Text(
              'caractères inhabituels : lis l’unité de près avant un geste',
              style: TextStyle(fontSize: 11, color: Colors.orange),
            ),
          for (final String d in detailsLigne(l))
            UntrustedLine(
              d,
              max: 200,
              style: const TextStyle(fontSize: 11.5, color: Colors.grey),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              if (l.decidable)
                for (final String g in kGestesAnnuaire)
                  // Ignoré par le Scruteur seul : encore proposé, donc encore
                  // à ignorer par le propriétaire.
                  if (l.etat != g || (g == 'ignore' && !l.ignoreeParHumain))
                    OutlinedButton(
                      onPressed: occupe ? null : () => onDecider(g),
                      child: Text(gesteLabel(g)),
                    ),
              if (!l.autreVersion)
                OutlinedButton.icon(
                  onPressed: occupe ? null : onAjouterContenu,
                  icon: const Icon(Icons.add_link_rounded, size: 16),
                  label: const Text('Ajouter un contenu'),
                ),
              if (!l.autreVersion && principal)
                OutlinedButton.icon(
                  key: const Key('annuaire_supprimer'),
                  onPressed: occupe ? null : onSupprimer,
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Supprimer'),
                ),
              if (!l.autreVersion && !principal)
                const Tooltip(
                  message: 'Réservé au compte principal',
                  child: OutlinedButton(
                    key: Key('annuaire_supprimer'),
                    onPressed: null,
                    child: Text('Supprimer (compte principal)'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _badgeEtat(LigneAnnuaire l) {
    final (Color color, String label) = l.autreVersion
        ? (Colors.grey, 'autre version')
        : switch (l.etat) {
            'actif' => (AppColors.neonGreen, 'actif'),
            'ignore' => (
              Colors.grey,
              l.ignoreeParHumain ? 'ignoré par toi' : 'ignoré par le Scruteur',
            ),
            'a_verifier' => (AppColors.categoryLink, 'à vérifier'),
            'candidat' => (AppColors.plusGold, 'candidat'),
            _ => (Colors.orange, 'illisible'),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
