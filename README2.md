# Basic4 — Architecture (ASCII)

A Vue SPA behind an API gateway, talking to four Ruby/Sinatra services. Each
service owns its own data; they coordinate with synchronous REST where a
decision needs another service's state, and asynchronous events over NATS for
fan-out and eventual consistency.

## 1. Topology & request routing

```
                            +-------------+
                            |   Browser   |   Vue SPA — sends Authorization: Bearer <JWT>
                            +------+------+
                                   | HTTP  :8080
                                   v
        +----------------------------------------------------------+
        |                      gateway  (BFF)                      |
        |  - serves the SPA / /browse / /admin  (static)           |
        |  - validates the JWT, STRIPS any client X-User-*,        |
        |    forwards trusted  X-User-Id / Role / Step / Name      |
        |  - reverse-proxies /api/*  by path                       |
        +----+-----------------------+-----------------------+-----+
             |                       |                       |
   auth / account             bid POST                 everything else
   /api/login                 /api/products            /api/products (GET, sell,
   /api/signup                   /:id/bid               start, stop, mine, images)
   /api/onboarding/*                                   /api/admin/auctions
   /api/profile                                        /api/products/:id (detail)
   /api/password/*
             |                       |                       |
             v                       v                       v
      +------------+          +-----------+          +------------------+
      |  identity  |          |  bidding  |          | product-auction  |
      |   :4001    |          |   :4003   |          |      :4567       |
      |  Accounts  |          |           |          |                  |
      | users, JWT |          | bids,     |          | products, admin, |
      | issuer,    |          | bid rules |          | image upload,    |
      | lifecycle  |          |           |          | bid subscriber   |
      +-----+------+          +-----+-----+          +--------+---------+
            |                       |                         |
            | Mongo                 | Mongo                   | Mongo
            v                       v                         v
     db: basic4_identity     db: basic4_bidding        db: basic4_auction

     (one MongoDB instance :27017, a database per service)
     product-auction also uses MinIO :9000 for product images.
```

## 2. Inter-service communication

```
SYNC (REST, at decision time)
-----------------------------
  bidding  ---- GET /internal/products/:id --------->  product-auction
            (status? seller? starting price? — to validate a bid)

  product-auction  ---- GET /internal/products/:id/bids ---->  bidding
            (compose the auction-detail bid history)


ASYNC (events over NATS :4222)
------------------------------
   identity              product-auction              bidding
  UserRegistered        ProductListedForAuction      BidPlaced
  EmailVerified         AuctionStarted
  ShippingAddressSaved  AuctionStopped
  BecameSeller ...
       |                       |                          |
       |       publish  basic4.<EventName>                |
       +-----------+-----------+--------------+-----------+
                   |                          |
                   v                          v
            +-------------+            (subscribe basic4.BidPlaced)
            | NATS :4222  |                   |
            +------+------+                   |
                   |                          v
       (subscribe basic4.>)           product-auction
                   |                  subscriber -> ApplyBid
                   v                  updates product's denormalized
            events-logger             current bid  ===> EVENTUAL CONSISTENCY
            (logs every event)
```

## 3. Placing a bid — the eventual-consistency showcase

```
  1. Browser  --POST /api/products/:id/bid  (Bearer JWT)-->  gateway
  2. gateway  --(JWT ok; + X-User-Id/Name)------------------>  bidding
  3. bidding  --GET /internal/products/:id----------------->  product-auction   [SYNC]
                 (live? not your own listing? >= price?)
  4. bidding  validates vs its OWN bid store (highest/count), records the Bid
  5. bidding  --publish basic4.BidPlaced------------------->  NATS              [ASYNC]
  6. bidding  --200 { bid }-------------------------------->  gateway --> Browser
  7. NATS  --BidPlaced--> product-auction subscriber --ApplyBid--> current_bid updated
           --BidPlaced--> events-logger (logs it)

  Later: GET /api/products/:id  -> product-auction returns the product AND
         calls bidding for the (already-presented) bid history.
```

## 4. Identity & auth (stateless JWT)

```
  login/signup -> identity issues HS256 JWT
      claims: { sub, role, step, email, name }   secret: JWT_SECRET (shared)

  every request:  Browser -> gateway       (Authorization: Bearer <JWT>)
                  gateway verifies + decodes
                  gateway --> service       (X-User-Id / Role / Step / Name)

  services trust the headers (internal network); they never see the raw token.
  Role/step change (e.g. become-seller) -> a fresh token is returned in the
  response body, so the next request carries the new claims.
```

## 5. Who owns what

```
  service           port    database            owns / responsibility
  ---------------   -----   -----------------   ----------------------------------
  gateway           8080    (none)              edge: static SPA, JWT, routing
  identity          4001    basic4_identity     users, accounts lifecycle, JWT
  product-auction   4567    basic4_auction      products, admin, images, read-model
  bidding           4003    basic4_bidding      bids, bid rules
  events-logger     -       (none)              consumes + logs all events
  nats              4222    -                   message broker
  mongo             27017   -                   one instance, DB per service
  minio             9000    -                   product image storage
```

## 6. Repo layout

```
  gateway/                  the BFF + the Vue SPA (public/, views/)
  services/
    identity/               Accounts service (+ bin/create_admin)
    product-auction/        Products service (+ lib/bid_subscriber.rb)
    bidding/                Bidding service
    events-logger/          standalone NATS consumer
  shared/                   basic4_kernel gem: Result, JWT, events publisher
                            (vendored into each service's lib/ for Docker)
  docker-compose.yml        wires all 8 containers
  lib/ bin/ test/           legacy utility library (unrelated to the marketplace)
```

See `README.md` for run instructions and the phase-by-phase migration history.
```
docker compose up -d --build      # then open http://localhost:8080
```
