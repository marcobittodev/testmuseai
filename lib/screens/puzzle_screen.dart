import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chess/chess.dart';
import '../services/auth_service.dart';
import '../services/lichess_api.dart';
import '../services/mock_data.dart';
import '../state/controllers.dart';
import '../widgets/chess_board.dart';
import '../widgets/tv_focusable.dart';

class PuzzleScreen extends StatefulWidget {
  const PuzzleScreen({super.key, required this.api, required this.auth});

  /// Pause before the opponent's reply is played, so the user can see
  /// their own move land first.
  static const Duration opponentReplyDelay = Duration(milliseconds: 700);

  final LichessApi api;
  final AuthService auth;

  @override
  State<PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends State<PuzzleScreen> {
  PuzzleController? _controller;
  bool _loading = true;
  String? _error;
  bool _demo = false;
  Timer? _replyTimer;
  final FocusNode _boardFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadDaily();
  }

  @override
  void dispose() {
    _replyTimer?.cancel();
    _boardFocus.dispose();
    super.dispose();
  }

  Future<void> _loadDaily() => _load(() => widget.api.dailyPuzzle());

  Future<void> _loadNext() async {
    final token = await widget.auth.currentToken();
    await _load(() => widget.api.nextPuzzle(token: token));
  }

  Future<void> _load(Future<dynamic> Function() fetch) async {
    setState(() {
      _loading = true;
      _error = null;
      _demo = false;
    });
    try {
      final puzzle = await fetch();
      if (!mounted) return;
      setState(() {
        _controller = PuzzleController(puzzle);
        _loading = false;
      });
      _boardFocus.requestFocus();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _controller = PuzzleController(MockData.puzzle());
        _loading = false;
        _demo = true;
        _error = 'Lichess non raggiungibile: puzzle demo. $error';
      });
      _boardFocus.requestFocus();
    }
  }

  void _onMove(Move move) {
    final controller = _controller;
    if (controller == null) return;
    final accepted = controller.tryMove(move);
    setState(() {});
    if (!accepted) return;
    if (controller.status == PuzzleStatus.playing && !controller.isPlayerTurn) {
      _replyTimer?.cancel();
      _replyTimer = Timer(PuzzleScreen.opponentReplyDelay, () {
        if (!mounted) return;
        setState(() => controller.playOpponentReply());
      });
    }
  }

  String get _statusText {
    final controller = _controller;
    if (controller == null) return '';
    return switch (controller.status) {
      PuzzleStatus.solved => 'Puzzle risolto! Ottimo lavoro.',
      PuzzleStatus.showingSolution => 'Ecco la soluzione completa.',
      PuzzleStatus.wrong => 'Mossa sbagliata, riprova.',
      PuzzleStatus.playing =>
        controller.isPlayerTurn
            ? 'Tocca a te: ${controller.playerSide.label} muove e vince.'
            : 'Risposta dell’avversario…',
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Puzzle', style: TextStyle(fontSize: 30)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: _loading || controller == null
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 20),
                      Text('Carico il puzzle…', style: TextStyle(fontSize: 26)),
                    ],
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Center(
                        child: ChessBoard(
                          position: controller.position,
                          orientation: controller.playerSide,
                          interactive: true,
                          interactiveSide: controller.playerSide,
                          onMove: _onMove,
                          lastMoveUci: controller.lastMoveUci,
                          autofocus: true,
                          focusNode: _boardFocus,
                        ),
                      ),
                    ),
                    const SizedBox(width: 40),
                    SizedBox(
                      width: 420,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _demo
                                ? 'Puzzle demo'
                                : 'Puzzle ${controller.puzzle.id}',
                            style: const TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Rating ${controller.puzzle.rating}'
                            '${controller.puzzle.themes.isEmpty ? '' : ' · ${controller.puzzle.themes.join(', ')}'}',
                            style: const TextStyle(fontSize: 22),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            _statusText,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              color: controller.status == PuzzleStatus.wrong
                                  ? Theme.of(context).colorScheme.error
                                  : controller.status == PuzzleStatus.solved
                                  ? Colors.green.shade700
                                  : null,
                            ),
                          ),
                          if (controller.mistakes > 0) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Errori: ${controller.mistakes}',
                              style: const TextStyle(fontSize: 21),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 14),
                            Text(
                              _error!,
                              style: TextStyle(
                                fontSize: 19,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                          const Spacer(),
                          const Text(
                            'Frecce: muovi il cursore · OK: seleziona '
                            'pezzo e casa di destinazione. '
                            'Oltre il bordo della scacchiera il focus '
                            'passa ai pulsanti.',
                            style: TextStyle(fontSize: 19),
                          ),
                          const SizedBox(height: 20),
                          TvButton(
                            label: 'Puzzle del giorno',
                            icon: Icons.today,
                            onPressed: _loadDaily,
                          ),
                          const SizedBox(height: 12),
                          TvButton(
                            label: 'Nuovo puzzle',
                            icon: Icons.shuffle,
                            onPressed: _loadNext,
                          ),
                          const SizedBox(height: 12),
                          TvButton(
                            label: 'Riprova',
                            icon: Icons.replay,
                            onPressed: () => setState(() => controller.reset()),
                          ),
                          const SizedBox(height: 12),
                          TvButton(
                            label: 'Mostra soluzione',
                            icon: Icons.lightbulb_outline,
                            onPressed: () =>
                                setState(() => controller.showSolution()),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
