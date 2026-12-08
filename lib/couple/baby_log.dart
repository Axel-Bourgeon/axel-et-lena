import 'package:cloud_firestore/cloud_firestore.dart';

/// Types d'entrées de l'agenda bébé.
enum BabyKind {
  bottle('Biberon', '🍼'),
  breast('Tétée', '🤱'),
  diaper('Couche', '🧷'),
  sleep('Dodo', '😴'),
  bath('Bain', '🛁'),
  other('Autre', '📝');

  const BabyKind(this.label, this.emoji);
  final String label;
  final String emoji;
}

/// Contenu d'une couche.
enum Diaper {
  wet('Pipi'),
  dirty('Caca'),
  both('Les deux');

  const Diaper(this.label);
  final String label;
}

class BabyEntry {
  BabyEntry({
    this.id,
    required this.kind,
    required this.at,
    required this.by,
    this.ml,
    this.diaper,
    this.vitD = false,
    this.note = '',
  });

  factory BabyEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return BabyEntry(
      id: doc.id,
      kind: BabyKind.values.firstWhere((k) => k.name == d['kind'], orElse: () => BabyKind.other),
      at: (d['at'] as Timestamp).toDate(),
      by: d['by'] as String? ?? '',
      ml: (d['ml'] as num?)?.toInt(),
      diaper: Diaper.values.where((x) => x.name == d['diaper']).firstOrNull,
      vitD: d['vitD'] == true,
      note: d['note'] as String? ?? '',
    );
  }

  final String? id;
  final BabyKind kind;
  final DateTime at;

  /// Person.name de celui ou celle qui a noté.
  final String by;
  final int? ml;
  final Diaper? diaper;

  /// Vitamine D donnée avec ce repas.
  final bool vitD;
  final String note;

  Map<String, dynamic> toMap() => {
        'kind': kind.name,
        'at': Timestamp.fromDate(at),
        'by': by,
        if (ml != null) 'ml': ml,
        if (diaper != null) 'diaper': diaper!.name,
        if (vitD) 'vitD': true,
        'note': note,
      };

  /// Ex. « 120 mL », « Caca », plus le commentaire.
  String get details => [
        if (ml != null) '$ml mL',
        if (diaper != null) diaper!.label,
        if (vitD) 'Vitamine D',
        if (note.isNotEmpty) note,
      ].join(' · ');
}

/// Dernière entrée de chaque type (les entrées sont triées de la plus récente
/// à la plus ancienne).
Map<BabyKind, BabyEntry> latestByKind(List<BabyEntry> entries) {
  final out = <BabyKind, BabyEntry>{};
  for (final e in entries) {
    out.putIfAbsent(e.kind, () => e);
  }
  return out;
}

/// Biberons et lait bu sur une période.
class BottleStats {
  const BottleStats(this.count, this.ml);
  final int count;
  final int ml;

  /// « 3 biberons · 360 mL ».
  String get label => [
        '$count biberon${count > 1 ? 's' : ''}',
        if (ml > 0) '$ml mL',
      ].join(' · ');
}

BottleStats _bottles(Iterable<BabyEntry> entries) {
  final b = entries.where((e) => e.kind == BabyKind.bottle).toList();
  return BottleStats(b.length, b.fold(0, (s, e) => s + (e.ml ?? 0)));
}

/// Biberons des 24 dernières heures.
BottleStats bottlesLast24h(List<BabyEntry> entries, DateTime now) =>
    _bottles(entries.where((e) => !e.at.isAfter(now) && now.difference(e.at).inMinutes < 24 * 60));

/// Biberons depuis minuit (jour de [now]).
BottleStats bottlesToday(List<BabyEntry> entries, DateTime now) =>
    _bottles(entries.where((e) => sameDay(e.at, now)));

/// Total de lait bu sur les 24 dernières heures.
int bottleMlLast24h(List<BabyEntry> entries, DateTime now) => bottlesLast24h(entries, now).ml;

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Première prise de vitamine D notée le jour de [now] (hors [exceptId]).
BabyEntry? vitaminDToday(List<BabyEntry> entries, DateTime now, {String? exceptId}) {
  BabyEntry? first;
  for (final e in entries) {
    if (e.vitD && sameDay(e.at, now) && (exceptId == null || e.id != exceptId)) {
      if (first == null || e.at.isBefore(first.at)) first = e;
    }
  }
  return first;
}
