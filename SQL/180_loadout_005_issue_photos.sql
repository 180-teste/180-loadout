-- 180 Loadout: update 005 - photos on issue reports, removed automatically after 6 months.
-- Safe to run more than once. It deletes no data and does not touch the inventory.
-- Run the whole file once in the Supabase SQL Editor, after updates 002 to 004.
--
-- 1. A Storage bucket "issue-photos" for damage photos. Images only (JPEG, PNG, WebP), at most 3 MB each.
--    The app shrinks photos to about 1600px (a few hundred KB) before uploading.
-- 2. Rules for the app's public key: it can view and add photos, but can never replace them,
--    and can only delete a photo once it is more than 6 months old.
-- 3. expired_issue_photos(): lists photos older than 6 months. The app calls it in the background
--    and deletes what it returns, so old photos are cleaned up without a server or a secret key.
-- 4. save_return: same as before, and a damaged or missing item can now carry photos.
--
-- issue_reports.photo_urls holds each photo's path inside the bucket, for example "425/1730812345678-ab12cd34.jpg".

begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('issue-photos', 'issue-photos', true, 3145728, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists issue_photos_read on storage.objects;
drop policy if exists issue_photos_add on storage.objects;
drop policy if exists issue_photos_remove_expired on storage.objects;

create policy issue_photos_read on storage.objects
  for select to anon using (bucket_id = 'issue-photos');

create policy issue_photos_add on storage.objects
  for insert to anon with check (bucket_id = 'issue-photos');

-- Photos can't be removed from the app while they still matter as evidence.
create policy issue_photos_remove_expired on storage.objects
  for delete to anon using (bucket_id = 'issue-photos' and created_at < now() - interval '6 months');

-- Paths of photos older than 6 months, oldest first, at most 200 per call.
create or replace function public.expired_issue_photos()
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
  select o.name
  from storage.objects o
  where o.bucket_id = 'issue-photos'
    and o.created_at < now() - interval '6 months'
  order by o.created_at
  limit 200;
$$;

-- p_items: [{"gear_id": 425, "outcome": "returned" | "damaged" | "missing", "note": "...", "photos": ["425/....jpg"]}]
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
  v_photos text[];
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
    v_photos := coalesce(
      array(select jsonb_array_elements_text(coalesce(v_item -> 'photos', '[]'::jsonb))),
      '{}'
    );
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
      insert into public.issue_reports (gear_id, project_id, type, description, reported_by, photo_urls)
      values (v_gear, p_project_id,
              case when v_outcome = 'damaged' then 'damage' else 'missing' end,
              v_note, nullif(btrim(coalesce(p_reported_by, '')), ''), v_photos);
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

grant execute on function public.expired_issue_photos() to anon;
grant execute on function public.save_return(bigint, jsonb, text) to anon;

commit;

-- Let the API see the changes straight away.
notify pgrst, 'reload schema';
