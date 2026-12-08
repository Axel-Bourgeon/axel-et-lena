import 'package:flutter/material.dart';

import 'engine.dart';

/// Couleur d'une case bonus vide.
Color bonusColor(Bonus b, ColorScheme scheme) => switch (b) {
      Bonus.tw => const Color(0xFFD9603B),
      Bonus.dw => const Color(0xFFE9A3A0),
      Bonus.tl => const Color(0xFF3F7FBF),
      Bonus.dl => const Color(0xFFA9CBE8),
      Bonus.start => const Color(0xFFE9A3A0),
      Bonus.none => scheme.surfaceContainerHighest,
    };

/// Case vide du plateau (avec son bonus).
class EmptyCell extends StatelessWidget {
  const EmptyCell(this.bonus, {super.key});

  final Bonus bonus;

  @override
  Widget build(BuildContext context) {
    final b = bonus;
    return Container(
      decoration: BoxDecoration(color: bonusColor(b, Theme.of(context).colorScheme), borderRadius: BorderRadius.circular(2)),
      alignment: Alignment.center,
      child: b == Bonus.none
          ? null
          : FittedBox(
              child: Padding(
                padding: const EdgeInsets.all(1.5),
                child: Text(
                  b.label,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: b == Bonus.tw || b == Bonus.tl ? Colors.white : Colors.black87,
                  ),
                ),
              ),
            ),
    );
  }
}

/// Jeton de lettre.
class CroixTile extends StatelessWidget {
  const CroixTile({
    super.key,
    required this.letter,
    this.joker = false,
    this.selected = false,
    this.pending = false,
    this.recent = false,
    this.small = false,
  });

  final String letter;
  final bool joker, selected, pending, recent, small;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = pending
        ? const Color(0xFFFFE08A)
        : (selected ? scheme.primary : (recent ? const Color(0xFFF3D9A4) : const Color(0xFFF4E6C8)));
    final fg = selected ? scheme.onPrimary : const Color(0xFF3B2A14);
    final shown = letter == kJoker ? '★' : letter;
    final value = joker ? 0 : (kValues[letter] ?? 0);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(small ? 3 : 6),
        border: Border.all(color: pending ? const Color(0xFFB8860B) : const Color(0xFFC9B48A), width: pending ? 1.5 : 1),
        boxShadow: small ? null : const [BoxShadow(color: Color(0x33000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Stack(children: [
        Center(
          child: FittedBox(
            child: Padding(
              padding: EdgeInsets.all(small ? 2 : 6),
              child: Text(
                shown,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: joker && letter != kJoker ? const Color(0xFF8A5A00) : fg,
                ),
              ),
            ),
          ),
        ),
        if (letter != kJoker)
          Positioned(
            right: small ? 1 : 3,
            bottom: small ? 0 : 2,
            child: Text('$value', style: TextStyle(fontSize: small ? 6 : 10, color: fg, fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }
}

/// Plateau en lecture seule (grille finale d'une partie), zoomable.
class CroixBoardView extends StatelessWidget {
  const CroixBoardView({super.key, required this.board});

  final Map<int, Tile> board;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: InteractiveViewer(
        maxScale: 4,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(children: [
            for (int r = 0; r < kSize; r++)
              Expanded(
                child: Row(children: [
                  for (int c = 0; c < kSize; c++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(0.8),
                        child: board[cellKey(r, c)] == null
                            ? EmptyCell(bonusAt(r, c))
                            : CroixTile(letter: board[cellKey(r, c)]!.letter, joker: board[cellKey(r, c)]!.joker, small: true),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
