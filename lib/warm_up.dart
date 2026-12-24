/// The pre-swim warm-up: what's on the page "Pre-swim warm-up", as plain
/// lists so a move is easy to change. No database.
library;

/// One move, like "Squat, stand into streamline" / "8 times".
class WarmUpMove {
  const WarmUpMove(
    this.number,
    this.name,
    this.amount,
    this.helps, {
    this.short = false,
  });

  /// The same in the short and the full version.
  final int number;
  final String name;
  final String amount;

  /// What the move is good for.
  final String helps;

  /// Also in the short version.
  final bool short;
}

/// A heading with its moves.
typedef WarmUpPart = ({String title, List<WarmUpMove> moves});

const List<WarmUpPart> warmUpParts = [
  (
    title: 'Warm up',
    moves: [
      WarmUpMove(
        1,
        'Skips on the spot, arms swinging',
        '40 seconds',
        'Raises your heart rate',
        short: true,
      ),
      WarmUpMove(
        2,
        'High knees, then heel kicks',
        '20 seconds each',
        'Hips and quick feet',
      ),
    ],
  ),
  (
    title: 'Open up',
    moves: [
      WarmUpMove(
        3,
        'Arm circles: forward, back, opposite',
        '10 each way',
        'Shoulders and stroke rhythm',
        short: true,
      ),
      WarmUpMove(
        4,
        'Leg swings: front to back, side to side',
        '10 each way, each leg',
        'Kick from the hips',
        short: true,
      ),
      WarmUpMove(
        5,
        'Walking lunge, turn and reach overhead',
        '5 each side',
        'Flat hips and body roll',
        short: true,
      ),
      WarmUpMove(
        6,
        'Squat, stand into streamline',
        '8 times',
        'Start and wall push-off',
        short: true,
      ),
      WarmUpMove(
        7,
        'Thread the needle, then open up',
        '6 each side',
        'Upper back turn and body roll',
      ),
      WarmUpMove(
        8,
        'Ankle rocks, knee over toes',
        '10 each side',
        'Kick and push-off',
      ),
      WarmUpMove(
        9,
        'Standing body wave',
        '8 times',
        'Butterfly and underwater kicks',
      ),
    ],
  ),
  (
    title: 'Switch on with bands',
    moves: [
      WarmUpMove(
        10,
        'Band pull-apart',
        '12 times',
        'Upper back and posture',
        short: true,
      ),
      WarmUpMove(
        11,
        'Band turn-out, elbows at the sides',
        '12 times',
        'Shoulder protection',
        short: true,
      ),
      WarmUpMove(
        12,
        'Streamline dead bug, pull the band apart',
        '6 each side',
        'Core and a flat streamline',
        short: true,
      ),
      WarmUpMove(
        13,
        'High-elbow pull, partner holds the band',
        '10 each arm',
        'Early catch',
      ),
      WarmUpMove(
        14,
        'Band rotation, partner holds, hips lead',
        '8 each side',
        'Hip roll into the pull',
      ),
    ],
  ),
  (
    title: 'Fire up (dry floor only)',
    moves: [
      WarmUpMove(15, 'Quick ankle hops', '20 times', 'Springy push-off'),
      WarmUpMove(
        16,
        'Jump to streamline, soft landing',
        '4 times',
        'Start power',
        short: true,
      ),
      WarmUpMove(
        17,
        'Fast arms in your own stroke',
        '2 x 10 seconds',
        'Race rhythm',
        short: true,
      ),
      WarmUpMove(18, 'Partner claps, you jump', '3 times', 'Start reaction'),
    ],
  ),
];

/// The parts of the full version, or with only the short version's moves.
List<WarmUpPart> warmUpFor({required bool full}) => [
  for (final p in warmUpParts)
    (
      title: p.title,
      moves: [
        for (final m in p.moves)
          if (full || m.short) m,
      ],
    ),
];

/// When to do each version, shown under the switch.
String warmUpWhen({required bool full}) => full
    ? 'Before afternoon training, and before the pool warm-up at a meet.'
    : 'Before morning training, and 20 minutes before a race.';

/// "On meet day": when, and what to do.
const List<(String, String)> meetDayPlan = [
  ('Before the pool warm-up', 'Full version'),
  ('After the pool warm-up', 'Dry off, stay warm and keep moving'),
  ('20 minutes before each race', 'Short version'),
  (
    'Behind the blocks',
    'Fast arms for 10 seconds, then 2 streamline jumps if the floor is dry',
  ),
  (
    'Less than 30 minutes between races',
    'Swim down, then only band pull-aparts, leg swings and fast arms',
  ),
];

const warmUpSafety =
    'Use a towel or mat for moves 7 and 12. Jump only on a dry floor. '
    'Check bands for tears before you start. Stop if anything hurts.';
