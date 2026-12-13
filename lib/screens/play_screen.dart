import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../chess/chess.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/lichess_api.dart';
import '../state/controllers.dart';
import '../widgets/chess_board.dart';
import '../widgets/tv_focusable.dart';

class _TimeControl {
  const _TimeControl(this.label, this.minutes, this.increment);
  final String label;
  final int minutes;
  final int increment;
}

const _timeControls = [
  _TimeControl('Rapid 10+0', 10, 0),
  _TimeControl('Rapid 15+10', 15, 10),
  _TimeControl('Classical 30+0', 30, 0),
  _TimeControl('Classical 30+20', 30, 20),
];

class PlayScreen extends StatefulWidget {
  const PlayScreen({super.key, required this.api, required this.auth});

  final LichessApi api;
  final AuthService auth;

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> {
  late final PlayController _controller;
  AccountInfo? _account;
  String? _token;
  Uri? _loginUrl;
  String? _error;
  bool _checkingAccount = true;
  bool _rated = true;
  _TimeControl _selected = _timeControls.first;
  final TextEditingController _codeController = TextEditingController();
  StreamSubscription<Uri>? _linkSub;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _controller = PlayController(api: widget.api);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _controller.clock != null) setState(() {});
    });
    _init();
  }

  @override
  void dispose() {
    _controller.dispose();
    _linkSub?.cancel();
    _ticker?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    // Deep link back from the browser: knighttv://oauth?code=...
    try {
      final appLinks = AppLinks();
      _linkSub = appLinks.uriLinkStream.listen((uri) {
        if (uri.scheme == 'knighttv') {
          _completeLogin(uri.toString());
        }
      }, onError: (_) {});
    } catch (_) {
      // Platform without deep links (e.g. tests): manual code still works.
    }
    try {
      final account = await widget.auth.currentAccount();
      final token = await widget.auth.currentToken();
      if (!mounted) return;
      setState(() {
        _account = account;
        _token = token;
        _checkingAccount = false;
      });
      if (account != null && token != null) {
        _controller.setLoggedIn(account.username);
        _controller.listenEvents(token, _refresh);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _checkingAccount = false;
        _error = 'Controllo account fallito: $error';
      });
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _beginLogin() {
    setState(() {
      _loginUrl = widget.auth.beginLogin();
      _error = null;
    });
  }

  Future<void> _openLoginInBrowser() async {
    final url = _loginUrl ?? widget.auth.beginLogin();
    setState(() => _loginUrl = url);
    final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      setState(() {
        _error =
            'Nessun browser disponibile sulla TV: usa il QR code '
            'con il telefono.';
      });
    }
  }

  Future<void> _completeLogin(String codeOrUri) async {
    try {
      final account = await widget.auth.completeLogin(codeOrUri);
      final token = await widget.auth.currentToken();
      if (!mounted) return;
      setState(() {
        _account = account;
        _token = token;
        _loginUrl = null;
        _error = null;
      });
      if (token != null) {
        _controller.setLoggedIn(account.username);
        _controller.listenEvents(token, _refresh);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Login fallito: $error');
    }
  }

  Future<void> _logout() async {
    await widget.auth.logout();
    if (!mounted) return;
    _controller.setLoggedOut();
    setState(() {
      _account = null;
      _token = null;
      _loginUrl = null;
    });
  }

  Future<void> _seek() async {
    final token = _token;
    if (token == null) return;
    await _controller.seek(
      token,
      timeMinutes: _selected.minutes,
      incrementSeconds: _selected.increment,
      rated: _rated,
      onChange: _refresh,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gioca su Lichess', style: TextStyle(fontSize: 30)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: _checkingAccount
              ? const Center(child: CircularProgressIndicator())
              : _account == null
              ? _buildLogin(context)
              : _controller.game != null &&
                    (_controller.phase == PlayPhase.playing ||
                        _controller.phase == PlayPhase.finished)
              ? _buildGame(context)
              : _buildLobby(context),
        ),
      ),
    );
  }

  Widget _buildLogin(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Accedi con Lichess',
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              const Text(
                'L’accesso usa OAuth2 con PKCE: la password la inserisci '
                'solo sul sito Lichess, mai in questa app. '
                'Permesso richiesto: board:play (giocare partite '
                'rapid/classical).',
                style: TextStyle(fontSize: 23),
              ),
              const SizedBox(height: 28),
              TvButton(
                label: _loginUrl == null
                    ? 'Mostra QR code di accesso'
                    : 'Rigenera QR code',
                icon: Icons.qr_code,
                autofocus: true,
                onPressed: _beginLogin,
              ),
              const SizedBox(height: 14),
              TvButton(
                label: 'Apri login nel browser TV',
                icon: Icons.open_in_browser,
                onPressed: _openLoginInBrowser,
              ),
              const SizedBox(height: 28),
              const Text(
                'Se autorizzi dal telefono, Lichess ti rimanda a un '
                'indirizzo knighttv://oauth?code=…: copia il codice e '
                'inseriscilo qui.',
                style: TextStyle(fontSize: 20),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codeController,
                      style: const TextStyle(fontSize: 24),
                      decoration: const InputDecoration(
                        labelText: 'Codice di autorizzazione',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  TvButton(
                    label: 'Conferma codice',
                    icon: Icons.check,
                    onPressed: () {
                      if (_loginUrl == null) _beginLogin();
                      _completeLogin(_codeController.text);
                    },
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 21,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 48),
        SizedBox(
          width: 420,
          child: Center(
            child: _loginUrl == null
                ? const Text(
                    'Il QR code apparirà qui.\n'
                    'Inquadralo col telefono per autorizzare.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        color: Colors.white,
                        child: QrImageView(
                          data: _loginUrl.toString(),
                          size: 340,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Inquadra col telefono e autorizza su Lichess',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 22),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildLobby(BuildContext context) {
    final seeking = _controller.phase == PlayPhase.seeking;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ciao, ${_account!.username}',
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Scegli il controllo del tempo. La Board API Lichess '
                'consente avversari casuali solo rapid, classical e '
                'correspondence: niente bullet/blitz.',
                style: TextStyle(fontSize: 22),
              ),
              const SizedBox(height: 26),
              Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final control in _timeControls)
                    TvFocusable(
                      autofocus: control == _selected,
                      onPressed: seeking
                          ? null
                          : () => setState(() => _selected = control),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 26,
                        vertical: 18,
                      ),
                      child: Text(
                        '${control == _selected ? '● ' : '○ '}'
                        '${control.label}',
                        style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              TvFocusable(
                onPressed: seeking
                    ? null
                    : () => setState(() => _rated = !_rated),
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 18,
                ),
                child: Text(
                  _rated ? '● Partita rated' : '○ Partita casual',
                  style: const TextStyle(fontSize: 27),
                ),
              ),
              const Spacer(),
              if (_controller.error != null)
                Text(
                  _controller.error!,
                  style: TextStyle(
                    fontSize: 21,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 48),
        SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (seeking) ...[
                const Center(child: CircularProgressIndicator()),
                const SizedBox(height: 20),
                const Text(
                  'Cerco un avversario…',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28),
                ),
                const SizedBox(height: 24),
                TvButton(
                  label: 'Annulla ricerca',
                  icon: Icons.close,
                  autofocus: true,
                  onPressed: () => _controller.cancelSeek(_refresh),
                ),
              ] else ...[
                TvButton(
                  label: 'Cerca partita ${_selected.label}',
                  icon: Icons.play_arrow,
                  onPressed: _seek,
                ),
                const SizedBox(height: 14),
                TvButton(
                  label: 'Esci dall’account',
                  icon: Icons.logout,
                  onPressed: _logout,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGame(BuildContext context) {
    final game = _controller.game!;
    final myColor = game.myColor ?? Side.white;
    final now = DateTime.now();
    final clock = _controller.clock;
    String clockFor(Side side) {
      if (clock == null) return '--:--';
      return formatClock(
        side == Side.white ? clock.whiteAt(now) : clock.blackAt(now),
      );
    }

    final statusText = game.isFinished
        ? 'Partita finita (${game.status})'
              '${game.winner != null ? ' · vince ${game.winner!.label}' : ''}'
        : game.isMyTurn
        ? 'Tocca a te'
        : 'In attesa dell’avversario…';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: ChessBoard(
              position: game.position,
              orientation: myColor,
              interactive: !game.isFinished,
              interactiveSide: myColor,
              autofocus: true,
              lastMoveUci: game.moves.isEmpty ? null : game.moves.last,
              onMove: (move) async {
                final token = _token;
                if (token == null) return;
                try {
                  await _controller.makeMove(token, move);
                } catch (error) {
                  if (mounted) {
                    setState(() => _error = 'Mossa rifiutata: $error');
                  }
                }
              },
            ),
          ),
        ),
        const SizedBox(width: 40),
        SizedBox(
          width: 430,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${game.whiteName}'
                '${game.whiteRating != null ? ' (${game.whiteRating})' : ''}'
                '  ${clockFor(Side.white)}',
                style: const TextStyle(fontSize: 27),
              ),
              const SizedBox(height: 8),
              Text(
                '${game.blackName}'
                '${game.blackRating != null ? ' (${game.blackRating})' : ''}'
                '  ${clockFor(Side.black)}',
                style: const TextStyle(fontSize: 27),
              ),
              const SizedBox(height: 22),
              Text(
                statusText,
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Giochi col ${myColor.label.toLowerCase()} · '
                '${game.rated ? 'rated' : 'casual'}'
                '${game.speed != null ? ' · ${game.speed}' : ''}',
                style: const TextStyle(fontSize: 21),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 20,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const Spacer(),
              if (!game.isFinished) ...[
                TvButton(
                  label: 'Proponi patta',
                  icon: Icons.handshake_outlined,
                  onPressed: () async {
                    final token = _token;
                    if (token != null) await _controller.offerDraw(token);
                  },
                ),
                const SizedBox(height: 12),
                TvButton(
                  label: game.moves.length < 2
                      ? 'Annulla partita'
                      : 'Abbandona',
                  icon: Icons.flag_outlined,
                  onPressed: () async {
                    final token = _token;
                    if (token != null) await _controller.resign(token);
                  },
                ),
              ] else
                TvButton(
                  label: 'Nuova partita',
                  icon: Icons.replay,
                  autofocus: true,
                  onPressed: () => setState(() {
                    _controller.game = null;
                    _controller.phase = PlayPhase.idle;
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
