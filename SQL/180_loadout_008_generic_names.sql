-- 180 Loadout: update 008 - plain names for cards, ND filters, EF adapters, batteries and chargers.
-- Run the whole file once in the Supabase SQL Editor, THEN run 180_loadout_007_gear_links.sql again
-- (it has been updated to these new names, so the booking picker finds them).
--
-- Safe to run more than once: an item already renamed is left alone, and the 330GB cards are only added once.
-- It deletes nothing. Each renamed item keeps its old name in its notes ("Previously: ..."),
-- and its codes or serial numbers stay in [brackets] where the old name had them.
--
-- Summary
--   SD cards (Sony):  Sony CF Express 160GB #1-5  -> SD Card 160GB #1-5
--                     Sony XQD 120GB #1           -> SD Card 120GB #1
--                     Sony XQD 120GB #2           -> SD Card 120GB #2, RETIRED (you have 1 x 120GB)
--                     NEW                         -> SD Card 330GB #1, #2
--   MicroSD:          Cartão MicroSD 64 GB / 400 GB, Adaptador MicroSD #1-4 -> MicroSD Card 64GB / 400GB, MicroSD Adapter #1-4
--   ND filters:       every ND filter becomes "ND Filter <size>mm #n" (49, 58, 67, 72, 77, 82)
--   EF adapters:      Metabones EF-E Mount T #1-3 + Commlite EF-NEX -> EF-E Adapter #1-4
--   Batteries:        named by camera: Battery FX3, Battery FX6 / FX9 (BP-U), Battery a7S II, Battery 60D,
--                     Battery V-Mount Large / Small, Battery Gimbal, Battery Monitor, Powerbank 5200mAh
--                     (Bateria FXLION Li-ion is left as it is: its type isn't clear from the name)
--   Chargers:         Charger FX3 (4, includes the CUB one), Charger FX6 / FX9 (4: FS7II and BC-U1A, all BP-U),
--                     Charger a7S II (2), Charger 60D (2), Charger Gimbal (1)

begin;

create temporary table renames (id bigint primary key, new_name text not null) on commit drop;

insert into renames (id, new_name) values
  -- SD cards for the Sony cameras
  (561, 'SD Card 160GB #1'), (562, 'SD Card 160GB #2'), (563, 'SD Card 160GB #3'), (564, 'SD Card 160GB #4'), (565, 'SD Card 160GB #5'),
  (566, 'SD Card 120GB #1'), (567, 'SD Card 120GB #2'),
  -- MicroSD
  (572, 'MicroSD Card 64GB'), (573, 'MicroSD Card 400GB'),
  (568, 'MicroSD Adapter #1'), (569, 'MicroSD Adapter #2'), (570, 'MicroSD Adapter #3'), (571, 'MicroSD Adapter #4'),
  -- ND filters, by diameter
  (529, 'ND Filter 49mm'),
  (528, 'ND Filter 58mm #1'), (530, 'ND Filter 58mm #2'), (516, 'ND Filter 58mm #3'), (517, 'ND Filter 58mm #4'),
  (526, 'ND Filter 67mm #1'), (527, 'ND Filter 67mm #2'),
  (523, 'ND Filter 72mm #1'), (525, 'ND Filter 72mm #2'), (524, 'ND Filter 72mm #3'),
  (521, 'ND Filter 77mm #1'), (522, 'ND Filter 77mm #2'), (520, 'ND Filter 77mm #3'),
  (518, 'ND Filter 82mm #1'), (519, 'ND Filter 82mm #2'),
  -- EF to Sony E adapters
  (486, 'EF-E Adapter #1'), (487, 'EF-E Adapter #2'), (488, 'EF-E Adapter #3'), (484, 'EF-E Adapter #4'),
  -- Batteries
  (531, 'Battery FX3 [NP-FZ100] #1'), (532, 'Battery FX3 [NP-FZ100] #2'), (533, 'Battery FX3 [NP-FZ100] #3'), (534, 'Battery FX3 [NP-FZ100] #4'),
  (535, 'Battery FX3 [NP-FZ100] #5'), (536, 'Battery FX3 [NP-FZ100] #6'), (537, 'Battery FX3 [NP-FZ100] #7'), (538, 'Battery FX3 [NP-FZ100] #8'),
  (539, 'Battery FX6 / FX9 [BP-U35] #1'), (540, 'Battery FX6 / FX9 [BP-U35] #2'), (541, 'Battery FX6 / FX9 [BP-U35] #3'),
  (542, 'Battery a7S II [NP-FW50] #1'), (543, 'Battery a7S II [NP-FW50] #2'), (545, 'Battery a7S II [NP-FW50] #3'), (681, 'Battery a7S II [NP-FW50] #4'),
  (544, 'Battery 60D [LP-E6] #1'), (677, 'Battery 60D [LP-E6] #2'), (678, 'Battery 60D [LP-E6] #3'), (679, 'Battery 60D [LP-E6] #4'), (680, 'Battery 60D [LP-E6] #5'),
  (548, 'Battery V-Mount Large'), (549, 'Battery V-Mount Small #1'), (683, 'Battery V-Mount Small #2'),
  (547, 'Battery Gimbal #1'), (682, 'Battery Gimbal #2'),
  (546, 'Battery Monitor'),
  (550, 'Powerbank 5200mAh'),
  -- Chargers
  (558, 'Charger FX3 #1'), (686, 'Charger FX3 #2'), (665, 'Charger FX3 #3'), (554, 'Charger FX3 #4'),
  (557, 'Charger FX6 / FX9 #1'), (685, 'Charger FX6 / FX9 #2'), (664, 'Charger FX6 / FX9 #3'), (555, 'Charger FX6 / FX9 [BC-U1A] #4'),
  (560, 'Charger a7S II [BC-VW1] #1 [NSW24625]'), (687, 'Charger a7S II [BC-VW1] #2'),
  (556, 'Charger 60D [LC-E6E] #1 [NSW23528]'), (684, 'Charger 60D [LC-E6E] #2'),
  (559, 'Charger Gimbal');

update public.gear g
set notes = concat_ws(' · ', nullif(btrim(g.notes), ''), 'Previously: ' || g.name),
    name = r.new_name
from renames r
where g.id = r.id and g.name <> r.new_name;

-- You have one 120GB card, not two: the second is retired (kept for history, no longer bookable).
update public.gear
set condition = 'retired',
    notes = concat_ws(' · ', nullif(btrim(notes), ''), 'Retired 2026-11: the team has one 120GB card.')
where id = 567 and condition <> 'retired';

-- Two new 330GB cards.
insert into public.gear (name, category_id, condition, notes)
select v.name, c.id, 'ok', 'Added 2026-11'
from (values ('SD Card 330GB #1'), ('SD Card 330GB #2')) as v(name)
join public.categories c on c.group_name = 'Imagem' and c.name = 'Cartões'
where not exists (select 1 from public.gear g where g.name = v.name);

commit;
