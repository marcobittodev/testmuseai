import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chess/chess.dart';
import '../models/models.dart';
import '../services/lichess_api.dart';
import '../services/mock_data.dart';
import '../state/controllers.dart';
import '../widgets/chess_board.dart';
import '../widgets/tv_focusable.dart';

class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, required this.api});

  final LichessApi api;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  List<TvChannel> _channels = const [];
  WatchState _state = const WatchState();
  StreamSubscription<TvEvent>? _feedSub;
  Timer? _ticker;
  Timer? _reconnectTimer;
  int _generation = 0;
  int _reconnectAttempt = 0;
  String? _channelsError;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _state.clock != null) setState(() {});
    });
    _loadChannels();
  }

  @override
  void dispose() {
    _generation++;
    _feedSub?.cancel();
    _ticker?.cancel();
    _reconnectTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadChannels() async {
    try {
      final channels = await widget.api.tvChannels();
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _channelsError = null;
      });
      if (channels.isNotEmpty) {
        _selectChannel(
          channels.firstWhere(
            (channel) => channel.key == 'rapid',
            orElse: () => channels.first,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _channels = MockData.channels();
        _channelsError =
            'Impossibile contattare Lichess: mostro canali demo. $error';
        _state = _state.copyWith(
          loading: false,
          demo: true,
          error: _channelsError,
        );
      });
    }
  }

  void _selectChannel(TvChannel channel) {
    _generation++;
    final generation = _generation;
    _reconnectAttempt = 0;
    _reconnectTimer?.cancel();
    _feedSub?.cancel();
    setState(() {
      _state = WatchState(channel: channel.key, loading: true);
    });
    _connectFeed(channel.key, generation);
  }

  void _connectFeed(String channel, int generation) {
    _feedSub = widget.api
        .tvFeed(channel)
        .listen(
          (event) {
            if (!mounted || generation != _generation) return;
            _reconnectAttempt = 0;
            setState(() => _state = _state.applyEvent(event));
          },
          onError: (Object error) {
            if (!mounted || generation != _generation) return;
            final rateLimited =
                error is LichessApiException && error.isRateLimited;
            final delay = reconnectDelay(
              _reconnectAttempt++,
              rateLimited: rateLimited,
            );
            setState(() {
              _state = _state.copyWith(
                loading: false,
                error:
                    'Connessione interrotta. Riprovo tra '
                    '${delay.inSeconds} secondi…',
              );
            });
            _reconnectTimer = Timer(delay, () {
              if (mounted && generation == _generation) {
                _connectFeed(channel, generation);
              }
            });
          },
          onDone: () {
            if (!mounted || generation != _generation) return;
            // The feed normally stays open and switches to the next
            // featured game by itself; if it closes, reconnect.
            final delay = reconnectDelay(_reconnectAttempt++);
            _reconnectTimer = Timer(delay, () {
              if (mounted && generation == _generation) {
                _connectFeed(channel, generation);
              }
            });
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final orientation = _state.orientation;
    final topSide = orientation.opposite;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guarda Lichess TV', style: TextStyle(fontSize: 30)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 330,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Canali',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: _channels.isEmpty
                          ? const Center(child: CircularProgressIndicator())
                          : ListView.separated(
                              itemCount: _channels.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final channel = _channels[index];
                                final selected = channel.key == _state.channel;
                                return TvFocusable(
                                  autofocus: index == 0,
                                  onPressed: () => _selectChannel(channel),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${selected ? '▶ ' : ''}'
                                        '${channel.label}',
                                        style: const TextStyle(
                                          fontSize: 25,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        '${channel.player.displayName}'
                                        '${channel.rating != null ? ' · ${channel.rating}' : ''}',
                                        style: const TextStyle(fontSize: 19),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    TvButton(
                      label: 'Aggiorna canali',
                      icon: Icons.refresh,
                      onPressed: _loadChannels,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 36),
              Expanded(
                child: Column(
                  children: [
                    _PlayerBar(
                      player: topSide == Side.white
                          ? _state.white
                          : _state.black,
                      side: topSide,
                      clock: _state.clock,
                      isTurn: _state.position.turn == topSide,
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Center(
                        child: ChessBoard(
                          position: _state.position,
                          orientation: orientation,
                          lastMoveUci: _state.lastMove,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _PlayerBar(
                      player: orientation == Side.white
                          ? _state.white
                          : _state.black,
                      side: orientation,
                      clock: _state.clock,
                      isTurn: _state.position.turn == orientation,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 36),
              SizedBox(
                width: 330,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _state.channel == null
                          ? 'Nessun canale'
                          : TvChannel.channelLabel(_state.channel!),
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_state.loading) ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      const Text(
                        'Connessione alla partita in diretta…',
                        style: TextStyle(fontSize: 22),
                      ),
                    ],
                    if (_state.error != null)
                      Text(
                        _state.error!,
                        style: TextStyle(
                          fontSize: 21,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (!_state.loading && _state.error == null)
                      const Text(
                        'Partita in diretta. Il feed Lichess TV è '
                        'ritardato di alcune mosse per anti-cheating, '
                        'quindi gli orologi sono approssimativi.',
                        style: TextStyle(fontSize: 21),
                      ),
                    const Spacer(),
                    const Text(
                      'Quando la partita finisce, il canale passa '
                      'automaticamente alla prossima.',
                      style: TextStyle(fontSize: 19),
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

class _PlayerBar extends StatelessWidget {
  const _PlayerBar({
    required this.player,
    required this.side,
    required this.clock,
    required this.isTurn,
  });

  final TvPlayer? player;
  final Side side;
  final ClockState? clock;
  final bool isTurn;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final remaining = clock == null
        ? null
        : side == Side.white
        ? clock!.whiteAt(now)
        : clock!.blackAt(now);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: isTurn
            ? Theme.of(context).colorScheme.primaryContainer
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(
            side == Side.white ? '♔' : '♚',
            style: const TextStyle(fontSize: 32),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              player == null
                  ? 'In attesa…'
                  : '${player!.displayName}'
                        '${player!.rating != null ? ' (${player!.rating})' : ''}',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            remaining == null ? '--:--' : formatClock(remaining),
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
