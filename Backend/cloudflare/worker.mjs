const schemaVersion = 1;

function error(status, detail) {
  return Response.json({ detail }, { status, headers: { "Cache-Control": "no-store" } });
}

async function reply(request, payload) {
  const body = JSON.stringify(payload);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body));
  const etag = `"${Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("")}"`;
  const headers = {
    "Content-Type": "application/json; charset=utf-8",
    "X-Content-Type-Options": "nosniff",
    "Cache-Control": "public, max-age=600",
    ETag: etag,
  };
  const validators = request.headers.get("If-None-Match")?.split(",").map(value => value.trim());
  if (validators?.some(value => value === "*" || value.replace(/^W\//, "") === etag)) {
    return new Response(null, { status: 304, headers });
  }
  return new Response(request.method === "HEAD" ? null : body, { headers });
}

async function timetable(request, db, routeId, since) {
  const route = await db.prepare("SELECT * FROM current_timetables WHERE route_id = ?").bind(routeId).first();
  if (!route) return error(404, "Unknown route");
  const snapshot = {
    schema_version: schemaVersion,
    route_id: route.route_id,
    route_name: route.route_name,
    version: route.version,
    updated_at: route.updated_at,
    schedules: JSON.parse(route.schedules),
  };
  const buses = JSON.parse(route.buses);
  if (since === null) return reply(request, { ...snapshot, buses });
  if (since === 0) return reply(request, { ...snapshot, upserts: buses, deleted_ids: [] });
  if (since === route.version) return reply(request, { ...snapshot, upserts: [], deleted_ids: [] });
  if (since > route.version) return error(422, "Version unavailable. Fetch the full timetable.");

  const previous = await db.prepare("SELECT buses FROM timetable_revisions WHERE route_id = ? AND version = ?")
    .bind(routeId, since).first();
  if (!previous) return error(422, "Version unavailable. Fetch the full timetable.");
  const oldBuses = new Map(JSON.parse(previous.buses).map(bus => [bus.id, JSON.stringify(bus)]));
  const currentIds = new Set(buses.map(bus => bus.id));
  return reply(request, {
    ...snapshot,
    upserts: buses.filter(bus => oldBuses.get(bus.id) !== JSON.stringify(bus)),
    deleted_ids: [...oldBuses.keys()].filter(id => !currentIds.has(id)),
  });
}

const databaseAPI = {
  async fetch(request, { DB }) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return Response.json({ detail: "Read-only timetable API" }, {
        status: 405,
        headers: { Allow: "GET, HEAD", "Cache-Control": "no-store" },
      });
    }

    const { pathname, searchParams } = new URL(request.url);
    try {
      switch (pathname) {
        case "/health":
        case "/api/v1/routes": {
          const { results: routes } = await DB.prepare(
            "SELECT route_id AS id, route_name AS name, origin_stop_id, destination_stop_id, version, updated_at " +
            "FROM current_timetables ORDER BY route_id",
          ).all();
          if (routes.length === 0) return error(503, "Timetable data has not been published");
          if (pathname === "/health") {
            return Response.json({ status: "ok", schema_version: schemaVersion }, {
              headers: { "Cache-Control": "no-store" },
            });
          }
          return reply(request, { schema_version: schemaVersion, routes });
        }
        case "/api/v1/stops": {
          const { results: stops } = await DB.prepare(
            "SELECT id, name, latitude, longitude FROM stops ORDER BY id",
          ).all();
          return reply(request, { stops });
        }
        default: {
          const match = pathname.match(/^\/api\/v1\/timetables\/([a-z0-9-]{1,80})(\/changes)?$/);
          if (!match) return error(404, "Not found");
          const value = searchParams.get("since_version");
          const since = match[2] ? Number(value) : null;
          if (since !== null && (!/^\d+$/.test(value ?? "") || !Number.isSafeInteger(since))) {
            return error(422, "since_version must be a nonnegative integer");
          }
          return await timetable(request, DB, match[1], since);
        }
      }
    } catch {
      return error(503, "Timetable data temporarily unavailable");
    }
  },
};

// Cache complete public responses before checking client validators so a 304
// can be returned without querying D1. A cold edge or expired entry reads D1.
export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (!["GET", "HEAD"].includes(request.method) || !url.pathname.startsWith("/api/v1/")) {
      return databaseAPI.fetch(request, env);
    }
    const sinceVersion = url.searchParams.get("since_version");
    url.search = "";
    if (url.pathname.endsWith("/changes") && sinceVersion !== null) {
      url.searchParams.set("since_version", sinceVersion);
    }
    const key = new Request(url, { method: "GET" });
    const cache = caches.default;
    let response = await cache.match(key).catch(() => undefined);
    const hit = response !== undefined;
    if (!response) {
      response = await databaseAPI.fetch(key, env);
      if (response.status === 200) {
        ctx.waitUntil(cache.put(key, response.clone()).catch(() => {}));
      }
    }
    const headers = new Headers(response.headers);
    headers.set("X-Timetable-Cache", hit ? "HIT" : "MISS");
    const etag = headers.get("ETag");
    const validators = request.headers.get("If-None-Match")?.split(",").map(value => value.trim());
    if (response.status === 200 && etag &&
        validators?.some(value => value === "*" || value.replace(/^W\//, "") === etag)) {
      return new Response(null, { status: 304, headers });
    }
    return new Response(request.method === "HEAD" ? null : response.body, {
      status: response.status, headers,
    });
  },
};
