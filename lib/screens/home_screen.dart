import 'package:material_ui/material_ui.dart';

import '../services/auth_service.dart';
import '../services/lichess_api.dart';
import '../widgets/tv_focusable.dart';
import 'play_screen.dart';
import 'puzzle_screen.dart';
import 'watch_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.api, required this.auth});

  final LichessApi api;
  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Text('♞', style: TextStyle(fontSize: 64)),
                  SizedBox(width: 20),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Knight TV',
                        style: TextStyle(
                          fontSize: 56,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Scacchi Lichess sul grande schermo',
                        style: TextStyle(fontSize: 26),
                      ),
                    ],
                  ),
                ],
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: _HomeCard(
                      icon: Icons.live_tv,
                      title: 'Guarda',
                      subtitle: 'Partite in diretta dai canali Lichess TV',
                      autofocus: true,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WatchScreen(api: api),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    child: _HomeCard(
                      icon: Icons.extension,
                      title: 'Puzzle',
                      subtitle: 'Puzzle del giorno e nuovi puzzle tattici',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PuzzleScreen(api: api, auth: auth),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    child: _HomeCard(
                      icon: Icons.sports_esports,
                      title: 'Gioca',
                      subtitle: 'Rapid e classical col tuo account Lichess',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PlayScreen(api: api, auth: auth),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const Text(
                'Client non ufficiale, non affiliato a Lichess. '
                'Usa le frecce del telecomando e OK per scegliere.',
                style: TextStyle(fontSize: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeCard extends StatelessWidget {
  const _HomeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
    this.autofocus = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onPressed: onPressed,
      padding: const EdgeInsets.all(36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 64),
          const SizedBox(height: 20),
          Text(
            title,
            style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          Text(subtitle, style: const TextStyle(fontSize: 22)),
        ],
      ),
    );
  }
}
