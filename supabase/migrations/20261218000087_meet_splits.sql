-- Splits for meet swims (2026-12-18).
--
-- Coaches type the splits of each swim read from a meet program (see
-- meet_files.sql): the time at every 25, 50 or 100 m, the last one being
-- the final time. Saved on the swim, for the landscape splits report.
--
-- Safe to run more than once.

alter table public.event_program_swims
  add column if not exists split_length integer,
  -- Times at each split from the start, in seconds (the last is the
  -- final time).
  add column if not exists splits numeric[],
  add column if not exists splits_by uuid references auth.users (id) on delete set null,
  add column if not exists splits_at timestamptz;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'event_program_swims_split_length_check') then
    alter table public.event_program_swims
      add constraint event_program_swims_split_length_check
      check (split_length is null or split_length in (25, 50, 100));
  end if;
end $$;

-- Saves (or with no times, clears) the splits of one swim. Coaches of
-- the swim's club only. Times must go up.
create or replace function public.save_swim_splits(
  p_swim_id      bigint,
  p_split_length integer,
  p_splits       numeric[]
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_prev numeric := 0;
  v_t    numeric;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.event_program_swims where id = p_swim_id;
  if v_club is null then
    raise exception 'That swim no longer exists.';
  end if;
  if not public.is_coach(v_club) then
    raise exception 'Only the club''s coaches can enter splits.' using errcode = '42501';
  end if;
  if p_splits is not null and cardinality(p_splits) > 0 then
    if p_split_length not in (25, 50, 100) then
      raise exception 'Splits are every 25, 50 or 100 m.';
    end if;
    if cardinality(p_splits) > 60 then
      raise exception 'Too many splits.';
    end if;
    foreach v_t in array p_splits loop
      if v_t is not null then
        if v_t <= v_prev or v_t > 7200 then
          raise exception 'Each split must be later than the one before.';
        end if;
        v_prev := v_t;
      end if;
    end loop;
    update public.event_program_swims
       set split_length = p_split_length, splits = p_splits,
           splits_by = auth.uid(), splits_at = now()
     where id = p_swim_id;
  else
    update public.event_program_swims
       set split_length = null, splits = null, splits_by = auth.uid(), splits_at = now()
     where id = p_swim_id;
  end if;
end $$;

revoke execute on function public.save_swim_splits(bigint, integer, numeric[]) from public, anon;
grant execute on function public.save_swim_splits(bigint, integer, numeric[]) to authenticated;
