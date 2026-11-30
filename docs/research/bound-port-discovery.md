# Can evaluated config reveal every bound port and allocated UID?

Research for [#146](https://github.com/masood09/nix/issues/146), part of the
Registry map [#145](https://github.com/masood09/nix/issues/145). Measured on
2026-11-30 against commit `5cf130e5` by running `nix eval --impure --json` probes
over `nixosConfigurations.<host>` (and `.config`) for all eleven NixOS hosts and
`darwinConfigurations.work-okta`. Nothing was deployed or decrypted.

## Answer

No single option tree does it. Evaluated config reveals **almost every
allocation**, but through four kinds of source with very different costs:

| Source | Kind | Registry rows recovered |
|---|---|---|
| `users.users.*.uid` / `users.groups.*.gid` | generic | 3/3 human, 21/23 service, 8 of the 11 arr IDs |
| `networking.firewall.*` (global + `interfaces.*`, incl. ranges) | generic | 20/88 port rows |
| `virtualisation.oci-containers.containers.*.ports` | generic | 6/88 |
| Caddy `virtualHosts.*.extraConfig` `reverse_proxy` targets | generic (regex) | 33/88 |
| `homelab.**` options typed `port` (walk of the *options* tree) | generic, but not enable-gated | 44/88 |
| Upstream `services.<enabled>.**port**` options (options-tree walk) | generic, noisy | 16/88 |
| `services.prometheus.exporters.<n>.{enable,port}` | one adapter | 6/88 |
| freeform `settings` / `config` / nixflix / `vpnNamespaces` | per-service adapters | ~15/88 |
| systemd sockets | generic | 0 (no network socket units in the fleet) |
| **nothing** (hardcoded in env strings, binaries, or upstream defaults) | none | ~10/88 |

The union of the generic sources covers roughly 75 of the 88 port rows; adapters
lift that to ~78; about ten rows are only knowable from prose. The generic
sources also surface **bindings the registry does not list** (see "Unregistered
bindings found"), which is the strongest argument for the coverage check.

## Method

Probe expressions applied to each host (kept outside the repo; the shapes are what matter):

- firewall: `allowedTCPPorts`, `allowedUDPPorts`, `allowedTCPPortRanges`,
  `allowedUDPPortRanges`, and the same four under `interfaces.<if>`;
- `users.users.<n>.uid`, `users.groups.<n>.gid`;
- `virtualisation.oci-containers.containers.<n>.{ports,extraOptions}`;
- `services.caddy.virtualHosts.<n>.extraConfig`, scanned for `reverse_proxy <target>`;
- `systemd.sockets.<n>.{listenStreams,listenDatagrams,socketConfig}`;
- `systemd.services.<n>.serviceConfig.DynamicUser`;
- a walk of `options.services.<n>` for every service whose `enable` option is
  visible and true, collecting options whose name matches `*port*`/`*Port*` and
  `isDefined`; the same walk over `options.homelab`.

Row counts compare against the 3 human, 23 service, and 88 port rows of
`docs/service-registry.org` (5 infrastructure, 71 application, 12 arr).

## Source by source

### Firewall (generic, reliable for what it covers)

`networking.firewall.{allowedTCPPorts,allowedUDPPorts,allowed*PortRanges}` and
`networking.firewall.interfaces.<if>.*` evaluate cleanly on every host. They list
only **opened** ports, never loopback listeners, so most 89xx services behind
Caddy are invisible here. Per-interface rules matter: heartbeat opens the arr
backends and llama.cpp on `tailscale0` only, Home Assistant's 5353/21063 on the
LAN NIC only, and DNS on `podman+`. Ranges appear (commrelay's LiveKit
50100-50200 shows up twice, from two modules opening the same range).

`extraCommands` on heartbeat holds only NAT boilerplate; no host uses
`networking.nftables` rulesets, so there are no opaque firewall rules today. A
check should still fail loudly if either becomes non-empty with port numbers in
it, because it cannot parse them.

### `users.users` / `users.groups` (generic, but null means two different things)

`users.users.<n>.uid` and `users.groups.<n>.gid` recover every static ID. A
`null` is ambiguous and must be classified, not ignored:

1. **Auto-allocated system users** (`acme`, `nscd`, `sshd`, `postgres-exporter`,
   `redis-immich`, `searx`, ...): `isSystemUser` without a uid; NixOS picks one
   below 1000 at activation. Not Registry material.
2. **Dropped pins**: nixflix's `users.users.<x> = mkForce {...} // {uid}` and
   `users.groups.media = mkForce {}` erase the declared ID, so
   `qbittorrent`, `navidrome`, `slskd` uids and the `media` gid all evaluate to
   `null` on heartbeat. The registry note says media is gid 169 and
   `modules/services/questarr/default.nix` already works around this by reading
   `config.nixflix.globals.gids.media`. The number that actually exists on disk
   (qBittorrent's 990) lives only in `/var/lib/nixos/uid-map` on the host;
   evaluation cannot see it. These are exactly the "named exceptions" the map
   anticipates.
3. **DynamicUser** services get no entry in `users.users` at all: authentik
   (+ldap, worker, migrate), blocky, livekit, lk-jwt-service, headscale, every
   prometheus exporter, flaresolverr, meilisearch, karakeep-browser, the mentat
   MCP servers and wake-proxy, ixian's controller-wake. Their IDs are ephemeral
   by design; the Registry only needs to know they are dynamic.

Coverage against the registry: all 3 human UIDs on NixOS; **21/23** service
UIDs (babybuddy 3004 and garage 3006 are enabled on no host, so only their
`homelab.services.<x>` option defaults carry the number); arr IDs jellyfin 146,
sonarr 274, radarr 275, prowlarr 293, sabnzbd 38, seerr 262, recyclarr 269 and
the unlisted lidarr 306 evaluate, the rest are null as above.
`config.nixflix.globals.{uids,gids}` (one adapter) recovers the full nixflix
table, including the dropped ones.

UID != GID today for two arr identities: prowlarr 293/287 and seerr 262/250.
The map's "UID always equals GID" rule needs these as exceptions.

**Darwin**: `darwinConfigurations.work-okta.config.users.users."masood.ahmed".uid`
throws ("accessed but has no value defined") because nix-darwin does not manage
the user (`users.knownUsers = []`). The only evaluated source is
`homelab.primaryUser.userId` (1000). The Registry must read that, not
`users.users`, on Darwin.

### OCI containers (generic for mapped ports, blind for host networking)

`virtualisation.oci-containers.containers.<n>.ports` gives
`127.0.0.1:8901:80`-style strings that parse to host IP, host port, and the
container-internal port (Collabora 9980, WOPI 9300, OpenCloud 9200/9205): 6
registry rows. Containers with `--network=host` in `extraOptions` (Home
Assistant 8920, Questarr 8925, LiteLLM 8923) bind ports that the container
declaration does not mention at all; a check can only detect "this container
binds something unknown" and must take the number from the service's
`homelab.services.<x>.listenPort`.

### Caddy upstreams (generic via regex, best single port source)

Every vhost in this fleet is hand-written `extraConfig`; scanning it for
`reverse_proxy (http|https)://HOST:PORT` recovers 33 rows, more than any other
single source, because every loopback-only web app sits behind Caddy. Gaps:

- the eight SSO-fronted arr vhosts proxy to the Authentik outpost
  (`reverse_proxy https://auth.<domain>`), so their real backend port is not in
  Caddy at all;
- commrelay proxies to heartbeat's tailnet address (Synapse 8008, MAS 8910/8911,
  Karakeep 8904): those ports belong to heartbeat's Allocations, not
  commrelay's, so the check must resolve upstream host, not just port;
- it is text parsing of a free-form DSL, so it is a cross-check, not a primary
  declaration.

### `homelab.**` options (generic, but tells you allocations, not bindings)

Walking `options.homelab` for options named `*port*` yields 39 values on every
host (plus `homelab.mcp.*` and the wake proxy on mentat), covering 44 registry
rows. This is the closest thing to today's declaration of intent. Its weakness:
the options exist with defaults on **every** host whether or not the service is
enabled (babybuddy 8903 appears on usul). Turning "allocated" into "bound on
host X" needs each value gated by the nearest enclosing `enable`, which the
`homelab.services.<svc>.enable` convention makes mechanical but not universal
(`homelab.services.matrix.rtc.livekit.ports.*`, `homelab.mcp.*`). The LiveKit
range start is `rtcPortRangeStart`, which a name-based walk only catches if the
pattern includes `*PortRange*`; type-based matching (`types.port`) would be more
robust than name matching.

### Upstream `services.*.port` (generic walk, noisy)

Walking the options tree (not `config`) is required: walking `config.services`
directly aborts evaluation on renamed-option aliases (`services.frp.enable`
throws a non-catchable "Renaming error"). With `visible != false` and
`isDefined` filters, the walk finds 16 registry rows (immich 2283, meilisearch
7700, headscale 8080, lk-jwt 8912, mailarchiver 8913, nightscout 8914,
llama-cpp 8921, open-webui 8924, prometheus 9090, karakeep browser 9222,
flaresolverr 8191, qbittorrent 8282, caddy 80/443, openssh 22222,
immich.database.port 5432). False positives come from defaulted options of
disabled sub-features: `prometheus.alertmanager.port` 9093,
`prometheus.sachet.port` 9876, `prometheus.alertmanagerGotify.port` 8080,
`tailscale.derper.{port,stunPort}` 8010/3478, `immich.redis.port` 0. The walk
also stops at submodule-typed options: `services.prometheus.exporters` is one
option, so exporter ports need `config.services.prometheus.exporters.<n>` read
with its own `enable` (one adapter, 6 rows: 9134, 9290, 9633, 9187, 9216, 9115).

Upstream convention is not uniform: `port`, `listenPort`, `webuiPort`,
`httpPort`, `ports` (list), and many services keep the port only in freeform
RFC 42 `settings`, where no option exists to find.

### Per-service adapters (freeform settings and third-party trees)

These evaluate fine on the host that enables them but need a hand-written path
each, and the paths throw on hosts without the service:

- `services.grafana.settings.server.http_port` (3000)
- `services.uptime-kuma.settings.PORT` (3001)
- `services.postgresql.settings.port` (5432)
- `services.matrix-synapse.settings.listeners[].port` (8008, 9092)
- `services.vaultwarden.config.ROCKET_PORT` (8222)
- `services.navidrome.settings.Port`, `services.searx.settings.server.port`
- `nixflix.<arr>.config.hostConfig.port`, `nixflix.jellyfin.network.internalHttpPort`,
  `nixflix.usenetClients.sabnzbd.settings.misc.port`, `nixflix.slskd.settings.*`
- `vpnNamespaces.<ns>.portMappings` (heartbeat `wg`: 50300, 5030, 8282): the only
  place the qBittorrent/slskd netns DNAT is visible
- `services.minecraft-servers.servers.<n>.serverProperties.server-port` (25567 is
  a `let` binding in `modules/services/minecraft/default.nix` fed into it)
- `services.blocky.settings.ports.*` (53, 4000)

### systemd sockets (no yield)

No unit in the fleet is a socket-activated network listener: the only sockets
are nix-daemon, podman, journald-audit, sshd-vsock, and the Minecraft console
FIFOs. `listenStreams` is empty everywhere. Worth supporting generically (it is
cheap) but it recovers nothing today.

### Bindings no option exposes

| Port | Where it actually lives |
|---|---|
| Caddy admin 2019 | Caddy's compiled-in default |
| Immich API/microservices metrics 8081/8082 | env strings in `modules/services/immich/default.nix` |
| Immich ML 3003 | upstream module's environment default |
| Authentik 9000, 9001, 9301 (and 9443 except via Caddy) | `AUTHENTIK_LISTEN__*` env strings in `modules/services/authentik/default.nix` and authentik's defaults |
| node-exporter 9100 | embedded in Alloy's River config, not a NixOS exporter |
| Alloy HTTP 12345 | Alloy's compiled-in default |
| MongoDB 27017 | mongod default; the module has no port option |
| Headscale reservation 8917 | not bound anywhere; exists only in the registry |
| Headscale gRPC 50443 (unregistered) | headscale's default `grpc_listen_addr` |

Env-string ports could be scraped from `systemd.services.<n>.environment` with a
`*_PORT`/`*_ADDR` regex, but that is heuristic. The honest answer is that these
need to be declared in the Registry and passed *into* the service, not discovered.

## Unregistered bindings found

Opened or bound by evaluated config, absent from `docs/service-registry.org`:

- **50300/tcp** on heartbeat: slskd's Soulseek listen port, opened in the firewall
  and DNAT'd via `vpnNamespaces.wg.portMappings`.
- **2049/tcp** on heartbeat: NFSv4 (`machines/heartbeat/_networking.nix`).
- **3389/tcp** on accesscontrolsystem `tailscale0`: Authentik LDAP outpost.
- **41641/udp** on every Tailscale host: `services.tailscale.port`.
- **27031-27037, 27040, 10400-10401** on usul, sonic, ixian: Steam, from
  `programs.steam.{remotePlay,localNetworkGameTransfers}.openFirewall` in
  `modules/nixos/desktop/_gaming.nix`; the numbers are hardcoded in nixpkgs'
  `nixos/modules/programs/steam.nix`, so the firewall list is the only place they surface.
- **5353/udp** on usul: Avahi mDNS (`machines/usul/_printer.nix`).
- lidarr uid 306 (nixflix global) is missing from the registry's arr note.

## Implications for the coverage check

- **Generic, cheap, trustworthy**: firewall lists (global, per-interface, ranges),
  OCI `ports`, `users.users`/`users.groups`, `DynamicUser` detection, and
  `vpnNamespaces.*.portMappings`. These describe the host-visible surface the
  map says Allocations are about.
- **Generic but advisory**: Caddy `reverse_proxy` targets (text), the
  options-tree `*port*` walk (false positives from disabled sub-features).
- **Adapters**: prometheus exporters, freeform `settings` services, nixflix.
- **Undiscoverable**: about ten rows; they must be declared and fed into config,
  which is also the cure (a service that reads its port from the Registry is
  covered by construction).
- A check that requires every firewall-opened port and every OCI host port to
  have an Allocation is sound today with zero false positives on servers; on
  desktops it needs Steam/Avahi entries or exceptions. Loopback listeners cannot
  be checked from evaluation alone; only runtime (`ss -ltnup` on the host, or
  Alloy's metrics) sees them.
- `null` UIDs must be split into auto-allocated system users, DynamicUser, and
  dropped pins; only the last kind is a Registry exception.

## Sources

- This repo at `5cf130e5`: `modules/services/*/options.nix`, `modules/services/arr/default.nix`,
  `modules/services/questarr/default.nix`, `modules/services/immich/default.nix`,
  `modules/services/authentik/default.nix`, `modules/services/minecraft/default.nix`,
  `machines/heartbeat/_networking.nix`, `machines/mentat/_mcp.nix`, `docs/service-registry.org`.
- nixflix at `bd645b77`: `modules/globals.nix` (fixed uid/gid table),
  `modules/default.nix` (`users.groups.media`), `modules/arr-common/mkArrServiceModule.nix`.
- Evaluated config of every host via `nix eval --impure --json` on the flake outputs above.
