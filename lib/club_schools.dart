import 'widgets/common.dart' show db;

/// One organization (school) a club is in. A club has one main one, whose
/// admins can manage the club; admins of the others can only look.
class ClubSchool {
  const ClubSchool({
    required this.id,
    required this.name,
    this.shortName,
    this.isMain = true,
  });

  factory ClubSchool.fromRow(Map<String, dynamic> r) {
    final short = (r['short_name'] as String?)?.trim() ?? '';
    return ClubSchool(
      id: r['school_id'] as String,
      name: r['name'] as String? ?? '',
      shortName: short.isEmpty ? null : short.toUpperCase(),
      isMain: r['is_main'] != false,
    );
  }

  final String id;
  final String name;
  final String? shortName;
  final bool isMain;
}

/// The organizations [clubId] is in, main one first. Before the "several
/// organizations" SQL update is run this is just the club's one school.
Future<List<ClubSchool>> loadClubSchools(String clubId) async {
  try {
    final rows = await db.rpc(
      'list_club_schools',
      params: {'p_club_id': clubId},
    );
    return [
      for (final r in rows as List)
        ClubSchool.fromRow(Map<String, dynamic>.from(r)),
    ];
  } catch (_) {
    final row = await db
        .from('clubs')
        .select('school_id, schools(name, short_name)')
        .eq('id', clubId)
        .maybeSingle();
    if (row?['school_id'] == null || row?['schools'] == null) return const [];
    return [
      ClubSchool.fromRow({
        'school_id': row!['school_id'],
        ...Map<String, dynamic>.from(row['schools']),
      }),
    ];
  }
}

/// The clubs of a school (id, name, status), A to Z. `view_only` is true
/// for clubs whose main organization is another one.
Future<List<Map<String, dynamic>>> loadSchoolClubs(String schoolId) async {
  try {
    final rows = await db.rpc(
      'list_school_clubs',
      params: {'p_school_id': schoolId},
    );
    return List<Map<String, dynamic>>.from(rows as List);
  } catch (_) {
    // The "several organizations" SQL update hasn't been run yet.
    final rows = await db
        .from('clubs')
        .select('id, name, status')
        .eq('school_id', schoolId)
        .order('name');
    return List<Map<String, dynamic>>.from(rows);
  }
}

/// The clubs a school runs itself, without the ones it can only look at.
List<Map<String, dynamic>> clubsRunBySchool(List<Map<String, dynamic>> clubs) =>
    [
      for (final c in clubs)
        if (c['view_only'] != true) c,
    ];
