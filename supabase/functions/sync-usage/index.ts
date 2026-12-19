// sync-usage: pulls the last 31 days of per-model token usage (and cost,
// where the provider reports it) from the Anthropic and OpenAI admin APIs
// and upserts it into public.usage_daily.
//
// Callers:
//   - pg_cron every 30 minutes, with the x-sync-secret header from Vault
//   - the TokenRings app's "Refresh now", with the owner's access token
//
// Secrets (Dashboard → Edge Functions → Secrets):
//   ANTHROPIC_ADMIN_KEY  sk-ant-admin... (optional; skipped when absent)
//   OPENAI_ADMIN_KEY     sk-admin-...    (optional; skipped when absent)
// SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY are provided
// by the platform.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

type Row = {
  provider: "anthropic" | "openai";
  model: string;
  day: string; // YYYY-MM-DD
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  requests: number;
  cost_usd: number | null;
};

type ProviderResult = {
  provider: string;
  ok: boolean;
  rows: number;
  skipped?: string;
  error?: string;
  data_refreshed_at?: string | null;
};

const DAY_MS = 86_400_000;
const LOOKBACK_DAYS = 31; // the Anthropic analytics API's maximum span
const USER_AGENT = "TokenRings/0.1 (self-hosted usage tracker)";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

function windowUtc() {
  const now = new Date();
  const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1));
  const start = new Date(end.getTime() - LOOKBACK_DAYS * DAY_MS);
  return { start, end };
}

const dayOf = (iso: string | number) =>
  new Date(typeof iso === "number" ? iso * 1000 : iso).toISOString().slice(0, 10);

async function getJson(url: string, headers: Record<string, string>) {
  const res = await fetch(url, { headers: { "user-agent": USER_AGENT, ...headers } });
  const text = await res.text();
  if (!res.ok) {
    // Never echo request headers; the body is the provider's error message.
    throw new Error(`${new URL(url).pathname} → HTTP ${res.status}: ${text.slice(0, 300)}`);
  }
  return JSON.parse(text);
}

// ------------------------------------------------------------ Anthropic
async function fetchAnthropic(key: string): Promise<{ rows: Row[]; refreshed: string | null }> {
  const { start, end } = windowUtc();
  const headers = {
    "x-api-key": key,
    "anthropic-version": "2026-10-21",
    "anthropic-beta": "analytics-usage-cost-2026-08-24",
  };
  const base = "https://api.anthropic.com/v1/organizations/analytics";
  const qs = (page?: string) => {
    const p = new URLSearchParams({
      starting_at: start.toISOString().replace(".000", ""),
      ending_at: end.toISOString().replace(".000", ""),
      time_bucket_width: "1d",
      order_by: "time",
      limit: "1000",
    });
    p.append("group_by[]", "model");
    if (page) p.set("page", page);
    return p.toString();
  };

  const byKey = new Map<string, Row>();
  const rowFor = (model: string, day: string) => {
    const k = `${model}|${day}`;
    let r = byKey.get(k);
    if (!r) {
      r = {
        provider: "anthropic", model, day,
        input_tokens: 0, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0,
        requests: 0, cost_usd: null,
      };
      byKey.set(k, r);
    }
    return r;
  };

  let refreshed: string | null = null;

  // Usage (tokens)
  let page: string | undefined;
  do {
    const body = await getJson(`${base}/usage?${qs(page)}`, headers);
    refreshed = body.data_refreshed_at ?? refreshed;
    for (const row of body.data ?? []) {
      const model = row.group?.model;
      if (!model) continue; // e.g. code execution usage has no model
      const u = row.usage ?? {};
      const r = rowFor(model, dayOf(row.starting_at));
      r.input_tokens += u.uncached_input_tokens ?? 0;
      r.output_tokens += u.output_tokens ?? 0;
      r.cache_read_tokens += u.cache_read_input_tokens ?? 0;
      r.cache_write_tokens +=
        (u.cache_creation?.ephemeral_1h_input_tokens ?? 0) +
        (u.cache_creation?.ephemeral_5m_input_tokens ?? 0);
      r.requests += u.requests ?? 0;
    }
    page = body.has_more ? body.next_page : undefined;
  } while (page);

  // Cost (amount is a decimal string in US cents)
  page = undefined;
  do {
    const body = await getJson(`${base}/cost?${qs(page)}`, headers);
    for (const row of body.data ?? []) {
      const model = row.group?.model;
      if (!model) continue;
      const cents = Number(row.cost?.amount ?? 0);
      const r = rowFor(model, dayOf(row.starting_at));
      r.cost_usd = (r.cost_usd ?? 0) + cents / 100;
    }
    page = body.has_more ? body.next_page : undefined;
  } while (page);

  return { rows: [...byKey.values()], refreshed };
}

