import '../models/models.dart';

/// Offline fallback data, clearly labelled as demo in the UI, so the app
/// still shows something sensible when the network or Lichess is down.
class MockData {
  static List<TvChannel> channels() => TvChannel.listFromJson({
    'best': {
      'user': {'name': 'DemoPlayer', 'title': 'GM'},
      'rating': 2800,
      'gameId': 'demo0001',
      'color': 'white',
    },
    'rapid': {
      'user': {'name': 'RapidDemo'},
      'rating': 2400,
      'gameId': 'demo0002',
      'color': 'black',
    },
    'blitz': {
      'user': {'name': 'BlitzDemo'},
      'rating': 2600,
      'gameId': 'demo0003',
      'color': 'white',
    },
    'classical': {
      'user': {'name': 'ClassicalDemo'},
      'rating': 2500,
      'gameId': 'demo0004',
      'color': 'white',
    },
  });

  /// A mate-in-2 style demo puzzle (back-rank mate).
  static PuzzleData puzzle() => const PuzzleData(
    id: 'demo',
    rating: 1200,
    themes: ['mateIn1', 'backRankMate'],
    solution: ['d1d8'],
    initialFen: '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1',
  );
}
