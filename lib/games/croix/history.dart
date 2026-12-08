import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/settings.dart';
import '../../couple/cloud.dart';
import 'board_view.dart';
import 'engine.dart';

/// Une partie terminée, telle qu'enregistrée dans games/croix_history.results.
class CroixRecord {
  CroixRecord._(this.raw, this.key, this.at, this.scores, this.winner, this.endText, this.board);

  factory CroixRecord.fromMap(Map<String, dynamic> m) {
    final at = m['at'] is Timestamp ? (m['at'] as Timestamp).toDate() : DateTime.fromMillisecondsSinceEpoch(0);
    return CroixRecord._(
      m,
      recordKey(m),
      at,
      {for (final p in Person.values) p: (m[p.name] as num?)?.toInt() ?? 0},
      Person.values.where((p) => p.name == m['winner']).firstOrNull,
      m['endText'] as String? ?? '',
      m['board'] is Map ? boardFromMap((m['board'] as Map).cast<String, dynamic>()) : null,
    );
  }

  /// Identifiant d'une partie : 'id' (depuis l'historique), sinon sa date.
  static String recordKey(Map<String, dynamic> m) {
    if (m['id'] is String) return m['id'] as String;
    final at = m['at'];
    return at is Timestamp ? 't${at.millisecondsSinceEpoch}' : '';
  }

  final Map<String, dynamic> raw;
  final String key;
  final DateTime at;
  final Map<Person, int> scores;

  /// null : égalité.
  final Person? winner;
  final String endText;

  /// Grille finale (null pour les parties d'avant l'historique détaillé).
  final Map<int, Tile>? board;
}

/// Parties, de la plus récente à la plus ancienne.
List<CroixRecord> parseCroixHistory(Object? results) {
  final list = [
    for (final r in (results as List<dynamic>? ?? const []))
      if (r is Map) CroixRecord.fromMap(r.cast<String, dynamic>()),
  ];
  list.sort((a, b) => b.at.compareTo(a.at));
  return list;
}

/// Qui commence la prochaine partie : le perdant de la dernière. null en cas
/// d'égalité ou s'il n'y a pas encore de partie (au hasard).
Person? nextCroixStarter(List<CroixRecord> records) {
  if (records.isEmpty) return null;
  return records.first.winner?.other;
}

/// Liste des résultats sans la partie [key].
List<Object?> withoutCroixRecord(Object? results, String key) => [
      for (final r in (results as List<dynamic>? ?? const []))
        if (r is! Map || CroixRecord.recordKey(r.cast<String, dynamic>()) != key) r,
    ];

/// Historique des parties : bilan, liste, grille finale, suppression.
class CroixHistoryPage extends StatelessWidget {
  const CroixHistoryPage({super.key, required this.historyRef});

  final DocumentReference<Map<String, dynamic>> historyRef;

  Future<void> _delete(BuildContext context, CroixRecord r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer cette partie ?'),
        content: Text(
          'Partie du ${dateLabel(r.at)} (${Person.values.map((p) => '${p.label} ${r.scores[p]}').join(' – ')}).\n\n'
          'Elle ne comptera plus dans les statistiques, pour vous deux.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await historyRef.firestore.runTransaction((tx) async {
        final snap = await tx.get(historyRef);
        tx.set(historyRef, {'results': withoutCroixRecord(snap.data()?['results'], r.key)}, SetOptions(merge: true));
      });
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Impossible de supprimer (connexion ?) : réessaie.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Parties passées')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: historyRef.snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final records = parseCroixHistory(snap.data!.data()?['results']);
          if (records.isEmpty) {
            return const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Aucune partie terminée pour l\'instant.')));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _CroixSummary(records),
              const SizedBox(height: 20),
              Text('Partie par partie', style: Theme.of(context).textTheme.titleMedium),
              Text(
                'Touche une partie pour voir sa grille finale. Appui long pour la supprimer.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final r in records)
                _GameTile(
                  record: r,
                  onOpen: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(builder: (_) => CroixFinalGridPage(record: r)),
                  ),
                  onDelete: () => _delete(context, r),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CroixSummary extends StatelessWidget {
  const _CroixSummary(this.records);
  final List<CroixRecord> records;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ties = records.where((r) => r.winner == null).length;
    Widget col(Person p) {
      final wins = records.where((r) => r.winner == p).length;
      final scores = records.map((r) => r.scores[p]!).toList();
      final avg = scores.fold<int>(0, (s, v) => s + v) / scores.length;
      final best = scores.fold<int>(scores.first, (m, v) => v > m ? v : m);
      return Expanded(
        child: Column(children: [
          Text(p.label, style: text.titleMedium, textAlign: TextAlign.center),
          Text('$wins', style: text.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          Text('victoire${wins > 1 ? 's' : ''}', style: text.bodySmall),
          const SizedBox(height: 10),
          Text('Moyenne : ${avg.round()} pts', style: text.bodySmall),
          Text('Record : $best pts', style: text.bodySmall),
        ]),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [col(Person.axel), const SizedBox(width: 16), col(Person.lena)]),
          const SizedBox(height: 8),
          Text(
            '${records.length} partie${records.length > 1 ? 's' : ''} · $ties égalité${ties > 1 ? 's' : ''}',
            style: text.bodySmall,
          ),
        ]),
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.record, required this.onOpen, required this.onDelete});

  final CroixRecord record;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = record;
    Widget side(Person p) => Expanded(
          child: Text(
            '${p.label} ${r.scores[p]}${r.winner == p ? ' 🏆' : ''}',
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(fontWeight: r.winner == p ? FontWeight.w800 : null),
          ),
        );
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        onLongPress: onDelete,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
          child: Row(children: [
            Expanded(
              child: Column(children: [
                Text('${dateLabel(r.at)} · ${timeLabel(r.at)}${r.winner == null ? ' · égalité' : ''}', style: text.titleSmall),
                const SizedBox(height: 6),
                Row(children: [side(Person.axel), side(Person.lena)]),
                if (r.endText.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(r.endText, style: text.bodySmall, textAlign: TextAlign.center),
                ],
              ]),
            ),
            PopupMenuButton<String>(
              onSelected: (v) => v == 'grid' ? onOpen() : onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'grid', child: Text('Voir la grille finale')),
                PopupMenuItem(value: 'delete', child: Text('Supprimer la partie')),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

/// Grille finale d'une partie, pour en discuter.
class CroixFinalGridPage extends StatelessWidget {
  const CroixFinalGridPage({super.key, required this.record});

  final CroixRecord record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text('Partie du ${dateLabel(r.at)}')),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(children: [
              Text(
                Person.values.map((p) => '${p.label} ${r.scores[p]}').join('  –  '),
                style: text.titleLarge,
              ),
              Text(
                [if (r.endText.isNotEmpty) r.endText, r.winner == null ? 'Égalité !' : '${r.winner!.label} gagne !'].join(' '),
                textAlign: TextAlign.center,
                style: text.bodySmall,
              ),
            ]),
          ),
          Expanded(
            child: Center(
              child: r.board == null
                  ? const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'La grille de cette partie n\'a pas été gardée : elle date d\'avant l\'historique détaillé.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : CroixBoardView(board: r.board!),
            ),
          ),
        ]),
      ),
    );
  }
}
