-- =====================================================================
-- SwimHQ update: event age groups for meet reports
-- =====================================================================
-- Plain-English summary:
--   * Each saved time can now keep who the event was for, as printed in
--     the results ("Women 11-12", "Boys 8 & Under"), so the Meet report
--     shows events like "Women 11-12 100 Breast".
--   * Read from Hy-Tek results PDFs. Uploading an old PDF again fills it
--     in (and any places still missing) for the times already saved.
--     Places and age groups already saved stay.
--   * Only coaches of the club can save them (through the upload).
--
--   * Also adds the place columns from meet_report_places.sql, in case
--     that file wasn't run, so this one file is enough.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.swim_results add column if not exists place smallint
  check (place is null or (place > 0 and place < 1000));
alter table public.swim_results add column if not exists division text
  check (division is null or division ~ '^[A-Z]$');
alter table public.swim_results add column if not exists event_group text
  check (event_group is null or length(event_group) between 1 and 40);

-- After a Hy-Tek upload, the app saves the places and age groups it read.
--   p_rows: [{"swimmer_id", "course", "stroke", "distance", "time_cs",
--             "place" (or null), "division" (or null),
--             "event_group" (or null)}, ...]
-- Returns how many times got something new.
create or replace function public.set_result_places(
  p_club_id   uuid,
  p_swim_date date,
  p_end_date  date,
  p_rows      jsonb
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_row jsonb;
  v_count integer := 0;
  v_n integer;
  v_place integer;
  v_div text;
  v_group text;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches of this club can upload results.' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) is distinct from 'array' then
    return 0;
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_place := case when (v_row->>'place') ~ '^\d{1,3}$'
                     and (v_row->>'place')::integer > 0
                    then (v_row->>'place')::integer end;
    v_div := upper(nullif(trim(coalesce(v_row->>'division', '')), ''));
    if v_div is not null and v_div !~ '^[A-Z]$' then
      v_div := null;
    end if;
    v_group := nullif(regexp_replace(trim(coalesce(v_row->>'event_group', '')), '\s+', ' ', 'g'), '');
    if v_group is not null and length(v_group) > 40 then
      v_group := null;
    end if;
    continue when v_place is null and v_group is null;
    update public.swim_results r
       set place = coalesce(r.place, v_place),
           division = case when r.place is null and v_place is not null then v_div else r.division end,
           event_group = coalesce(r.event_group, v_group)
     where r.club_id = p_club_id
       and r.swimmer_id = (v_row->>'swimmer_id')::uuid
       and r.course::text = v_row->>'course'
       and r.stroke::text = v_row->>'stroke'
       and r.distance = (v_row->>'distance')::integer
       and r.time_cs = (v_row->>'time_cs')::integer
       and r.swim_date <= coalesce(p_end_date, p_swim_date)
       and coalesce(r.end_date, r.swim_date) >= p_swim_date
       and ((r.place is null and v_place is not null)
            or (r.event_group is null and v_group is not null));
    get diagnostics v_n = row_count;
    v_count := v_count + v_n;
  end loop;
  return v_count;
end;
$$;

revoke execute on function public.set_result_places(uuid, date, date, jsonb) from public, anon;
grant execute on function public.set_result_places(uuid, date, date, jsonb) to authenticated;
