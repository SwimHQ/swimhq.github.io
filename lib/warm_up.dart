/// The dynamic warm-up: what's on the page "Pre-swim warm-up", as plain
/// lists so a move is easy to change. No database.
library;

/// One move, like "Squat, stand into streamline" / "8".
class WarmUpMove {
  const WarmUpMove(this.number, this.name, this.amount, {this.short = false});

  final int number;
  final String name;
  final String amount;

  /// Also in the short version: its number is in a filled circle.
  final bool short;
}

/// A heading with about how long it takes, and its moves.
typedef WarmUpPart = ({String title, int minutes, List<WarmUpMove> moves});

const List<WarmUpPart> warmUpParts = [
  (
    title: 'Warm up',
    minutes: 1,
    moves: [
      WarmUpMove(1, 'Skips on the spot, arms swinging', '40 s', short: true),
      WarmUpMove(2, 'High knees, then heel kicks', '20 s each'),
    ],
  ),
  (
    title: 'Open up',
    minutes: 7,
    moves: [
      WarmUpMove(
        3,
        'Arm circles: forward, back, opposite',
        '10 each way',
        short: true,
      ),
      WarmUpMove(
        4,
        'Leg swings: front-back, side-side',
        '10 each way, each leg',
        short: true,
      ),
      WarmUpMove(
        5,
        'Walking lunge, turn and reach overhead',
        '5 each side',
        short: true,
      ),
      WarmUpMove(6, 'Squat, stand into streamline', '8', short: true),
      WarmUpMove(7, 'Thread the needle, then open up', '6 each side'),
      WarmUpMove(8, 'Ankle rocks, knee over toes', '10 each side'),
      WarmUpMove(9, 'Standing body wave', '8'),
    ],
  ),
  (
    title: 'Switch on with bands',
    minutes: 4,
    moves: [
      WarmUpMove(10, 'Band pull-apart', '12', short: true),
      WarmUpMove(11, 'Band turn-out, elbows at the sides', '12', short: true),
      WarmUpMove(
        12,
        'Streamline dead bug, pull the band apart',
        '6 each side',
        short: true,
      ),
      WarmUpMove(13, 'High-elbow pull, partner holds the band', '10 each arm'),
      WarmUpMove(14, 'Band rotation, partner holds, hips lead', '8 each side'),
    ],
  ),
  (
    title: 'Fire up, dry floor only',
    minutes: 3,
    moves: [
      WarmUpMove(15, 'Quick ankle hops', '20'),
      WarmUpMove(16, 'Jump to streamline, soft landing', '4', short: true),
      WarmUpMove(17, 'Fast arms in your own stroke', '2 x 10 s', short: true),
      WarmUpMove(18, 'Partner claps, you jump', '3'),
    ],
  ),
];

/// The lines at the bottom: when, and what to do.
const List<(String, String)> warmUpNotes = [
  ('Moves 7 and 12', 'On a towel or mat'),
  ('Before pool warm-up', 'Full version'),
  ('20 min before a race', 'Short version'),
  ('Behind the blocks', 'Fast arms 10 s, 2 streamline jumps'),
  ('Under 30 min between', 'Swim down, then 10, 4 and 17'),
];

const warmUpSafety =
    'Check bands for tears before you start. Stop if anything hurts. Under '
    '18: do this with a coach or adult nearby.';
