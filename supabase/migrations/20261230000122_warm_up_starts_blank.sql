-- =====================================================================
-- SwimHQ update: the pre-swim warm-up starts blank
-- =====================================================================
-- Plain-English summary:
--   * A club has no pre-swim warm-up until its head coach writes one.
--     Swimmers who tap the button before that see a short pop-up.
--   * The warm-up that was built into the app belongs to Xavier School
--     Swim Club. It is saved as that club's own, so nothing changes there.
--     If the club already saved a warm-up, that one is kept.
--   * The safety line at the bottom can be left empty.
--
-- Run club_warm_up.sql before this one, and don't run that one again
-- after it. Run this once in the Supabase SQL Editor. It is all or
-- nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- The same as in club_warm_up.sql, but the safety line may be empty.
create or replace function public.set_club_warm_up(p_club_id uuid, p_content jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_part jsonb;
  v_item jsonb;
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the warm-up.' using errcode = '42501';
  end if;
  if p_content is null or jsonb_typeof(p_content) = 'null' then
    delete from public.club_warm_ups where club_id = p_club_id;
    return;
  end if;

  if jsonb_typeof(p_content) <> 'object' or length(p_content::text) > 40000 then
    raise exception 'This warm-up is too long to save.';
  end if;
  if not public.is_short_text(p_content->'title', 60) then
    raise exception 'Give the warm-up a name.';
  end if;
  -- The safety line may be left empty.
  if jsonb_typeof(p_content->'safety') is distinct from 'string'
     or length(p_content->>'safety') > 400 then
    raise exception 'The safety line is too long.';
  end if;
  if not public.is_warm_up_minutes(p_content->'short_minutes') then
    raise exception 'The minutes must be from 1 to 120.';
  end if;
  if jsonb_typeof(p_content->'parts') is distinct from 'array'
     or jsonb_array_length(p_content->'parts') not between 1 and 12 then
    raise exception 'A warm-up needs 1 to 12 parts.';
  end if;
  for v_part in select * from jsonb_array_elements(p_content->'parts') loop
    if jsonb_typeof(v_part) <> 'object'
       or not public.is_short_text(v_part->'title', 60) then
      raise exception 'Every part needs a name.';
    end if;
    if not public.is_warm_up_minutes(v_part->'minutes') then
      raise exception 'The minutes must be from 1 to 120.';
    end if;
    if jsonb_typeof(v_part->'moves') is distinct from 'array'
       or jsonb_array_length(v_part->'moves') not between 1 and 30 then
      raise exception 'Every part needs 1 to 30 moves.';
    end if;
    for v_item in select * from jsonb_array_elements(v_part->'moves') loop
      if jsonb_typeof(v_item) <> 'object'
         or not public.is_short_text(v_item->'name', 120)
         or not public.is_short_text(v_item->'amount', 40)
         or jsonb_typeof(v_item->'short') is distinct from 'boolean' then
        raise exception 'Every move needs a name and how much to do.';
      end if;
    end loop;
  end loop;
  if jsonb_typeof(p_content->'notes') is distinct from 'array'
     or jsonb_array_length(p_content->'notes') > 12 then
    raise exception 'A warm-up can have up to 12 notes.';
  end if;
  for v_item in select * from jsonb_array_elements(p_content->'notes') loop
    if jsonb_typeof(v_item) <> 'object'
       or not public.is_short_text(v_item->'when', 60)
       or not public.is_short_text(v_item->'do', 160) then
      raise exception 'Every note needs both of its boxes filled in.';
    end if;
  end loop;

  insert into public.club_warm_ups (club_id, content, updated_at, updated_by)
  values (p_club_id, p_content, now(), v_user)
  on conflict (club_id) do update
    set content = excluded.content, updated_at = now(), updated_by = v_user;
end;
$$;

insert into public.club_warm_ups (club_id, content)
select c.id, $w${
 "title": "Dynamic warm-up",
 "short_minutes": 8,
 "parts": [
  {
   "title": "Warm up",
   "minutes": 1,
   "moves": [
    {"name": "Skips on the spot, arms swinging", "amount": "40 s", "short": true},
    {"name": "High knees, then heel kicks", "amount": "20 s each", "short": false}
   ]
  },
  {
   "title": "Open up",
   "minutes": 7,
   "moves": [
    {"name": "Arm circles: forward, back, opposite", "amount": "10 each way", "short": true},
    {"name": "Leg swings: front-back, side-side", "amount": "10 each way, each leg", "short": true},
    {"name": "Walking lunge, turn and reach overhead", "amount": "5 each side", "short": true},
    {"name": "Squat, stand into streamline", "amount": "8", "short": true},
    {"name": "Thread the needle, then open up", "amount": "6 each side", "short": false},
    {"name": "Ankle rocks, knee over toes", "amount": "10 each side", "short": false},
    {"name": "Standing body wave", "amount": "8", "short": false}
   ]
  },
  {
   "title": "Switch on with bands",
   "minutes": 4,
   "moves": [
    {"name": "Band pull-apart", "amount": "12", "short": true},
    {"name": "Band turn-out, elbows at the sides", "amount": "12", "short": true},
    {"name": "Streamline dead bug, pull the band apart", "amount": "6 each side", "short": true},
    {"name": "High-elbow pull, partner holds the band", "amount": "10 each arm", "short": false},
    {"name": "Band rotation, partner holds, hips lead", "amount": "8 each side", "short": false}
   ]
  },
  {
   "title": "Fire up, dry floor only",
   "minutes": 3,
   "moves": [
    {"name": "Quick ankle hops", "amount": "20", "short": false},
    {"name": "Jump to streamline, soft landing", "amount": "4", "short": true},
    {"name": "Fast arms in your own stroke", "amount": "2 x 10 s", "short": true},
    {"name": "Partner claps, you jump", "amount": "3", "short": false}
   ]
  }
 ],
 "notes": [
  {"when": "Moves 7 and 12", "do": "On a towel or mat"},
  {"when": "Before pool warm-up", "do": "Full version"},
  {"when": "20 min before a race", "do": "Short version"},
  {"when": "Behind the blocks", "do": "Fast arms 10 s, 2 streamline jumps"},
  {"when": "Under 30 min between", "do": "Swim down, then 10, 4 and 17"}
 ],
 "safety": "Check bands for tears before you start. Stop if anything hurts. Under 18: do this with a coach or adult nearby."
}$w$::jsonb
  from public.clubs c
 where lower(trim(c.name)) = 'xavier school swim club'
on conflict (club_id) do nothing;

commit;

-- ---------- Check -----------------------------------------------------
select case when exists (select 1 from public.club_warm_ups w join public.clubs c on c.id = w.club_id
                          where lower(trim(c.name)) = 'xavier school swim club')
            then 'Xavier School Swim Club has its own warm-up. Every other club starts blank'
            else 'Xavier School Swim Club was not found - send a screenshot to Claude' end as result;
