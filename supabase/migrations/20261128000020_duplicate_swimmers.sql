-- =====================================================================
-- SwimHQ update: no more swimmers added twice, and merging copies
-- =====================================================================
-- Plain-English summary:
--   * Same club + same name + same birthday = the same swimmer. A second
--     copy can't be added any more (the app uses the swimmer already
--     there instead).
--   * Copies already in the app (like Paolo Reyes three times) are
--     merged into one when this runs. Everything moves to the copy that
--     is kept: times and PBs, relays, attendance, parent links, the login
--     and the history. Times saved on both copies are kept once.
--   * The head coach can also merge two copies by hand (merge_swimmers).
--
-- Run this once in the Supabase SQL Editor (after the Top Times update).
-- Running it again is safe.
-- =====================================================================

-- A swimmer's name, for spotting the same person twice ("Paolo  Reyes"
-- and "paolo reyes" are the same).
create or replace function public.swimmer_name_key(p_first text, p_last text)
returns text language sql immutable as $$
  select lower(regexp_replace(trim(coalesce(p_first, '') || ' ' || coalesce(p_last, '')), '\s+', ' ', 'g'))
$$;

-- ---------- Stop the same swimmer being added twice --------------------

create or replace function public.prevent_duplicate_swimmer()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_other public.swimmers;
begin
  select * into v_other from public.swimmers s
   where s.club_id = new.club_id and s.status = 'active'
     and s.birth_date = new.birth_date
     and public.swimmer_name_key(s.first_name, s.last_name)
         = public.swimmer_name_key(new.first_name, new.last_name)
   limit 1;
  if v_other.id is not null then
    raise exception '% % (born %) is already in the club.',
      v_other.first_name, v_other.last_name, to_char(v_other.birth_date, 'FMDD Mon YYYY')
      using errcode = '23505';
  end if;
  return new;
end;
$$;
revoke execute on function public.prevent_duplicate_swimmer() from public, anon, authenticated;

drop trigger if exists swimmers_prevent_duplicate on public.swimmers;
create trigger swimmers_prevent_duplicate
  before insert on public.swimmers
  for each row execute function public.prevent_duplicate_swimmer();

-- ---------- Merging two copies of one swimmer ---------------------------

-- Moves everything from p_copy to p_keep, then removes p_copy. Returns
-- how many times were moved. Only used by merge_swimmers and this update.
create or replace function public.merge_swimmer_copy(p_keep uuid, p_copy uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_keep public.swimmers;
  v_copy public.swimmers;
  v_moved integer;
begin
  select * into v_keep from public.swimmers where id = p_keep for update;
  select * into v_copy from public.swimmers where id = p_copy for update;
  if v_keep.id is null or v_copy.id is null then
    raise exception 'One of these swimmers is no longer in the app. Reload and try again.';
  end if;
  if v_keep.id = v_copy.id then
    raise exception 'Pick two different swimmers to merge.';
  end if;
  if v_keep.club_id <> v_copy.club_id then
    raise exception 'Both swimmers must be in the same club.';
  end if;
  if v_keep.user_id is not null and v_copy.user_id is not null then
    raise exception 'Both copies have their own login, so they can''t be merged.';
  end if;

  -- The login moves to the copy that is kept.
  if v_copy.user_id is not null then
    update public.swimmers set user_id = null where id = v_copy.id;
    update public.swimmers set user_id = v_copy.user_id where id = v_keep.id;
  end if;

  -- History rows first, so the clean-up below doesn't leave notes behind.
  update public.swim_result_changes  set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.attendance_changes   set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.result_notifications set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Times saved on both copies are kept once.
  delete from public.swim_results c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.swim_results k
                  where k.swimmer_id = v_keep.id and k.course = c.course and k.stroke = c.stroke
                    and k.distance = c.distance and k.time_cs = c.time_cs
                    and k.swim_date = c.swim_date);
  update public.swim_results set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  get diagnostics v_moved = row_count;

  -- Attendance: when both copies were marked for one session, the kept
  -- copy's mark stays.
  delete from public.attendance c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.attendance k
                  where k.swimmer_id = v_keep.id and k.session_id = c.session_id);
  update public.attendance set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Moving rows writes "edited" notes in the history; they aren't real
  -- changes, so they are dropped.
  delete from public.swim_result_changes
   where swimmer_id in (v_keep.id, v_copy.id) and changed_at = now();
  delete from public.attendance_changes
   where swimmer_id in (v_keep.id, v_copy.id) and changed_at = now();

  update public.relay_legs set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.swimmer_name_aliases set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  insert into public.parent_links (club_id, swimmer_id, parent_user_id, created_at)
  select club_id, v_keep.id, parent_user_id, created_at
    from public.parent_links where swimmer_id = v_copy.id
  on conflict (swimmer_id, parent_user_id) do nothing;

  -- Removes the copy (its group history and unused invite codes go with it).
  delete from public.swimmers where id = v_copy.id;

  perform public.write_audit(v_keep.club_id, 'swimmers_merged',
    jsonb_build_object('name', v_keep.first_name || ' ' || v_keep.last_name,
                       'merged', v_copy.first_name || ' ' || v_copy.last_name,
                       'times_moved', v_moved));
  return v_moved;
end;
$$;
revoke execute on function public.merge_swimmer_copy(uuid, uuid) from public, anon, authenticated;

-- The head coach merges two copies by hand.
create or replace function public.merge_swimmers(p_keep uuid, p_copy uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_keep;
  if v_club is null or not public.is_head_coach(v_club) then
    raise exception 'Only the head coach can merge swimmers.' using errcode = '42501';
  end if;
  return public.merge_swimmer_copy(p_keep, p_copy);
end;
$$;
revoke execute on function public.merge_swimmers(uuid, uuid) from public, anon;
grant execute on function public.merge_swimmers(uuid, uuid) to authenticated;

-- ---------- Merge the copies already in the app -------------------------

-- Same club, same name, same birthday, still active: one swimmer. The one
-- kept is the one with a login, else the one in a group, else the oldest.
-- (Two copies that each have their own login are left for the coach.)
do $$
declare
  v record;
begin
  for v in
    select s.id,
           first_value(s.id) over w as keep_id,
           first_value(s.user_id) over w as keep_user,
           s.user_id
      from public.swimmers s
     where s.status = 'active'
    window w as (
      partition by s.club_id, public.swimmer_name_key(s.first_name, s.last_name), s.birth_date
      order by (s.user_id is null), (s.current_group_id is null), s.created_at, s.id)
  loop
    if v.id <> v.keep_id and (v.user_id is null or v.keep_user is null) then
      perform public.merge_swimmer_copy(v.keep_id, v.id);
    end if;
  end loop;
end;
$$;
