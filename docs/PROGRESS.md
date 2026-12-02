# Progress

## 2026-12-02 — F0.3

Implemented in the feature branch:
- Next.js App Router scaffold, strict TypeScript, Tailwind, ESLint and Node.js 22 configuration.
- Responsive landing page and public liveness route.
- Vitest health contract test and production HTTP smoke script.
- Modular boundaries and foundational documentation.
- CI definition, environment placeholder and ignore rules.

Verification status at authoring: the local execution environment cannot resolve registry.npmjs.org or github.com; dependency installation and runtime verification could not run locally. GitHub Actions is configured to install, lint, typecheck, test, build and check HTTP responses. Results must be inspected, not assumed.

Outstanding: generate/review/commit package-lock.json from a network-enabled local installation; re-run CI with npm ci; verify Vercel preview. Do not merge until these gates pass. No real credentials or integrations are used.

### CI repair and security boundary
The first CI run failed in npm 10 with an `edgesOut` resolver error; downstream checks were skipped. npm 11 and Vitest 5 are selected to address the known npm/Vitest peer-resolution issue. CI is read-only, does not persist checkout credentials, and does not export files or encode file contents into logs. Run CI once per PR update. Lockfile generation must occur locally and be reviewed through the ordinary Git diff. Verification remains pending until CI completes.
