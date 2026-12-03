-- Self-test for prova-rabbitmq: provision RabbitMQ, then prove each claim in docs/design/contract.md
-- through the docker-exec client, the way a consumer uses it. Requires docker; skips otherwise.
--
-- Each proof names the claims it proves with `covers`, so `prova attest` can check that every claim
-- was proven and `prova specs backfill` that every proof is backed by a claim.

local rabbitmq = require("rabbitmq")
local C = "docs/design/contract.md#"
local DOCKER = { "docker" }

local mq = prova.fixture("rabbitmq", Scope.File, function(ctx)
  return rabbitmq.container(ctx)
end)

-- The queue's durability, read straight from the broker rather than through the client under test.
local function durable(container, queue)
  for _, row in ipairs(prova.parse.table(container:run({
    "rabbitmqadmin", "list", "queues", "name", "durable", "-f", "tsv",
  }))) do
    if row.name == queue then return row.durable end
  end
end

prova.test("container returns a client, a url and the container, ready to answer", {
  requires = DOCKER,
  covers = { C .. "provisions-a-resource", C .. "ready-when-returned" },
}, function(t)
  local r = t:use(mq)
  t:expect(type(r.client)):equals("table")
  t:expect(type(r.url)):equals("string")
  t:expect(r.container):never():is_nil()
  -- The first call after container() returns, with no wait or retry of our own.
  t:expect(type(r.client:list_queues())):equals("table")
end)

prova.test("the url is guest's AMQP address on the host's mapped port", {
  requires = DOCKER,
  covers = { C .. "host-url" },
}, function(t)
  local r = t:use(mq)
  local port = r.url:match("^amqp://guest:guest@127%.0%.0%.1:(%d+)$")
  t:expect(port, "url is amqp://guest:guest@127.0.0.1:PORT"):never():is_nil()
  t:expect(tonumber(port)):equals(tonumber(r.container:host_port(5672)))
end)

prova.test("declare_queue creates a transient queue, or a durable one, and list_queues names them", {
  requires = DOCKER,
  covers = { C .. "declare-queue", C .. "list-queues" },
}, function(t)
  local r = t:use(mq)
  t:expect(r.client:declare_queue("transient-q")):equals(r.client)
  r.client:declare_queue("durable-q", { durable = true })

  local names = {}
  for _, n in ipairs(r.client:list_queues()) do names[n] = true end
  t:expect(names["transient-q"]):is_true()
  t:expect(names["durable-q"]):is_true()
  t:expect(names["never-declared"]):is_nil()

  t:expect(durable(r.container, "transient-q")):equals("False")
  t:expect(durable(r.container, "durable-q")):equals("True")
end)

prova.test("publish lands in the named queue, and get takes the oldest first and acks", {
  requires = DOCKER,
  covers = { C .. "publish-to-queue", C .. "get-acks" },
}, function(t)
  local c = t:use(mq).client
  c:declare_queue("orders")
  t:expect(c:publish("orders", "first")):equals(c)
  c:publish("orders", "second")
  c:publish("orders", "third")

  local one = c:get("orders")
  t:expect(#one, "count defaults to 1"):equals(1)
  t:expect(one[1]):equals("first")

  local rest = c:get("orders", { count = 5 })
  t:expect(#rest):equals(2)
  t:expect(rest[1]):equals("second")
  t:expect(rest[2]):equals("third")

  t:expect(#c:get("orders"), "acked messages left the queue"):equals(0)
end)

prova.test("get with ack = false puts the messages back", {
  requires = DOCKER,
  covers = { C .. "get-requeues" },
}, function(t)
  local c = t:use(mq).client
  c:declare_queue("peek")
  c:publish("peek", "kept")

  t:expect(c:get("peek", { ack = false })[1]):equals("kept")
  t:expect(c:get("peek")[1], "the message was requeued"):equals("kept")
  t:expect(#c:get("peek")):equals(0)
end)

prova.test("publish routes through a named exchange with its own routing key", {
  requires = DOCKER,
  covers = { C .. "publish-routing" },
}, function(t)
  local r = t:use(mq)
  local c = r.client
  c:declare_queue("routed")
  r.container:run({ "rabbitmqadmin", "declare", "exchange", "name=events", "type=direct" })
  r.container:run({
    "rabbitmqadmin", "declare", "binding", "source=events", "destination=routed", "routing_key=order.placed",
  })

  -- The queue argument isn't a queue here: the exchange and routing key decide where it lands.
  c:publish("unused", "via-exchange", { exchange = "events", routing_key = "order.placed" })
  t:expect(c:get("routed")[1]):equals("via-exchange")

  -- A routing key alone, through the default exchange, names the queue.
  c:publish("unused", "via-key", { routing_key = "routed" })
  t:expect(c:get("routed")[1]):equals("via-key")
end)

prova.test("the default is rabbitmq:3-management; opts.tag and opts.image choose another", {
  requires = DOCKER,
  covers = { C .. "image-options" },
}, function(t)
  local function version(r)
    return r.container:run({ "rabbitmqctl", "version" })
  end
  t:expect(version(t:use(mq))):matches("^3%.13%.")

  local by_tag = rabbitmq.container(t, { tag = "3.12-management" })
  t:expect(version(by_tag)):matches("^3%.12%.")
  t:expect(type(by_tag.client:list_queues())):equals("table")

  local by_image = rabbitmq.container(t, { image = "rabbitmq:3.12-management" })
  t:expect(version(by_image)):matches("^3%.12%.")
end)
