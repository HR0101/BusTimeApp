import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
import { beforeEach, test } from "node:test";
import worker from "./worker.mjs";

const fixture = JSON.parse(await readFile(new URL("../../BusTimeAppTests/Fixtures/timetableSeed.json", import.meta.url)));
const routes = fixture.snapshots.map(snapshot => ({ id: snapshot.route_id, version: snapshot.version }));
const createInquiries = await readFile(new URL("./migrations/0003_inquiries.sql", import.meta.url), "utf8");
const addRequestHash = await readFile(new URL("./migrations/0004_inquiry_idempotency.sql", import.meta.url), "utf8");
let cacheEntries;

beforeEach(() => {
  cacheEntries = new Map();
  globalThis.caches = { default: {
    async match(key) { return cacheEntries.get(key.url)?.clone(); },
    async put(key, response) {
      // The local Workers runtime does not keep a 422, so code must not rely on caching one.
      assert.equal(response.status, 200);
      cacheEntries.set(key.url, response);
    },
  } };
});

function runtime({
  requestLimit = 300,
  databaseLimit = 60,
  historyLimit = 60,
  inquiryLimit = 5,
  inquiryWriteLimit = 30,
  version = 1,
  secrets = {},
} = {}) {
  const requests = new Map();
  const inquiryRequests = new Map();
  const databaseCalls = { "database-reads": 0, "database-history": 0 };
  let inquiryWriteCalls = 0;
  let reads = 0;
  const writes = [];
  const statements = [];
  const pending = [];
  const inquiryDB = new DatabaseSync(":memory:");
  inquiryDB.exec(createInquiries);
  inquiryDB.exec(addRequestHash);
  const env = {
    ...secrets,
    REQUEST_LIMITER: { async limit({ key }) {
      const count = (requests.get(key) || 0) + 1;
      requests.set(key, count);
      return { success: count <= requestLimit };
    } },
    DATABASE_LIMITER: { async limit({ key }) {
      assert(Object.hasOwn(databaseCalls, key), key);
      return { success: ++databaseCalls[key] <= (key === "database-reads" ? databaseLimit : historyLimit) };
    } },
    INQUIRY_LIMITER: { async limit({ key }) {
      const count = (inquiryRequests.get(key) || 0) + 1;
      inquiryRequests.set(key, count);
      return { success: count <= inquiryLimit };
    } },
    INQUIRY_WRITE_LIMITER: { async limit({ key }) {
      assert.equal(key, "inquiry-writes");
      return { success: ++inquiryWriteCalls <= inquiryWriteLimit };
    } },
    DB: { prepare(sql) {
      statements.push(sql);
      let values = [];
      return {
        bind(...parameters) { values = parameters; return this; },
        async run() {
          const { changes } = inquiryDB.prepare(sql).run(...values);
          if (changes) writes.push({ sql, values });
          return { success: true, meta: { changes } };
        },
        async all() {
          reads++;
          return { results: sql.includes("FROM stops") ? [] : routes.map(route => ({
            ...route, version, trip_version: version, calendar_version: 1, closures: '[{"from":"2026-12-30","to":"2027-01-03"}]',
            source_revised_on: sourceRevisionDate(route.id),
          })) };
        },
        async first() {
          reads++;
          if (sql.includes("FROM inquiries")) {
            return inquiryDB.prepare(sql).get(...values) ?? null;
          }
          const snapshot = fixture.snapshots.find(item => item.route_id === values[0]);
          if (!snapshot) return null;
          if (sql.includes("FROM timetable_revisions")) {
            const requestedVersion = values[1];
            if (requestedVersion !== 1 && requestedVersion !== version) return null;
            const buses = structuredClone(snapshot.buses);
            if (requestedVersion > 1) {
              buses.shift();
              buses[0].note = "updated";
            }
            return {
              ...snapshot,
              version: requestedVersion,
              route_name: snapshot.route_id,
              source_revised_on: sourceRevisionDate(snapshot.route_id),
              schedules: JSON.stringify(snapshot.schedules),
              buses: JSON.stringify(buses),
            };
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
    env, statements, writes, requests, inquiryDB,
    get reads() { return reads; },
    async fetch(path, { method = "GET", headers = {}, body, origin = "https://api.test" } = {}) {
      const init = {
        method,
        headers: { "CF-Connecting-IP": "192.0.2.1", ...headers },
      };
      if (body !== undefined) {
        init.body = typeof body === "string" ? body : JSON.stringify(body);
        if (!init.headers["Content-Type"]) {
          init.headers["Content-Type"] = "application/json; charset=utf-8";
        }
      }
      const response = await worker.fetch(new Request(origin + path, init), env, {
        waitUntil(task) { pending.push(task); },
      });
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
    cacheEntries.set(`https://api.test/__timetable_cache/v4${path}`, Response.json({ schema_version: 1 }));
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
  assert.equal(api.reads, 6);
});

test("health remains available without querying D1", async () => {
  const api = runtime({ databaseLimit: 0 });
  assert.equal((await api.fetch("/health")).status, 200);
  assert.equal(api.reads, 0);
  assert.deepEqual(await (await api.fetch("/health")).json(), { status: "ok", schema_version: 1 });
});

// The app accepts a snapshot only when its endpoints match "<origin>-<destination>",
// and the Worker answers 404 for every ID missing from its own list.
test("the Worker serves every route of the seed under its origin-destination ID", async () => {
  const seed = JSON.parse(await readFile(new URL("../seed.json", import.meta.url)));
  const api = runtime();
  for (const route of seed.routes) {
    assert.equal(route.id, `${route.origin_stop_id}-${route.destination_stop_id}`);
    assert.equal(route.id.split("-").length, 2);
    assert.equal((await api.fetch(`/api/v1/timetables/${route.id}`)).status, 200, route.id);
  }
  assert.deepEqual(routes.map(route => route.id).sort(), seed.routes.map(route => route.id).sort());
});

test("unknown and injection-shaped routes never reach D1", async () => {
  const api = runtime();
  for (const path of ["/api/v1/timetables/fake", "/api/v1/timetables/unknown/changes?since_version=1",
    "/api/v1/timetables/mansion-station%27%20OR%201=1--", "/__timetable_cache/v4/api/v1/routes",
    "/__timetable_cache/v6/api/v1/routes", "/admin"]) {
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
  assert.equal(api.reads, 2);
});

test("equivalent version strings share one cache entry", async () => {
  const api = runtime();
  assert.equal((await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=01")).status, 200);
  const response = await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1");
  assert.equal(response.headers.get("X-Timetable-Cache"), "HIT");
  assert.equal(api.reads, 2);
});

test("changed trips and deleted IDs retain the existing delta contract", async () => {
  const api = runtime({ version: 2 });
  const response = await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1");
  const body = await response.json();
  assert.equal(body.version, 2);
  assert.deepEqual(body.deleted_ids, [fixture.snapshots[0].buses[0].id]);
  assert.equal(body.upserts.length, 1);
  assert.equal(body.upserts[0].note, "updated");
  assert.equal(api.reads, 3);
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

test("a missing old version is read from D1 once and then answered from the cache", async () => {
  const api = runtime({ version: 5 });
  const path = "/api/v1/timetables/mansion-station/changes?since_version=3";
  for (let attempt = 0; attempt < 100; attempt++) {
    const response = await api.fetch(path);
    assert.equal(response.status, 422);
    assert.equal(response.headers.get("X-Timetable-Cache"), attempt === 0 ? "MISS" : "HIT");
    assert.equal(response.headers.get("Cache-Control"), "no-store");
    assert.equal(response.headers.get("X-Timetable-Missing-Version"), null);
    assert.equal((await response.json()).detail, "Version unavailable. Fetch the full timetable.");
  }
  assert.equal(api.reads, 3); // Catalog, current timetable, and one lookup of the gap.
  assert.equal((await api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1")).status, 200);
});

test("walking through old versions cannot block the reads other clients need", async () => {
  const api = runtime({ version: 100, requestLimit: 1000, databaseLimit: 7, historyLimit: 5 });
  for (let since = 2; since < 100; since++) {
    const response = await api.fetch(`/api/v1/timetables/mansion-station/changes?since_version=${since}`);
    assert.equal(response.status, 422);
  }
  assert.equal(api.reads, 7); // Catalog, current timetable, and five old versions.
  const other = { headers: { "CF-Connecting-IP": "192.0.2.2" } };
  for (const path of ["/api/v1/stops", ...routes.map(route => `/api/v1/timetables/${route.id}`)]) {
    assert.equal((await api.fetch(path, other)).status, 200, path);
  }
  // Without a delta the app asks for the full timetable, so its update still completes.
  const delta = "/api/v1/timetables/mansion-station/changes?since_version=1";
  const refused = await api.fetch(delta, other);
  assert.equal(refused.status, 422);
  assert.equal(refused.headers.get("Cache-Control"), "no-store");
  const full = await api.fetch("/api/v1/timetables/mansion-station", other);
  assert.equal((await full.json()).version, 100);
});

test("clients without a Cloudflare address share a single request budget", async () => {
  const api = runtime({ requestLimit: 2 });
  const anonymous = { headers: { "CF-Connecting-IP": "" } };
  assert.equal((await api.fetch("/api/v1/routes", anonymous)).status, 200);
  assert.equal((await api.fetch("/health", anonymous)).status, 200);
  assert.equal((await api.fetch("/api/v1/routes", anonymous)).status, 429);
  assert.deepEqual([...api.requests.keys()], ["unknown"]);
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

test("inquiries reject read and non-POST methods without exposing stored records", async () => {
  const api = runtime();
  for (const method of ["GET", "HEAD", "PUT", "DELETE", "PATCH", "OPTIONS"]) {
    const response = await api.fetch("/api/v1/inquiries", { method });
    assert.equal(response.status, 405);
    assert.equal(response.headers.get("Allow"), "POST");
  }
  assert.equal(api.writes.length, 0);
});

test("inquiry submission stores record in D1 and notifies both Slack and email", async () => {
  const originalFetch = globalThis.fetch;
  const outbound = [];
  globalThis.fetch = async (url, init) => {
    outbound.push({ url: String(url), init, body: JSON.parse(init.body) });
    return new Response("{}", { status: 200 });
  };
  try {
    const api = runtime({
      secrets: {
        SLACK_WEBHOOK_URL: "https://slack.example.test/incoming",
        RESEND_API_KEY: "resend-placeholder-value",
        INQUIRY_EMAIL_FROM: "noreply@hr0101.dev",
        INQUIRY_EMAIL_TO: "hr0101.dev@gmail.com",
      },
    });
    const response = await api.fetch("/api/v1/inquiries", {
      method: "POST",
      body: {
        category: "timetable_error",
        message: "10:30発が10:35発に変わっています @channel <script>",
        trip: {
          route_id: "mansion-station",
          route_name: "コロンブスシティ → 海浜幕張駅",
          trip_stops: "コロンブスシティ → ヨーカドー前 → 海浜幕張駅",
          service_date: "2026-08-12",
          departure_time: "6:03",
          arrival_time: "6:11",
        },
        app_version: "1.0 (1)",
        locale: "ja",
      },
    });
    assert.equal(response.status, 201);
    assert.equal(response.headers.get("Cache-Control"), "no-store");
    const body = await response.json();
    assert(body.id.startsWith("inq_"));
    assert.equal(body.status, "received");
    assert.equal(api.writes.length, 1);
    assert.match(api.writes[0].sql, /^INSERT INTO inquiries /);
    assert.equal(api.writes[0].values[1], "timetable_error");
    assert.equal(api.writes[0].values[3], "mansion-station");
    assert.equal(api.writes[0].values[6], "2026-08-12");
    assert.deepEqual(api.writes[0].values.slice(7, 9), ["06:03", "06:11"]);

    assert.equal(outbound.length, 2);
    const slackCall = outbound.find(entry => entry.url === "https://slack.example.test/incoming");
    const emailCall = outbound.find(entry => entry.url === "https://api.resend.com/emails");
    assert(slackCall);
    assert(emailCall);
    assert(slackCall.body.text.includes("＠channel"));
    assert(!slackCall.body.text.includes("@channel"));
    assert(slackCall.body.text.includes("&lt;script&gt;"));
    assert(slackCall.body.text.includes("2026-08-12"));
    assert.equal(slackCall.body.mrkdwn, false);
    assert.equal(slackCall.body.unfurl_links, false);
    assert.equal(slackCall.body.unfurl_media, false);
    assert.equal(emailCall.init.headers.Authorization, "Bearer resend-placeholder-value");
    assert.deepEqual(emailCall.body.to, ["hr0101.dev@gmail.com"]);
    assert.equal(emailCall.body.from, "noreply@hr0101.dev");
    assert.equal(emailCall.body.html, undefined);
    assert(emailCall.body.text.includes("06:03 発 -> 06:11 着"));
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("general feedback succeeds without trip info and survives notification failure", async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response("upstream error", { status: 500 });
  try {
    const api = runtime({
      secrets: {
        SLACK_WEBHOOK_URL: "https://slack.example.test/incoming",
        RESEND_API_KEY: "resend-placeholder-value",
        INQUIRY_EMAIL_FROM: "noreply@hr0101.dev",
      },
    });
    const response = await api.fetch("/api/v1/inquiries", {
      method: "POST",
      body: {
        category: "feedback",
        message: "通知一覧が見やすくなりました。",
        app_version: "1.0 (2)",
        locale: "ja",
      },
    });
    assert.equal(response.status, 201);
    assert.equal(api.writes.length, 1);
    assert.equal(api.writes[0].values[1], "feedback");
    assert.equal(api.writes[0].values[3], null);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("invalid, oversized, or non-JSON inquiries are rejected before D1 writes", async () => {
  const api = runtime({ inquiryLimit: 20 });
  assert.equal((await api.fetch("/api/v1/inquiries", {
    method: "POST",
    headers: { "Content-Type": "text/plain" },
    body: "{}",
  })).status, 415);

  assert.equal((await api.fetch("/api/v1/inquiries", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: "{not-json",
  })).status, 400);

  assert.equal((await api.fetch("/api/v1/inquiries", {
    method: "POST",
    body: { category: "feedback", message: "x".repeat(17000) },
  })).status, 413);

  for (const invalid of [
    { category: "unknown", message: "test" },
    { category: "feedback", message: "   \n  " },
    { category: "feedback", message: "😀".repeat(2001) },
    { category: "feedback", message: "ok", email: "user@example.com" },
    { category: "bug", message: "ok", trip: { route_name: "A", service_date: "2026-08-12", departure_time: "08:00", arrival_time: "08:15" } },
    { category: "timetable_error", message: "ok", trip: { route_name: "A", service_date: "2026-02-30", departure_time: "08:00", arrival_time: "08:15" } },
    { category: "timetable_error", message: "ok", trip: { route_name: "A", service_date: "2026-08-12", departure_time: "25:00", arrival_time: "08:15" } },
  ]) {
    assert.equal((await api.fetch("/api/v1/inquiries", { method: "POST", body: invalid })).status, 422);
  }
  assert.equal((await api.fetch("/api/v1/inquiries?extra=1", { method: "POST", body: { category: "feedback", message: "ok" } })).status, 422);
  assert.equal(api.writes.length, 0);
});

test("inquiry rate limiters isolate inquiry spikes from timetable reads and fail closed", async () => {
  const limited = runtime({ requestLimit: 1, inquiryLimit: 2 });
  assert.equal((await limited.fetch("/api/v1/inquiries", { method: "POST", body: { category: "feedback", message: "one" } })).status, 201);
  assert.equal((await limited.fetch("/api/v1/inquiries", { method: "POST", body: { category: "feedback", message: "two" } })).status, 201);
  const blocked = await limited.fetch("/api/v1/inquiries", { method: "POST", body: { category: "feedback", message: "three" } });
  assert.equal(blocked.status, 429);
  assert.equal(blocked.headers.get("Retry-After"), "60");
  // Timetable reads continue working under inquiry rate limiting.
  assert.equal((await limited.fetch("/api/v1/routes")).status, 200);

  const missing = runtime();
  delete missing.env.INQUIRY_LIMITER;
  assert.equal((await missing.fetch("/api/v1/inquiries", { method: "POST", body: { category: "feedback", message: "ok" } })).status, 503);
  assert.equal((await missing.fetch("/api/v1/routes")).status, 200);
});

test("a full-length inquiry with multibyte characters and trip details is accepted", async () => {
  const api = runtime();
  const message = "😀".repeat(2000);
  const response = await api.fetch("/api/v1/inquiries", {
    method: "POST",
    body: {
      category: "timetable_error", message,
      trip: { route_id: "mansion-station", route_name: "コロンブスシティ → 海浜幕張駅",
        service_date: "2026-08-12", departure_time: "0:04", arrival_time: "0:11" },
    },
  });
  assert.equal(response.status, 201);
  assert.equal(api.writes[0].values[2], message);
  assert.deepEqual(api.writes[0].values.slice(7, 9), ["00:04", "00:11"]);
});

test("concurrent retries share one receipt and send notifications once", async () => {
  const originalFetch = globalThis.fetch;
  let notifications = 0;
  globalThis.fetch = async () => {
    notifications++;
    return new Response("ok");
  };
  try {
    const api = runtime({ inquiryLimit: 10, secrets: { SLACK_WEBHOOK_URL: "https://slack.example.test/hook" } });
    const submit = (message, key) => api.fetch("/api/v1/inquiries", {
      method: "POST", body: { category: "feedback", message }, headers: { "Idempotency-Key": key },
    });
    const key = crypto.randomUUID();
    const responses = await Promise.all(Array.from({ length: 4 }, () => submit("Same draft", key)));
    assert.deepEqual(responses.map(response => response.status).sort(), [200, 200, 200, 201]);
    const receipts = await Promise.all(responses.map(response => response.json()));
    for (const receipt of receipts) assert.deepEqual(receipt, receipts[0]);
    assert.equal((await submit("Edited draft", key)).status, 409);
    assert.equal((await submit("Different draft", "not-a-uuid")).status, 422);
    assert.equal(api.writes.length, 1);
    assert.equal(notifications, 1);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("global rolling quotas cap new rows while preserving replays and timetable reads", async () => {
  for (const [alreadyStored, ageInHours] of [[59, 0.5], [199, 2]]) {
    const api = runtime();
    const createdAt = new Date(Date.now() - ageInHours * 3600000).toISOString();
    const seed = api.inquiryDB.prepare("INSERT INTO inquiries (id, category, message, created_at) VALUES (?, 'other', 'seed', ?)");
    for (let index = 0; index < alreadyStored; index++) seed.run(String(index), createdAt);

    const submit = (key) => api.fetch("/api/v1/inquiries", {
      method: "POST", body: { category: "feedback", message: "Example" }, headers: { "Idempotency-Key": key },
    });
    const key = crypto.randomUUID();
    const last = await submit(key);
    assert.equal(last.status, 201);
    const limited = await submit(crypto.randomUUID());
    assert.equal(limited.status, 429);
    assert.equal(limited.headers.get("Retry-After"), "3600");
    const replay = await submit(key);
    assert.equal(replay.status, 200);
    assert.deepEqual(await replay.json(), await last.json());
    assert.equal(api.writes.length, 1);
    assert.equal((await api.fetch("/api/v1/routes")).status, 200);
  }
});

test("calendar is sent once and compact responses preserve full and incremental trips", async () => {
  const api = runtime({ version: 2 });
  const catalog = await (await api.fetch("/api/v1/routes")).json();
  assert.equal(catalog.calendar_version, 1);
  assert.deepEqual(catalog.closures, [{ from: "2026-12-30", to: "2027-01-03" }]);
  assert.ok(catalog.routes.every(route => route.trip_version === 2 && !("closures" in route)));
  for (const suffix of ["", "/changes?since_version=1"]) {
    const path = "mansion-station" + suffix;
    const compact = await (await api.fetch("/api/v1/trips/" + path)).json();
    const original = await (await api.fetch("/api/v1/timetables/" + path)).json();
    assert.ok(original.schedules.length > 0);
    assert.deepEqual(compact, { ...original, schedules: [] });
  }
});

test("catalog refresh never serves stale cached route snapshots or deltas from an older version", async () => {
  let currentVersion = 1;
  const v1Api = runtime({ version: 1 });
  const v2Api = runtime({ version: 2 });
  const proxy = {
    async fetch(path, options) {
      return (currentVersion === 1 ? v1Api : v2Api).fetch(path, options);
    },
  };

  // Populate edge cache at version 1 for catalog, full timetable, and delta.
  assert.equal((await (await proxy.fetch("/api/v1/routes")).json()).routes[0].version, 1);
  assert.equal((await (await proxy.fetch("/api/v1/timetables/mansion-station")).json()).version, 1);
  assert.equal((await (await proxy.fetch("/api/v1/timetables/mansion-station/changes?since_version=1")).json()).version, 1);

  // Simulate catalog cache expiring after D1 updates to version 2, while v1 route/delta entries remain in edge cache.
  currentVersion = 2;
  cacheEntries.delete("https://api.test/__timetable_cache/v6/api/v1/routes");

  const catalogResponse = await proxy.fetch("/api/v1/routes");
  assert.equal(catalogResponse.headers.get("X-Timetable-Cache"), "MISS");
  const catalog = await catalogResponse.json();
  assert.equal(catalog.routes.find(route => route.id === "mansion-station").version, 2);

  const deltaResponse = await proxy.fetch("/api/v1/timetables/mansion-station/changes?since_version=1");
  assert.equal(deltaResponse.headers.get("X-Timetable-Cache"), "MISS");
  const delta = await deltaResponse.json();
  assert.equal(delta.version, 2);
  assert.equal(delta.upserts.length, 1);
  assert.equal(delta.deleted_ids.length, 1);

  const compactDelta = await (await proxy.fetch("/api/v1/trips/mansion-station/changes?since_version=1")).json();
  assert.equal(compactDelta.version, 2);
  assert.equal(compactDelta.upserts.length, 1);

  const fullResponse = await proxy.fetch("/api/v1/timetables/mansion-station");
  assert.equal(fullResponse.headers.get("X-Timetable-Cache"), "HIT");
  assert.equal((await fullResponse.json()).version, 2);
});

test("stale cached catalog pins route responses to the catalog version until catalog expires", async () => {
  const v1Api = runtime({ version: 1 });
  const v2Api = runtime({ version: 2 });

  // Populate only catalog at v1; route/delta caches are cold when D1 advances to v2.
  const catalog = await (await v1Api.fetch("/api/v1/routes")).json();
  assert.equal(catalog.routes.find(route => route.id === "mansion-station").version, 1);

  const fullAtPinnedV1 = await (await v2Api.fetch("/api/v1/timetables/mansion-station")).json();
  assert.equal(fullAtPinnedV1.version, 1);
  const deltaAtPinnedV1 = await (await v2Api.fetch("/api/v1/timetables/mansion-station/changes?since_version=1")).json();
  assert.equal(deltaAtPinnedV1.version, 1);
  assert.deepEqual(deltaAtPinnedV1.upserts, []);
});

test("response ETags use a rotated namespace so legacy validators get a full 200", async () => {
  const api = runtime();
  const response = await api.fetch("/api/v1/timetables/mansion-station");
  assert.match(response.headers.get("ETag"), /^"r2-[0-9a-f]{64}"$/);
  const legacy = '"' + "0".repeat(64) + '"';
  const stale = await api.fetch("/api/v1/timetables/mansion-station", { headers: { "If-None-Match": legacy } });
  assert.equal(stale.status, 200);
  const fresh = await api.fetch("/api/v1/timetables/mansion-station", {
    headers: { "If-None-Match": response.headers.get("ETag") },
  });
  assert.equal(fresh.status, 304);
});

test("catalog eviction rebuilds the catalog once and never uses unversioned route entries", async () => {
  const api = runtime({ version: 2 });
  await api.fetch("/api/v1/routes");
  cacheEntries.delete("https://api.test/__timetable_cache/v6/api/v1/routes");
  const before = api.reads;
  const full = await api.fetch("/api/v1/timetables/mansion-station");
  assert.equal((await full.json()).version, 2);
  const other = await api.fetch("/api/v1/timetables/" + (await (await api.fetch("/api/v1/routes")).json()).routes[1].id);
  assert.equal(other.status, 200);
  assert.ok(api.reads - before <= 3);
  assert.ok([...cacheEntries.keys()].every(key => !/timetables\/[a-z0-9-]+$/.test(key)));
  assert.equal((await api.fetch("/api/v1/timetables/unknown-route")).status, 404);
});
