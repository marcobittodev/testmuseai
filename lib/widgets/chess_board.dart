import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../chess/chess.dart';

/// 8x8 chess board designed for a TV remote:
/// - arrow keys move a big visible cursor square by square;
/// - OK/Select picks a piece (legal targets are highlighted), OK again on
///   a target square plays the move, OK on the same square deselects;
/// - promotion opens a D-pad friendly chooser;
/// - pressing an arrow beyond the board edge moves focus out of the board
///   so side buttons stay reachable.
class ChessBoard extends StatefulWidget {
  const ChessBoard({
    super.key,
    required this.position,
    this.orientation = Side.white,
    this.interactive = false,
    this.interactiveSide,
    this.onMove,
    this.lastMoveUci,
    this.autofocus = false,
    this.focusNode,
  });

  final ChessPosition position;
  final Side orientation;

  /// When false the board is display-only (Watch screen).
  final bool interactive;

  /// Side the user may move; defaults to the side to move.
  final Side? interactiveSide;

  /// Called with the attempted move. The parent validates/applies it.
  final void Function(Move move)? onMove;
  final String? lastMoveUci;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> {
  late int _cursor;
  int? _selected;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _cursor = widget.orientation == Side.white
        ? parseSquare('e2')
        : parseSquare('e7');
  }

