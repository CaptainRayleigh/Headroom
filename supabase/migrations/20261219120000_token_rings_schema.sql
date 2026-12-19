-- TokenRings schema: tracked models with budgets, daily usage synced from
-- provider admin APIs, app settings, and a sync log.
--
-- Access model: one owner. The first signed-in user calls claim_owner();
-- after that, only the owner can read or change anything. Usage rows are
-- written only by the sync-usage edge function (service role).

create extension if not exists pg_net;
create extension if not exists pg_cron;

-- ---------------------------------------------------------------- owner
create table public.app_owner (
  singleton boolean primary key default true check (singleton),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  claimed_at timestamptz not null default now()
);
alter table public.app_owner enable row level security;

create or replace function public.is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.app_owner where user_id = (select auth.uid())
  );
$$;
revoke all on function public.is_owner() from public, anon;
grant execute on function public.is_owner() to authenticated;

create policy "owner reads owner row" on public.app_owner
  for select to authenticated using (user_id = (select auth.uid()));

-- First signed-in user becomes the owner. Later callers get false.
create or replace function public.claim_owner()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    return false;
  end if;
  insert into public.app_owner (user_id) values ((select auth.uid()))
  on conflict (singleton) do nothing;
  return public.is_owner();
end;
$$;
revoke all on function public.claim_owner() from public, anon;
grant execute on function public.claim_owner() to authenticated;

