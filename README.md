# TokenRings

A macOS menu bar app that shows how much of each AI model's budget you've
used, as rings in the menu bar and on a slim strip at the right edge of the
screen. Hover a ring to see what you've spent and what's left; pin it to keep
the card open.

Usage comes live from the Anthropic and OpenAI admin APIs, synced into
Supabase every 30 minutes.

```
┌──────────────┐   every 30 min    ┌─────────────────────┐   admin APIs   ┌───────────────┐
│ pg_cron      │ ───────────────▶ │ sync-usage (Edge Fn) │ ─────────────▶ │ Anthropic     │
│ (Supabase)   │  x-sync-secret    │  upserts usage_daily │                │ OpenAI        │
└──────────────┘                   └─────────────────────┘                └───────────────┘
                                             ▲  "Refresh now" (owner's token)
┌──────────────────────────┐   ring_summary()│
│ TokenRings.app (SwiftUI) │ ────────────────┘  polls every 60 s, signed in as the owner
└──────────────────────────┘
```

## Layout

| Path | What it is |
| --- | --- |
| `App/` | Swift package for the menu bar app (SwiftUI, macOS 14+) |
| `supabase/migrations/` | Schema, row level security, cron job |
| `supabase/functions/sync-usage/` | Edge function that pulls usage from the providers |
| `supabase/seed.sql` | Starter rings (Claude Opus / Sonnet / Haiku 5) |
| `scripts/build-app.sh` | Builds and ad-hoc signs `build/TokenRings.app` |

## Set up

1. **Provider keys.** In Supabase → Edge Functions → Secrets, add one or both:
   - `ANTHROPIC_ADMIN_KEY`: a Claude Console Admin API key (`sk-ant-admin…`)
   - `OPENAI_ADMIN_KEY`: an OpenAI admin key (`sk-admin…`)

   A provider without a key is skipped.
2. **Build the app:** `scripts/build-app.sh`, then open `build/TokenRings.app`.
3. **Sign in.** Choose *Create account* the first time. The first account to sign
   in becomes the owner, and nobody else can read anything. After that, turn
   off new sign-ups in Supabase → Authentication → Sign In / Providers.
4. **Budgets.** Settings → Models: name, provider, model ID prefix, budget
   and period. OpenAI rings also need input/output rates, because OpenAI's
   usage API reports tokens but not cost.

To try it without an account: `build/TokenRings.app/Contents/MacOS/TokenRings --demo`.

## Notes

- Anthropic's Usage and Cost Analytics API refreshes within about 4 hours, so
  today's ring can trail real usage. Costs are in USD and converted with the
  rate in Settings → Sidebar.
- Budget periods (day, week, month) are in UTC.
- Building needs only the Command Line Tools. The app uses a small `@Local`
  wrapper instead of `@State`, because the `@State` macro's plugin ships with
  Xcode only.

## Versions

Releases are git tags (`v0.1.0`, …). `scripts/build-app.sh` stamps the latest
tag into the app's version.
