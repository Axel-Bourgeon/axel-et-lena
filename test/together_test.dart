import 'package:flutter_test/flutter_test.dart';
import 'package:axel_lena/core/together.dart';

void main() {
  final since = DateTime.utc(2017, 6, 1);

  test('nombre de jours et détail', () {
    final s = togetherSpan(since, DateTime.utc(2026, 10, 9));
    expect(s.days, 3417);
    expect(s.years, 9);
    expect(s.months, 4);
    expect(s.restDays, 8);
    expect(s.detail, '9 ans, 4 mois et 8 jours');
    expect(s.isAnniversary, isFalse);
  });

  test('anniversaire', () {
    final s = togetherSpan(since, DateTime.utc(2027, 6, 1));
    expect(s.isAnniversary, isTrue);
    expect(s.years, 10);
  });

  test('jour du mois inférieur au jour de départ', () {
    final s = togetherSpan(DateTime.utc(2017, 1, 31), DateTime.utc(2017, 3, 1));
    expect(s.months, 1);
    expect(s.restDays, 1);
  });

  test('décompte bébé', () {
    final lmp = DateTime.utc(2026, 7, 21);
    final b = BabyCountdown(lmp, DateTime.utc(2026, 11, 26));
    expect(b.dueDate, DateTime.utc(2027, 5, 4));
    expect(b.daysLeft, 159);
    expect(b.label, 'Bébé arrive dans 159 jours');
    expect(b.pregnancyLabel, '18 SA + 2 j');
    expect(b.monthLabel, '4e mois de grossesse');
    expect(b.dueLabel, '4 mai 2027');
    expect(BabyCountdown(lmp, DateTime.utc(2026, 8, 10)).monthLabel, '1er mois de grossesse');
    expect(BabyCountdown(lmp, DateTime.utc(2027, 5, 3)).label, 'Bébé arrive demain !');
    expect(BabyCountdown(lmp, DateTime.utc(2027, 5, 1)).month, 9);
    expect(BabyCountdown(lmp, DateTime.utc(2027, 5, 6)).pregnancyLabel, isEmpty);
  });

  test('séparateur de milliers', () {
    expect(formatThousands(3417), '3 417');
    expect(formatThousands(999), '999');
    expect(formatThousands(1234567), '1 234 567');
  });

  test('titre du bandeau après la naissance', () {
    final today = DateTime.utc(2027, 5, 10);
    expect(babyTitle('Rose', DateTime(2027, 5, 10, 3, 12), today), "Rose est né·e aujourd'hui !");
    expect(babyTitle('Rose', DateTime(2027, 5, 1, 23, 50), today), 'Rose a 9 jours');
    expect(babyTitle('Bébé', DateTime(2027, 5, 12), today), 'Bébé arrive bientôt');
    expect(longDateLabel(DateTime(2027, 5, 1)), '1er mai 2027');
  });
}
