-- =====================================================================
-- SwimHQ update: a club's own Word templates for its reports
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can upload one Word
--     file for the attendance report and one for the meet report. SwimHQ
--     fills it in when a coach makes the report.
--   * Only the club's coaches can open the templates. Swimmers, parents
--     and other clubs can't.
--   * SwimHQ's own reports stay as they are.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- The Word file is kept as text (base64). 2 MB is about 2.8 million
-- letters. Every Word file starts with "PK", which is "UEsDB" here.
create table if not exists public.club_report_templates (
  club_id    uuid not null references public.clubs (id) on delete cascade,
  kind       text not null check (kind in ('attendance', 'meet')),
  file_name  text not null check (char_length(file_name) between 1 and 200),
  content    text not null check (length(content) <= 2800000
                                  and content ~ '^UEsDB[A-Za-z0-9+/]+=*$'),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null,
  primary key (club_id, kind)
);

alter table public.club_report_templates enable row level security;

drop policy if exists "Coaches read the report templates" on public.club_report_templates;
create policy "Coaches read the report templates" on public.club_report_templates
  for select to authenticated using (
    public.is_coach(club_id) or public.is_superadmin()
    or public.is_school_viewer_of_club(club_id)
  );

-- Reading goes through the rule above; changes only through
-- save_report_template() below.
revoke all on public.club_report_templates from public, anon, authenticated;
grant select on public.club_report_templates to authenticated;

-- Saves a template, or takes it away when there is no file.
create or replace function public.save_report_template(
  p_club_id uuid, p_kind text, p_file_name text, p_content text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the report templates.' using errcode = '42501';
  end if;
  if p_content is null then
    delete from public.club_report_templates where club_id = p_club_id and kind = p_kind;
    return;
  end if;
  if length(p_content) > 2800000 then
    raise exception 'That file is bigger than 2 MB. Please use smaller pictures in it.';
  end if;
  insert into public.club_report_templates (club_id, kind, file_name, content, updated_at, updated_by)
  values (p_club_id, p_kind, coalesce(nullif(right(btrim(p_file_name), 200), ''), 'Template.docx'),
          p_content, now(), v_user)
  on conflict (club_id, kind) do update
    set file_name = excluded.file_name, content = excluded.content,
        updated_at = now(), updated_by = v_user;
end;
$$;

revoke execute on function public.save_report_template(uuid, text, text, text) from public, anon;
grant execute on function public.save_report_template(uuid, text, text, text) to authenticated;

commit;

notify pgrst, 'reload schema';

-- ===== Check: this should say the update worked =====
select case
  when to_regprocedure('public.save_report_template(uuid, text, text, text)') is not null
    then 'Clubs can now upload their own report templates'
  else 'Something is missing. Please run the file again.'
end as result;
