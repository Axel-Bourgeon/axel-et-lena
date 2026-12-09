import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/settings.dart';
import '../../couple/cloud.dart';
import 'board_view.dart';
import 'engine.dart';
import 'history.dart';

/// Dictionnaire (Lexique 3.83), chargé une seule fois.
Set<String>? _dico;
Future<Set<String>> _loadDico() async {
  if (_dico != null) return _dico!;
  final s = await rootBundle.loadString('assets/words/dico.txt');
  _dico = s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toSet();
  return _dico!;
}

/// Lettre en attente sur le plateau (pas encore jouée).
class _Pending {
  _Pending(this.rackIndex, this.tile);
  final int rackIndex;
  final Tile tile;
}

class CroixPage extends StatefulWidget {
  const CroixPage({super.key, required this.cloud, required this.me});

  final CoupleCloud cloud;
  final Person me;

  @override
  State<CroixPage> createState() => _CroixPageState();
}

class _CroixPageState extends State<CroixPage> {
  DocumentReference<Map<String, dynamic>> get _ref => widget.cloud.games.doc('croix');
  DocumentReference<Map<String, dynamic>> get _historyRef => widget.cloud.games.doc('croix_history');

  final Map<int, _Pending> _pending = {};
  int? _selected; // index dans le chevalet affiché
  List<int> _order = []; // ordre d'affichage du chevalet
  String _rackSig = '';
  bool _busy = false;

  /// Lettres d'un mot hors dictionnaire proposé, en attente de l'accord de
  /// l'autre (pas encore sur le plateau ; le sac attend aussi).
  Map<int, Tile> _proposal = const {};
  String? _askedProposal;

  Person get me => widget.me;

  @override
  void initState() {
    super.initState();
    _loadDico();
  }

  // ---------------------------------------------------------------- actions

  Future<void> _newGame() async {
    final rnd = math.Random.secure();
    final bag = fullBag(rnd);
    final racks = <String, List<String>>{};
    for (final p in Person.values) {
      racks[p.name] = bag.sublist(0, kRackSize);
      bag.removeRange(0, kRackSize);
    }
    // Le perdant de la partie précédente commence ; au hasard sinon.
    Person? starter;
    String reason = ' (tiré au sort)';
    try {
      final h = await _historyRef.get();
      starter = nextCroixStarter(parseCroixHistory(h.data()?['results']));
      if (starter != null) reason = ' (perdant·e de la dernière partie)';
    } catch (_) {}
    starter ??= Person.values[rnd.nextInt(2)];
    await _ref.set({
      'status': 'playing',
      'turn': starter.name,
      'board': <String, String>{},
      'bag': bag,
      'racks': racks,
      'scores': {for (final p in Person.values) p.name: 0},
      'passes': 0,
      'moves': 0,
      'last': {'by': '', 'text': 'Nouvelle partie : ${starter.label} commence$reason.'},
      'startedAt': Timestamp.now(),
    });
    _clearLocal();
    if (starter != me) {
      widget.cloud.ping(me.name, 'Mots en croix', '${me.label} a lancé une partie : à toi de commencer !').catchError((Object _) {});
    }
  }

  void _clearLocal() => setState(() {
        _pending.clear();
        _selected = null;
      });

