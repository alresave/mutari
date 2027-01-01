# Mutari

Mutari provides questionnaires and descriptive similarity comparisons for people and teams.
The production web client uses Supabase Auth, Postgres and Edge Functions. Similarity
results are experimental descriptions of answers, not validated predictions of performance,
relationship outcomes or hiring suitability.

## Mutari BCC — planned partition solver

The evaluation roadmap defines a standalone TypeScript/Node team-partition solver with a non-pairwise BCC objective, branch-and-bound, seeded annealing and certified optimality gaps. See the [BCC implementation roadmap and acceptance criteria](ROADMAP.md). The solver is planned separately from the current application; the benchmark targets are not yet achieved results.

## Current application

- Production: https://mutari-iota.vercel.app
- Supabase API contract: [docs/supabase-openapi.yaml](docs/supabase-openapi.yaml)
- Questionnaire: 64 questions in eight blocks; every question must be answered explicitly.
- Person matches: overall and per-block cosine similarities, from −100 to 100. A neutral
  vector cannot be compared and returns a null score.
- Team simulation: average pairwise similarity before and after hypothetically adding a
  candidate, plus candidate-to-member block similarities. No membership is changed.
- Teams, company invitations and administration use the caller's Supabase session and
  database authorization checks.

Relationship outcome simulation is not implemented. The former Go prototype returns fixed
values and must not be presented as a validated model.

## Supabase deployment

Link the intended project before running hosted commands and confirm the CLI target:

```sh
supabase link --project-ref YOUR_PROJECT_REF
supabase db push --remote --dry-run
supabase db push --remote
supabase functions deploy mcp
supabase functions deploy teams
supabase functions deploy admin
```

For a new empty project, use `supabase db push --remote --include-seed`. The question
migration refuses to overwrite questions when old answers or profiles exist; those answers
must be handled explicitly because they refer to different text.

Optional fictional team fixtures for Supabase are in `supabase/seed_demo.sql`.
Apply the optional fixtures only to an explicitly selected demo environment after the
migrations. They create 50 synthetic, non-login Auth users with complete questionnaire
answers, five companies and seven teams. They do not attach an existing administrator
to the demo company. The script aborts if its fixture users or NovaTech company already
exist and does not delete existing data. A permitted account must belong to NovaTech
to view its teams; configure access separately through the normal admin/invitation flow.
The landing page's public demonstration uses `get_public_demo_analysis()`, which returns
aggregated values and candidates from the explicitly marked synthetic fixtures. The demo
seed does not include third-party profile photos.

The browser loads the public URL and publishable key from `src/assets/supabase-config.js`.
Edge Functions read the default named keys from `SUPABASE_PUBLISHABLE_KEYS` and
`SUPABASE_SECRET_KEYS`, supplied by Supabase. Never put a secret key in client code.
Functions have gateway JWT verification disabled because requests use publishable keys;
the functions validate user sessions and database RPCs enforce authorization.

Auth requires email confirmation. Set the production Site URL and allowed redirects in
Supabase Auth, and configure custom SMTP before inviting or registering external users.
The default Supabase SMTP is intended for limited testing with organization members.

## Testing

```sh
npm test
deno check --config supabase/functions/deno.json supabase/functions/mcp/index.ts supabase/functions/teams/index.ts supabase/functions/admin/index.ts
```

`supabase/tests/match_engine.sql` and `supabase/tests/team_simulation.sql` are transaction-
scoped integration checks for a disposable database with migrations and seed applied. They
create temporary fixtures and roll back. Browser and real email delivery tests remain separate.

## Vercel and Go service

The Angular application lives in `src/`. Run `npm ci` and `npm run build` to produce
`dist/mutari-web/browser`, which `vercel.json` serves with SPA route fallback. Previous
`/app/*.html` and `/dating/*.html` links redirect to their Angular equivalents. Apply the public demo analysis migration
before publishing the Angular client; the enhanced demo depends on that RPC.

Third-party dependencies and their licenses are described in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
The production build includes its extracted third-party license notices in the browser output,
and the application footer links to them.

The legacy Go service is maintained separately at https://github.com/alresave/mutari-go.
It uses a different database schema, authentication and API contract and is not the backend
for the production Angular application.
