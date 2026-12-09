import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { beforeEach, test } from "node:test";
import worker from "./worker.mjs";

const fixture = JSON.parse(await readFile(new URL("../../BusTimeAppTests/Fixtures/timetableSeed.json", import.meta.url)));
const routes = fixture.snapshots.map(snapshot => ({ id: snapshot.route_id, version: snapshot.version }));
let cacheEntries;

beforeEach(() => {
  cacheEntries = new Map();
  globalThis.caches = { default: {
    async match(key) { return cacheEntries.get(key.url)?.clone(); },
    async put(key, response) { cacheEntries.set(key.url, response); },
  } };
});

function runtime({ requestLimit = 300, databaseLimit = 60, version = 1 } = {}) {
  const requests = new Map();
  let databaseCalls = 0;
  let reads = 0;
  const statements = [];
  const pending = [];
  const env = {
    REQUEST_LIMITER: { async limit({ key }) {
      const count = (requests.get(key) || 0) + 1;
      requests.set(key, count);
      return { success: count <= requestLimit };
    } },
    DATABASE_LIMITER: { async limit({ key }) {
      assert.equal(key, "database-reads");
      return { success: ++databaseCalls <= databaseLimit };
    } },
    DB: { prepare(sql) {
      statements.push(sql);
      let values = [];
      return {
        bind(...parameters) { values = parameters; return this; },
        async all() {
          reads++;
          return { results: sql.includes("FROM stops") ? [] : routes.map(route => ({
            ...route, source_revised_on: sourceRevisionDate(route.id),
          })) };
        },
        async first() {
          reads++;
          const snapshot = fixture.snapshots.find(item => item.route_id === values[0]);
          if (!snapshot) return null;
          if (sql.includes("FROM timetable_revisions")) {
            return values[1] === 1 ? { buses: JSON.stringify(snapshot.buses) } : null;
          }
          const buses = structuredClone(snapshot.buses);
          if (version > 1) {
            buses.shift();
            buses[0].note = "updated";
          }
          return {
            ...snapshot,
            version,
            route_name: snapshot.route_id,
            source_revised_on: sourceRevisionDate(snapshot.route_id),
            schedules: JSON.stringify(snapshot.schedules),
            buses: JSON.stringify(buses),
          };
        },
      };
    } },
  };
  return {
    env, statements, requests,
    get reads() { return reads; },
    async fetch(path, { method = "GET", headers = {}, origin = "https://api.test" } = {}) {
      const response = await worker.fetch(new Request(origin + path, {
        method, headers: { "CF-Connecting-IP": "192.0.2.1", ...headers },
      }), env, { waitUntil(task) { pending.push(task); } });
      while (pending.length) await Promise.all(pending.splice(0));
      return response;
    },
  };
}

function sourceRevisionDate(routeId) {
  return routeId === "mansion-station" ? "2026-03-16" : null;
}

