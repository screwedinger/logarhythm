# LogaRhythm

A personal nutrition and body-metrics application for Indian home-cooked meals, weighed portions, Telegram logging and a responsive dashboard.

## F0.3 — application bootstrap

This release is a minimal landing page and public process-liveness endpoint. No account, database, nutrition, Telegram, AI, storage or scheduling features are implemented. No credentials are needed.

## Local development

Install Node.js 22.12+ (within 22.x) and npm 11.21.0. From the repository root:

```sh
nvm use
npm install --global npm@11.21.0
npm install
npm run dev
```

Open http://localhost:3000 and http://localhost:3000/api/health. The latter returns HTTP 200 and `{"status":"ok"}` when the process can respond.

## Verification

```sh
npm run lint
npm run typecheck
npm test
npm run build
node scripts/smoke.mjs
```

Use `npm ci` after a reviewed package-lock.json is committed. The initial lockfile is not yet checked in; generate it locally using the documented npm version. Do not merge until the lockfile is committed and CI passes with npm ci.

## Vercel

Import this GitHub repository at https://vercel.com/new after the application branch is ready (or deploy the feature branch as a preview via the Vercel CLI). Choose Next.js, root directory '.', Node.js 22.x and npm; leave build/output settings at framework defaults. No environment variables are required. Keep main as the production branch and do not promote the preview before review. Verify the deployed root and /api/health endpoint. Later, use separate Supabase and other provider resources for preview/test vs production.

## Documentation

- [Product](docs/PRODUCT.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Roadmap](docs/ROADMAP.md)
- [Decisions](docs/DECISIONS.md)
- [Progress](docs/PROGRESS.md)
- [Contributor instructions](AGENTS.md)

Never commit personal data, actual credentials or provider dumps, even in a private repository.
