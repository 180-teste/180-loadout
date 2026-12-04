-- 180 Loadout: update 003 - notes on each item at check-out and return.
-- Safe to run more than once. It deletes no data and does not touch the inventory.
-- Run the whole file once in the Supabase SQL Editor, after update 002.
--
-- 1. project_gear gets checkout_note and return_note: short notes such as
--    "battery at 40%" or "lens cap missing" that don't need a full issue report.
-- 2. save_checkout: checks out a project (all its reserved items, their notes, and the
--    project status) in one step. If anything fails, nothing is changed.
-- 3. save_return: same as before, and now also stores each item's note as return_note.
--
-- These functions run with the caller's permissions, so the existing access rules still apply.

begin;

alter table public.project_gear add column if not exists checkout_note text;
alter table public.project_gear add column if not exists return_note text;

-- p_notes: [{"gear_id": 425, "note": "battery at 40%"}]. Items without a note can be left out.
-- Returns how many items were checked out.
create or replace function public.save_checkout(
  p_project_id bigint,
  p_notes jsonb
)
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
  if v_status <> 'planned' then
    raise exception 'This project has already been checked out or closed.' using errcode = 'P0001';
  end if;

  update public.project_gear pg
  set status = 'out',
      checked_out_at = now(),
      checkout_note = (
        select nullif(btrim(n ->> 'note'), '')
        from jsonb_array_elements(coalesce(p_notes, '[]'::jsonb)) as n
        where (n ->> 'gear_id')::bigint = pg.gear_id
        limit 1
      )
  where pg.project_id = p_project_id and pg.status = 'reserved';
  get diagnostics v_count = row_count;

  if v_count = 0 then
    raise exception 'This project has no gear to check out.' using errcode = 'P0001';
  end if;

  update public.projects set status = 'out' where id = p_project_id;
  return v_count;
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
        returned_at = case when v_outcome = 'missing' then null else now() end,
        return_note = v_note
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

grant execute on function public.save_checkout(bigint, jsonb) to anon;
grant execute on function public.save_return(bigint, jsonb, text) to anon;

commit;

-- Let the API see the new columns and function straight away.
notify pgrst, 'reload schema';
