-- 180 Loadout: update 002 - atomic saves and Lisbon dates.
-- Safe to run more than once. It deletes no data and does not touch the inventory.
-- Run the whole file once in the Supabase SQL Editor.
--
-- 1. save_booking: creates a project with its gear, or edits a planned project's
--    details and gear, in one step. If anything fails (for example a date clash),
--    nothing is changed.
-- 2. save_return: records a return (statuses, issue reports, project status) in one step.
-- 3. available_gear: "today" now means today in Lisbon, not in UTC.
--
-- These functions run with the caller's permissions, so the existing access rules
-- (for example: only 'reserved' rows can be deleted) still apply.

begin;

create or replace function public.save_booking(
  p_project_id bigint,
  p_name text,
  p_client text,
  p_responsible_name text,
  p_start_date date,
  p_end_date date,
  p_notes text,
  p_gear_ids jsonb
)
returns bigint
language plpgsql
as $$
declare
  v_id bigint;
  v_status text;
  v_ids bigint[];
begin
  select coalesce(array_agg(distinct value::bigint), '{}')
  into v_ids
  from jsonb_array_elements_text(coalesce(p_gear_ids, '[]'::jsonb));

  if p_project_id is null then
    insert into public.projects (name, client, responsible_name, start_date, end_date, notes, status)
    values (btrim(p_name), btrim(p_client), btrim(p_responsible_name), p_start_date, p_end_date,
            nullif(btrim(p_notes), ''), 'planned')
    returning id into v_id;
  else
    select status into v_status from public.projects where id = p_project_id for update;
    if not found then
      raise exception 'Project not found.' using errcode = 'P0002';
    end if;
    if v_status <> 'planned' then
      raise exception 'This project has already been checked out or closed, so its gear can no longer be changed here.'
        using errcode = 'P0001';
    end if;
    v_id := p_project_id;

    delete from public.project_gear
    where project_id = v_id and status = 'reserved' and gear_id <> all (v_ids);

    update public.projects
    set name = btrim(p_name),
        client = btrim(p_client),
        responsible_name = btrim(p_responsible_name),
        start_date = p_start_date,
        end_date = p_end_date,
        notes = nullif(btrim(p_notes), '')
    where id = v_id;
  end if;

  insert into public.project_gear (project_id, gear_id, reserved_from, reserved_to)
  select v_id, g, p_start_date, p_end_date
  from unnest(v_ids) as g
  where not exists (
    select 1 from public.project_gear pg where pg.project_id = v_id and pg.gear_id = g
  );

  return v_id;
end $$;

-- p_items: [{"gear_id": 425, "outcome": "returned" | "damaged" | "missing", "note": "..."}]
-- Returns how many items are still out after this save.
create or replace function public.save_return(
  p_project_id bigint,
  p_items jsonb,
  p_reported_by text
)
returns integer
language plpgsql
as $$
declare
  v_item jsonb;
  v_gear bigint;
  v_outcome text;
  v_note text;
  v_left integer;
begin
  perform 1 from public.projects
  where id = p_project_id and status in ('out', 'partially_returned')
  for update;
  if not found then
    if exists (select 1 from public.projects where id = p_project_id) then
      raise exception 'This project has nothing left to return.' using errcode = 'P0001';
    end if;
    raise exception 'Project not found.' using errcode = 'P0002';
  end if;

  for v_item in select value from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    v_gear := (v_item ->> 'gear_id')::bigint;
    v_outcome := v_item ->> 'outcome';
    v_note := nullif(btrim(coalesce(v_item ->> 'note', '')), '');
    if v_outcome is null or v_outcome not in ('returned', 'damaged', 'missing') then
      raise exception 'Unknown return outcome: %', v_outcome using errcode = '22023';
    end if;

    -- Only items still out on this project. An item someone else already recorded is skipped.
    update public.project_gear
    set status = case when v_outcome = 'missing' then 'missing' else 'returned' end,
        returned_at = case when v_outcome = 'missing' then null else now() end
    where project_id = p_project_id and gear_id = v_gear and status = 'out';

    if found and v_outcome <> 'returned' then
      insert into public.issue_reports (gear_id, project_id, type, description, reported_by)
      values (v_gear, p_project_id,
              case when v_outcome = 'damaged' then 'damage' else 'missing' end,
              v_note, nullif(btrim(coalesce(p_reported_by, '')), ''));
    end if;
  end loop;

  select count(*) into v_left
  from public.project_gear
  where project_id = p_project_id and status = 'out';

  update public.projects
  set status = case when v_left > 0 then 'partially_returned' else 'returned' end
  where id = p_project_id;

  return v_left;
end $$;

-- Same as before, except "today" is the date in Lisbon.
create or replace function public.available_gear(p_from date, p_to date)
returns setof public.gear
language sql stable as $$
  select g.*
  from public.gear g
  where g.condition = 'ok'
    and not exists (
      select 1 from public.project_gear pg
      where pg.gear_id = g.id
        and (
          (pg.status in ('reserved', 'out')
            and daterange(pg.reserved_from, pg.reserved_to, '[]') && daterange(p_from, p_to, '[]'))
          or (pg.status = 'out' and pg.reserved_to < (now() at time zone 'Europe/Lisbon')::date)
        )
    )
  order by g.name;
$$;

grant execute on function public.save_booking(bigint, text, text, text, date, date, text, jsonb) to anon;
grant execute on function public.save_return(bigint, jsonb, text) to anon;
grant execute on function public.available_gear(date, date) to anon;

commit;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
