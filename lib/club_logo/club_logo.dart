import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../brand/brand_colors.dart';
import 'image_picker_io.dart'
    if (dart.library.js_interop) 'image_picker_web.dart'
    as picker;

/// Club and school logos: each club (and each school) can have one small
/// picture. A club's logo shows in the top right corner of every screen
/// while you are inside that club, and next to it in lists.
///
/// Logos are saved in the `club_logos` and `school_logos` tables (see
/// the SQL file ending in club_logos.sql) as small PNGs, so they load
/// quickly everywhere.
class ClubLogos {
  ClubLogos._();

  /// The logo to show in the top right right now, or null for none.
  static final shown = ValueNotifier<Uint8List?>(null);

  /// True when the database update for logos hasn't been run yet.
  static final setupMissing = ValueNotifier<bool>(false);

  /// Logos already fetched, by [_key] (null = it has none).
  static final Map<String, Uint8List?> _cache = {};

  /// The logo that shows on the home screen (when you are in just one
  /// club), and the clubs or schools opened on top of it, newest last.
  static String? _homeKey;
  static final List<String> _open = [];

  /// Largest side of a saved logo, in pixels.
  static const maxSide = 256;

  /// Most characters the database accepts for one logo.
  static const maxTextLength = 400000;

  static SupabaseClient get _db => Supabase.instance.client;

  static String _key(bool school, String id) =>
      '${school ? 'school' : 'club'}:$id';

  /// True when [e] means the logo table or function doesn't exist yet.
  static bool isMissingSetup(Object e) =>
      e is PostgrestException &&
      (e.code == 'PGRST205' ||
          e.code == 'PGRST202' ||
          e.code == '42P01' ||
          e.code == '42883');

  /// The club's logo, or null when it has none (or logos aren't set up).
  static Future<Uint8List?> load(String clubId, {bool fresh = false}) =>
      _load(false, clubId, fresh);

  /// The school's logo, or null when it has none.
  static Future<Uint8List?> loadSchool(String schoolId, {bool fresh = false}) =>
      _load(true, schoolId, fresh);

  /// The logos for a club's report header: the school (organisation)
  /// logo for the left and the club logo for the right. Either is null
  /// when there is none (or the club isn't in a school).
  static Future<({Uint8List? school, Uint8List? club})> forReports(
    String clubId,
  ) async {
    final club = await load(clubId);
    Uint8List? school;
    try {
      final rows = await _db
          .from('clubs')
          .select('school_id')
          .eq('id', clubId)
          .limit(1);
      final schoolId = rows.isEmpty ? null : rows.first['school_id'] as String?;
      if (schoolId != null) school = await loadSchool(schoolId);
    } catch (_) {
      // A logo is a nice extra: never let it stop a report.
    }
    return (school: school, club: club);
  }

  /// The logo if it was already fetched (for showing it straight away).
  static Uint8List? cached(String id, {bool school = false}) =>
      _cache[_key(school, id)];

  static Future<Uint8List?> _load(bool school, String id, bool fresh) async {
    final key = _key(school, id);
    if (!fresh && _cache.containsKey(key)) return _cache[key];
    try {
      final rows = await _db
          .from(school ? 'school_logos' : 'club_logos')
          .select('image')
          .eq(school ? 'school_id' : 'club_id', id)
          .limit(1);
      setupMissing.value = false;
      final bytes = rows.isEmpty
          ? null
          : decodeDataUrl(rows.first['image'] as String?);
      _cache[key] = bytes;
      return bytes;
    } catch (e) {
      if (isMissingSetup(e)) setupMissing.value = true;
      // A logo is a nice extra: never let it break a screen.
      return null;
    }
  }

  /// Saves (or with null, removes) the club's logo. Throws when it
  /// can't, with a message for the coach.
  static Future<void> save(String clubId, Uint8List? png) =>
      _save(false, clubId, png);

  /// Saves (or with null, removes) the school's logo.
  static Future<void> saveSchool(String schoolId, Uint8List? png) =>
      _save(true, schoolId, png);

  static Future<void> _save(bool school, String id, Uint8List? png) async {
    try {
      await _db.rpc(
        school ? 'set_school_logo' : 'set_club_logo',
        params: {
          school ? 'p_school_id' : 'p_club_id': id,
          'p_image': png == null ? null : encodeDataUrl(png),
        },
      );
    } catch (e) {
      if (isMissingSetup(e)) {
        setupMissing.value = true;
        throw const ClubLogoException(setupMessage);
      }
      rethrow;
    }
    _cache[_key(school, id)] = png;
    _update();
  }

  /// What to tell a coach when the database update hasn't been run.
  static const setupMessage =
      'Logos need a one-time database update. Ask Miguel (the app '
      'owner) to run the SQL file ending in club_logos.sql.';

  /// The home screen calls this with your club when you are in only one
  /// club (or null otherwise), so its logo shows there too.
  static Future<void> setHomeClub(String? clubId) async {
    _homeKey = clubId == null ? null : _key(false, clubId);
    if (clubId != null) await load(clubId);
    _update();
  }

  /// A club screen opened: show its logo until [leave] is called.
  static Future<void> enter(String clubId) => _enter(false, clubId);

  /// The club screen from [enter] closed.
  static void leave(String clubId) => _leave(false, clubId);

