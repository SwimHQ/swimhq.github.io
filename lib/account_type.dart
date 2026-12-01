/// What someone said they are when they made their account. Stored in
/// the account's details as `account_type`. Older accounts have none.
const accountTypes = {
  'coach': 'Coach',
  'parent': 'Parent',
  'swimmer': 'Swimmer',
};

/// Whether to offer "Register a club or school". Real coaches and school
/// admins always get it. Otherwise only people who are not in a club yet
/// and did not sign up as a parent or a swimmer.
bool showRegisterClub({
  required String? accountType,
  required bool isCoachSomewhere,
  required bool isSchoolAdmin,
  required bool inAnyClub,
}) {
  if (isCoachSomewhere || isSchoolAdmin) return true;
  if (inAnyClub) return false;
  return accountType != 'parent' && accountType != 'swimmer';
}
