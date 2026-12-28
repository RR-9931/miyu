-- 密语相册：在「事后诸葛亮」那个 Supabase 项目里打开 SQL Editor，整段贴上，按 Run，跑一次就好（多跑也没事）。

create table if not exists public.miyu_days (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);
alter table public.miyu_days enable row level security;
grant select, insert, update, delete on public.miyu_days to authenticated;

drop policy if exists "miyu: read own" on public.miyu_days;
drop policy if exists "miyu: add own" on public.miyu_days;
drop policy if exists "miyu: change own" on public.miyu_days;
drop policy if exists "miyu: delete own" on public.miyu_days;
create policy "miyu: read own"   on public.miyu_days for select to authenticated using (user_id = auth.uid());
create policy "miyu: add own"    on public.miyu_days for insert to authenticated with check (user_id = auth.uid());
create policy "miyu: change own" on public.miyu_days for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "miyu: delete own" on public.miyu_days for delete to authenticated using (user_id = auth.uid());

create or replace function public.miyu_touch() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists miyu_touch on public.miyu_days;
create trigger miyu_touch before insert or update on public.miyu_days for each row execute function public.miyu_touch();

do $$ begin
  alter publication supabase_realtime add table public.miyu_days;
exception when duplicate_object then null; end $$;

-- 照片：私有仓库，每个人只碰得到自己 id 开头的文件夹
insert into storage.buckets (id, name, public) values ('miyu', 'miyu', false) on conflict (id) do nothing;
drop policy if exists "miyu photos: read own" on storage.objects;
drop policy if exists "miyu photos: add own" on storage.objects;
drop policy if exists "miyu photos: change own" on storage.objects;
drop policy if exists "miyu photos: delete own" on storage.objects;
create policy "miyu photos: read own"   on storage.objects for select to authenticated using (bucket_id = 'miyu' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "miyu photos: add own"    on storage.objects for insert to authenticated with check (bucket_id = 'miyu' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "miyu photos: change own" on storage.objects for update to authenticated using (bucket_id = 'miyu' and (storage.foldername(name))[1] = auth.uid()::text) with check (bucket_id = 'miyu' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "miyu photos: delete own" on storage.objects for delete to authenticated using (bucket_id = 'miyu' and (storage.foldername(name))[1] = auth.uid()::text);
