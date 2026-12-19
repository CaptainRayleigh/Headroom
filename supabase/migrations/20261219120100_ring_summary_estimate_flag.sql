-- Only flag a ring as estimated when it has usage rows without a provider cost.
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
      bool_or(u.day is not null and u.cost_usd is null) as estimated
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