  /// Exécute un coup dans une transaction (refusé si ce n'est plus notre tour).
  Future<void> _transact(String Function(Map<String, dynamic> d, Transaction tx) apply, {String? pingText}) async {
    setState(() => _busy = true);
    try {
      await _ref.firestore.runTransaction((tx) async {
        final snap = await tx.get(_ref);
        final d = snap.data();
        if (d == null || d['status'] != 'playing') throw const CoupleException('La partie est terminée');
        if (d['turn'] != me.name) throw const CoupleException("Ce n'est pas ton tour");
        if (d['proposal'] != null) {
          throw CoupleException('Un mot proposé attend la réponse de ${me.other.label}');
        }
        final err = apply(d, tx);
        if (err.isNotEmpty) throw CoupleException(err);
      });
      _clearLocal();
      if (pingText != null) widget.cloud.ping(me.name, 'Mots en croix', pingText).catchError((Object _) {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is CoupleException ? e.message : 'Impossible de jouer (connexion ?) : réessaie.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static List<String> _list(Object? o) => [for (final x in (o as List<dynamic>? ?? const [])) x as String];
  static Map<String, int> _scores(Object? o) =>
      {for (final p in Person.values) p.name: ((o as Map<String, dynamic>?)?[p.name] as num?)?.toInt() ?? 0};

  /// Fin de partie : points restants sur les chevalets.
  Map<String, Object> _endGame(Map<String, int> scores, Map<String, List<String>> racks, Person? finisher, String reason) {
    final s = Map<String, int>.of(scores);
    for (final p in Person.values) {
      final v = rackValue(racks[p.name]!);
      s[p.name] = s[p.name]! - v;
      if (finisher != null && p != finisher) s[finisher.name] = s[finisher.name]! + v;
    }
    final a = s[Person.axel.name]!, l = s[Person.lena.name]!;
    final winner = a == l ? '' : (a > l ? Person.axel.name : Person.lena.name);
    return {'status': 'over', 'scores': s, 'winner': winner, 'endText': reason};
  }

  /// Ajoute la partie finie à l'historique, avec sa grille finale.
  void _recordHistory(Transaction tx, Map<String, Object> end, Map<String, dynamic> d, {Map<String, String> placed = const {}}) {
    final s = end['scores'] as Map<String, int>;
    final now = Timestamp.now();
    tx.set(
      _historyRef,
      {
        'results': FieldValue.arrayUnion([
          {
            ...s,
            'winner': end['winner'],
            'at': now,
            'id': '${now.millisecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}',
            'endText': end['endText'] ?? '',
            'board': <String, Object?>{...?(d['board'] as Map<String, dynamic>?), ...placed},
            if (d['startedAt'] != null) 'startedAt': d['startedAt'],
          },
        ]),
      },
      SetOptions(merge: true),
    );
  }

  void _openHistory() => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => CroixHistoryPage(historyRef: _historyRef)),
      );

  Future<void> _play(Map<String, dynamic> d) async {
    final board = boardFromMap(d['board'] as Map<String, dynamic>?);
    final placed = [for (final e in _pending.entries) Placement(e.key ~/ kSize, e.key % kSize, e.value.tile)];
    final eval = evaluate(board, placed);
    if (!eval.ok) {
      _snack(eval.error!);
      return;
    }
    final dico = await _loadDico();
    final unknown = eval.words.map((w) => w.text).where((w) => !dico.contains(w)).toSet();
    if (unknown.isNotEmpty && mounted) {
      final many = unknown.length > 1;
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Mot inconnu'),
          content: Text(
            '${unknown.join(', ')} ${many ? "ne sont pas" : "n'est pas"} dans le dictionnaire de l\'appli.\n\n'
            'Tu peux ${many ? 'les' : 'le'} proposer à ${me.other.label} : s\'il ou elle accepte, ton coup compte. '
            'Sinon, il est annulé et tu rejoues.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('Proposer à ${me.other.label}')),
          ],
        ),
      );
      if (go == true) await _propose(placed, unknown);
      return;
    }
    final mainWord = eval.words.first.text;
    await _transact(
      (d, tx) => _applyMove(d, tx, me, placed),
      pingText: 'À toi ! ${me.label} a joué $mainWord (${eval.score} pts).',
    );
  }

  /// Applique le coup de [player] : plateau, chevalet, sac, score, tour.
  /// Renvoie un message d'erreur, ou '' si tout va bien.
  String _applyMove(Map<String, dynamic> d, Transaction tx, Person player, List<Placement> placed, {String note = ''}) {
    final board = boardFromMap(d['board'] as Map<String, dynamic>?);
    final check = evaluate(board, placed);
    if (!check.ok) return check.error!;
    final racks = {for (final p in Person.values) p.name: _list((d['racks'] as Map<String, dynamic>)[p.name])};
    final left = removeFromRack(racks[player.name]!, placed.map((p) => p.tile));
    if (left == null) return 'Le chevalet a changé : réessaie';
    final bag = _list(d['bag']);
    final draw = math.min(kRackSize - left.length, bag.length);
    left.addAll(bag.sublist(0, draw));
    bag.removeRange(0, draw);
    racks[player.name] = left;
    final scores = _scores(d['scores']);
    scores[player.name] = scores[player.name]! + check.score;
    final text = '${player.label} a joué ${check.words.map((w) => w.text).join(', ')} : ${check.score} pts'
        '${placed.length == kRackSize ? ' (les 7 lettres !)' : ''}$note';
    final update = <String, Object>{
      for (final p in placed) 'board.${cellId(p.r, p.c)}': p.tile.code,
      'bag': bag,
      'racks': racks,
      'scores': scores,
      'passes': 0,
      'moves': ((d['moves'] as num?)?.toInt() ?? 0) + 1,
      'turn': player.other.name,
      'proposal': FieldValue.delete(),
      'last': {'by': player.name, 'text': text, 'cells': [for (final p in placed) cellId(p.r, p.c)]},
    };
    if (left.isEmpty && bag.isEmpty) {
      final end = _endGame(scores, racks, player, '${player.label} a posé sa dernière lettre.');
      update.addAll(end);
      _recordHistory(tx, end, d, placed: {for (final p in placed) cellId(p.r, p.c): p.tile.code});
    }
    tx.update(_ref, update);
    return '';
  }

