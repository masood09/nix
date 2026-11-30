# Homelab Fleet

The machines, services and accounts this flake declares, and the shared numbering that keeps them from colliding.

## Language

**Allocation**:
One claimed number (a port, a port range, a UID or a GID) bound to one service identity, valid across the whole fleet.
_Avoid_: assignment, reservation, port mapping

**Registry**:
The complete set of Allocations for the fleet, from which uniqueness is judged and the human-readable listing is produced.
_Avoid_: service registry doc, port table, ID table

**Number space**:
One of the two independent sets of numbers Allocations are drawn from: ports, and IDs (a UID and its matching GID share one number). Uniqueness holds within a space, never across them.
_Avoid_: namespace, kind

**Block**:
A contiguous range of one number space that the repo assigns its own numbers from, such as service UIDs from 3000 or app ports in the 89xx range.
_Avoid_: pool, bucket

**Origin**:
Whether an Allocation's number was picked by the repo (assigned, so it must lie in a Block) or dictated from outside it (upstream, such as a protocol's well-known port or an image's built-in UID).
_Avoid_: source, provenance

**Named exception**:
A recorded, reasoned departure from the uniqueness rule: two identities knowingly sharing a number, an ID the system picks at runtime, or a pin an upstream module discards. Never a way to leave a number without an owner.
_Avoid_: waiver, allowlist entry

**Coverage**:
The property that every number a host actually opens or binds is held by some Allocation.
_Avoid_: completeness, discovery
