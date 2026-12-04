-- 180 Loadout: update 011 - delete a project from the app.
-- Safe to run more than once. Running it deletes nothing by itself.
--
-- delete_project(p_project_id): permanently deletes one project and its bookings (project_gear rows).
--   - A project that is out or partly returned can't be deleted: record its return first.
--   - Issue reports are kept (damage history stays on each item); they just lose their link to the project.
--   - It returns how many bookings were removed with it.
--
-- The app's public key still can't delete projects directly. This one function is the only way,
-- and it runs with the owner's rights (security definer) so it can do exactly these steps and nothing else.

begin;

create or replace function public.delete_project(p_project_id bigint)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_count integer;
begin
  select status into v_status from public.projects where id = p_project_id for update;
  if not found then
    raise exception 'Project not found.' using errcode = 'P0002';
  end if;
  if v_status in ('out', 'partially_returned') then
    raise exception 'This project still has gear out. Record its return before deleting it.' using errcode = 'P0001';
  end if;

  update public.issue_reports set project_id = null where project_id = p_project_id;
  delete from public.project_gear where project_id = p_project_id;
  get diagnostics v_count = row_count;
  delete from public.projects where id = p_project_id;

  return v_count;
end $$;

revoke all on function public.delete_project(bigint) from public;
grant execute on function public.delete_project(bigint) to anon;

commit;

notify pgrst, 'reload schema';
