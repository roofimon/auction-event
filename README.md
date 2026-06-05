# Basic4

A Ruby 4 project with two things in it:

1. A small **library module** (`Basic4`) with a CSV report generator, a `Ractor`-based parallel greeter, and a `greet` helper.
2. A **4-step user onboarding web app** built with **Sinatra**, **MongoDB**, and **Vue.js**, themed after Coinbase's visual language.

Requires Ruby `4.0.5` (see `.ruby-version`). Also runs on **JRuby 10.0.5.0**
(Ruby 3.4 compat) — see [Running on JRuby](#running-on-jruby).

> **Microservices migration in progress.** This app is being restructured from a
> modular monolith into per-sub-domain services behind an API gateway (see
> `plan-to-restructure-to-woolly-phoenix.md`). Run the stack and hit
> **`http://localhost:8080`** (the gateway); the monolith answers on `:4567` behind it.
>
> - **Phase 0 (done):** an API **gateway** (`gateway/`) serves the front-end
>   (SPA/`/browse`/`/admin`) and reverse-proxies `/api/*` to the monolith.
> - **Phase 1 (done):** **stateless JWT auth**. Login/signup return a token; the
>   gateway verifies it and forwards trusted `X-User-*` headers (stripping any
>   client-supplied ones). Cookie sessions are gone; the SPA sends a bearer
>   token. `JWT_SECRET` is shared by all services.
> - **Phase 2 (done):** the **Identity service** (`services/identity`, `:4001`) is
>   extracted — it authenticates credentials, issues JWTs, and owns the users
>   store.
> - **Phase 3 (done):** Identity absorbs the whole **user lifecycle** and becomes
>   the **sole users writer with its own DB**. A **NATS** bus (`:4222`) carries
>   domain events; a standalone **events-logger** consumer logs them
>   (`docker compose logs -f events-logger`).
> - **Phase 4 (done):** the auction context is split into **product-auction**
>   (`:4567`, owns products) and **bidding** (`:4003`, owns bids). Bidding
>   validates against a sync read of product state and publishes **`BidPlaced`**;
>   product-auction **subscribes** and folds it into its denormalized current bid
>   (the eventual-consistency showcase), and composes auction-detail bid history
>   from bidding.
> - **Phase 5 (done):** product-auction relocated under `services/`; every
>   service lives in `services/` (or `gateway/`), the repo root holds only the
>   shared kernel, compose, and the legacy utility library. **Migration complete.**

Services: **gateway** `:8080` · **identity** (accounts) `:4001` · **product-auction**
`:4567` · **bidding** `:4003` · **nats** `:4222` · **events-logger** · mongo · minio.
Admins are seeded via `services/identity/bin/create_admin`.

---

## Onboarding flow

Every new account is a **buyer**. Selling is an opt-in **upgrade**.

```
  Buyer:   Signup → Verify email → Shipping address → Done (role=buyer)
  Upgrade: Done buyer → "Become a seller" → Credit score → Done (role=seller)
```

1. **Signup** — email format + uniqueness validated, bcrypt-hashed password. New users start as `role: "buyer"`.
2. **Verify email** — a 6-digit token is generated, stored on the user doc with a 15-minute TTL, and **logged to stdout** (no SMTP). The user submits the code to advance.
3. **Shipping address** — US-style address (line1, optional line2, city, region, postal code, country) for where orders ship. Completing it lands the buyer at `done`.
4. **Done (buyer)** — dashboard with the public catalog (`/browse`) and a **Become a seller** option.

**Become a seller (upgrade):** a done buyer opts in, which re-enters onboarding at the **credit scoring** step (annual income, employment, existing debt, years of credit history → deterministic score in `300..850`). On completion the user's `role` flips to `seller` and the seller dashboard (sell / edit listings) unlocks. Selling endpoints are gated by `require_seller!` (`role == "seller"`).

State lives on the user document (`role` + `step` fields). Each step is guarded server-side so the API can't be skipped or replayed out of order.

### Credit-score formula

`Basic4::CreditScoring.score` is pure and deterministic:

```
base                500
+ income / 1000     capped at +150
+ employment        employed +50 · self_employed +30 · student 0 · unemployed −50
+ history_years × 5 capped at +75
− DTI penalty       debt/income > 0.5 → −100 · 0.3..0.5 → −50 · else 0
clamped to          [300, 850]
```

Worked example — income `80_000`, employed, debt `10_000`, 5y history → **655**.

### Auction lifecycle

A listing is created as a **draft**, **started** manually by the seller, and later
**stopped** manually by the seller:

```
  create → draft → (seller Start) → live → (seller Stop) → ended
```

- **draft** — editable; visible to the seller in "My auctions" and tagged `draft` on `/browse`.
- **Start** (`POST /api/products/:id/start`) flips it to **live** and records `started_at` and `ends_at` (= `started_at` + `duration_days`). `ends_at` is informational — there is no automatic close.
- Once **live**, the listing is **locked**: `PUT /api/products/:id` returns `422` (drafts only). Starting an already-live auction also returns `422`.
- **Stop** (`POST /api/products/:id/stop`) flips **live → ended**, records `ended_at`, and closes bidding (further bids return `422`). The outcome is shown from the highest bid — "Sold for $X to &lt;bidder&gt;", or "Ended — no bids".

`/browse` lists everything (draft / live / ended), each tagged with its status.

### Bidding

Any **signed-in** user can bid on a **live** auction from `/browse` (the page prompts
sign-in if you're logged out). Rules (`POST /api/products/:id/bid` with `{ amount_cents }`):

- the auction must be `live` and not past its `ends_at` (else `422`);
- you can't bid on **your own** listing (`422`);
- the **first** bid must be ≥ the starting price; each **later** bid must strictly exceed the
  current highest (no fixed increment).

The highest bid is denormalized on the product (`current_bid_cents`, `bid_count`,
`highest_bidder_id`); each bid is also recorded in a `bids` collection. Clicking an auction
on `/browse` opens a **detail view** with the full description, image, and the complete
**bid history** (newest-first, each bid showing the bidder's name — your own shown as
"You"); bidding happens there. There's no settlement/checkout step yet.

### Admin (back office)

A third role, `admin`, exists for back-office oversight and is **restricted to
closed auctions only** — admins never see drafts or live listings. Admins are
created out-of-band (there is no admin signup; see [CLI utilities](#cli-utilities)),
then sign in through the normal `/app` login. Their dashboard links to the
read-only console at **`/admin`**, which lists every **ended** auction across all
sellers (newest-closed first) and opens each one's detail + full bid history.

The data comes from `GET /api/admin/auctions`, gated by `require_admin!`
(`role == "admin"`, else `403`); the page itself gates on `/api/me` and shows an
"administrators only" notice to anyone else.

---

## Run with Docker Compose

The `app` image is **JRuby-backed** (`jruby:10.0.5.0-jre`). First boot is
~5–10 s slower than MRI; steady-state throughput is higher (JVM JIT, true
threaded Puma).

```bash
cp .env.example .env          # edit SESSION_SECRET (must be ≥64 chars)
docker compose up --build
```

Open <http://localhost:4567>. To read the verification token during signup:

```bash
docker compose logs -f app | grep "verification token"
```

State persists in the named `mongo_data` volume across restarts.

## Run locally

Requires a running MongoDB on `mongodb://localhost:27017`.

```bash
bundle install
bundle exec rackup -p 4567    # or: rake server
```

### Running on JRuby

The Sinatra app runs under JRuby 10.0.5.0 (Ruby 3.4 compat) on the JVM. MRI
remains the default; JRuby is opt-in via `RBENV_VERSION`. JRuby 10.1.x is
**not** supported — `bson-5.2.0-java` crashes on its newer
`RubyFixnum` internals.

```bash
rbenv install jruby-10.0.5.0          # one-off
RBENV_VERSION=jruby-10.0.5.0 bundle install
RBENV_VERSION=jruby-10.0.5.0 bundle exec rake test
RBENV_VERSION=jruby-10.0.5.0 bundle exec rackup -p 4567
```

The two `Basic4.parallel_greet` tests skip under JRuby because `Ractor`
isn't implemented — `parallel_greet` is library code, not used by the API.

---

## HTTP API

| Method | Path                               | Auth    | Body                                            |
|--------|------------------------------------|---------|-------------------------------------------------|
| POST   | `/api/check-existing`              | none    | `{ email }` → `{ exists: Boolean }`             |
| POST   | `/api/signup`                      | none    | `{ email, password, name }`                     |
| POST   | `/api/onboarding/verify-email`     | session | `{ token }`                                     |
| POST   | `/api/onboarding/resend-token`     | session | —                                               |
| POST   | `/api/onboarding/shipping-address` | session | `{ line1, line2?, city, region, postal_code, country }` |
| POST   | `/api/onboarding/become-seller`    | session | — (done buyer → credit-scoring step)            |
| POST   | `/api/onboarding/credit-score`     | session | `{ income, employment, debt, history_years }` → flips role to `seller` |
| GET    | `/browse`                          | none    | public storefront page (HTML)                   |
| GET    | `/api/products`                    | none    | — → all listings, newest-first                  |
| GET    | `/api/products/:id`                | none    | — → `{ product, bids[] }` (bids newest-first)   |
| POST   | `/api/products`                    | seller  | `{ title, description, category, starting_price_cents, duration_days, images[] }` |
| PUT    | `/api/products/:id`                | seller  | same as POST (owner only; draft only)           |
| POST   | `/api/products/:id/start`          | seller  | — (owner only; draft → live)                    |
| POST   | `/api/products/:id/stop`           | seller  | — (owner only; live → ended)                    |
| POST   | `/api/products/:id/bid`            | session | `{ amount_cents }` (not own; live; beats current) |
| POST   | `/api/products/images`             | seller  | multipart `file` → `{ url }` (MinIO)            |
| GET    | `/api/products/mine`               | seller  | — → caller's own listings                       |
| GET    | `/admin`                           | none    | admin console page (HTML; gates on `/api/me`)   |
| GET    | `/api/admin/auctions`              | admin   | — → closed (ended) auctions only, newest-first  |
| GET    | `/api/me`                          | session | —                                               |
| POST   | `/api/signout`                     | session | —                                               |
| GET    | `/api/health`                      | none    | —                                               |

All responses are JSON. Validation failures return `422` with `{ error, field }`. Signup/login (and every endpoint that returns a user) include a fresh `token` (JWT); the client sends it as `Authorization: Bearer <token>`. The gateway verifies it and forwards `X-User-Id`/`X-User-Role`/`X-User-Step` to the backend. **Auth column:** `session` = a valid token is present (`401` otherwise); `seller` = token **and** `role == "seller"` (`403` otherwise, via `require_seller!`); `admin` = token **and** `role == "admin"` (`403` otherwise, via `require_admin!`).

---

## Architecture (microservices)

The app is a **monorepo of small Ruby/Sinatra services** behind an API gateway,
wired together with `docker compose`. Each service keeps the original
**hexagonal** shape internally (application use-cases, ports, infrastructure
adapters, a `Container` composition root) and owns its own data.

```
.
├── gateway/                 API gateway / BFF (:8080)
│   ├── app.rb               serves the SPA/browse/admin static; reverse-proxies /api/*
│   │                        by path (auth→identity, bid→bidding, rest→product-auction);
│   │                        validates the JWT and forwards trusted X-User-* headers
│   ├── lib/jwt.rb           vendored kernel JWT (verify)
│   └── public/ views/       the Vue 3 SPA + storefront + admin console
├── services/
│   ├── identity/            Accounts service (:4001, DB basic4_identity)
│   │   ├── owns the users store; signup, check-existing, onboarding,
│   │   │ credit-scoring, login, profile, password; ISSUES the JWT;
│   │   │ publishes user-lifecycle events
│   │   ├── lib/basic4/{shared,register,check_existing,verify_token,
│   │   │                buyer_onboarding,credit_scoring,identity}/
│   │   └── bin/create_admin seed/promote a back-office admin
│   ├── product-auction/     Products service (:4567, DB basic4_auction)
│   │   ├── list/edit/start/stop/browse/mine/admin + image upload (MinIO)
│   │   ├── composes auction detail (product + bids) from bidding over HTTP
│   │   ├── lib/bid_subscriber.rb  consumes BidPlaced → ApplyBid (read-model)
│   │   └── lib/basic4/{shared,product_auction}/
│   ├── bidding/             Bidding service (:4003, DB basic4_bidding)
│   │   ├── owns the bids store + bid rules; validates against a read of
│   │   │ product state; publishes BidPlaced
│   │   └── lib/basic4/{shared,bidding}/
│   └── events-logger/       standalone NATS consumer — logs every basic4.* event
├── shared/                  basic4_kernel path gem — Result, JWT, events publisher
│                            (vendored into each service whose Docker context excludes it)
├── docker-compose.yml       gateway · identity · product-auction · bidding ·
│                            nats · events-logger · mongo · minio
├── lib/basic4.rb  bin/      legacy utility library (greet / parallel_greet / report)
└── test/test_basic4.rb      ↳ its test (root `rake test`)
```

**Communication.** Synchronous REST where a decision needs another service's
current state (bidding → product-auction to validate a bid; product-auction →
bidding to compose bid history). Asynchronous **events over NATS** for fan-out
and eventual consistency — the headline example: bidding publishes `BidPlaced`,
product-auction subscribes and folds it into the product's denormalized current
bid. `events-logger` logs the whole stream.

**Auth.** Identity issues a stateless HS256 JWT (claims: `sub`, `role`, `step`,
`email`, `name`). The gateway verifies it, strips any client-supplied identity
headers, and forwards `X-User-Id/Role/Step/Name`. Services trust those headers;
`JWT_SECRET` is shared.

---

## Tests

Each service has its own suite (`rack-test` against a live MongoDB, auto-skipping
when Mongo is unreachable). The kernel and the legacy library are tested at their
own roots.

```bash
(cd services/identity        && bundle exec rake test)
(cd services/product-auction && bundle exec rake test)
(cd services/bidding         && bundle exec rake test)
(cd gateway                  && bundle exec rake test)
(cd shared && ruby -Ilib -Itest test/test_jwt.rb)   # kernel JWT
rake test                                            # legacy library
```

---

## CLI utilities

**Seed a back-office admin** (admins are users, so this lives with Identity):

```bash
cd services/identity
ADMIN_EMAIL=ops@basic4.test ADMIN_PASSWORD=supersecret MONGO_DB=basic4_identity bin/create_admin
bin/create_admin ops@basic4.test supersecret "Ops Team"   # positional form
```

It creates the admin (or, if the email already exists, promotes that user to
`admin` without touching their password). Honors `MONGO_URL` / `MONGO_DB`. Then
sign in at `/app` and open `/admin`.

The legacy utility library at the repo root ships `bin/basic4` (`ruby bin/basic4
"Ruby"` → `Hello, Ruby!`) and `bin/basic4-report input.csv out.txt` (a score
report from a `name,email,score` CSV) — unrelated to the marketplace.
