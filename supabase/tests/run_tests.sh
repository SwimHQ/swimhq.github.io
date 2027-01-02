#!/usr/bin/env bash
# Runs the database tests on a throwaway local Postgres database.
# Needs PostgreSQL installed locally. Usage: supabase/tests/run_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
DB=swimbase_test
PSQL="psql -v ON_ERROR_STOP=1 -q -X"
dropdb --if-exists "$DB" >/dev/null
createdb "$DB"
$PSQL -d "$DB" -f supabase/tests/supabase_stub.sql
for f in supabase/migrations/*.sql; do
  $PSQL -d "$DB" -f "$f"
done
# The Hy-Tek and later updates are meant to be safe to run twice.
$PSQL -d "$DB" -f supabase/migrations/20261128000017_hytek_import.sql
$PSQL -d "$DB" -f supabase/migrations/20261128000018_meet_date_range.sql
$PSQL -d "$DB" -f supabase/migrations/20261128000019_top_times.sql
$PSQL -d "$DB" -f supabase/migrations/20261128000020_duplicate_swimmers.sql
$PSQL -d "$DB" -f supabase/migrations/20261128000021_groups_left_out_of_attendance.sql
$PSQL -d "$DB" -f supabase/migrations/20261128000022_competition_attendance.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000024_fix_relay_type.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000030_notifications.sql
# (its training list has fewer columns than the newest one, so that goes first)
$PSQL -d "$DB" -c 'drop function public.swimmer_schedule(uuid, date, date)'
$PSQL -d "$DB" -f supabase/migrations/20261129000036_swimmers_from_other_groups.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000036_swimmers_from_other_groups.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000037_security_tightening.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000039_hide_move_history_from_families.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000040_unofficial_times.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000050_schools.sql
$PSQL -d "$DB" -f supabase/migrations/20261129000041_season_leaderboards.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000097_leaderboard_gender.sql
$PSQL -d "$DB" -f supabase/migrations/20261130000051_coach_birthdays.sql
$PSQL -d "$DB" -f supabase/migrations/20261130000052_meet_swimmers.sql
$PSQL -d "$DB" -f supabase/migrations/20261201000051_school_dashboard.sql
$PSQL -d "$DB" -f supabase/migrations/20261201000052_school_hall_of_fame.sql
$PSQL -d "$DB" -f supabase/migrations/20261201000053_school_announcements.sql
$PSQL -d "$DB" -f supabase/migrations/20261201000054_move_swimmer_between_clubs.sql
$PSQL -d "$DB" -f supabase/migrations/20261201000055_school_branding.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000056_school_hall_of_fame_top10.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000057_school_short_name.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000058_delete_club.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000059_meet_report_places.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000060_meet_report_event_groups.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000061_club_logos.sql
$PSQL -d "$DB" -f supabase/migrations/20261202000061_club_logos.sql
$PSQL -d "$DB" -f supabase/migrations/20261204000062_faster_times_less_storage.sql
$PSQL -d "$DB" -f supabase/migrations/20261204000063_server_checks.sql
$PSQL -d "$DB" -f supabase/migrations/20261204000064_school_hall_of_fame_fast.sql
$PSQL -d "$DB" -f supabase/migrations/20261204000065_easier_parent_links.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000067_delete_accounts.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000068_dues_amounts.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000069_dues_free_and_summary.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000070_dues_on_hold.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000072_attendance_pdf_upload.sql
$PSQL -d "$DB" -f supabase/migrations/20261210000082_attendance_upload_old_days.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000073_delete_hall_of_fame_records.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000074_relays_free_or_medley.sql
$PSQL -d "$DB" -f supabase/migrations/20261205000075_relay_top_times.sql
$PSQL -d "$DB" -f supabase/migrations/20261206000076_children_logins.sql
$PSQL -d "$DB" -f supabase/migrations/20261208000077_attendance_reminders.sql
$PSQL -d "$DB" -f supabase/migrations/20261209000079_club_join_links.sql
$PSQL -d "$DB" -f supabase/migrations/20261209000081_school_time_standards.sql
$PSQL -d "$DB" -f supabase/migrations/20261209000081_school_time_standards.sql
$PSQL -d "$DB" -f supabase/migrations/20261210000083_new_swimmers_past_attendance.sql
$PSQL -d "$DB" -f supabase/migrations/20261210000084_coaches_delete_merge_swimmers.sql
$PSQL -d "$DB" -f supabase/migrations/20261218000085_check_times.sql
$PSQL -d "$DB" -f supabase/migrations/20261218000085_check_times.sql
$PSQL -d "$DB" -f supabase/migrations/20261218000086_meet_files.sql
$PSQL -d "$DB" -f supabase/migrations/20261218000087_meet_splits.sql
$PSQL -d "$DB" -f supabase/migrations/20261218000088_meet_sheet_rows.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000089_meet_sheet_coaches.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000090_qr_join_no_approval.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000092_email_verified.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000093_ask_head_coach_wrong_birthday.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000094_meet_finished.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000096_dq_swims.sql
$PSQL -d "$DB" -f supabase/migrations/20261220000097_leaderboard_gender.sql
$PSQL -d "$DB" -f supabase/migrations/20261222000098_change_day_schedule.sql
$PSQL -d "$DB" -f supabase/migrations/20261222000099_cant_make_it.sql
$PSQL -d "$DB" -f supabase/migrations/20261223000100_high_fives.sql
$PSQL -d "$DB" -f supabase/migrations/20261223000101_swim_goals.sql
# (the extra sessions update adds columns to these two, so they go first)
$PSQL -d "$DB" -c 'drop function public.swimmer_attendance(uuid, date, date), public.club_attendance_summary(uuid, date, date)'
$PSQL -d "$DB" -f supabase/migrations/20261223000102_club_in_many_schools.sql
$PSQL -d "$DB" -f supabase/migrations/20261223000102_new_bests_7_days.sql
$PSQL -d "$DB" -f supabase/migrations/20261223000103_extra_sessions_half.sql
$PSQL -d "$DB" -f supabase/migrations/20261223000103_extra_sessions_half.sql
$PSQL -d "$DB" -f supabase/migrations/20261224000104_safer_sign_ups.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261225000105_swimmer_nicknames.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261225000106_coach_nicknames.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20270102000133_head_coach_sets_nicknames.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261225000107_join_by_typed_name.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261225000108_faster_privacy_checks.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261227000109_parent_consent.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261227000110_admin_page.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261228000111_saved_club_lists.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261228000112_most_improved_leaves_out_groups.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261228000113_dues_inactive.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261229000114_saturday_playday.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261229000115_inactive_swimmers.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261229000116_active_if_came_this_month.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261229000117_playday_on_off.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261229000118_playday_alert.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261229000119_last_meet_and_notes.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000120_club_warm_up.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000121_dues_reminder_days.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000122_warm_up_starts_blank.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000123_improvement_points_rule.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000124_hall_of_fame_top5.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000125_tell_parents_cant_make_it.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000126_attendance_rules.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000127_attendance_goal_and_reminder.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000128_season_and_age_groups.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000129_fun_extras.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000130_club_time_zone_and_currency.sql
# (older updates above re-created functions this one adds to)
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20270102000134_meets_for_boys_or_girls.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20270102000135_who_is_going_for_parents.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/privacy_rules_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/schedule_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/attendance_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/attendance_pdf_upload_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/delete_attendance_month_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/events_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/personal_bests_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/attendance_summary_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/delete_swimmer_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/group_coaches_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/left_swimmers_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/session_edit_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/change_day_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/hytek_import_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/duplicate_swimmers_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/coaches_delete_merge_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/team_records_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/notifications_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/schedule_from_earlier_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/swimmer_schedules_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/cant_make_it_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/tell_parents_cant_make_it_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/high_fives_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/swim_goals_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/new_swimmers_past_attendance_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/security_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/parent_edit_child_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/swimmer_nicknames_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/unofficial_times_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/schools_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/school_features_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/season_leaderboards_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/extra_sessions_half_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/coach_birthdays_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/coach_nicknames_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/meet_swimmers_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/meets_for_boys_or_girls_test.sql
# (the test above re-ran an older update, so this one goes again)
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20270102000136_meet_sign_up_alert.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/meet_sign_up_alert_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/club_logos_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/club_warm_up_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/faster_times_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/faster_privacy_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/school_hall_of_fame_fast_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/server_checks_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/easier_parent_links_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/delete_club_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/monthly_dues_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/dues_amounts_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/dues_summary_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/dues_hold_test.sql
# (the merge test above re-ran the older merge, so this goes again first)
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261228000113_dues_inactive.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000121_dues_reminder_days.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/dues_inactive_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/dues_reminder_days_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/staff_titles_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/delete_accounts_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/delete_records_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/check_times_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/relays_free_or_medley_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/relay_top_times_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/children_logins_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/attendance_reminders_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/club_join_links_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/qr_join_no_approval_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/join_by_typed_name_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/parent_consent_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/time_standards_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/meet_files_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/email_verified_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/return_swimmer_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/dq_swims_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/club_in_many_schools_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/admin_page_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/attendance_rules_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/season_rules_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/club_extras_test.sql
# (the dues updates above were run again, so this one goes after them again)
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000130_club_time_zone_and_currency.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/club_basics_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000131_report_templates.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000131_report_templates.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/report_templates_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20270102000132_training_plan.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20270102000132_training_plan.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/training_plan_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/improvement_points_rule_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/saved_club_lists_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/saturday_playday_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/playday_alert_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/inactive_swimmers_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/last_meet_report_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/tests/notes_for_parents_test.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261208000078_fix_old_updates.sql
# fix_old_updates.sql re-creates the older delete_swimmer, so the coach
# delete/merge update runs again after it, then the dues update that adds
# to it (both are safe to run twice).
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261210000084_coaches_delete_merge_swimmers.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261228000113_dues_inactive.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000121_dues_reminder_days.sql
$PSQL -d "$DB" -o /dev/null -f supabase/migrations/20261230000130_club_time_zone_and_currency.sql
# The "which updates ran" check must say true for every file here
# (daily_moves needs pg_cron, which local Postgres doesn't have).
not_ran=$(psql -X -At -F '|' -d "$DB" -f supabase/checks/check_which_updates_ran.sql | awk -F'|' '$3=="f" && $2!="daily_moves.sql"')
if [ -n "$not_ran" ]; then echo "check_which_updates_ran.sql is out of date:"; echo "$not_ran"; exit 1; fi
echo "Update check query is up to date."
dropdb "$DB"
