-- 180 Loadout: update 009 - remove the MicroSD adapters from the inventory.
-- Run the whole file once in the Supabase SQL Editor, THEN run 180_loadout_007_gear_links.sql again
-- (it no longer offers the adapter and now offers a cleaning kit with every camera).
--
-- Deletes the 4 "MicroSD Adapter" items. An adapter that appears in a booking or an issue report
-- can't be deleted without breaking that history, so it is retired instead (hidden from booking, history kept).
-- Safe to run more than once.

begin;

delete from public.gear_links where child_model = 'MicroSD Adapter';

-- Retire any adapter that is part of a booking or an issue, so its history stays readable.
update public.gear g
set condition = 'retired',
    notes = concat_ws(' · ', nullif(btrim(g.notes), ''), 'Removed from the inventory 2026-11 (kept for booking history).')
where g.name like 'MicroSD Adapter%'
  and g.condition <> 'retired'
  and (exists (select 1 from public.project_gear pg where pg.gear_id = g.id)
       or exists (select 1 from public.issue_reports i where i.gear_id = g.id));

-- Delete the rest outright.
delete from public.gear g
where g.name like 'MicroSD Adapter%'
  and not exists (select 1 from public.project_gear pg where pg.gear_id = g.id)
  and not exists (select 1 from public.issue_reports i where i.gear_id = g.id);

commit;
