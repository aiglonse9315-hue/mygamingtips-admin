// Pur (VM) — P10 L0c (conception P10 §5 bis.5 et §19) : SEULE fonction de
// présélection de la catégorie d'insertion d'une suggestion analysée, pour
// les tableaux de Sentinelle (« 99 % sûr », « À vérifier », « Jeux à
// créer »), le dialogue de revue et les validations du contrôleur.
import 'models/category.dart';
import 'models/suggestion.dart';

/// Marque affichée à côté d'une présélection.
enum NotePreselection {
  aucune,

  /// Patch par défaut : l'avis ne dit pas si c'est un Patch ou un MoD.
  aVerifier,

  /// MoD proposé, enregistré en Patch tant que l'interrupteur « Catégorie
  /// MoD ouverte » est éteint (le reclassement B4b le reprendra).
  modPlusTard;

  /// Texte court ajouté au libellé ; vide pour [aucune].
  String get texte => switch (this) {
    NotePreselection.aucune => '',
    NotePreselection.aVerifier => 'à vérifier',
    NotePreselection.modPlusTard => 'MoD plus tard',
  };
}

/// Catégorie présélectionnée pour l'avis [ai] d'un contenu.
///
/// [estVideo] : l'URL est celle d'une plateforme vidéo (sinon → Links, ou
/// MoD si `patch_mod_hint.family` vaut « mod »).
/// Avis `guides` (Patch et MoD, choix 1196) : `category_v` 3 et plus →
/// `categorie_fine` ; `category_v` 2 (avant la séparation) →
/// `patch_mod_hint.family` ; sans l'un ni l'autre → Patch « à vérifier ».
/// Avant `category_v` 2, « guides » était un guide écrit → Guide (§123).
({ContentCategory categorie, NotePreselection note}) preselectionCategorie(
  AiRecommendation? ai, {
  required bool estVideo,
  required bool modOuvert,
}) {
  ({ContentCategory categorie, NotePreselection note}) de(
    ContentCategory c, [
    NotePreselection note = NotePreselection.aucune,
  ]) {
    if (c == ContentCategory.mods && !modOuvert) {
      return (
        categorie: ContentCategory.guides,
        note: NotePreselection.modPlusTard,
      );
    }
    return (categorie: c, note: note);
  }

  // 12/12/2026 (demande du propriétaire) : page web dont le TITRE parle d'un
  // mod (indice posé par les règles de Sentinelle) → MoD, sinon Links.
  if (!estVideo) {
    return de(
      ai?.familleIndice?.trim().toLowerCase() == 'mod'
          ? ContentCategory.mods
          : ContentCategory.links,
    );
  }
  final String? proposee = ai?.suggestedCategory?.trim().toLowerCase();
  if (proposee == 'mods' || proposee == 'mod') return de(ContentCategory.mods);
  final int version = ai?.categoryVersion ?? 0;
  if ((proposee != 'guides' && proposee != 'guide') || version < 2) {
    return de(ContentCategory.video);
  }
  final String? famille = version >= 3 ? ai?.categorieFine : ai?.familleIndice;
  return switch (famille?.trim().toLowerCase()) {
    'mod' => de(ContentCategory.mods),
    'patch' => de(ContentCategory.guides),
    _ => de(ContentCategory.guides, NotePreselection.aVerifier),
  };
}

/// Libellé de la catégorie proposée par l'avis (infobulle « Catégorie
/// suggérée ») : `guides` lu comme Patch ou MoD d'après `categorie_fine`
/// (`category_v` 3 et plus) ou l'indice (`category_v` 2) ; valeur brute si
/// elle est inconnue.
String libelleCategorieSuggeree(AiRecommendation ai) {
  ContentCategory? c = categorieChoisie(ai.suggestedCategory, modOuvert: true);
  if (c == ContentCategory.guides) {
    final int version = ai.categoryVersion ?? 0;
    final String? famille = version >= 3
        ? ai.categorieFine
        : (version == 2 ? ai.familleIndice : null);
    if (famille?.trim().toLowerCase() == 'mod') c = ContentCategory.mods;
  }
  return c?.label ?? (ai.suggestedCategory ?? '');
}

/// Catégorie d'une valeur choisie (colonne « Catégorie », lot) : `mods`
/// devient `guides` tant que MoD est fermé ; null si la valeur est inconnue.
ContentCategory? categorieChoisie(String? valeur, {required bool modOuvert}) {
  final ContentCategory? c = switch (valeur?.trim().toLowerCase()) {
    'video' => ContentCategory.video,
    'guides' || 'guide' => ContentCategory.guides,
    'mods' || 'mod' => ContentCategory.mods,
    'links' || 'link' => ContentCategory.links,
    _ => null,
  };
  if (c == ContentCategory.mods && !modOuvert) return ContentCategory.guides;
  return c;
}
