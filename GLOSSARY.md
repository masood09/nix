# Homelab Fleet

The machines, services and agent-facing software this flake describes, and the
language shared between them.

## Language

**Host**:
One machine the flake describes — a server, desktop or macOS machine — named by
its flake attribute (`mentat`, `heartbeat`, `work-okta`).
_Avoid_: server (reserved for an **MCP server**), node, box

**Gateway**:
The LiteLLM deployment agents talk to. It authenticates an agent and forwards
both its model calls and its MCP tool calls.
_Avoid_: model router (it routes tool calls too), proxy, AI gateway

**MCP gateway**:
The part of the fleet that runs the **MCP servers** and builds the **Catalog**
from them, including each one's egress rules and hardening.
_Avoid_: mcp wiring, the mcp file

**MCP server**:
The process on a **Host** that answers MCP tool calls for one upstream system.
_Avoid_: component, backend, tool, and "server" when a **Host** is meant

**Endpoint**:
One way an **MCP server** answers the **Gateway**: a path plus the description
and credentials a caller needs. One **MCP server** may expose two **Endpoints**
with different capabilities.
_Avoid_: API, tool, route

**Catalog**:
The set of **Endpoints** the **MCP gateway** publishes for the **Gateway** to
offer to agents.
_Avoid_: registry, server list

**Bundle**:
A named group of **Endpoints** one client is granted as a unit, addressed as a
path segment on the **Gateway**.
_Avoid_: group, scope, profile

**Read-only endpoint**:
An **Endpoint** whose tools cannot change the system it acts on.
_Avoid_: safe endpoint, low-privilege endpoint

**Writable endpoint**:
An **Endpoint** that can change the system it acts on, and therefore may only
reach an agent through a client that asked for it by name.
_Avoid_: admin endpoint (it is a capability, not a name), dangerous endpoint

**Egress rule**:
What a process is allowed to reach, set on its own unit (`IPAddressAllow`,
`IPAddressDeny`), separate from the host's firewall and from the vhosts that
publish it.
_Avoid_: firewall rule, network policy, egress policy

**Registry**:
The fleet's single table of allocations — every **Port**, **Service ID** and
domain prefix — so a number is assigned once and cannot collide with itself. The
Registry is `modules/shared/registry.nix`, read by the modules as `homelab.registry`.
_Avoid_: port list; `docs/service-registry.org` (that document is the generated
view of the **Registry**)

**Port**:
A number a service listens on, allocated in the **Registry** and named for the
slot it fills (`web`, `api`, `loopback`) rather than by its value.
_Avoid_: socket, listener

**Service ID**:
The user and group numbers a service runs as, allocated in the **Registry** so
nothing on any **Host** collides with them.
_Avoid_: UID, GID, account number

**Reservation**:
An entry in the **Registry** owned outside this repo — a third-party package's
own numbers, or a port infrastructure holds — recorded so nothing new may claim
it.
_Avoid_: taken port, legacy number

**Fleet fact**:
A claim true of every **Host**, such as a **Port** or **Service ID**, and
therefore at home in the **Registry**.
_Avoid_: global setting, shared value

**Host fact**:
A claim true of one **Host**, such as its address on a VLAN, and therefore at
home in that machine's own files even when another machine reads it.
_Avoid_: local hack, exception

**Snapshot**:
A committed record of what an evaluated **Host** produces, compared against
later evaluations so an unintended change fails.
_Avoid_: golden file, expected output
