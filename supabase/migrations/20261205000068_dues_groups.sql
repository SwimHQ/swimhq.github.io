-- =====================================================================
-- SwimHQ update: dues list by group, and "mark all as paid"
-- =====================================================================
-- Plain-English summary:
--   * set_dues_paid_many() ticks (or unticks) many swimmers at once,
--     for the "Mark all shown as paid" button on the Dues list.
--     Same rules as ticking one swimmer: head coach, secretaries and the
--     club's school admins only, and all swimmers must be in one club.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

create or replace function public.set_dues_paid_many(p_swimmer_ids uuid[], p_month date, p_paid boolean)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_club uuid;
  v_month date := date_trunc('month', p_month)::date;
  v_n integer;
begin
  perform public.require_signed_in();
  if coalesce(cardinality(p_swimmer_ids), 0) = 0 then
    return 0;
  end if;
  if cardinality(p_swimmer_ids) > 2000 then
    raise exception 'Too many swimmers at once.';
  end if;
  select array_agg(distinct club_id), count(*) into v_clubs, v_n
    from public.swimmers where id = any (p_swimmer_ids);
  if v_n <> (select count(distinct x) from unnest(p_swimmer_ids) x)
     or cardinality(v_clubs) <> 1 then
    raise exception 'Pick swimmers from one club.';
  end if;
  v_club := v_clubs[1];
  if not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can mark dues paid.' using errcode = '42501';
  end if;
  if v_month is null or v_month > (date_trunc('month', public.club_today(v_club)) + interval '12 months')::date then
    raise exception 'Pick a month no more than a year ahead.';
  end if;
  if coalesce(p_paid, false) then
    insert into public.dues_payments (swimmer_id, club_id, month, marked_by)
    select x, v_club, v_month, auth.uid() from unnest(p_swimmer_ids) x
    on conflict (swimmer_id, month) do nothing;
  else
    delete from public.dues_payments where swimmer_id = any (p_swimmer_ids) and month = v_month;
  end if;
  get diagnostics v_n = row_count;
  perform public.write_audit(v_club, case when coalesce(p_paid, false) then 'dues_marked_paid'
                                          else 'dues_marked_unpaid' end,
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'month', v_month, 'changed', v_n));
  return v_n;
end;
$$;

revoke execute on function public.set_dues_paid_many(uuid[], date, boolean) from public, anon;
grant execute on function public.set_dues_paid_many(uuid[], date, boolean) to authenticated;
