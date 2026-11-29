# UniQalbi — Project Folder Structure

```
uniqalbi/
├── apps/
│   ├── student_app/
│   │   ├── lib/
│   │   │   ├── main.dart
│   │   │   ├── app.dart
│   │   │   ├── router/
│   │   │   ├── features/          # feature-first (home, food, transport, ...)
│   │   │   └── ...
│   │   ├── android/, ios/, web/, macos/, windows/, linux/
│   │   └── pubspec.yaml
│   ├── admin_dashboard/
│   └── provider_dashboard/
├── packages/
│   ├── core/                      # constants, utils, errors, extensions
│   ├── design_system/             # Liquid Glass theme, widgets, animations
│   ├── shared_models/             # Freezed models + serializers
│   ├── authentication/
│   ├── api_client/                # Dio client + interceptors
│   ├── local_storage/             # Drift DB + secure storage
│   ├── permissions/
│   ├── notifications/
│   ├── university_management/
│   ├── service_management/
│   ├── food_solutions/
│   ├── transportation/
│   ├── accommodation/
│   ├── healthcare/
│   ├── jobs/
│   ├── community/
│   ├── uniqsnap/
│   ├── payments/
│   ├── analytics/
│   └── customer_support/
├── backend/
│   └── cloudflare_workers/
│       ├── src/
│       │   ├── index.ts           # Hono app entry
│       │   ├── middleware/       # auth, rateLimit, cors, appCheck
│       │   ├── routes/           # route modules
│       │   ├── services/         # business logic
│       │   ├── validators/       # zod schemas
│       │   ├── repositories/     # firestore access
│       │   ├── scheduled/        # cron handlers
│       │   ├── security/         # token verify, r2 helpers
│       │   └── tests/
│       ├── wrangler.toml
│       ├── package.json
│       └── tsconfig.json
├── firebase/
│   ├── firestore.rules
│   ├── firestore.indexes.json
│   └── firebase.json
├── docs/
├── scripts/                       # migration, seed, deploy helpers
├── tests/                         # cross-package integration tests
├── .github/
│   └── workflows/                 # ci.yml, deploy.yml, release.yml
├── melos.yaml                     # monorepo management
└── README.md
```

## Conventions

- Feature-first within apps; shared logic in packages.
- Each package: `lib/src/...`, public barrel `lib/<package>.dart`.
- Clean architecture per feature: presentation / application / domain / data / infrastructure.
- No direct Firestore access from Flutter; all via Workers (except realtime listeners where Workers not needed — still rules-enforced).
- Shared models (Freezed) in `shared_models`.
- Design tokens in `design_system`.
