-- =====================================================================
-- SwimHQ update: new meets ask families to sign up
-- =====================================================================
-- Plain-English summary:
--   * A new meet with a web link sends "<meet> is calling 🏊" with the days
--     and venue, and "Sign up now!". It replaces the "New event" alert.
--   * A meet without a link sends "New meet". The sign-up alert goes out
--     when a coach adds the link, once per meet, and not to swimmers who
--     are already ticked under "Swimmers going".
--   * Other changes, and events that are not meets, send the same as before.
--     Unticking "Notify families" still sends nothing.
--   * Meets already in the calendar with a link don't send it again.
--     Running this sends nothing by itself.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- When families were asked to sign up. Empty: not yet.
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'events'
                    and column_name = 'sign_up_alert_at') then
    alter table public.events add column sign_up_alert_at timestamptz;
    -- Families already heard about these.
    update public.events set sign_up_alert_at = now() where kind = 'meet' and link is not null;
  end if;
end;
$$;

-- Same as before, plus the wording for meets.
create or replace function public.notification_text(p_kind text, p_items jsonb, out title text, out body text)
language plpgsql stable as $$
declare
  v_n integer := jsonb_array_length(p_items);
  v_one jsonb := p_items -> 0;
  v_groups text;
  v_first text;
  v_last text;
  v_why text;
  v_pbs integer;
  v_weekly integer;
begin
  select string_agg(distinct i ->> 'group', ', '), min(i ->> 'date'), max(i ->> 'date'),
         min(i ->> 'why'), count(*) filter (where (i ->> 'pb')::boolean),
         count(*) filter (where (i ->> 'weekly')::boolean)
    into v_groups, v_first, v_last, v_why, v_pbs, v_weekly
    from jsonb_array_elements(p_items) i;

  if p_kind = 'results' then
    title := (v_one ->> 'first') || ': new results';
    body := v_n || case when v_n = 1 then ' new time' else ' new times' end
            || ' from ' || (v_one ->> 'meet')
            || case when v_pbs = 0 then ''
                    when v_pbs = 1 then ', including a PB!'
                    else ', including ' || v_pbs || ' PBs!' end;

  elsif p_kind = 'event' then
    body := public.notif_days(v_one ->> 'date', v_one ->> 'end')
            || coalesce(', ' || public.notif_time(v_one ->> 'start'), '')
            || coalesce(' at ' || (v_one ->> 'venue'), '');
    if v_one ->> 'reason' = 'sign_up' then
      -- Miguel's wording (2027-01-02).
      title := (v_one ->> 'title') || ' is calling 🏊';
      body := body || '. Don''t leave it on read. Sign up now!';
    else
      title := case when v_one ->> 'reason' = 'updated' then 'Event changed: '
                    when v_one ->> 'kind' = 'meet' then 'New meet: '
                    else 'New event: ' end
               || (v_one ->> 'title');
    end if;

  elsif p_kind = 'session_cancelled' then
    if v_n = 1 then
      title := 'Training cancelled';
      body := (v_one ->> 'group') || ': ' || public.notif_day(v_one ->> 'date')
              || ', ' || public.notif_time(v_one ->> 'start');
    else
      title := v_n || ' training sessions cancelled';
      body := v_groups || ': ' || public.notif_days(v_first, v_last);
    end if;
    body := body || coalesce(' (' || v_why || ')', '');

  elsif p_kind = 'session_restored' then
    title := case when v_n = 1 then 'Training is back on' else v_n || ' training sessions are back on' end;
    body := case when v_n = 1
                 then (v_one ->> 'group') || ': ' || public.notif_day(v_one ->> 'date')
                      || ', ' || public.notif_time(v_one ->> 'start')
                 else v_groups || ': ' || public.notif_days(v_first, v_last) end;

  else -- session_added
    if v_n = 1 and v_weekly = 1 then
      title := 'New weekly training session';
      body := (v_one ->> 'group') || ': every ' || trim(to_char((v_one ->> 'date')::date, 'Day'))
              || ', ' || public.notif_time(v_one ->> 'start')
              || ', from ' || public.notif_day(v_one ->> 'date');
    elsif v_n = 1 then
      title := 'Extra training session';
      body := (v_one ->> 'group') || ': ' || public.notif_day(v_one ->> 'date')
              || ', ' || public.notif_time(v_one ->> 'start')
              || coalesce(' at ' || (v_one ->> 'venue'), '');
    else
      title := v_n || ' training sessions added';
      body := v_groups || ': ' || public.notif_days(v_first, v_last)
              || case when v_weekly > 0 then ' (weekly)' else '' end;
    end if;
  end if;
end;
$$;

-- Same as before, plus the sign-up alert.
create or replace function public.notify_event()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_swimmers uuid[];
  v_to_sign_up uuid[] := '{}';  -- logins asked to sign up
  v_user uuid;
begin
  select * into v_event from public.events where id = new.event_id;
  if v_event.id is null or v_event.end_date < public.club_today(v_event.club_id) then
    return null;
  end if;
  select coalesce(array_agg(s.id), '{}') into v_swimmers
    from public.swimmers s
   where s.club_id = v_event.club_id and s.status = 'active'
     and public.meet_is_for(v_event.meet_for, s.gender)
     and (v_event.whole_club
          or s.current_group_id in (select group_id from public.event_groups where event_id = v_event.id));

  -- The first time families hear of a meet they can sign up for.
  if v_event.kind = 'meet' and v_event.link is not null and v_event.sign_up_alert_at is null
     and v_event.start_date >= public.club_today(v_event.club_id) then
    update public.events set sign_up_alert_at = now() where id = v_event.id;
    select coalesce(array_agg(f), '{}') into v_to_sign_up
      from public.family_logins(array(
        select s from unnest(v_swimmers) s
         where not exists (select 1 from public.event_swimmers es
                            where es.event_id = v_event.id and es.swimmer_id = s))) f;
  end if;

  for v_user in select * from public.family_logins(v_swimmers) loop
    perform public.notify_person(
      v_user, v_event.club_id, 'event',
      'event:' || v_event.id || ':' || txid_current(),
      jsonb_build_object('title', v_event.title, 'kind', v_event.kind,
                         'reason', case when v_user = any (v_to_sign_up) then 'sign_up' else new.reason end,
                         'date', v_event.start_date::text, 'end', v_event.end_date::text,
                         'start', v_event.start_time::text, 'venue', v_event.venue),
      p_event => v_event.id);
  end loop;
  return null;
end;
$$;

-- Tells the app's connection about the new column now.
notify pgrst, 'reload schema';
