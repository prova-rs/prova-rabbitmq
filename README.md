# prova-rabbitmq

A [RabbitMQ](https://www.rabbitmq.com/) package for [Prova](https://github.com/prova-rs/prova): it
provisions a broker for a test and drives it over `rabbitmqadmin`, with no native code.

Prova bundles no native AMQP client. This package provisions an ephemeral RabbitMQ container and
drives it through `rabbitmqadmin` *inside* the container (a docker-exec client), so there's nothing
to compile and it runs anywhere Docker does. It's built on Prova's `prova.containerized` helper, so
it returns the standard `{ client, url, container }` shape.

## Use it

Declare the package in your `prova.toml` (prova 0.30 or later):

```toml
[dependencies]
rabbitmq = "prova-rs/prova-rabbitmq@v1"   # org/repo shorthand (fetched + pinned + cached)
```

Then in a test:

```lua
local rabbitmq = require("rabbitmq")

local mq = prova.fixture("rabbitmq", Scope.File, function(ctx)
  return rabbitmq.container(ctx)            -- provisions, waits, attaches a client, ties teardown
end)

prova.group("orders", { requires = { "docker" } }, function(g)
  g:test("an order is enqueued", function(t)
    local r = t:use(mq)
    r.client:declare_queue("orders")
    r.client:publish("orders", "order-42")
    t:expect(r.client:get("orders")[1]):equals("order-42")
  end)
end)
```

The typical shape is to hand `r.url` (an `amqp://…` endpoint) to the app under test via its env, let
the app produce/consume, and assert the effect either through the app's API (black-box) or directly
with the client here.

## API

`rabbitmq.container(ctx, opts?)` → `{ client, url, container }`

- `url` — `amqp://guest:guest@127.0.0.1:<port>`, the endpoint for the app under test.
- `container` — the Docker handle (`:host_port`, `:exec`, `:logs`, …).
- `client` — the docker-exec client:
  - `client:declare_queue(name, { durable? })`
  - `client:publish(queue, payload, { exchange?, routing_key? })`
  - `client:get(queue, { count?, ack? })` → list of payload strings
  - `client:list_queues()` → list of queue names

`opts`: `tag` (default `3-management`), `image` (a whole reference such as
`rabbitmq:3.12-management`), and `timeout` (default `90s`), the `prova.containerized` options. Don't
combine `image` and `tag`: prova ignores `tag` when `image` is set. RabbitMQ 4 images aren't
supported yet: they ship `rabbitmqadmin` 2, whose arguments differ.

The full contract is [`docs/design/contract.md`](docs/design/contract.md).

## Requirements

Docker at test time. Gate tests with `requires = { "docker" }` so they skip cleanly where the daemon
is absent (CI without Docker, a locked-down laptop).

## Design

The package's contract lives in [`docs/design/contract.md`](docs/design/contract.md), declared as
Prova's spec source in `prova.toml`. Each normative statement there carries a `<!-- claim: id -->`
anchor, and each proof in `proofs/` names the claims it proves with `covers`. CI fails if a claim
has no passing proof, or a proof has no claim.

## Develop

```bash
prova                        # run proofs/ against ./init.lua (needs Docker)
prova package lint init.lua  # check the namespacing grammar
prova attest                 # every claim proven by a proof that passed in the last run
prova specs backfill         # every proof backed by a claim
```

When you change the API, update the contract first, then the proof that covers the claim, then the
code.

MIT licensed.