-- ------------------------------------------------------- tracked models
create table public.tracked_models (
  id uuid primary key default gen_random_uuid(),
  display_name text not null check (length(display_name) between 1 and 60),
  provider text not null check (provider in ('anthropic', 'openai')),
  -- Provider model ids that start with this prefix count toward the ring,
  -- e.g. 'claude-sonnet-5' covers 'claude-sonnet-5-5'.
  model_prefix text not null check (length(model_prefix) > 0),
  budget_usd numeric(12, 2) not null default 10 check (budget_usd > 0),
  budget_period text not null default 'month'
    check (budget_period in ('day', 'week', 'month')),
  -- Used only when the provider gives tokens but no cost (OpenAI).
  input_usd_per_mtok numeric(10, 4) not null default 0 check (input_usd_per_mtok >= 0),
  output_usd_per_mtok numeric(10, 4) not null default 0 check (output_usd_per_mtok >= 0),
  color text not null default '#E8735A' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  sort_order integer not null default 0,
  pinned boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.tracked_models enable row level security;

create policy "owner reads models" on public.tracked_models
  for select to authenticated using ((select public.is_owner()));
create policy "owner adds models" on public.tracked_models
  for insert to authenticated with check ((select public.is_owner()));
create policy "owner edits models" on public.tracked_models
  for update to authenticated using ((select public.is_owner()))
  with check ((select public.is_owner()));
create policy "owner removes models" on public.tracked_models
  for delete to authenticated using ((select public.is_owner()));

-- ---------------------------------------------------------- daily usage
create table public.usage_daily (
  provider text not null check (provider in ('anthropic', 'openai')),
  model text not null,
  day date not null,
  input_tokens bigint not null default 0,
  output_tokens bigint not null default 0,
  cache_read_tokens bigint not null default 0,
  cache_write_tokens bigint not null default 0,
  requests bigint not null default 0,
  -- Null when the provider reports no cost; ring_summary then estimates it.
  cost_usd numeric(14, 6),
  synced_at timestamptz not null default now(),
  primary key (provider, model, day)
);
create index usage_daily_day_idx on public.usage_daily (day);
alter table public.usage_daily enable row level security;

create policy "owner reads usage" on public.usage_daily
  for select to authenticated using ((select public.is_owner()));
-- No insert/update/delete policies: only the service role writes usage.

-- ------------------------------------------------------------ settings
create table public.app_settings (
  singleton boolean primary key default true check (singleton),
  ring_display text not null default 'percent'
    check (ring_display in ('percent', 'money_percent', 'tokens')),
  currency_code text not null default 'USD' check (currency_code ~ '^[A-Z]{3}$'),
  -- How many units of currency_code one US dollar buys.
  usd_rate numeric(12, 6) not null default 1 check (usd_rate > 0),
  edge_strip boolean not null default true,
  updated_at timestamptz not null default now()
);
insert into public.app_settings default values;
alter table public.app_settings enable row level security;

create policy "owner reads settings" on public.app_settings
  for select to authenticated using ((select public.is_owner()));
create policy "owner edits settings" on public.app_settings
  for update to authenticated using ((select public.is_owner()))
  with check ((select public.is_owner()));

-- ------------------------------------------------------------ sync log
create table public.sync_runs (
  id bigint generated always as identity primary key,
  provider text not null,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  ok boolean,
  rows_written integer not null default 0,
  data_refreshed_at timestamptz,
  error text
);
create index sync_runs_started_idx on public.sync_runs (started_at desc);
alter table public.sync_runs enable row level security;

create policy "owner reads sync runs" on public.sync_runs
  for select to authenticated using ((select public.is_owner()));

-- ---------------------------------------------------- updated_at stamps
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger tracked_models_touch before update on public.tracked_models
  for each row execute function public.touch_updated_at();
create trigger app_settings_touch before update on public.app_settings
  for each row execute function public.touch_updated_at();

-- ------------------------------------------------------- ring summary
-- One row per tracked model for its current budget period (UTC).
create or replace function public.ring_summary()
returns table (
  id uuid,
  display_name text,
  provider text,
  color text,
  pinned boolean,
  sort_order integer,
  budget_period text,
  period_start date,
  budget_usd numeric,
  spent_usd numeric,
  left_usd numeric,
  used_ratio numeric,
  input_tokens bigint,
  output_tokens bigint,
  total_tokens bigint,
  requests bigint,
  cost_is_estimate boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
  with m as (
    select
      t.*,
      case t.budget_period
        when 'day' then (now() at time zone 'utc')::date
        when 'week' then date_trunc('week', now() at time zone 'utc')::date
        else date_trunc('month', now() at time zone 'utc')::date
      end as p_start
    from public.tracked_models t
  ),
  agg as (
    select
      m.id,
      coalesce(sum(u.input_tokens + u.cache_read_tokens + u.cache_write_tokens), 0)::bigint as in_tok,
      coalesce(sum(u.output_tokens), 0)::bigint as out_tok,
      coalesce(sum(u.requests), 0)::bigint as reqs,
      coalesce(sum(
        coalesce(
          u.cost_usd,
          (u.input_tokens + u.cache_read_tokens + u.cache_write_tokens) / 1e6 * m.input_usd_per_mtok
            + u.output_tokens / 1e6 * m.output_usd_per_mtok
        )
      ), 0) as spent,
      bool_or(u.cost_usd is null) as estimated
    from m
    left join public.usage_daily u
      on u.provider = m.provider
     and u.model like m.model_prefix || '%'
     and u.day >= m.p_start
    group by m.id
  )
  select
    m.id, m.display_name, m.provider, m.color, m.pinned, m.sort_order,
    m.budget_period, m.p_start, m.budget_usd,
    round(a.spent, 4),
    round(greatest(m.budget_usd - a.spent, 0), 4),
    round(a.spent / m.budget_usd, 4),
    a.in_tok, a.out_tok, a.in_tok + a.out_tok, a.reqs,
    coalesce(a.estimated, false)
  from m join agg a using (id)
  order by m.sort_order, m.created_at;
$$;
revoke all on function public.ring_summary() from public, anon;
grant execute on function public.ring_summary() to authenticated;

-- ------------------------------------------------- sync secret + cron
-- A random secret, kept in Vault, that the cron job sends to the
-- sync-usage function. The function checks it through
-- sync_secret_matches(), which only the service role may call.
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'token_rings_sync_secret');

create or replace function public.sync_secret_matches(candidate text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from vault.decrypted_secrets
    where name = 'token_rings_sync_secret' and decrypted_secret = candidate
  );
$$;
revoke all on function public.sync_secret_matches(text) from public, anon, authenticated;
grant execute on function public.sync_secret_matches(text) to service_role;

select cron.schedule(
  'token-rings-sync',
  '*/30 * * * *',
  $$
  select net.http_post(
    url := 'https://jlhcvvjlpojjkgmtorui.supabase.co/functions/v1/sync-usage',
    headers := jsonb_build_object(
      'content-type', 'application/json',
      'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets
                        where name = 'token_rings_sync_secret')
    ),
    body := '{"source":"cron"}'::jsonb,
    timeout_milliseconds := 60000
  );
  $$
);

-- Keep the sync log short.
select cron.schedule(
  'token-rings-prune-sync-runs',
  '15 3 * * *',
  $$ delete from public.sync_runs where started_at < now() - interval '14 days'; $$
);
