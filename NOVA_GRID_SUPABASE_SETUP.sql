-- NOVA GRID Supabase setup. Run once in Dashboard > SQL Editor > New query.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 display_name text not null default 'NOVA GRID member',
 bio text not null default '',
 updated_at timestamptz not null default now()
);
create table if not exists public.posts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 content text not null check (char_length(content) between 1 and 2000),
 created_at timestamptz not null default now()
);
create table if not exists public.messages (
 id uuid primary key default gen_random_uuid(),
 sender_id uuid not null references public.profiles(id) on delete cascade,
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 content text not null check (char_length(content) between 1 and 2000),
 created_at timestamptz not null default now(),
 constraint messages_no_self_message check (sender_id <> recipient_id)
);
create index if not exists posts_created_at_idx on public.posts(created_at desc);
create index if not exists messages_sender_created_idx on public.messages(sender_id,created_at desc);
create index if not exists messages_recipient_created_idx on public.messages(recipient_id,created_at desc);

alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.messages enable row level security;

drop policy if exists "Profiles visible to signed-in members" on public.profiles;
create policy "Profiles visible to signed-in members" on public.profiles for select to authenticated using (true);
drop policy if exists "Users create own profile" on public.profiles;
create policy "Users create own profile" on public.profiles for insert to authenticated with check (auth.uid()=id);
drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile" on public.profiles for update to authenticated using (auth.uid()=id) with check (auth.uid()=id);

drop policy if exists "Signed-in members read posts" on public.posts;
create policy "Signed-in members read posts" on public.posts for select to authenticated using (true);
drop policy if exists "Users publish own posts" on public.posts;
create policy "Users publish own posts" on public.posts for insert to authenticated with check (auth.uid()=user_id);

drop policy if exists "Message participants read messages" on public.messages;
create policy "Message participants read messages" on public.messages for select to authenticated using (auth.uid()=sender_id or auth.uid()=recipient_id);
drop policy if exists "Users send own messages" on public.messages;
create policy "Users send own messages" on public.messages for insert to authenticated with check (auth.uid()=sender_id and sender_id<>recipient_id and exists(select 1 from public.profiles p where p.id=recipient_id));

create or replace function public.handle_new_nova_grid_user() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 insert into public.profiles(id,display_name,bio) values (new.id,coalesce(nullif(left(new.raw_user_meta_data->>'display_name',60),''),split_part(coalesce(new.email,'member'),'@',1)),'') on conflict(id) do nothing;
 return new;
end; $$;
drop trigger if exists on_nova_grid_auth_user_created on auth.users;
create trigger on_nova_grid_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_nova_grid_user();

-- Email confirmation is controlled in Authentication settings. Never use a service-role key in browser code.