// --------------------------------------------------------------- OpenAI
// The completions usage endpoint gives tokens per model; cost is left null
// so ring_summary() estimates it from the model's configured rates.
async function fetchOpenAI(key: string): Promise<{ rows: Row[]; refreshed: string | null }> {
  const { start, end } = windowUtc();
  const headers = { authorization: `Bearer ${key}` };
  const rows = new Map<string, Row>();

  let page: string | undefined;
  do {
    const p = new URLSearchParams({
      start_time: String(Math.floor(start.getTime() / 1000)),
      end_time: String(Math.floor(end.getTime() / 1000)),
      bucket_width: "1d",
      limit: String(LOOKBACK_DAYS),
    });
    p.append("group_by", "model");
    if (page) p.set("page", page);
    const body = await getJson(`https://api.openai.com/v1/organization/usage/completions?${p}`, headers);
    for (const bucket of body.data ?? []) {
      const day = dayOf(bucket.start_time);
      for (const res of bucket.results ?? []) {
        if (!res.model) continue;
        const k = `${res.model}|${day}`;
        const cached = res.input_cached_tokens ?? 0;
        const r = rows.get(k) ?? {
          provider: "openai" as const, model: res.model, day,
          input_tokens: 0, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0,
          requests: 0, cost_usd: null,
        };
        r.input_tokens += Math.max((res.input_tokens ?? 0) - cached, 0);
        r.cache_read_tokens += cached;
        r.output_tokens += res.output_tokens ?? 0;
        r.requests += res.num_model_requests ?? 0;
        rows.set(k, r);
      }
    }
    page = body.has_more ? body.next_page : undefined;
  } while (page);

  return { rows: [...rows.values()], refreshed: null };
}

// ---------------------------------------------------------------- runner
async function runProvider(
  admin: SupabaseClient,
  provider: "anthropic" | "openai",
  key: string | undefined,
  fetcher: (key: string) => Promise<{ rows: Row[]; refreshed: string | null }>,
): Promise<ProviderResult> {
  if (!key) return { provider, ok: true, rows: 0, skipped: "no admin key set" };

  const { data: run } = await admin
    .from("sync_runs").insert({ provider }).select("id").single();

  try {
    const { rows, refreshed } = await fetcher(key);
    const synced_at = new Date().toISOString();
    for (let i = 0; i < rows.length; i += 500) {
      const { error } = await admin.from("usage_daily").upsert(
        rows.slice(i, i + 500).map((r) => ({ ...r, synced_at })),
        { onConflict: "provider,model,day" },
      );
      if (error) throw new Error(`upsert: ${error.message}`);
    }
    await admin.from("sync_runs").update({
      finished_at: new Date().toISOString(), ok: true,
      rows_written: rows.length, data_refreshed_at: refreshed,
    }).eq("id", run?.id);
    return { provider, ok: true, rows: rows.length, data_refreshed_at: refreshed };
  } catch (e) {
    const error = e instanceof Error ? e.message : String(e);
    await admin.from("sync_runs").update({
      finished_at: new Date().toISOString(), ok: false, error,
    }).eq("id", run?.id);
    return { provider, ok: false, rows: 0, error };
  }
}

async function authorized(req: Request, admin: SupabaseClient): Promise<boolean> {
  const secret = req.headers.get("x-sync-secret");
  if (secret) {
    const { data } = await admin.rpc("sync_secret_matches", { candidate: secret });
    return data === true;
  }
  const auth = req.headers.get("authorization");
  if (!auth?.startsWith("Bearer ")) return false;
  const asUser = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { authorization: auth } }, auth: { persistSession: false } },
  );
  const { data } = await asUser.rpc("is_owner");
  return data === true;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "use POST" }, 405);

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );

  if (!(await authorized(req, admin))) return json({ error: "unauthorized" }, 401);

  const results = await Promise.all([
    runProvider(admin, "anthropic", Deno.env.get("ANTHROPIC_ADMIN_KEY"), fetchAnthropic),
    runProvider(admin, "openai", Deno.env.get("OPENAI_ADMIN_KEY"), fetchOpenAI),
  ]);
  return json({ ok: results.every((r) => r.ok), results });
});
