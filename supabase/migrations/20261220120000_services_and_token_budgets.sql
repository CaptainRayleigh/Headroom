-- One ring per service (ChatGPT, Claude, Perplexity) measured in tokens,
-- plus manual usage logging for services without a usage API.

-- Perplexity joins the providers.
alter table public.tracked_models drop constraint tracked_models_provider_check;
alter table public.tracked_models add constraint tracked_models_provider_check
  check (provider in ('anthropic', 'openai', 'perplexity'));
alter table public.usage_daily drop constraint usage_daily_provider_check;
alter table public.usage_daily add constraint usage_daily_provider_check
  check (provider in ('anthropic', 'openai', 'perplexity'));

-- An empty prefix counts every model of the provider toward the ring.
alter table public.tracked_models drop constraint tracked_models_model_prefix_check;

-- Rings now fill by tokens. The dollar budget stays for the spend line.
alter table public.tracked_models
  add column token_budget bigint not null default 1000000 check (token_budget > 0);

-- Adds tokens (negative to correct) to today's manual row for a provider.
create or replace function public.log_manual_usage(
  p_provider text,
  p_tokens bigint,
  p_cost_usd numeric default 0
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_owner() then
    raise exception 'only the owner can log usage' using errcode = '42501';
  end if;
  insert into public.usage_daily (provider, model, day, input_tokens, cost_usd)
  values (p_provider, 'manual', (now() at time zone 'utc')::date,
          greatest(p_tokens, 0), greatest(coalesce(p_cost_usd, 0), 0))
  on conflict (provider, model, day) do update
    set input_tokens = greatest(public.usage_daily.input_tokens + p_tokens, 0),
        cost_usd = greatest(coalesce(public.usage_daily.cost_usd, 0) + coalesce(p_cost_usd, 0), 0),
        synced_at = now();
end;
$$;
revoke all on function public.log_manual_usage(text, bigint, numeric) from public, anon;
grant execute on function public.log_manual_usage(text, bigint, numeric) to authenticated;

-- ring_summary gains token budget columns, last activity and the data source.
drop function public.ring_summary();
create function public.ring_summary()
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
  cost_is_estimate boolean,
  token_budget bigint,
  tokens_left bigint,
  token_ratio numeric,
  last_activity date,
  has_api_data boolean,
  has_manual_data boolean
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
      bool_or(u.day is not null and u.cost_usd is null) as estimated,
      max(u.day) as last_day,
      bool_or(u.model <> 'manual') as api_rows,
      bool_or(u.model = 'manual') as manual_rows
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
    coalesce(a.estimated, false),
    m.token_budget,
    greatest(m.token_budget - (a.in_tok + a.out_tok), 0),
    round((a.in_tok + a.out_tok)::numeric / m.token_budget, 4),
    a.last_day,
    coalesce(a.api_rows, false),
    coalesce(a.manual_rows, false)
  from m join agg a using (id)
  order by m.sort_order, m.created_at;
$$;
revoke all on function public.ring_summary() from public, anon;
grant execute on function public.ring_summary() to authenticated;