  @override
  void didUpdateWidget(ChessBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      // Keep the cursor, drop a stale selection.
      if (_selected != null &&
          widget.position.pieceAt(_selected!)?.side != widget.position.turn) {
        _selected = null;
      }
    }
  }

  Side get _movableSide => widget.interactiveSide ?? widget.position.turn;

  bool get _canInteract =>
      widget.interactive && widget.position.turn == _movableSide;

  List<Move> get _selectedMoves => _selected == null
      ? const []
      : widget.position.legalMoves(from: _selected);

  void _moveCursor(int dFile, int dRank) {
    // Cursor movement is in screen space, so flip for black orientation.
    final flip = widget.orientation == Side.black ? -1 : 1;
    final file = squareFile(_cursor) + dFile * flip;
    final rank = squareRank(_cursor) + dRank * flip;
    if (!onBoard(file, rank)) {
      // Leaving the board: hand focus to the neighbouring control.
      final scope = FocusScope.of(context);
      if (dFile > 0 || dRank < 0) {
        scope.nextFocus();
      } else {
        scope.previousFocus();
      }
      return;
    }
    setState(() => _cursor = squareIndex(file, rank));
  }

  Future<void> _activate() async {
    if (!_canInteract) return;
    final piece = widget.position.pieceAt(_cursor);
    if (_selected == null) {
      if (piece != null && piece.side == _movableSide) {
        setState(() => _selected = _cursor);
      }
      return;
    }
    if (_cursor == _selected) {
      setState(() => _selected = null);
      return;
    }
    if (piece != null && piece.side == _movableSide) {
      setState(() => _selected = _cursor);
      return;
    }
    final candidates = _selectedMoves
        .where((move) => move.to == _cursor)
        .toList();
    if (candidates.isEmpty) return;
    Move move;
    if (candidates.length > 1) {
      final promotion = await _choosePromotion();
      if (promotion == null || !mounted) return;
      move = candidates.firstWhere(
        (candidate) => candidate.promotion == promotion,
        orElse: () => candidates.first,
      );
    } else {
      move = candidates.first;
    }
    setState(() => _selected = null);
    widget.onMove?.call(move);
  }

  Future<PieceType?> _choosePromotion() {
    final side = _movableSide;
    return showDialog<PieceType>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Promozione', style: TextStyle(fontSize: 28)),
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final type in const [
                PieceType.queen,
                PieceType.rook,
                PieceType.bishop,
                PieceType.knight,
              ])
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: _PromotionButton(
                    piece: Piece(type, side),
                    autofocus: type == PieceType.queen,
                    onPressed: () => Navigator.of(dialogContext).pop(type),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _moveCursor(-1, 0);
      case LogicalKeyboardKey.arrowRight:
        _moveCursor(1, 0);
      case LogicalKeyboardKey.arrowUp:
        _moveCursor(0, 1);
      case LogicalKeyboardKey.arrowDown:
        _moveCursor(0, -1);
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.gameButtonA:
        if (event is KeyDownEvent) _activate();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final lastMove = widget.lastMoveUci == null
        ? null
        : Move.parseUci(widget.lastMoveUci!);
    final legalTargets = _selectedMoves.map((move) => move.to).toSet();
    final checkSquare = widget.position.isCheck
        ? widget.position.kingSquare(widget.position.turn)
        : null;

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: _onKey,
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: _focused ? Colors.amber : Colors.black54,
              width: _focused ? 5 : 2,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Column(
              children: [
                for (var row = 0; row < 8; row++)
                  Expanded(
                    child: Row(
                      children: [
                        for (var col = 0; col < 8; col++)
                          Expanded(
                            child: _buildSquare(
                              row,
                              col,
                              lastMove,
                              legalTargets,
                              checkSquare,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSquare(
    int row,
    int col,
    Move? lastMove,
    Set<int> legalTargets,
    int? checkSquare,
  ) {
    final file = widget.orientation == Side.white ? col : 7 - col;
    final rank = widget.orientation == Side.white ? 7 - row : row;
    final square = squareIndex(file, rank);
    final piece = widget.position.pieceAt(square);
    final isLight = (file + rank) % 2 == 1;
    var color = isLight ? const Color(0xFFF0D9B5) : const Color(0xFFB58863);
    if (lastMove != null &&
        (square == lastMove.from || square == lastMove.to)) {
      color = Color.alphaBlend(Colors.yellow.withValues(alpha: 0.45), color);
    }
    if (square == checkSquare) {
      color = Color.alphaBlend(Colors.red.withValues(alpha: 0.65), color);
    }
    if (square == _selected) {
      color = Color.alphaBlend(Colors.green.withValues(alpha: 0.55), color);
    }
    final isCursor = _focused && square == _cursor && widget.interactive;
    final isTarget = legalTargets.contains(square);

    return GestureDetector(
      onTap: () {
        setState(() => _cursor = square);
        _activate();
      },
      child: Container(
        key: ValueKey('square-${squareName(square)}'),
        decoration: BoxDecoration(
          color: color,
          border: isCursor ? Border.all(color: Colors.amber, width: 4) : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (col == 0)
              Positioned(
                left: 3,
                top: 2,
                child: Text(
                  '${rank + 1}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isLight
                        ? const Color(0xFFB58863)
                        : const Color(0xFFF0D9B5),
                  ),
                ),
              ),
            if (row == 7)
              Positioned(
                right: 3,
                bottom: 2,
                child: Text(
                  'abcdefgh'[file],
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isLight
                        ? const Color(0xFFB58863)
                        : const Color(0xFFF0D9B5),
                  ),
                ),
              ),
            if (isTarget && piece == null)
              Center(
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            if (isTarget && piece != null)
              Container(
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Colors.black.withValues(alpha: 0.35),
                    width: 5,
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            if (piece != null)
              Center(
                child: FittedBox(
                  child: Text(
                    piece.glyph,
                    style: TextStyle(
                      fontSize: 64,
                      height: 1,
                      color: piece.side == Side.white
                          ? Colors.white
                          : Colors.black,
                      shadows: const [
                        Shadow(color: Colors.black54, blurRadius: 3),
                        Shadow(
                          color: Colors.black54,
                          offset: Offset(1, 1),
                          blurRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PromotionButton extends StatefulWidget {
  const _PromotionButton({
    required this.piece,
    required this.onPressed,
    this.autofocus = false,
  });

  final Piece piece;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  State<_PromotionButton> createState() => _PromotionButtonState();
}

class _PromotionButtonState extends State<_PromotionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            color: _focused ? Colors.amber.shade200 : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _focused ? Colors.amber.shade800 : Colors.transparent,
              width: 4,
            ),
          ),
          child: Center(
            child: Text(
              widget.piece.glyph,
              style: TextStyle(
                fontSize: 64,
                color: widget.piece.side == Side.white
                    ? Colors.white
                    : Colors.black,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 3)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
