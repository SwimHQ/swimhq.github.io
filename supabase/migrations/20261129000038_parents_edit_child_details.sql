-- SwimHQ update: parents can fix their child's name and birthday.
--
-- Coaches might misspell a name or type the wrong birthday, so a parent
-- linked to a swimmer can correct them. Gender, group and everything else
-- stay coach-only. Only swimmers still in the club can be changed, and
-- each change is written to the club's audit log (old and new values) so
-- the coaches can see who changed what.
--
-- Safe to run more than once.

create or replace function public.update_child_details(
  p_swimmer_id uuid,
  p_first_name text,
  p_last_name  text,
  p_birth_date date
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id for update;
  if v_swimmer.id is null
     or not exists (select 1 from public.parent_links
                     where swimmer_id = p_swimmer_id and parent_user_id = auth.uid()) then
    raise exception 'Only a parent linked to this swimmer can change their details.' using errcode = '42501';
  end if;
  if v_swimmer.status <> 'active' then
    raise exception 'This swimmer has left the club, so their details can''t be changed.' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_first_name, ''))) = 0 or length(trim(coalesce(p_last_name, ''))) = 0 then
    raise exception 'Enter a first and last name.';
  end if;
  if p_birth_date is null or p_birth_date > current_date then
    raise exception 'Choose a date of birth that is not in the future.';
  end if;

  update public.swimmers
     set first_name = trim(p_first_name),
         last_name  = trim(p_last_name),
         birth_date = p_birth_date
   where id = p_swimmer_id;

  perform public.write_audit(v_swimmer.club_id, 'parent_edited_swimmer',
    jsonb_build_object(
      'swimmer_id', p_swimmer_id,
      'old', jsonb_build_object('first_name', v_swimmer.first_name,
                                'last_name', v_swimmer.last_name,
                                'birth_date', v_swimmer.birth_date),
      'new', jsonb_build_object('first_name', trim(p_first_name),
                                'last_name', trim(p_last_name),
                                'birth_date', p_birth_date)));
end;
$$;
revoke execute on function public.update_child_details(uuid, text, text, date) from public, anon;
grant execute on function public.update_child_details(uuid, text, text, date) to authenticated;
