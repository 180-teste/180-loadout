-- 180 Loadout: update 006 - turn inventory faults into issue reports.
-- Safe to run more than once: an item that already has an open issue is skipped.
-- It deletes nothing and doesn't change any item's name, category, or notes.
-- Run the whole file once in the Supabase SQL Editor.
--
-- Some items arrived from the original inventory already marked faulty or in maintenance,
-- with no issue report, so they counted in "Need attention" but didn't appear on the Issues page.
-- This files one open "Fault" issue for each of them:
--   - description: the item's note from the inventory, or a default sentence when it has none
--   - reported by: "Inventory import"
--   - date: the date the item was added to the inventory
-- Filing a Fault issue also sets the item's condition to faulty (existing trigger), so all of them end up faulty.
--
-- At the time of writing this covers 9 items: Canon 70-200mm f/2.8 #2, Sony 24mm f/1.4,
-- Tamron 17-50mm f/2.8 #1, Zoom H4n Pro, Zoom H6, DJI MIC 2 Kit, Rode Lapela #1, #8 and #9.

begin;

insert into public.issue_reports (gear_id, type, description, reported_by, created_at)
select g.id,
       'fault',
       coalesce(nullif(btrim(g.notes), ''), 'Marked as not working in the original inventory.'),
       'Inventory import',
       g.created_at
from public.gear g
where g.condition in ('faulty', 'maintenance')
  and not exists (
    select 1 from public.issue_reports i
    where i.gear_id = g.id and i.resolved_at is null
  );

commit;
