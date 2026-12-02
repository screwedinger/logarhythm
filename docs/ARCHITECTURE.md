# Architecture

## Locked target stack
TypeScript strict, Next.js App Router on Node.js, React, Tailwind CSS, shadcn/ui, Vercel, Supabase PostgreSQL and Auth, Drizzle ORM, private Cloudflare R2, grammY Telegram webhooks, Gemini behind a replaceable provider interface, Supabase Cron, Zod, Recharts, Vitest and Playwright.

Only Next.js, React, Tailwind, TypeScript, ESLint and Vitest tooling are installed in F0.3. All other integrations and shadcn components are deferred until a real feature needs them.

## Modular monolith
- src/domain: pure business rules, nutrition/analytics computations and invariants; no provider/framework dependencies.
- src/application: use cases, orchestration and ports introduced when actually required; depends on domain.
- src/infrastructure: implementations of persistence, private storage and provider adapters; depends on domain/application contracts.
- src/interfaces: reusable inbound adapter mapping and validation, when needed.
- src/app: Next.js routing, rendering and composition root; thin entry points may call application services and wire infrastructure.

Dependencies point inward. Domain and application code must not import Next.js routes or concrete infrastructure. No DI container or placeholder provider implementations are introduced.

## Privacy and boundaries
Use separate production and test provider resources, least-privilege credentials, per-user authorization and row-level security when persistence is introduced. Store images privately with scoped access; no public buckets for health records. Validate all inputs and avoid logging personal content. AI remains optional and cannot become the source of truth for nutrition.

## Health endpoint
GET /api/health is process liveness only. HTTP 200 with status ok and no-store. It never exposes environment, dependency, version, database or secret information. It is not a readiness or dependency diagnostic.

## Deployment
One Next.js application on Vercel; Node.js 22.x local/CI/hosting. Preview and production must remain separate as integrations are added.
