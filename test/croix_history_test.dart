import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:axel_lena/core/settings.dart';
import 'package:axel_lena/games/croix/history.dart';

void main() {
  test('mots en croix : historique, perdant qui commence, suppression', () {
    final old = {'axel': 120, 'lena': 150, 'winner': 'lena', 'at': Timestamp.fromMillisecondsSinceEpoch(1000)};
    final recent = {
      'axel': 200,
      'lena': 180,
      'winner': 'axel',
      'at': Timestamp.fromMillisecondsSinceEpoch(5000),
      'id': 'x1',
      'endText': 'Axel a posé sa dernière lettre.',
      'board': {'7_7': 'C', '7_8': 'h'},
    };
    final tie = {'axel': 90, 'lena': 90, 'winner': '', 'at': Timestamp.fromMillisecondsSinceEpoch(3000), 'id': 'x2'};
    final raw = [old, recent, tie];

    final records = parseCroixHistory(raw);
    expect(records.map((r) => r.key), ['x1', 'x2', 't1000']);
    expect(records.first.winner, Person.axel);
    expect(records.first.board!.length, 2);
    expect(records.first.board!.values.last.joker, isTrue);
    expect(records.last.board, isNull);
    expect(records[1].winner, isNull);

    // Le perdant de la dernière partie (b) commence.
    expect(nextCroixStarter(records), Person.lena);
    // Après une égalité : au hasard.
    expect(nextCroixStarter(parseCroixHistory([old, tie])), isNull);
    expect(nextCroixStarter(const []), isNull);

    // Supprimer la partie récente (test) : la précédente redevient la dernière.
    final left = withoutCroixRecord(raw, 'x1');
    expect(left.length, 2);
    expect(nextCroixStarter(parseCroixHistory(left)), isNull);
    expect(withoutCroixRecord(raw, 't1000').length, 2);
  });
}
