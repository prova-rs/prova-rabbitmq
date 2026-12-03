# Contract

This document states what `prova-rabbitmq` guarantees to the projects that depend on it. It is the
package's spec.

Each normative statement carries a `<!-- claim: id -->` anchor. A proof in `proofs/` names the claims
it proves with `covers`. `prova attest` fails on a claim that no passing proof covers, and `prova
specs backfill` fails on a proof that no claim backs.

## Provisioning

<!-- claim: provisions-a-resource -->
`require("rabbitmq").container(ctx, opts)` starts a RabbitMQ container and returns a table with
three fields: `client`, `url` and `container`.

<!-- claim: ready-when-returned -->
`container` returns a broker that is ready: the first client call a test makes is answered, with no
wait or retry in the test.

Two waits make that true. Prova waits for the AMQP port to open, and the package then retries
listing queues until RabbitMQ's management API, which the client drives, answers. In practice the
management API is up by the time the AMQP port opens, so no proof here can tell the two waits
apart; the second guards a broker that starts its management plugin late.

<!-- claim: host-url -->
`url` is `amqp://guest:guest@127.0.0.1:PORT`, where `PORT` is the host port Docker mapped to the
container's AMQP port 5672. This is the address to hand an application under test that runs on the
host.

<!-- claim: image-options -->
Without options, the package runs `rabbitmq:3-management`. `opts.tag` picks another tag of the
`rabbitmq` image. `opts.image` names a whole image reference, tag included, and replaces the
default.

The client speaks the `rabbitmqadmin` CLI that RabbitMQ 3's `-management` images ship. RabbitMQ 4
images ship `rabbitmqadmin` 2, whose arguments differ, so the package doesn't support them yet: a
RabbitMQ 4 container never becomes ready, and `container` fails with the CLI's error.

Don't pass `opts.image` and `opts.tag` together: when `opts.image` is set, prova ignores `opts.tag`
and pulls the image's `latest` tag.

Teardown is Prova's: the container is tied to `ctx`, and `prova.containerized` removes it when the
fixture's scope ends.

## The client

The client runs `rabbitmqadmin` inside the container, so it needs nothing installed on the host.

<!-- claim: declare-queue -->
`client:declare_queue(name, opts)` creates a queue and returns the client. The queue is transient
unless `opts.durable` is `true`.

<!-- claim: list-queues -->
`client:list_queues()` returns the names of the broker's queues.

<!-- claim: publish-to-queue -->
`client:publish(queue, payload)` publishes `payload` through the default exchange with the queue's
name as the routing key, so the message lands in that queue. It returns the client.

<!-- claim: publish-routing -->
`opts.exchange` publishes through a named exchange instead, and `opts.routing_key` replaces the
queue name as the routing key.

<!-- claim: get-acks -->
`client:get(queue, opts)` takes up to `opts.count` messages from the queue, 1 by default, and
returns their payloads as a list of strings, oldest first. The messages are acknowledged, so they
leave the queue. An empty queue returns an empty list.

<!-- claim: get-requeues -->
With `opts.ack` set to `false`, `client:get` returns the payloads but puts the messages back on the
queue.
