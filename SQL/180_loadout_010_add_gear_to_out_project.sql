-- 180 Loadout: update 010 - add gear to a project that is already out.
-- Safe to run more than once. It deletes no data.
--
-- add_project_gear(p_project_id, p_gear_ids): for a project that is out or partly returned,
-- adds the given items as checked out now, in one step. If any item is booked elsewhere on those dates,
-- nothing is added. An item that was on this project before and has been returned goes back out.
-- Planned projects keep using save_booking. Items already out can only leave a project through a return.
-- It runs with the caller's permissions, so the existing access rules still apply.

begin;

create or replace function public.add_project_gear(p_project_id bigint, p_gear_ids jsonb)
returns integer
language plpgsql
as $$
declare
  v_status text;
  v_count integer;
begin
  select status into v_status from public.projects where id = p_project_id for update;
  if not found then
    raise exception 'Project not found.' using errcode = 'P0002';
  end if;
  if v_status not in ('out', 'partially_returned') then
    raise exception 'Gear can only be added this way to a project that is out.' using errcode = 'P0001';
  end if;

  insert into public.project_gear (project_id, gear_id, reserved_from, reserved_to, status, checked_out_at)
  select p_project_id, g.id, pr.start_date, pr.end_date, 'out', now()
  from (select distinct (value)::bigint as id from jsonb_array_elements_text(coalesce(p_gear_ids, '[]'::jsonb))) g
  join public.projects pr on pr.id = p_project_id
  on conflict (project_id, gear_id) do update
  set status = 'out', checked_out_at = now(), returned_at = null, return_note = null, checkout_note = null
  where public.project_gear.status in ('returned', 'cancelled');
  get diagnostics v_count = row_count;

  return v_count;
end $$;

grant execute on function public.add_project_gear(bigint, jsonb) to anon;

commit;

notify pgrst, 'reload schema';
