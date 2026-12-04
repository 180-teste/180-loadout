-- 180 Loadout: update 004 - undo a check-out made by mistake.
-- Safe to run more than once. It deletes no data and does not touch the inventory.
-- Run the whole file once in the Supabase SQL Editor, after updates 002 and 003.
--
-- undo_checkout: within 30 minutes of a check-out, and only if nothing has been returned yet,
-- puts the project back to 'planned' and its items back to 'reserved', in one step.
-- The 30-minute limit is checked here in the database, so it can't be bypassed from the app.
-- It runs with the caller's permissions, so the existing access rules still apply.

begin;

-- Returns how many items went back to reserved.
create or replace function public.undo_checkout(p_project_id bigint)
returns integer
language plpgsql
as $$
declare
  v_status text;
  v_first timestamptz;
  v_count integer;
begin
  select status into v_status from public.projects where id = p_project_id for update;
  if not found then
    raise exception 'Project not found.' using errcode = 'P0002';
  end if;
  if v_status <> 'out' then
    raise exception 'Only a checked-out project with nothing returned yet can be undone.' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.project_gear
    where project_id = p_project_id and status in ('returned', 'missing')
  ) then
    raise exception 'Some gear on this project has already been returned, so the check-out can no longer be undone.'
      using errcode = 'P0001';
  end if;

  select min(checked_out_at) into v_first
  from public.project_gear
  where project_id = p_project_id and status = 'out';
  if v_first is null or v_first < now() - interval '30 minutes' then
    raise exception 'The 30 minutes to undo this check-out have passed. Record a return instead.' using errcode = 'P0001';
  end if;

  update public.project_gear
  set status = 'reserved', checked_out_at = null, checkout_note = null
  where project_id = p_project_id and status = 'out';
  get diagnostics v_count = row_count;

  update public.projects set status = 'planned' where id = p_project_id;
  return v_count;
end $$;

grant execute on function public.undo_checkout(bigint) to anon;

commit;

-- Let the API see the new function straight away.
notify pgrst, 'reload schema';
