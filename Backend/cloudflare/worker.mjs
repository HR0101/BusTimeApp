const schemaVersion = 1;
const routeIds = new Set([
  "mansion-station", "mansion-yokado", "station-mansion", "station-yokado", "yokado-mansion",
]);
const securityHeaders = {
  "Content-Type": "application/json; charset=utf-8",
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "no-referrer",
  "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
  "Strict-Transport-Security": "max-age=31536000",
};

function error(status, detail, extraHeaders = {}) {
  return Response.json({ detail }, {
    status, headers: { ...securityHeaders, "Cache-Control": "no-store", ...extraHeaders },
  });
}

function tooManyRequests() {
  return error(429, "Too many requests. Try again later.", { "Retry-After": "60" });
}

class DatabaseLimitExceeded extends Error {}

async function allowDatabaseRead(env) {
  const { success } = await env.DATABASE_LIMITER.limit({ key: "database-reads" });
  if (!success) throw new DatabaseLimitExceeded();
}

async function reply(payload) {
  const body = JSON.stringify(payload);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body));
  const etag = `"${Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("")}"`;
  return new Response(body, {
    headers: { ...securityHeaders, "Cache-Control": "public, max-age=600", ETag: etag },
  });
}

// The key excludes caller headers and unvalidated parameters. Store a complete
// response so conditional requests and HEAD cannot poison the cached body.
async function cached(url, ctx, load) {
  const cacheURL = new URL(url);
  // Entries from before source_revised_on omit the new response field.
  cacheURL.pathname = "/__timetable_cache/v4" + cacheURL.pathname;
  const key = new Request(cacheURL, { method: "GET" });
  let response = await caches.default.match(key).catch(() => undefined);
  const hit = response !== undefined;
  if (!response) {
    response = await load();
    if (response.status === 200) {
      ctx.waitUntil(caches.default.put(key, response.clone()).catch(() => {}));
    }
  }
  const result = new Response(response.body, response);
  result.headers.set("X-Timetable-Cache", hit ? "HIT" : "MISS");
  return result;
}

async function currentTimetable(url, env, ctx, routeId) {
  const fullURL = new URL(`/api/v1/timetables/${routeId}`, url);
  return cached(fullURL, ctx, async () => {
    await allowDatabaseRead(env);
    const route = await env.DB.prepare("SELECT * FROM current_timetables WHERE route_id = ?")
      .bind(routeId).first();
    if (!route) return error(404, "Unknown route");
    return reply({
      schema_version: schemaVersion,
      route_id: route.route_id,
      route_name: route.route_name,
      version: route.version,
      updated_at: route.updated_at,
      source_revised_on: route.source_revised_on ?? null,
      schedules: JSON.parse(route.schedules),
      buses: JSON.parse(route.buses),
    });
  });
}

async function timetableChanges(url, env, ctx, routeId, since) {
  const current = await currentTimetable(url, env, ctx, routeId);
  if (current.status !== 200) return current;
  const { buses, ...snapshot } = await current.json();
  if (since > snapshot.version) return error(422, "Version unavailable. Fetch the full timetable.");
  if (since === 0) return reply({ ...snapshot, upserts: buses, deleted_ids: [] });
  if (since === snapshot.version) return reply({ ...snapshot, upserts: [], deleted_ids: [] });

  await allowDatabaseRead(env);
  const previous = await env.DB.prepare("SELECT buses FROM timetable_revisions WHERE route_id = ? AND version = ?")
    .bind(routeId, since).first();
  if (!previous) return error(422, "Version unavailable. Fetch the full timetable.");
  const oldBuses = new Map(JSON.parse(previous.buses).map(bus => [bus.id, JSON.stringify(bus)]));
  const currentIds = new Set(buses.map(bus => bus.id));
  return reply({
    ...snapshot,
    upserts: buses.filter(bus => oldBuses.get(bus.id) !== JSON.stringify(bus)),
    deleted_ids: [...oldBuses.keys()].filter(id => !currentIds.has(id)),
  });
}

