-- Meets to Google Sheets (2026-12-18).
--
-- The Google Apps Script in tools/meet_sheet/ copies every meet of the
-- year into one Google Sheet file per year (a new file on 1 January),
-- one tab per meet: each swimmer's event, heat, lane, seed and splits.
-- It reads them with this function, using the project's service key, so
-- the app's users can't call it.
--
-- Safe to run more than once.

create or replace function public.meet_sheet_rows(p_club_id uuid, p_year integer)
returns table (
  event_id      uuid,
  meet_title    text,
  start_date    date,
  end_date      date,
  venue         text,
  course        text,
  session       text,
  first_name    text,
  last_name     text,
  event_number  text,
  age_group     text,
  race          text,
  heat          integer,
  lane          integer,
  seed          text,
  relay_team    text,
  split_length  integer,
  splits        numeric[],
  sort          integer,
  uploaded_at   timestamptz
)
language sql stable security definer set search_path = public as $$
  select e.id, e.title, e.start_date, e.end_date, e.venue, e.course, p.session,
         s.first_name, s.last_name, p.event_number, p.age_group, p.race,
         p.heat, p.lane, p.seed, p.relay_team, p.split_length, p.splits,
         p.sort, f.uploaded_at
    from public.event_program_swims p
    join public.events e on e.id = p.event_id
    join public.event_files f on f.id = p.file_id
    join public.swimmers s on s.id = p.swimmer_id
   where p.club_id = p_club_id
     and extract(year from e.start_date) = p_year
   order by e.start_date, e.id, f.uploaded_at, p.sort
$$;

revoke execute on function public.meet_sheet_rows(uuid, integer) from public, anon, authenticated;
grant execute on function public.meet_sheet_rows(uuid, integer) to service_role;
