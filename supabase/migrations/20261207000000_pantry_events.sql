-- Waste-risk feature: event log of what happened to each removed pantry item,
-- plus the per-user, per-category waste rate the risk model uses as input.
-- Run once in the Supabase SQL editor (or `supabase db push`).

-- 1. Event log ---------------------------------------------------------------

create table if not exists public.pantry_events (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid()
                     references auth.users (id) on delete cascade,
  item_name        text not null,
  category         text not null
                     check (category in ('vegetables', 'protein', 'grains', 'dairy', 'other')),
  storage_location text not null
                     check (storage_location in ('shelf', 'fridge', 'freezer')),
  quantity         numeric not null check (quantity > 0),
  expiry_date      date,
  added_at         timestamptz not null,
  outcome          text not null check (outcome in ('used', 'discarded')),
  event_at         timestamptz not null default now()
);

create index if not exists pantry_events_user_category_idx
  on public.pantry_events (user_id, category);

alter table public.pantry_events enable row level security;
grant select, insert on public.pantry_events to authenticated;

drop policy if exists "pantry_events_select_own" on public.pantry_events;
create policy "pantry_events_select_own" on public.pantry_events
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "pantry_events_insert_own" on public.pantry_events;
create policy "pantry_events_insert_own" on public.pantry_events
  for insert to authenticated
  with check (user_id = auth.uid());

-- Events are an append-only history: no update/delete policies on purpose.

-- 2. past_waste_rate ---------------------------------------------------------
-- discarded / total per user and category. Every category always has a row for
-- the signed-in user; with no history (cold start) past_waste_rate is 0.3.
-- security_invoker makes the view run with the caller's RLS, so each user sees
-- only their own rates.

create or replace view public.user_waste_rates
with (security_invoker = true) as
select
  auth.uid()                                                  as user_id,
  c.category,
  count(e.id) filter (where e.outcome = 'discarded')          as discarded_count,
  count(e.id)                                                 as total_count,
  coalesce(
    (count(e.id) filter (where e.outcome = 'discarded'))::numeric
      / nullif(count(e.id), 0),
    0.3
  )::double precision                                         as past_waste_rate
from unnest(array['vegetables', 'protein', 'grains', 'dairy', 'other']) as c(category)
left join public.pantry_events e
  on e.category = c.category
 and e.user_id = auth.uid()
group by c.category;

grant select on public.user_waste_rates to authenticated;