async function serve(url, env, ctx, match, since) {
  switch (url.pathname) {
    case "/health":
      // Liveness only. Timetable readiness can be checked through /api/v1/routes.
      return Response.json({ status: "ok", schema_version: schemaVersion }, {
        headers: { ...securityHeaders, "Cache-Control": "no-store" },
      });
    case "/api/v1/routes":
      return cached(url, ctx, async () => {
        await allowDatabaseRead(env);
        const { results: routes } = await env.DB.prepare(
          "SELECT route_id AS id, route_name AS name, origin_stop_id, destination_stop_id, version, updated_at, source_revised_on " +
          "FROM current_timetables ORDER BY route_id",
        ).all();
        if (routes.length === 0) return error(503, "Timetable data has not been published");
        return reply({ schema_version: schemaVersion, routes });
      });
    case "/api/v1/stops":
      return cached(url, ctx, async () => {
        await allowDatabaseRead(env);
        const { results: stops } = await env.DB.prepare(
          "SELECT id, name, latitude, longitude FROM stops ORDER BY id",
        ).all();
        return reply({ stops });
      });
    default:
      if (match[2]) {
        return cached(url, ctx, () => timetableChanges(url, env, ctx, match[1], since));
      }
      return currentTimetable(url, env, ctx, match[1]);
  }
}

export default {
  async fetch(request, env, ctx) {
    try {
      // Missing or unavailable rate-limit bindings fail closed before any DB read.
      if (!env.REQUEST_LIMITER || !env.DATABASE_LIMITER) {
        return error(503, "Service temporarily unavailable");
      }
      // Cloudflare sets CF-Connecting-IP at ingress. Do not use caller-supplied
      // X-Forwarded-For as an identity or accept an API key embedded in the app.
      const client = request.headers.get("CF-Connecting-IP") || "unknown";
      const { success } = await env.REQUEST_LIMITER.limit({ key: client });
      if (!success) return tooManyRequests();
      if (request.method !== "GET" && request.method !== "HEAD") {
        return error(405, "Read-only timetable API", { Allow: "GET, HEAD" });
      }
      if (request.url.length > 2048) return error(414, "URL too long");
      if ((request.headers.get("If-None-Match") || "").length > 2048) {
        return error(431, "Request headers too large");
      }
      const url = new URL(request.url);
      if (url.protocol !== "https:" && !["localhost", "127.0.0.1", "[::1]"].includes(url.hostname)) {
        url.protocol = "https:";
        return new Response(null, { status: 308, headers: { ...securityHeaders, Location: url.href } });
      }
      const match = url.pathname.match(/^\/api\/v1\/timetables\/([a-z0-9-]{1,80})(\/changes)?$/);
      const fixed = ["/health", "/api/v1/routes", "/api/v1/stops"].includes(url.pathname);
      if (!fixed && (!match || !routeIds.has(match[1]))) return error(404, "Not found");
      const changes = Boolean(match?.[2]);
      const parameters = [...url.searchParams.keys()];
      if (parameters.length !== (changes ? 1 : 0) ||
          (changes && parameters[0] !== "since_version")) {
        return error(422, "Unexpected query parameters");
      }
      const value = url.searchParams.get("since_version");
      const since = changes ? Number(value) : null;
      if (changes && (!/^\d{1,16}$/.test(value) || !Number.isSafeInteger(since))) {
        return error(422, "since_version must be a nonnegative integer");
      }
      // Collapse 01 and 1 into one cache key.
      if (changes) url.searchParams.set("since_version", String(since));
      const response = await serve(url, env, ctx, match, since);
      const etag = response.headers.get("ETag");
      const validators = request.headers.get("If-None-Match")?.split(",").map(value => value.trim());
      if (response.status === 200 && etag &&
          validators?.some(value => value === "*" || value.replace(/^W\//, "") === etag)) {
        return new Response(null, { status: 304, headers: response.headers });
      }
      return request.method === "HEAD"
        ? new Response(null, { status: response.status, headers: response.headers }) : response;
    } catch (failure) {
      if (failure instanceof DatabaseLimitExceeded) return tooManyRequests();
      return error(503, "Service temporarily unavailable");
    }
  },
};
