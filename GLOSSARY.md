# Homelab Fleet

The machines, services and accounts this flake declares, and the shared numbering that keeps them from colliding.

## Language

**Allocation**:
One claimed number (a port, a port range, a UID or a GID) bound to one service identity, valid across the whole fleet.
_Avoid_: assignment, reservation, port mapping

**Registry**:
The complete set of Allocations for the fleet, from which uniqueness is judged and the human-readable listing is produced.
_Avoid_: service registry doc, port table, ID table
