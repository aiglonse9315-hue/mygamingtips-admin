import 'package:flutter/material.dart';

/// Sélecteur de date du panneau (P10 §79, choix 2206) : le petit crayon écrit
/// et lit JJ/MM/AAAA, comme partout, au lieu de MM/JJ/AAAA.
Future<DateTime?> choisirDate({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) => showDatePicker(
  context: context,
  initialDate: initialDate,
  firstDate: firstDate,
  lastDate: lastDate,
  builder: (BuildContext context, Widget? child) => Localizations.override(
    context: context,
    delegates: const <LocalizationsDelegate<Object?>>[_DatesJourMois()],
    child: child,
  ),
);

class _DatesJourMois extends LocalizationsDelegate<MaterialLocalizations> {
  const _DatesJourMois();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) async =>
      const _TextesJourMois();

  @override
  bool shouldReload(_DatesJourMois old) => false;
}

class _TextesJourMois extends DefaultMaterialLocalizations {
  const _TextesJourMois();

  @override
  String formatCompactDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  @override
  DateTime? parseCompactDate(String? texte) {
    final Match? m = RegExp(
      r'^\s*(\d{1,2})/(\d{1,2})/(\d{4})\s*$',
    ).firstMatch(texte ?? '');
    if (m == null) return null;
    final int jour = int.parse(m[1]!), mois = int.parse(m[2]!);
    final DateTime d = DateTime(int.parse(m[3]!), mois, jour);
    return d.day == jour && d.month == mois ? d : null;
  }

  @override
  String get dateHelpText => 'jj/mm/aaaa';

  @override
  String get dateInputLabel => 'Date (jour/mois/année)';

  @override
  String get invalidDateFormatLabel => 'Écris la date en jj/mm/aaaa.';
}
