-- 密语相册：在「事后诸葛亮」那个 Supabase 项目里打开 SQL Editor，整段贴上，按 Run。之前跑过旧版也没事，再跑一次就好。

create table if not exists public.miyu_days (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);
alter table public.miyu_days enable row level security;
grant select, insert, update, delete on public.miyu_days to authenticated;
grant select on public.miyu_days to service_role;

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

-- 每日提醒：哪些手机要通知
create table if not exists public.miyu_push (
  endpoint text primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);
alter table public.miyu_push enable row level security;
grant select, insert, update, delete on public.miyu_push to authenticated, service_role;
drop policy if exists "miyu push: read own" on public.miyu_push;
drop policy if exists "miyu push: add own" on public.miyu_push;
drop policy if exists "miyu push: change own" on public.miyu_push;
drop policy if exists "miyu push: delete own" on public.miyu_push;
create policy "miyu push: read own"   on public.miyu_push for select to authenticated using (user_id = auth.uid());
create policy "miyu push: add own"    on public.miyu_push for insert to authenticated with check (user_id = auth.uid());
create policy "miyu push: change own" on public.miyu_push for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "miyu push: delete own" on public.miyu_push for delete to authenticated using (user_id = auth.uid());

-- 发过的通知（同一件事不会重复叫）和推送钥匙：只有服务器碰得到
create table if not exists public.miyu_push_log (
  user_id uuid not null references auth.users(id) on delete cascade,
  key text not null,
  sent_at timestamptz not null default now(),
  primary key (user_id, key)
);
alter table public.miyu_push_log enable row level security;
grant select, insert, update, delete on public.miyu_push_log to service_role;
create table if not exists public.miyu_push_keys (
  id int primary key default 1,
  public_key text,
  private_key text,
  cron_secret text not null default (gen_random_uuid()::text || gen_random_uuid()::text)
);
alter table public.miyu_push_keys enable row level security;
grant select, insert, update, delete on public.miyu_push_keys to service_role;
insert into public.miyu_push_keys (id) values (1) on conflict (id) do nothing;

-- 每小时叫一次 Edge Function「miyu」，它自己看要不要提醒
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
do $$ begin perform cron.unschedule('miyu-push'); exception when others then null; end $$;
select cron.schedule('miyu-push', '0 * * * *', $job$
  select net.http_post(
    url := '__FNURL__',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', (select cron_secret from public.miyu_push_keys where id = 1)),
    body := '{"action":"cron"}'::jsonb
  );
$job$);