  /// A school screen opened: show its logo until [leaveSchool].
  static Future<void> enterSchool(String schoolId) => _enter(true, schoolId);

  /// The school screen from [enterSchool] closed.
  static void leaveSchool(String schoolId) => _leave(true, schoolId);

  static Future<void> _enter(bool school, String id) async {
    _open.add(_key(school, id));
    _update();
    await _load(school, id, false);
    _update();
  }

  static void _leave(bool school, String id) {
    final i = _open.lastIndexOf(_key(school, id));
    if (i >= 0) _open.removeAt(i);
    _update();
  }

  /// Forgets everything (for example when someone signs out).
  static void reset() {
    _cache.clear();
    _open.clear();
    _homeKey = null;
    shown.value = null;
  }

  static void _update() {
    final key = _open.isNotEmpty ? _open.last : _homeKey;
    shown.value = key == null ? null : _cache[key];
  }

  /// True where coaches can pick a picture (web and phone app).
  static bool get canPick => picker.canPickImages;

  /// Lets the coach pick a JPG or PNG and shrinks it to a small PNG.
  /// Null when nothing was picked. Throws [ClubLogoException] when the
  /// file isn't a picture the app can read.
  static Future<Uint8List?> pickAndShrink() async {
    final bytes = await picker.pickImageBytes();
    if (bytes == null) return null;
    return shrink(bytes);
  }

  /// Turns any JPG/PNG into a PNG no bigger than [maxSide] on its
  /// longest side, small enough for the database.
  static Future<Uint8List> shrink(Uint8List bytes) async {
    for (final side in [maxSide, 192, 128, 96]) {
      final Uint8List png;
      try {
        png = await _resizeToPng(bytes, side);
      } catch (_) {
        throw const ClubLogoException(
          'That file couldn\'t be read as a picture. Please pick a JPG or '
          'PNG file.',
        );
      }
      if (encodeDataUrl(png).length <= maxTextLength) return png;
    }
    throw const ClubLogoException(
      'That picture is too detailed to save. Please try a simpler logo.',
    );
  }

  static Future<Uint8List> _resizeToPng(Uint8List bytes, int side) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final (tw, th) = fitInside(w, h, side);
        return ui.TargetImageSize(width: tw, height: th);
      },
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    if (data == null) throw StateError('No picture data');
    return data.buffer.asUint8List();
  }
}

/// The width and height of a [w] x [h] picture shrunk so its longest
/// side is at most [side] (pictures already that small stay the same).
(int, int) fitInside(int w, int h, int side) {
  if (w <= side && h <= side) return (w, h);
  if (w >= h) return (side, (h * side / w).round().clamp(1, side));
  return ((w * side / h).round().clamp(1, side), side);
}

/// "data:image/png;base64,..." for [png].
String encodeDataUrl(Uint8List png) =>
    'data:image/png;base64,${base64Encode(png)}';

/// The picture inside a "data:image/...;base64,..." text, or null.
Uint8List? decodeDataUrl(String? text) {
  if (text == null) return null;
  final comma = text.indexOf(',');
  if (!text.startsWith('data:image/') || comma < 0) return null;
  try {
    return base64Decode(text.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// A problem with a picked logo, with a message for the coach.
class ClubLogoException implements Exception {
  const ClubLogoException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The club's logo, for the right end of a top bar. Shows nothing when
/// the current club has no logo.
class ClubLogoBadge extends StatelessWidget {
  const ClubLogoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: ClubLogos.shown,
      builder: (context, logo, _) {
        if (logo == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(left: 4, right: 12),
          child: ClubLogoImage(logo, size: 36),
        );
      },
    );
  }
}

/// A logo picture fitted inside a [size] x [size] square.
class ClubLogoImage extends StatelessWidget {
  const ClubLogoImage(this.logo, {super.key, required this.size});
  final Uint8List logo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: 'Club logo',
      image: true,
      child: Container(
        width: size,
        height: size,
        // Many logos are dark on a see-through background, so in dark
        // mode they sit on a white tile.
        padding: dark ? const EdgeInsets.all(2) : null,
        decoration: dark
            ? BoxDecoration(
                color: BrandColors.white,
                borderRadius: BorderRadius.circular(6),
              )
            : null,
        child: Image.memory(
          logo,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// A club's or school's logo for the start of a list row, or [fallback]
/// (the usual icon) when it has none.
class LogoOrIcon extends StatefulWidget {
  const LogoOrIcon({
    super.key,
    required this.id,
    required this.fallback,
    this.school = false,
    this.size = 40,
  });
  final String id;
  final IconData fallback;
  final bool school;
  final double size;

  @override
  State<LogoOrIcon> createState() => _LogoOrIconState();
}

class _LogoOrIconState extends State<LogoOrIcon> {
  late Uint8List? _logo = ClubLogos.cached(widget.id, school: widget.school);

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(LogoOrIcon old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.school != widget.school) _fetch();
  }

  Future<void> _fetch() async {
    final logo = widget.school
        ? await ClubLogos.loadSchool(widget.id)
        : await ClubLogos.load(widget.id);
    if (mounted && logo != _logo) setState(() => _logo = logo);
  }

  @override
  Widget build(BuildContext context) {
    final logo = _logo;
    if (logo == null || widget.id.isEmpty) {
      return Icon(widget.fallback);
    }
    return ClubLogoImage(logo, size: widget.size);
  }
}
