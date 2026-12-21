# `ctx.host.communityRequest` (carried patch `community-request.patch`)

A plugin asks a service on the host of the community the person has
selected, and the app signs the request natively with the person's own key
(NIP-98), so the service knows who is asking. The plugin never sees the key,
the event or the `Authorization` header. Desktop only (macOS and Windows
alike); this is Cone's addition, not upstream's: the text here is what
`docs/plugin-authoring-guide.md` and `docs/managed-plugins.md` would say
beside `host.request` and host access review.

## Services table row

| Service | What | How |
|---------|------|-----|
| `host.communityRequest` (desktop) | An HTTPS request to the selected community's own host, signed as the person | `await ctx.host.communityRequest?.({ path, method?, headers?, body?, timeoutMs?, signal? })` → `{ status, headers, body }`, as `host.request`; needs `host.communityPaths` in the manifest |

## Host access (`manifest.host.communityPaths`)

```json
{ "host": { "communityPaths": ["/views/v1/"] } }
```

```js
const res = await ctx.host.communityRequest({
  path: "/views/v1/profile",          // under a declared prefix; a query string is allowed
  method: "GET",                      // GET or POST only (default GET)
  headers: { accept: "application/json" },
  body: undefined,                    // a string, POST only
  timeoutMs: 15000,                   // 1–180000, default 30000
  signal,                             // stops waiting; a sent request may still arrive
  origin,                             // ctx.relay.snapshot().origin when the plugin read its data
});
// → { status, headers, body }, exactly as host.request returns
```

- **The declaration.** At most 4 prefixes. Each starts with `/views/` and
  ends with `/`, is ASCII `[A-Za-z0-9/_.-]`, at most 256 bytes, with no
  `.` or `..` segment, no `//` and no duplicate. `/views/` is the namespace a
  community host reserves for services meant for plugins: an allowlist, so
  the relay's own API, git and media paths are never reachable this way. A
  manifest that breaks the rule is refused, as a bad `networkOrigins` is.
- **The target** is always the host of the community selected when the call
  is made: its relay address with `wss://` read as `https://`. No selected
  community, or one that is not `https://`, is an error. The plugin names a
  path, never a host. `ctx.host` passes the selection to the native command;
  as with `webhookGateway`, an unsandboxed plugin that calls the native
  command itself could name another `https://` origin (one the build's relay
  policy allows, when it has one; Cone's build has none), but still only
  under its declared prefixes and signed for that exact URL.
- **A community switch mid-flow.** `origin`, when given, is the community the
  plugin means, as `ctx.relay.snapshot().origin` reports it (`wss://` and
  `https://` spellings of one origin are the same). If another community is
  selected at the moment of the call, it rejects with `The selected
  community changed` and sends nothing. Omitted, the call goes to whichever
  community is selected. Pass it (Cone's E-handel plugin always does).
- **The path** is at most 2048 bytes, starts with `/` and lies under a
  declared prefix. Its part before `?` is an allowlist: ASCII letters,
  digits and `/ _ . ~ -`, and `%XX` escapes (two hex digits, either case)
  except `XX` = `00`–`1F`, `25`, `2E`, `2F`, `5C` and `7F`–`FF`. So no `;`
  path parameter, no double encoding (`%25`), no encoded NUL or control
  byte, no encoded dot, slash or backslash, no non-ASCII escape (overlong
  UTF-8 such as `%c0%ae`), and no other raw character. The segment rules
  hold too: no `.` or `..` segment and no `//`. The query, after the first
  `?`, may hold any printable ASCII but `#`. The whole must already be
  percent-encoded: the URL it parses to must spell it back unchanged, so a
  character the URL parser would encode in the query (space, `"`, `<`, `>`,
  `'`) is refused.
- **The request** follows `host.request`'s rules, by the same code: the same
  refused headers, plus, in any case, `authorization` (the app sets it) and
  the headers a server or proxy may read as another method or path:
  `x-http-method-override`, `x-http-method`, `x-method-override`,
  `x-original-url`, `x-rewrite-url`, `forwarded` and any `x-forwarded-*`;
  32 headers and
  8 KiB of them, a 1 MiB body, a 16 MiB UTF-8 response, no redirect followed
  (a 3xx comes back as it is), `Set-Cookie` dropped, the same timeout bounds.
  A GET has no body.
- **Without the grant**, the call rejects (`Community paths are not
  declared`), as `host.request` does for an undeclared origin. Outside the
  desktop app it throws (`Community requests require an installed desktop
  plugin`).

## What the service receives

`Authorization: Nostr <base64 of the signed event's JSON>` (standard base64
with padding), the event:

| Field | Value |
|-------|-------|
| `kind` | `27235` |
| `created_at` | now, in seconds |
| `content` | `""` |
| `tags` | `["u", <the absolute URL as sent>]`, `["method", "GET" or "POST"]`, only when there is a body `["payload", <lowercase hex SHA-256 of the body's UTF-8 bytes>]`, and last `["nonce", <16 random bytes, 32 lowercase hex>]` — in that order, nothing else |
| `pubkey`, `id`, `sig` | the signed-in person's key; a BIP-340 signature over the NIP-01 id |

`u` is `https://<host>` followed by the path and query exactly as the plugin
gave them: the host as the community's address has it, lowercase, with a
port only when it is not 443, and no trailing slash, fragment or other
normalisation added. A service can rebuild it as `https://` + its own
public host + the request target (path and query) it received, and compare
the strings. An empty POST body (`""`) is a body: its `payload` is the hash
of zero bytes. The `nonce` is fresh for every request, so two identical
requests in the same second are two events with different ids: a service
can refuse an id it has seen within its `created_at` window.

## Install and update review

Each declared prefix is shown in the access review, wherever HTTPS origins
are shown, as "Ask your community at `<prefix>`, as you". The declared
prefixes are part of a plugin's host access: an update, managed or not, that
adds, removes or changes `communityPaths` is changed host access, so an
automatic (managed) update waits for the person's review, as one that
changes `networkOrigins` does.
