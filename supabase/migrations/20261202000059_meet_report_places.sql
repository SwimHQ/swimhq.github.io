-- =====================================================================
-- SwimHQ update: places for meet reports
-- =====================================================================
-- Plain-English summary:
--   * Each saved time can now keep the place the swimmer finished
--     (1st, 2nd, 3rd...) and, for meets split into "A - Division",
--     "B - Division"..., the division letter. The Meet report uses them
--     for the Medal tally and the Rank column.
--   * Places are read from Hy-Tek results PDFs. Heats/prelims places are
--     not kept (they aren't the meet's final places).
--   * Uploading an old PDF again fills in the places for the times that
--     are already saved. Places already saved stay.
--   * Only coaches of the club can save places (through the upload).
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.swim_results add column if not exists place smallint
  check (place is null or (place > 0 and place < 1000));
alter table public.swim_results add column if not exists division text
  check (division is null or division ~ '^[A-Z]$');

-- After a Hy-Tek upload, the app saves the places it read.
--   p_rows: [{"swimmer_id", "course", "stroke", "distance", "time_cs",
--             "place", "division" (or null)}, ...]
-- Returns how many times got a place.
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
  v_div text;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches of this club can upload results.' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) is distinct from 'array' then
    return 0;
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    continue when coalesce((v_row->>'place')::integer, 0) <= 0
              or (v_row->>'place')::integer >= 1000;
    v_div := upper(nullif(trim(coalesce(v_row->>'division', '')), ''));
    if v_div is not null and v_div !~ '^[A-Z]$' then
      v_div := null;
    end if;
    update public.swim_results r
       set place = (v_row->>'place')::integer,
           division = v_div
     where r.club_id = p_club_id
       and r.swimmer_id = (v_row->>'swimmer_id')::uuid
       and r.course::text = v_row->>'course'
       and r.stroke::text = v_row->>'stroke'
       and r.distance = (v_row->>'distance')::integer
       and r.time_cs = (v_row->>'time_cs')::integer
       and r.swim_date <= coalesce(p_end_date, p_swim_date)
       and coalesce(r.end_date, r.swim_date) >= p_swim_date
       and r.place is null;
    get diagnostics v_n = row_count;
    v_count := v_count + v_n;
  end loop;
  return v_count;
end;
$$;

revoke execute on function public.set_result_places(uuid, date, date, jsonb) from public, anon;
grant execute on function public.set_result_places(uuid, date, date, jsonb) to authenticated;
