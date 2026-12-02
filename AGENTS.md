# Contributor and agent instructions

- Read docs/PRODUCT.md, ARCHITECTURE.md, ROADMAP.md, DECISIONS.md and PROGRESS.md before changing scope.
- Use a focused feature branch and reviewable commits; never merge into main without explicit approval.
- Use TypeScript strict mode, npm, App Router and the Node.js runtime. Keep the locked stack unless a blocker and alternative are recorded.
- Keep domain calculations deterministic and provider-independent. Application services coordinate domain logic; infrastructure implements real external dependencies; interface adapters translate inbound requests.
- Prefer a modular monolith. Do not add speculative abstractions, dependencies or unrelated features.
- Validate untrusted inputs with Zod when inputs are introduced. Do not log secrets, personal health data or message contents. Use synthetic fixtures and separate production/test resources.
- Keep .env.example placeholder-only. Never commit environment files, private data, tokens or provider credentials.
- Run npm run lint, npm run typecheck, npm test, npm run build and the production HTTP smoke check. Record actual results and blockers in docs/PROGRESS.md.
- Review lockfile changes and dependency security; use npm ci once the lockfile exists.
- Update documentation and decisions for material changes. Do not mark planned functionality as complete.
