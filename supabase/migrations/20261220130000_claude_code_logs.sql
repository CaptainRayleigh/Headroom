-- Claude Code usage read from local logs on the owner's Mac.
-- Rows use provider 'anthropic' and model 'claude-code', one per local day.

-- Replaces the given days' Claude Code totals (the app sends absolute values).
create or replace function public.set_claude_code_usage(p_days jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  if not public.is_owner() then
    raise exception 'only the owner can write usage' using errcode = '42501';
  end if;
  insert into public.usage_daily
    (provider, model, day, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, requests, cost_usd, synced_at)
  select 'anthropic', 'claude-code', (d->>'day')::date,
         greatest((d->>'input')::bigint, 0), greatest((d->>'output')::bigint, 0),
         greatest((d->>'cache_read')::bigint, 0), greatest((d->>'cache_write')::bigint, 0),
         greatest((d->>'requests')::bigint, 0), 0, now()
  from jsonb_array_elements(p_days) d
  on conflict (provider, model, day) do update
    set input_tokens = excluded.input_tokens,
        output_tokens = excluded.output_tokens,
        cache_read_tokens = excluded.cache_read_tokens,
        cache_write_tokens = excluded.cache_write_tokens,
        requests = excluded.requests,
        synced_at = now();
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function public.set_claude_code_usage(jsonb) from public, anon;
grant execute on function public.set_claude_code_usage(jsonb) to authenticated;

-- Rings count new tokens (input + cache writes + output). Cache reads are
-- re-reads of earlier context, often 50x larger, so they're reported apart.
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
  has_manual_data boolean,
  has_local_data boolean,
  cache_read_tokens bigint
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
      coalesce(sum(u.input_tokens + u.cache_write_tokens), 0)::bigint as in_tok,
      coalesce(sum(u.output_tokens), 0)::bigint as out_tok,
      coalesce(sum(u.cache_read_tokens), 0)::bigint as cr_tok,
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
      bool_or(u.model not in ('manual', 'claude-code')) as api_rows,
      bool_or(u.model = 'manual') as manual_rows,
      bool_or(u.model = 'claude-code') as local_rows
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
    coalesce(a.manual_rows, false),
    coalesce(a.local_rows, false),
    a.cr_tok
  from m join agg a using (id)
  order by m.sort_order, m.created_at;
$$;
revoke all on function public.ring_summary() from public, anon;
grant execute on function public.ring_summary() to authenticated;
