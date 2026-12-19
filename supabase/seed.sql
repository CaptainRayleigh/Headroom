-- Starter rings. Edit budgets and prefixes in the app's Models tab.
insert into public.tracked_models (display_name, provider, model_prefix, budget_usd, color, sort_order)
values
  ('Claude Opus 5',   'anthropic', 'claude-opus-5',   50, '#E8735A', 0),
  ('Claude Sonnet 5', 'anthropic', 'claude-sonnet-5', 25, '#B88CF5', 1),
  ('Claude Haiku 5',  'anthropic', 'claude-haiku-5',  10, '#4FD1A5', 2);
