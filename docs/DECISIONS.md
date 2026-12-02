# Architectural decisions

## ADR-001 — Modular monolith (accepted)
Use a single Next.js application with inward-facing domain and application boundaries. Avoid distributed services and unused abstractions.

## ADR-002 — Deterministic nutrition (accepted)
Domain logic is independent of infrastructure and AI. Gemini may later assist input interpretation through a replaceable interface, never silently override deterministic calculations.

## ADR-003 — Runtime and toolchain (accepted)
Node.js 22.12+ within 22.x, npm 11.21.0, stable Next.js 16.x, React 19.x, Tailwind 4.x, strict TypeScript, ESLint flat config and Vitest 5.1.2. Next.js lint is run via ESLint CLI; no remote fonts or build-time network fetches. Direct core versions are pinned; review and commit the generated npm lockfile before merging.

## ADR-004 — Liveness and scope (accepted)
Expose only a public minimal process-liveness response. Defer all external providers, shadcn components and Playwright until a real feature requires them. The production HTTP check uses Node fetch rather than a browser dependency.

## ADR-005 — Environment separation (accepted)
No secrets in F0.3. Future preview/test resources must not access production health data. Keep environment configuration documented, and use private storage and least privilege.

## ADR-006 — Repository initialization (accepted for bootstrap)
The remote repository had no commits or branches. A minimal README baseline on main was necessary to establish a review target; application changes are isolated on feat/project-bootstrap. Main must not be merged automatically.
