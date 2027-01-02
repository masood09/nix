# Homelab Fleet

The machines, services and accounts this flake declares, and the shared numbering that keeps them from colliding.

## Language

**Allocation**:
One claimed number (a port, a port range, a UID or a GID) bound to one service identity, valid across the whole fleet.
_Avoid_: assignment, reservation, port mapping

**Service identity**:
The named owner of a set of Allocations: one service, or one human account, carrying the same numbers on every host it runs on. A second instance needing different numbers is a different identity.
_Avoid_: service, app

**Claimant**:
Whatever a Registry check failure names as being behind a number: usually the path of one entry (`actual.ports.http`), and for some failures a reserved name in NixOS's `ids` table, or a Named exception and the Service identities it lists. Not another word for Service identity.

**Registry**:
The complete set of Allocations for the fleet, from which uniqueness is judged and the human-readable listing is produced.
_Avoid_: service registry doc, port table, ID table

**Number space**:
One of the two independent sets of numbers Allocations are drawn from: ports, and IDs (a UID and its matching GID share one number). Uniqueness holds within a space, never across them.
_Avoid_: namespace, kind

**Block**:
A contiguous range of one number space that the repo assigns its own numbers from, such as service UIDs from 3000 or app ports in the 89xx range.
_Avoid_: pool, bucket

**Dynamic range**:
The part of the ID space from which the system hands out numbers at runtime to accounts that pin none. Numbers there belong to no Allocation, and the repo never assigns from it.
_Avoid_: dynamic block, free range

**Origin**:
Whether the repo drew an Allocation's number from a Block (assigned, so it must lie in one) or not (upstream). Upstream numbers are mostly dictated from outside the repo, such as a protocol's well-known port or an image's built-in UID; the term also covers the few long-standing numbers the repo chose where it has no Block, such as SSH on 22222.
_Avoid_: source, provenance

**Named exception**:
A recorded, reasoned departure from the uniqueness rule, of exactly three kinds: a collision (two identities knowingly sharing a number), a dropped pin (a number an upstream module means to fix but discards, so the system picks one at runtime) or a reserved id (an identity holding a number NixOS reserves for an unused name). Never a way to leave a number without an owner.
_Avoid_: waiver, allowlist entry

**Coverage**:
The property that every number a host actually opens or binds is held by some Allocation.
_Avoid_: completeness, discovery

**Registry-backed option**:
A NixOS option declared through `lib/registry-option.nix`, marked by the description it writes, which names the Service identity its number comes from. Every one is read-only, declares no default, and holds a number that identity holds — including a disabled service's port, user and group options, which are set whether or not the service is on. An option carrying the opening of that description without its full sentence is still Registry-backed and fails the option check, so padding a description is not a way out of it.
_Avoid_: registered option, table option