test("the posted revision date is available in the catalog, full response and delta", async () => {
  const api = runtime({ version: 2 });
  const catalog = await (await api.fetch("/api/v1/routes")).json();
  assert.equal(catalog.routes.find(route => route.id === "mansion-station").source_revised_on, "2026-03-16");
  assert.equal(catalog.routes.find(route => route.id === "station-mansion").source_revised_on, null);

  const full = await (await api.fetch("/api/v1/timetables/mansion-station")).json();
  const delta = await (await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1")).json();
  assert.equal(full.source_revised_on, "2026-03-16");
  assert.equal(delta.source_revised_on, full.source_revised_on);
  assert.equal(delta.updated_at, full.updated_at);
});

test("responses use the new cache namespace after the posted revision date is added", async () => {
  const api = runtime({ version: 2 });
  for (const path of ["/api/v1/routes", "/api/v1/timetables/mansion-station",
    "/api/v1/timetables/mansion-station/changes?since_version=1"]) {
    cacheEntries.set(`https://api.test/__timetable_cache/v3${path}`, Response.json({ schema_version: 1 }));
    const response = await api.fetch(path);
    assert.equal(response.headers.get("X-Timetable-Cache"), "MISS");
    const data = await response.json();
    const route = data.routes?.find(entry => entry.id === "mansion-station") ?? data;
    assert.equal(route.source_revised_on, "2026-03-16");
    assert.equal((await api.fetch(path)).headers.get("X-Timetable-Cache"), "HIT");
  }
});

test("all supported routes remain available with the existing schema", async () => {
  const api = runtime();
  for (const route of routes) {
    const response = await api.fetch(`/api/v1/timetables/${route.id}`);
    assert.equal(response.status, 200);
    const data = await response.json();
    assert.equal(data.schema_version, 1);
    assert.equal(data.route_id, route.id);
    assert.deepEqual(data.buses, fixture.snapshots.find(item => item.route_id === route.id).buses);
  }
  assert.equal(api.reads, 5);
});

test("health remains available without querying D1", async () => {
  const api = runtime({ databaseLimit: 0 });
  assert.equal((await api.fetch("/health")).status, 200);
  assert.equal(api.reads, 0);
  assert.deepEqual(await (await api.fetch("/health")).json(), { status: "ok", schema_version: 1 });
});

test("unknown and injection-shaped routes never reach D1", async () => {
  const api = runtime();
  for (const path of ["/api/v1/timetables/fake", "/api/v1/timetables/unknown/changes?since_version=1",
    "/api/v1/timetables/mansion-station%27%20OR%201=1--", "/__timetable_cache/v4/api/v1/routes", "/admin"]) {
    assert.equal((await api.fetch(path)).status, 404);
  }
  assert.equal(api.reads, 0);
});

test("unexpected and duplicated parameters are rejected before D1", async () => {
  const api = runtime();
  for (const path of ["/api/v1/routes?random=1", "/health?random=1",
    "/api/v1/timetables/mansion-station?since_version=1",
    "/api/v1/timetables/mansion-station/changes?since_version=1&since_version=2",
    "/api/v1/timetables/mansion-station/changes?since_version=1&random=1"]) {
    assert.equal((await api.fetch(path)).status, 422);
  }
  assert.equal(api.reads, 0);
});

test("invalid versions and oversized inputs never reach D1", async () => {
  const api = runtime();
  for (const suffix of ["", "?since_version=-1", "?since_version=1.5", "?since_version=NaN",
    "?since_version=9007199254740992", "?since_version=%27%20OR%201=1"]) {
    assert.equal((await api.fetch("/api/v1/timetables/mansion-station/changes" + suffix)).status, 422);
  }
  assert.equal((await api.fetch("/" + "x".repeat(2100))).status, 414);
  assert.equal((await api.fetch("/api/v1/routes", { headers: { "If-None-Match": "x".repeat(2100) } })).status, 431);
  assert.equal(api.reads, 0);
});

test("write methods are rejected and every SQL statement is a SELECT", async () => {
  const api = runtime();
  for (const method of ["POST", "PUT", "DELETE", "PATCH", "OPTIONS"]) {
    const response = await api.fetch("/api/v1/routes", { method });
    assert.equal(response.status, 405);
    assert.equal(response.headers.get("Allow"), "GET, HEAD");
  }
  assert.equal(api.reads, 0);
  await api.fetch("/api/v1/routes");
  await api.fetch("/api/v1/stops");
  await api.fetch("/api/v1/timetables/mansion-station");
  assert(api.statements.every(sql => /^SELECT /.test(sql)));
});

test("conditional and HEAD responses reuse a complete cached representation", async () => {
  const api = runtime();
  const head = await api.fetch("/api/v1/routes", { method: "HEAD" });
  assert.equal(await head.text(), "");
  const response = await api.fetch("/api/v1/routes");
  assert.equal(response.headers.get("X-Timetable-Cache"), "HIT");
  assert.equal((await response.json()).routes.length, 5);
  const unchanged = await api.fetch("/api/v1/routes", {
    headers: { "If-None-Match": "W/" + head.headers.get("ETag") },
  });
  assert.equal(unchanged.status, 304);
  assert.equal(await unchanged.text(), "");
  assert.equal(api.reads, 1);
});

test("future-version cache bypass attempts reuse the current timetable", async () => {
  const api = runtime();
  for (let version = 2; version < 42; version++) {
    assert.equal((await api.fetch(`/api/v1/timetables/mansion-station/changes?since_version=${version}`)).status, 422);
  }
  assert.equal(api.reads, 1);
});

test("equivalent version strings share one cache entry", async () => {
  const api = runtime();
  assert.equal((await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=01")).status, 200);
  const response = await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1");
  assert.equal(response.headers.get("X-Timetable-Cache"), "HIT");
  assert.equal(api.reads, 1);
});

test("changed trips and deleted IDs retain the existing delta contract", async () => {
  const api = runtime({ version: 2 });
  const response = await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1");
  const body = await response.json();
  assert.equal(body.version, 2);
  assert.deepEqual(body.deleted_ids, [fixture.snapshots[0].buses[0].id]);
  assert.equal(body.upserts.length, 1);
  assert.equal(body.upserts[0].note, "updated");
  assert.equal(api.reads, 2);
});

test("request limits include cache hits and cannot be bypassed with X-Forwarded-For", async () => {
  const api = runtime({ requestLimit: 2 });
  assert.equal((await api.fetch("/api/v1/routes")).status, 200);
  assert.equal((await api.fetch("/api/v1/routes")).status, 200);
  const denied = await api.fetch("/api/v1/routes", { headers: { "X-Forwarded-For": "192.0.2.99" } });
  assert.equal(denied.status, 429);
  assert.equal(denied.headers.get("Retry-After"), "60");
  assert.equal(api.reads, 1);
});

test("D1 budget is shared across clients and preserves cache hits", async () => {
  const api = runtime({ databaseLimit: 1 });
  assert.equal((await api.fetch("/api/v1/routes")).status, 200);
  const denied = await api.fetch("/api/v1/stops", { headers: { "CF-Connecting-IP": "192.0.2.2" } });
  assert.equal(denied.status, 429);
  assert.equal(api.reads, 1);
  assert.equal((await api.fetch("/api/v1/routes")).status, 200);
});

test("missing or failed protection bindings fail closed", async () => {
  const api = runtime();
  delete api.env.DATABASE_LIMITER;
  assert.equal((await api.fetch("/api/v1/routes")).status, 503);
  api.env.DATABASE_LIMITER = { async limit() { throw new Error("private infrastructure detail"); } };
  const failed = await api.fetch("/api/v1/routes");
  assert.equal(failed.status, 503);
  assert(!(await failed.text()).includes("private infrastructure detail"));
  assert.equal(api.reads, 0);
});

test("cache failure still enforces the D1 budget", async () => {
  const api = runtime({ databaseLimit: 1 });
  globalThis.caches.default.match = async () => { throw new Error("cache failed"); };
  globalThis.caches.default.put = async () => { throw new Error("cache failed"); };
  assert.equal((await api.fetch("/api/v1/routes")).status, 200);
  assert.equal((await api.fetch("/api/v1/routes")).status, 429);
  assert.equal(api.reads, 1);
});

test("cached data, errors, and health responses carry protection headers", async () => {
  const api = runtime();
  for (const path of ["/health", "/api/v1/routes", "/api/v1/routes", "/unknown"]) {
    const response = await api.fetch(path);
    assert.equal(response.headers.get("X-Content-Type-Options"), "nosniff");
    assert.equal(response.headers.get("X-Frame-Options"), "DENY");
    assert.equal(response.headers.get("Referrer-Policy"), "no-referrer");
    assert.equal(response.headers.get("Strict-Transport-Security"), "max-age=31536000");
  }
});

test("HTTP is redirected before accessing D1", async () => {
  const api = runtime();
  const response = await api.fetch("/api/v1/routes", { origin: "http://api.test" });
  assert.equal(response.status, 308);
  assert.equal(response.headers.get("Location"), "https://api.test/api/v1/routes");
  assert.equal(api.reads, 0);
});

test("local development remains usable over loopback HTTP", async () => {
  const api = runtime();
  assert.equal((await api.fetch("/api/v1/routes", { origin: "http://127.0.0.1:8787" })).status, 200);
});
