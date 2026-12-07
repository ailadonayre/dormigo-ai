-- Test data for the waste-risk feature: pantry items plus past pantry_events,
-- so badges show a mix of high / medium / low and "Use First!" has content.
--
-- Run as the database owner (bypasses RLS) for one existing account:
--   psql "$SUPABASE_DB_URL" -v email=you@example.com -f supabase/seed_waste_risk_test.sql
--
-- Dates are relative to today. Safe to re-run: rows get fixed ids per account,
-- so a re-run refreshes the items (dates, active status) and skips existing events.
-- Remove with the delete statements at the bottom (commented out).

\set ON_ERROR_STOP 1

select id as uid from auth.users where email = :'email' \gset
\if :{?uid}
\else
  \echo 'No account with that email. Sign up in the app first.'
  \quit
\endif

begin;

-- Waste history -> past_waste_rate per category:
--   vegetables 3/4 = 0.75, dairy 1/2 = 0.5, protein 0/2 = 0, grains 0/3 = 0,
--   other: no history -> 0.3 (cold start)
insert into public.pantry_events
  (id, user_id, item_name, category, storage_location, quantity, expiry_date, added_at, outcome, event_at)
select md5(:'uid' || ':event:' || e.n)::uuid, :'uid'::uuid, e.name, e.category, e.storage,
       e.qty, current_date + e.exp_offset, now() - make_interval(days => e.added_days_ago),
       e.outcome, now() - make_interval(days => e.event_days_ago)
from (values
  (1, 'Lettuce',      'vegetables', 'fridge', 1, -1, 12, 'discarded', 10),
  (2, 'Cucumber',     'vegetables', 'fridge', 2, -2, 15, 'discarded', 12),
  (3, 'Broccoli',     'vegetables', 'fridge', 1, -1, 9,  'discarded', 7),
  (4, 'Carrots',      'vegetables', 'fridge', 3,  5, 8,  'used',      3),
  (5, 'Milk',         'dairy',      'fridge', 1, -1, 10, 'discarded', 6),
  (6, 'Butter',       'dairy',      'fridge', 1, 30, 20, 'used',      4),
  (7, 'Eggs',         'protein',    'fridge', 12, 10, 14, 'used',     2),
  (8, 'Canned tuna',  'protein',    'shelf',  2, 300, 30, 'used',     5),
  (9, 'Rice',         'grains',     'shelf',  1, 180, 40, 'used',     8),
  (10, 'Oats',        'grains',     'shelf',  1, 120, 25, 'used',     6),
  (11, 'Pasta',       'grains',     'shelf',  1, 200, 18, 'used',     9)
) as e(n, name, category, storage, qty, exp_offset, added_days_ago, outcome, event_days_ago)
on conflict (id) do nothing;

-- Active pantry items (expiry in days from today; null = no expiry date).
insert into public.pantry_items
  (id, user_id, name, category, quantity, unit, expiry_date, storage_location, status, created_at)
select md5(:'uid' || ':item:' || i.name)::uuid, :'uid'::uuid, i.name, i.category, i.qty, i.unit,
       current_date + i.exp_offset, i.storage, 'active', now() - make_interval(days => i.added_days_ago)
from (values
  ('Spinach',        'vegetables', 1,   'pcs', 2,    'fridge',  5),
  ('Bell pepper',    'vegetables', 2,   'pcs', 6,    'fridge',  2),
  ('Greek yogurt',   'dairy',      1,   'pcs', 3,    'fridge',  4),
  ('Cheddar',        'dairy',      200, 'g',   20,   'fridge',  1),
  ('Tofu',           'protein',    1,   'pcs', 1,    'fridge',  3),
  ('Chicken thighs', 'protein',    500, 'g',   60,   'freezer', 7),
  ('Bread',          'grains',     1,   'pcs', 2,    'shelf',   4),
  ('Instant noodles','grains',     5,   'pcs', 120,  'shelf',   10),
  ('Leftover adobo', 'other',      1,   'pcs', 1,    'fridge',  2),
  ('Hot sauce',      'other',      1,   'pcs', null, 'fridge',  30)
) as i(name, category, qty, unit, exp_offset, storage, added_days_ago)
on conflict (id) do update set
  expiry_date = excluded.expiry_date,
  created_at  = excluded.created_at,
  status      = 'active';

commit;

select 'Seeded test data for ' || :'email' as done;

-- To remove the test data for this account:
-- delete from public.pantry_items  where user_id = :'uid' and id in (select md5(:'uid' || ':item:' || n)::uuid from unnest(array['Spinach','Bell pepper','Greek yogurt','Cheddar','Tofu','Chicken thighs','Bread','Instant noodles','Leftover adobo','Hot sauce']) n);
-- delete from public.pantry_events where user_id = :'uid' and id in (select md5(:'uid' || ':event:' || n)::uuid from generate_series(1, 11) n);
