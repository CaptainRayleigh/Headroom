-- Starter rings: one per service. An empty prefix counts every model of the
-- provider. Edit budgets in the app's Services tab.
insert into public.tracked_models (display_name, provider, model_prefix, budget_usd, token_budget, color, sort_order)
values
  ('ChatGPT',    'openai',     '', 20, 2000000, '#10A37F', 0),
  ('Claude',     'anthropic',  '', 20, 10000000, '#D97757', 1),
  ('Perplexity', 'perplexity', '', 20, 1000000, '#20B8CD', 2);