  static List<Placement> _placementsOf(Map<String, dynamic> proposal) => [
        for (final e in boardFromMap((proposal['cells'] as Map?)?.cast<String, dynamic>()).entries)
          Placement(e.key ~/ kSize, e.key % kSize, e.value),
      ];

  /// Propose un coup avec un mot hors dictionnaire : rien ne bouge (plateau,
  /// chevalet, sac) tant que l'autre n'a pas répondu.
  Future<void> _propose(List<Placement> placed, Set<String> unknown) => _transact((d, tx) {
        final check = evaluate(boardFromMap(d['board'] as Map<String, dynamic>?), placed);
        if (!check.ok) return check.error!;
        tx.update(_ref, {
          'proposal': {
            'id': '${DateTime.now().millisecondsSinceEpoch}',
            'by': me.name,
            'cells': {for (final p in placed) cellId(p.r, p.c): p.tile.code},
            'unknown': unknown.toList(),
            'score': check.score,
          },
          'last': {'by': me.name, 'text': '${me.label} propose ${unknown.join(', ')} : en attente de ${me.other.label}.'},
        });
        return '';
      }, pingText: '${me.label} propose ${unknown.join(', ')} (hors dictionnaire) : es-tu d\'accord ?');

  /// Réponse à la proposition de l'autre : le coup compte, ou il est annulé
  /// et l'autre rejoue.
  Future<void> _respond(String id, bool accept) async {
    setState(() => _busy = true);
    var words = '';
    var score = 0;
    try {
      await _ref.firestore.runTransaction((tx) async {
        final d = (await tx.get(_ref)).data();
        final p = d?['proposal'];
        if (d == null || d['status'] != 'playing' || p is! Map || p['id'] != id) {
          throw const CoupleException("Cette proposition n'est plus d'actualité");
        }
        final proposal = p.cast<String, dynamic>();
        final by = Person.values.where((x) => x.name == proposal['by']).firstOrNull;
        if (by == null || by == me) throw const CoupleException("Cette proposition n'est plus d'actualité");
        words = _list(proposal['unknown']).join(', ');
        score = (proposal['score'] as num?)?.toInt() ?? 0;
        if (accept) {
          final err = _applyMove(d, tx, by, _placementsOf(proposal), note: ' (accepté par ${me.label})');
          if (err.isNotEmpty) throw CoupleException(err);
        } else {
          tx.update(_ref, {
            'proposal': FieldValue.delete(),
            'last': {'by': me.name, 'text': '${me.label} a refusé $words : ${by.label} rejoue.'},
          });
        }
      });
      widget.cloud
          .ping(
            me.name,
            'Mots en croix',
            accept ? '${me.label} a accepté $words (+$score pts).' : '${me.label} a refusé $words : à toi de rejouer.',
          )
          .catchError((Object _) {});
    } catch (e) {
      _snack(e is CoupleException ? e.message : 'Impossible (connexion ?) : réessaie.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Retire sa propre proposition (on rejoue autre chose).
  Future<void> _withdraw(String id) async {
    try {
      await _ref.firestore.runTransaction((tx) async {
        final p = (await tx.get(_ref)).data()?['proposal'];
        if (p is! Map || p['id'] != id || p['by'] != me.name) return;
        tx.update(_ref, {
          'proposal': FieldValue.delete(),
          'last': {'by': me.name, 'text': '${me.label} a retiré sa proposition.'},
        });
      });
    } catch (_) {
      _snack('Impossible (connexion ?) : réessaie.');
    }
  }

  /// Boîte de dialogue pour l'autre joueur, à l'arrivée d'une proposition.
  Future<void> _askProposal(Map<String, dynamic> p, Person by) async {
    if (!mounted) return;
    final unknown = _list(p['unknown']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mot hors dictionnaire'),
        content: Text(
          '${by.label} propose ${unknown.join(', ')} (${p['score']} pts), '
          '${unknown.length > 1 ? "qui ne sont pas" : "qui n'est pas"} dans le dictionnaire de l\'appli.\n\n'
          'Tu es d\'accord ? Sinon, le coup est annulé et ${by.label} rejoue.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Plus tard')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Refuser')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Accepter')),
        ],
      ),
    );
    if (ok != null) await _respond(p['id'] as String, ok);
  }

  Widget _proposalBanner(BuildContext context, Map<String, dynamic> p, Person? by) {
    final scheme = Theme.of(context).colorScheme;
    final words = _list(p['unknown']).join(', ');
    final mine = by == me;
    final id = p['id'] as String? ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Material(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(children: [
            Expanded(
              child: Text(
                mine
                    ? 'Tu proposes $words : en attente de ${me.other.label}.'
                    : '${by?.label ?? ''} propose $words (${p['score']} pts), hors dictionnaire.',
                style: TextStyle(color: scheme.onTertiaryContainer),
              ),
            ),
            if (mine)
              TextButton(onPressed: _busy ? null : () => _withdraw(id), child: const Text('Retirer'))
            else ...[
              TextButton(onPressed: _busy ? null : () => _respond(id, false), child: const Text('Refuser')),
              FilledButton(onPressed: _busy ? null : () => _respond(id, true), child: const Text('Accepter')),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _pass() async {
    final ok = await _confirm('Passer ton tour ?', 'Si vous passez chacun 3 fois de suite, la partie s\'arrête.');
    if (!ok) return;
    await _transact((d, tx) {
      final passes = ((d['passes'] as num?)?.toInt() ?? 0) + 1;
      final update = <String, Object>{
        'passes': passes,
        'turn': me.other.name,
        'last': {'by': me.name, 'text': '${me.label} a passé son tour.'},
      };
      if (passes >= 6) {
        final racks = {for (final p in Person.values) p.name: _list((d['racks'] as Map<String, dynamic>)[p.name])};
        final end = _endGame(_scores(d['scores']), racks, null, 'Trois tours passés chacun.');
        update.addAll(end);
        _recordHistory(tx, end, d);
      }
      tx.update(_ref, update);
      return '';
    }, pingText: 'À toi ! ${me.label} a passé son tour.');
  }

  Future<void> _swap(List<String> rack, int bagCount) async {
    if (bagCount < kRackSize) {
      _snack('Il faut au moins $kRackSize lettres dans le sac pour échanger');
      return;
    }
    final chosen = await showDialog<Set<int>>(context: context, builder: (_) => _SwapDialog(rack: rack));
    if (chosen == null || chosen.isEmpty) return;
    await _transact((d, tx) {
      final racks = {for (final p in Person.values) p.name: _list((d['racks'] as Map<String, dynamic>)[p.name])};
      final mine = racks[me.name]!;
      if (mine.join() != rack.join()) return 'Ton chevalet a changé : réessaie';
      final bag = _list(d['bag']);
      final out = [for (final i in chosen) mine[i]];
      final keep = [for (int i = 0; i < mine.length; i++) if (!chosen.contains(i)) mine[i]];
      keep.addAll(bag.sublist(0, out.length));
      bag.removeRange(0, out.length);
      bag.addAll(out);
      bag.shuffle(math.Random.secure());
      racks[me.name] = keep;
      tx.update(_ref, {
        'bag': bag,
        'racks': racks,
        'passes': ((d['passes'] as num?)?.toInt() ?? 0) + 1,
        'turn': me.other.name,
        'last': {'by': me.name, 'text': '${me.label} a échangé ${out.length} lettre${out.length > 1 ? 's' : ''}.'},
      });
      return '';
    }, pingText: 'À toi ! ${me.label} a échangé des lettres.');
  }

  Future<void> _resign(Map<String, dynamic> d) async {
    final ok = await _confirm('Abandonner la partie ?', '${me.other.label} gagnera cette partie.');
    if (!ok) return;
    try {
      await _ref.firestore.runTransaction((tx) async {
        final snap = await tx.get(_ref);
        final d = snap.data();
        if (d == null || d['status'] != 'playing') return;
        final end = <String, Object>{
          'status': 'over',
          'winner': me.other.name,
          'endText': '${me.label} a abandonné.',
        };
        tx.update(_ref, {...end, 'proposal': FieldValue.delete()});
        _recordHistory(tx, {...end, 'scores': _scores(d['scores'])}, d);
      });
      _clearLocal();
    } catch (_) {
      _snack('Impossible (connexion ?) : réessaie.');
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Oui')),
          ],
        ),
      ) ==
      true;

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------ pose locale

  Future<void> _tapCell(int r, int c, Map<int, Tile> board, List<String> rack) async {
    final k = cellKey(r, c);
    if (_proposal.isNotEmpty) {
      _snack('Un mot proposé attend une réponse');
      return;
    }
    if (_pending.containsKey(k)) {
      setState(() => _pending.remove(k));
      return;
    }
    if (board.containsKey(k)) return;
    final sel = _selected;
    if (sel == null) {
      _snack('Choisis d\'abord une lettre de ton chevalet');
      return;
    }
    final rackIndex = _order[sel];
    var letter = rack[rackIndex];
    final joker = letter == kJoker;
    if (joker) {
      final chosen = await showDialog<String>(context: context, builder: (_) => const _JokerDialog());
      if (chosen == null) return;
      letter = chosen;
    }
    setState(() {
      _pending[k] = _Pending(rackIndex, Tile(letter, joker: joker));
      _selected = null;
    });
  }

  void _syncRack(List<String> rack) {
    final sig = rack.join();
    if (sig == _rackSig && _order.length == rack.length) return;
    _rackSig = sig;
    _order = List.generate(rack.length, (i) => i);
    _pending.clear();
    _selected = null;
  }

  // -------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _ref.snapshots(),
      builder: (context, snap) {
        final d = snap.data?.data();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Mots en croix'),
            actions: [
              IconButton(tooltip: 'Parties passées', icon: const Icon(Icons.history), onPressed: _openHistory),
              IconButton(tooltip: 'Règles', icon: const Icon(Icons.help_outline), onPressed: _showRules),
              if (d != null && d['status'] == 'playing')
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'resign') _resign(d);
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'resign', child: Text('Abandonner la partie'))],
                ),
            ],
          ),
          body: !snap.hasData
              ? (snap.hasError
                  ? const Center(child: Text('Connexion impossible'))
                  : const Center(child: CircularProgressIndicator()))
              : (d == null || d['status'] != 'playing')
                  ? _lobby(context, d)
                  : _game(context, d),
        );
      },
    );
  }

  Widget _lobby(BuildContext context, Map<String, dynamic>? last) {
    final text = Theme.of(context).textTheme;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _historyRef.snapshots(),
      builder: (context, h) {
        final results = parseCroixHistory(h.data?.data()?['results']);
        final wins = {for (final p in Person.values) p.name: results.where((r) => r.winner == p).length};
        final next = nextCroixStarter(results);
        return ListView(padding: const EdgeInsets.all(24), children: [
          const Icon(Icons.grid_on, size: 56),
          const SizedBox(height: 12),
          Text('Mots en croix', style: text.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text(
            'Chacun son tour, quand vous voulez : l\'autre reçoit une notification quand c\'est à lui de jouer.',
            textAlign: TextAlign.center,
          ),
          if (last != null && last['status'] == 'over') ...[
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Text('Dernière partie', style: text.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    Person.values.map((p) => '${p.label} ${_scores(last['scores'])[p.name]}').join('  –  '),
                    style: text.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${last['endText'] ?? ''} ${_winnerText(last['winner'] as String?)}',
                    textAlign: TextAlign.center,
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => CroixFinalGridPage(
                          record: CroixRecord.fromMap({
                            ..._scores(last['scores']),
                            'winner': last['winner'],
                            'endText': last['endText'],
                            'board': last['board'],
                            'at': last['startedAt'] ?? Timestamp.now(),
                          }),
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.grid_on),
                    label: const Text('Voir la grille finale'),
                  ),
                ]),
              ),
            ),
          ],
          if (results.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Parties gagnées : ${Person.values.map((p) => '${p.label} ${wins[p.name]}').join(' · ')}',
              textAlign: TextAlign.center,
            ),
            TextButton.icon(
              onPressed: _openHistory,
              icon: const Icon(Icons.history),
              label: const Text('Parties passées'),
            ),
          ],
          const SizedBox(height: 24),
          Text(
            next == null
                ? 'Le premier joueur sera tiré au sort.'
                : '${next.label} commencera (perdant·e de la dernière partie).',
            textAlign: TextAlign.center,
            style: text.bodySmall,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _newGame,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Nouvelle partie'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
        ]);
      },
    );
  }

  String _winnerText(String? w) {
    final p = Person.values.where((p) => p.name == w).firstOrNull;
    return p == null ? 'Égalité !' : '${p.label} gagne !';
  }

  Widget _game(BuildContext context, Map<String, dynamic> d) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final board = boardFromMap(d['board'] as Map<String, dynamic>?);
    final rack = _list((d['racks'] as Map<String, dynamic>?)?[me.name]);
    final bag = _list(d['bag']);
    final scores = _scores(d['scores']);
    final myTurn = d['turn'] == me.name;
    final last = d['last'] as Map<String, dynamic>?;
    final lastCells = _list(last?['cells']).toSet();
    _syncRack(rack);

    // Mot hors dictionnaire proposé, en attente de réponse.
    final prop = d['proposal'] is Map ? (d['proposal'] as Map).cast<String, dynamic>() : null;
    final propBy = Person.values.where((p) => p.name == prop?['by']).firstOrNull;
    _proposal = prop == null ? const {} : boardFromMap((prop['cells'] as Map?)?.cast<String, dynamic>());
    if (prop != null && propBy != null && propBy != me && prop['id'] != _askedProposal) {
      _askedProposal = prop['id'] as String?;
      WidgetsBinding.instance.addPostFrameCallback((_) => _askProposal(prop, propBy));
    }

    final placed = [for (final e in _pending.entries) Placement(e.key ~/ kSize, e.key % kSize, e.value.tile)];
    final eval = placed.isEmpty ? null : evaluate(board, placed);
    final usedIdx = _pending.values.map((p) => p.rackIndex).toSet();
    if (propBy == me) {
      // Les lettres proposées ne sont plus sur le chevalet affiché.
      for (final t in _proposal.values) {
        final want = t.joker ? kJoker : t.letter;
        for (int i = 0; i < rack.length; i++) {
          if (rack[i] == want && !usedIdx.contains(i)) {
            usedIdx.add(i);
            break;
          }
        }
      }
    }
    final canAct = myTurn && !_busy && prop == null;

    Widget score(Person p) {
      final active = d['turn'] == p.name;
      return Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
          decoration: BoxDecoration(
            color: active ? scheme.primaryContainer : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? scheme.primary : Colors.transparent, width: 2),
          ),
          child: Row(children: [
            Expanded(child: Text(p == me ? '${p.label} (toi)' : p.label, overflow: TextOverflow.ellipsis)),
            Text('${scores[p.name]}', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          ]),
        ),
      );
    }

    return SafeArea(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(children: [score(Person.axel), const SizedBox(width: 8), score(Person.lena)]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '${prop != null ? (propBy == me ? 'Mot proposé' : 'Ta réponse est attendue') : (myTurn ? 'À toi de jouer' : 'Au tour de ${me.other.label}')} · ${bag.length} lettre${bag.length > 1 ? 's' : ''} dans le sac'
            '${last?['text'] != null ? '\n${last!['text']}' : ''}',
            textAlign: TextAlign.center,
            style: text.bodySmall,
          ),
        ),
        if (prop != null) _proposalBanner(context, prop, propBy),
        const SizedBox(height: 4),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: InteractiveViewer(
                maxScale: 3,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(children: [
                    for (int r = 0; r < kSize; r++)
                      Expanded(
                        child: Row(children: [
                          for (int c = 0; c < kSize; c++)
                            Expanded(child: _cell(r, c, board, rack, lastCells, scheme)),
                        ]),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        // Chevalet
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: Row(children: [
            for (int i = 0; i < _order.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: usedIdx.contains(_order[i])
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                          )
                        : GestureDetector(
                            onTap: () => setState(() => _selected = _selected == i ? null : i),
                            child: CroixTile(
                              letter: rack[_order[i]],
                              joker: rack[_order[i]] == kJoker,
                              selected: _selected == i,
                            ),
                          ),
                  ),
                ),
              ),
            for (int i = _order.length; i < kRackSize; i++) const Expanded(child: SizedBox()),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
          child: Row(children: [
            IconButton(
              tooltip: _pending.isEmpty ? 'Mélanger' : 'Reprendre les lettres',
              onPressed: () => setState(() {
                if (_pending.isNotEmpty) {
                  _pending.clear();
                } else {
                  _order.shuffle();
                }
                _selected = null;
              }),
              icon: Icon(_pending.isEmpty ? Icons.shuffle : Icons.undo),
            ),
            IconButton(
              tooltip: 'Échanger des lettres',
              onPressed: canAct ? () => _swap(rack, bag.length) : null,
              icon: const Icon(Icons.swap_vert),
            ),
            IconButton(
              tooltip: 'Passer',
              onPressed: canAct ? _pass : null,
              icon: const Icon(Icons.skip_next_outlined),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: FilledButton(
                onPressed: canAct && eval != null && eval.ok ? () => _play(d) : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: Text(
                  eval == null
                      ? (prop != null
                          ? (propBy == me ? 'En attente de ${me.other.label}' : 'Réponds à la proposition')
                          : (myTurn ? 'Pose des lettres' : 'Pas ton tour'))
                      : (eval.ok ? 'Jouer · ${eval.score} pts' : eval.error!),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _cell(int r, int c, Map<int, Tile> board, List<String> rack, Set<String> lastCells, ColorScheme scheme) {
    final k = cellKey(r, c);
    final placed = board[k];
    final pending = _pending[k]?.tile ?? (placed == null ? _proposal[k] : null);
    Widget child;
    if (placed != null || pending != null) {
      child = CroixTile(
        letter: (placed ?? pending)!.letter,
        joker: (placed ?? pending)!.joker,
        pending: pending != null,
        recent: placed != null && lastCells.contains(cellId(r, c)),
        small: true,
      );
    } else {
      child = EmptyCell(bonusAt(r, c));
    }
    return GestureDetector(
      onTap: () => _tapCell(r, c, board, rack),
      child: Padding(padding: const EdgeInsets.all(0.8), child: child),
    );
  }

  void _showRules() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Règles'),
        content: const SingleChildScrollView(
          child: Text(
            'Touche une lettre de ton chevalet, puis une case du plateau. Touche une lettre posée pour la reprendre.\n\n'
            '• Le premier mot passe par l\'étoile centrale.\n'
            '• Ensuite, chaque mot touche une lettre déjà posée, sur une seule ligne ou colonne.\n'
            '• Tous les mots formés comptent.\n'
            '• L×2 / L×3 : la lettre compte double / triple. M×2 / M×3 : tout le mot compte double / triple (seulement quand on y pose une lettre).\n'
            '• Poser ses 7 lettres d\'un coup : +50 points.\n'
            '• Le joker (étoile, 0 point) remplace la lettre de ton choix.\n'
            '• Échanger des lettres ou passer fait perdre son tour.\n\n'
            'La partie finit quand le sac est vide et qu\'un joueur a posé toutes ses lettres : il gagne les points restant chez l\'autre. '
            'Elle finit aussi après 3 tours passés chacun.\n\n'
            'Dictionnaire : Lexique 3.83 (lexique.org). Un mot inconnu peut être proposé à l\'autre : s\'il ou elle accepte, le coup compte ; sinon il est annulé et on rejoue.',
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
      ),
    );
  }
}

class _JokerDialog extends StatelessWidget {
  const _JokerDialog();

  @override
  Widget build(BuildContext context) {
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    return AlertDialog(
      title: const Text('Le joker devient…'),
      content: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final l in letters.split(''))
          SizedBox(
            width: 40,
            height: 40,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => Navigator.pop(context, l),
              child: Text(l, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
      ]),
    );
  }
}

class _SwapDialog extends StatefulWidget {
  const _SwapDialog({required this.rack});
  final List<String> rack;

  @override
  State<_SwapDialog> createState() => _SwapDialogState();
}

class _SwapDialogState extends State<_SwapDialog> {
  final Set<int> _chosen = {};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Échanger quelles lettres ?'),
      content: Wrap(spacing: 6, runSpacing: 6, children: [
        for (int i = 0; i < widget.rack.length; i++)
          GestureDetector(
            onTap: () => setState(() => _chosen.contains(i) ? _chosen.remove(i) : _chosen.add(i)),
            child: SizedBox.square(
              dimension: 42,
              child: CroixTile(letter: widget.rack[i], joker: widget.rack[i] == kJoker, selected: _chosen.contains(i)),
            ),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        TextButton(
          onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen),
          child: Text('Échanger (${_chosen.length})'),
        ),
      ],
    );
  }
}
