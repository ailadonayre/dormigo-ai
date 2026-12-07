-- Parent repo's schema (nikkibuttowsk/dormigo Supabase project), so this fork's
-- database matches it. Tables are copied from the parent's schema export.
--
-- The export lists tables only. The parts marked "not in the export" are what a
-- new project additionally needs for the app to work: row-level security,
-- API grants (new projects don't grant these by default) and storage buckets.
-- Skip them when running against the parent project, which already has its own.

-- 1. Tables (from the parent export) -----------------------------------------

create table if not exists public.pantry_items (
  id uuid not null default gen_random_uuid(),
  user_id uuid not null,
  name text not null,
  category text not null default 'Other'::text,
  quantity numeric not null default 1,
  unit text not null default 'pcs'::text,
  expiry_date date,
  storage_location text not null default 'Shelf'::text,
  status text not null default 'active'::text,
  created_at timestamp with time zone default now(),
  image_url text,
  constraint pantry_items_pkey primary key (id),
  constraint pantry_items_user_id_fkey foreign key (user_id) references auth.users(id)
);

create table if not exists public.user_profiles (
  id uuid not null,
  display_name text default 'Dorm Chef'::text,
  equipment text[] default array['Rice Cooker'::text, 'Kettle'::text],
  updated_at timestamp with time zone default now(),
  constraint user_profiles_pkey primary key (id),
  constraint user_profiles_id_fkey foreign key (id) references auth.users(id)
);

create table if not exists public.recipes (
  id uuid not null default gen_random_uuid(),
  title text not null,
  prep_minutes integer not null default 15,
  required_equipment text[] not null,
  ingredients jsonb not null,
  steps text[] not null,
  image_url text,
  constraint recipes_pkey primary key (id)
);

-- 2. Row-level security and grants (not in the export) -----------------------

alter table public.pantry_items enable row level security;
grant select, insert, update, delete on public.pantry_items to authenticated;

drop policy if exists "pantry_items_select_own" on public.pantry_items;
create policy "pantry_items_select_own" on public.pantry_items
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "pantry_items_insert_own" on public.pantry_items;
create policy "pantry_items_insert_own" on public.pantry_items
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "pantry_items_update_own" on public.pantry_items;
create policy "pantry_items_update_own" on public.pantry_items
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "pantry_items_delete_own" on public.pantry_items;
create policy "pantry_items_delete_own" on public.pantry_items
  for delete to authenticated using (user_id = auth.uid());

alter table public.user_profiles enable row level security;
grant select, insert, update on public.user_profiles to authenticated;

drop policy if exists "user_profiles_select_own" on public.user_profiles;
create policy "user_profiles_select_own" on public.user_profiles
  for select to authenticated using (id = auth.uid());

drop policy if exists "user_profiles_insert_own" on public.user_profiles;
create policy "user_profiles_insert_own" on public.user_profiles
  for insert to authenticated with check (id = auth.uid());

drop policy if exists "user_profiles_update_own" on public.user_profiles;
create policy "user_profiles_update_own" on public.user_profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Recipes are shared reference data: anyone may read, nobody writes via the API.
alter table public.recipes enable row level security;
grant select on public.recipes to anon, authenticated;

drop policy if exists "recipes_read_all" on public.recipes;
create policy "recipes_read_all" on public.recipes
  for select to anon, authenticated using (true);

-- 3. Storage buckets the app uploads to (not in the export) ------------------

insert into storage.buckets (id, name, public)
values ('pantry-images', 'pantry-images', true),
       ('avatars', 'avatars', true)
on conflict (id) do nothing;

drop policy if exists "dormigo_images_select_own" on storage.objects;
create policy "dormigo_images_select_own" on storage.objects
  for select to authenticated
  using (bucket_id in ('pantry-images', 'avatars')
         and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "dormigo_images_insert_own" on storage.objects;
create policy "dormigo_images_insert_own" on storage.objects
  for insert to authenticated
  with check (bucket_id in ('pantry-images', 'avatars')
              and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "dormigo_images_update_own" on storage.objects;
create policy "dormigo_images_update_own" on storage.objects
  for update to authenticated
  using (bucket_id in ('pantry-images', 'avatars')
         and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "dormigo_images_delete_own" on storage.objects;
create policy "dormigo_images_delete_own" on storage.objects
  for delete to authenticated
  using (bucket_id in ('pantry-images', 'avatars')
         and (storage.foldername(name))[1] = auth.uid()::text);
