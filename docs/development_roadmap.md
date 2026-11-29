# UniQalbi — Development Roadmap

## Milestone 0 — Setup (Week 1)
- Repo, monorepo tooling, CI skeleton, environments, Firebase + Cloudflare provisioning.

## Milestone 1 — Core Foundation (Weeks 2–4)
- Design system, auth, RBAC, university management, student registration, super admin dashboard core, remote config, rules/indexes.

## Milestone 2 — Core Services (Weeks 5–8)
- Food (end-to-end), pricing, collection points, transportation, accommodation, healthcare.

## Milestone 3 — Community & Opportunities (Weeks 9–11)
- Jobs, community, notifications, support, moderation.

## Milestone 4 — UniqSnap (Weeks 12–14)
- Camera, uploads, one-time view, deletion, expiry cleanup, admin controls.

## Milestone 5 — Coming Soon (Week 15)
- Kalbi AI & Drone Delivery pages + waitlists.

## Milestone 6 — Production Readiness (Weeks 16–20)
- Payments (when approved), security testing, performance, migration, analytics, releases.

## Ongoing
- Bug fixes, performance tuning, cost monitoring, feature flags.

## Risk Register
- Payment gateway approval delays → ship cash/COD/bank transfer first.
- Flutter Web performance on low-end → reduced-effects mode, profiling.
- R2 deletion reliability → retry + scheduled cleanup + lifecycle rules.
- Firestore cost → quotas, pagination, aggregated stats.
- Multi-tenant rule complexity → automated rules tests.
