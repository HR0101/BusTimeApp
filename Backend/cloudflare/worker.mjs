const schemaVersion = 1;
const defaultSupportEmail = "hr0101.dev@gmail.com";
const maxInquiryBodyBytes = 16 * 1024;
const maxInquiryMessageLength = 2000;
const inquiryHourlyLimit = 60;
const inquiryDailyLimit = 200;
const hourInMilliseconds = 60 * 60 * 1000;
const submissionKeyPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const routeIds = new Set([
  "mansion-station", "mansion-yokado", "station-mansion", "station-yokado", "yokado-mansion",
]);
const inquiryCategories = {
  timetable_error: "時刻表の誤り",
  bug: "アプリの不具合",
  feedback: "ご意見・ご要望",
  other: "その他",
};
const allowedInquiryKeys = new Set(["category", "message", "trip", "app_version", "locale"]);
const allowedTripKeys = new Set([
  "route_id", "route_name", "trip_stops", "service_date", "departure_time", "arrival_time",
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
class PayloadTooLargeError extends Error {}
class InvalidUTF8Error extends Error {}

// Reads every client depends on. Their results form a small, fixed set of cache entries,
// so varying the request cannot use up this budget while the edge cache works.
async function allowDatabaseRead(env) {
  const { success } = await env.DATABASE_LIMITER.limit({ key: "database-reads" });
  if (!success) throw new DatabaseLimitExceeded();
}

// Old versions are read only to build deltas, and the caller chooses which one. A separate
// budget keeps a client that walks through versions from blocking the reads above.
async function allowHistoryRead(env) {
  const { success } = await env.DATABASE_LIMITER.limit({ key: "database-history" });
  return success;
}

// Clients answer this status by fetching the full timetable, which is served from the cache.
function versionUnavailable() {
  return error(422, "Version unavailable. Fetch the full timetable.");
}

function sanitizeSingleLine(value) {
  return value.replace(/[\r\n\t\x00-\x1F\x7F]+/g, " ").trim();
}

function sanitizeMultiline(value) {
  return value
    .replace(/\r\n?/g, "\n")
    .replace(/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/g, "")
    .trim();
}

function codePointLength(value) {
  return [...value].length;
}

function isPlainObject(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isValidIsoDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const [year, month, day] = value.split("-").map(Number);
  if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) return false;
  const parsed = new Date(Date.UTC(year, month - 1, day));
  return parsed.getUTCFullYear() === year &&
    parsed.getUTCMonth() === month - 1 &&
    parsed.getUTCDate() === day;
}

function normalizedTime(value) {
  return typeof value === "string" && /^(?:[0-9]|[01]\d|2[0-3]):[0-5]\d$/.test(value)
    ? value.padStart(5, "0")
    : null;
}

async function readLimitedBody(request, maxBytes) {
  if (!request.body) return "";
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        throw new PayloadTooLargeError();
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    merged.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(merged);
  } catch {
    throw new InvalidUTF8Error();
  }
}

function validateInquiryPayload(payload) {
  if (!isPlainObject(payload)) return { error: "Inquiry payload must be a JSON object" };
  for (const key of Object.keys(payload)) {
    if (!allowedInquiryKeys.has(key)) return { error: "Unexpected inquiry fields" };
  }
  if (typeof payload.category !== "string" || !Object.hasOwn(inquiryCategories, payload.category)) {
    return { error: "Invalid inquiry category" };
  }
  if (typeof payload.message !== "string") {
    return { error: "message must be a string" };
  }
  const message = sanitizeMultiline(payload.message);
  const messageLength = codePointLength(message);
  if (messageLength < 1 || messageLength > maxInquiryMessageLength) {
    return { error: `message must be between 1 and ${maxInquiryMessageLength} characters` };
  }

  let trip = null;
  if (payload.trip !== undefined && payload.trip !== null) {
    if (payload.category !== "timetable_error") {
      return { error: "trip is only allowed for timetable_error inquiries" };
    }
    if (!isPlainObject(payload.trip)) return { error: "trip must be an object" };
    for (const key of Object.keys(payload.trip)) {
      if (!allowedTripKeys.has(key)) return { error: "Unexpected trip fields" };
    }
    if (typeof payload.trip.route_name !== "string") {
      return { error: "trip.route_name is required" };
    }
    const routeName = sanitizeSingleLine(payload.trip.route_name);
    if (codePointLength(routeName) < 1 || codePointLength(routeName) > 120) {
      return { error: "trip.route_name must be between 1 and 120 characters" };
    }
    let routeId = null;
    if (payload.trip.route_id !== undefined && payload.trip.route_id !== null) {
      if (typeof payload.trip.route_id !== "string" || !routeIds.has(payload.trip.route_id)) {
        return { error: "Invalid trip.route_id" };
      }
      routeId = payload.trip.route_id;
    }
    let tripStops = null;
    if (payload.trip.trip_stops !== undefined && payload.trip.trip_stops !== null) {
      if (typeof payload.trip.trip_stops !== "string") {
        return { error: "trip.trip_stops must be a string" };
      }
      tripStops = sanitizeSingleLine(payload.trip.trip_stops);
      if (codePointLength(tripStops) < 1 || codePointLength(tripStops) > 240) {
        return { error: "trip.trip_stops must be between 1 and 240 characters" };
      }
    }
    if (typeof payload.trip.service_date !== "string" || !isValidIsoDate(payload.trip.service_date)) {
      return { error: "trip.service_date must be a valid YYYY-MM-DD date" };
    }
    const departureTime = normalizedTime(payload.trip.departure_time);
    const arrivalTime = normalizedTime(payload.trip.arrival_time);
    if (!departureTime || !arrivalTime) return { error: "Trip times must be H:MM or HH:MM" };
    trip = {
      route_id: routeId,
      route_name: routeName,
      trip_stops: tripStops,
      service_date: payload.trip.service_date,
      departure_time: departureTime,
      arrival_time: arrivalTime,
    };
  }

  let appVersion = null;
  if (payload.app_version !== undefined && payload.app_version !== null) {
    if (typeof payload.app_version !== "string") return { error: "app_version must be a string" };
    appVersion = sanitizeSingleLine(payload.app_version);
    if (codePointLength(appVersion) < 1 || codePointLength(appVersion) > 40) {
      return { error: "app_version must be between 1 and 40 characters" };
    }
  }

  let locale = null;
  if (payload.locale !== undefined && payload.locale !== null) {
    if (typeof payload.locale !== "string" || !/^[A-Za-z0-9_-]{1,20}$/.test(payload.locale)) {
      return { error: "Invalid locale" };
    }
    locale = payload.locale;
  }

  return {
    value: {
      category: payload.category,
      message,
      trip,
      app_version: appVersion,
      locale,
    },
  };
}

function formatJapanTime(isoString) {
  const formatter = new Intl.DateTimeFormat("sv-SE", {
    timeZone: "Asia/Tokyo",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  });
  return `${formatter.format(new Date(isoString))} JST`;
}

function sanitizeSlackText(value) {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/@(channel|here|everyone)/gi, "＠$1");
}

function buildInquirySummaryLines(record, { forSlack = false } = {}) {
  const format = forSlack ? sanitizeSlackText : value => value;
  const categoryLabel = inquiryCategories[record.category] || record.category;
  const lines = [
    `種別: ${categoryLabel} (${record.category})`,
    `受付ID: ${record.id}`,
    `受付日時: ${formatJapanTime(record.created_at)}`,
  ];
  if (record.trip) {
    lines.push(`経路: ${format(record.trip.route_name)}`);
    if (record.trip.trip_stops && record.trip.trip_stops !== record.trip.route_name) {
      lines.push(`停留所: ${format(record.trip.trip_stops)}`);
    }
    lines.push(`運行日: ${record.trip.service_date}`);
    lines.push(`予定時刻: ${record.trip.departure_time} 発 -> ${record.trip.arrival_time} 着`);
  }
  if (record.app_version || record.locale) {
    const meta = [record.app_version ? format(record.app_version) : null, record.locale].filter(Boolean);
    lines.push(`環境: ${meta.join(" / ")}`);
  }
  lines.push("", "内容:", format(record.message));
  return lines;
}

function isValidHttpsEndpoint(value) {
  if (typeof value !== "string" || !value) return false;
  try {
    const parsed = new URL(value);
    return parsed.protocol === "https:";
  } catch {
    return false;
  }
}

async function sendSlackNotification(env, record) {
  if (!isValidHttpsEndpoint(env.SLACK_WEBHOOK_URL)) return;
  const lines = buildInquirySummaryLines(record, { forSlack: true });
  const text = ["[BusTimeApp] 新しいお問い合わせ", ...lines].join("\n");
  const response = await fetch(env.SLACK_WEBHOOK_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json; charset=utf-8" },
    body: JSON.stringify({ text, mrkdwn: false, unfurl_links: false, unfurl_media: false }),
    signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) {
    console.error(`Slack inquiry notification failed with status ${response.status}`);
  }
}

async function sendEmailNotification(env, record) {
  if (typeof env.RESEND_API_KEY !== "string" || !env.RESEND_API_KEY.trim()) return;
  if (typeof env.INQUIRY_EMAIL_FROM !== "string" || !env.INQUIRY_EMAIL_FROM.trim()) {
    console.error("Email inquiry notification skipped: INQUIRY_EMAIL_FROM is not configured");
    return;
  }
  const recipient = typeof env.INQUIRY_EMAIL_TO === "string" && env.INQUIRY_EMAIL_TO.trim()
    ? sanitizeSingleLine(env.INQUIRY_EMAIL_TO)
    : defaultSupportEmail;
  const categoryLabel = inquiryCategories[record.category] || record.category;
  const subject = sanitizeSingleLine(`[BusTimeApp] お問い合わせ（${categoryLabel}）`);
  const text = buildInquirySummaryLines(record, { forSlack: false }).join("\n");

  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY.trim()}`,
      "Content-Type": "application/json; charset=utf-8",
    },
    body: JSON.stringify({
      from: sanitizeSingleLine(env.INQUIRY_EMAIL_FROM),
      to: [recipient],
      subject,
      text,
    }),
    signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) {
    console.error(`Email inquiry notification failed with status ${response.status}`);
  }
}

async function notifyInquiry(env, record) {
  const results = await Promise.allSettled([
    sendSlackNotification(env, record),
    sendEmailNotification(env, record),
  ]);
  for (const result of results) {
    if (result.status === "rejected") {
      console.error("Inquiry notification error:", result.reason?.name || "UnknownError");
    }
  }
}

async function handleInquiry(request, env, ctx, client, url) {
  if (request.method !== "POST") {
    return error(405, "Method not allowed", { Allow: "POST" });
  }
  if (!env.INQUIRY_LIMITER || !env.INQUIRY_WRITE_LIMITER) {
    return error(503, "Service temporarily unavailable");
  }
  if ([...url.searchParams.keys()].length > 0) {
    return error(422, "Unexpected query parameters");
  }

  const { success: ipAllowed } = await env.INQUIRY_LIMITER.limit({ key: client });
  if (!ipAllowed) return tooManyRequests();

  const contentType = request.headers.get("Content-Type") || "";
  if (!/^application\/json(?:\s*;|$)/i.test(contentType)) {
    return error(415, "Content-Type must be application/json");
  }

  const submissionKey = request.headers.get("Idempotency-Key");
  if (submissionKey !== null && !submissionKeyPattern.test(submissionKey)) {
    return error(422, "Invalid Idempotency-Key");
  }

  const contentLengthHeader = request.headers.get("Content-Length");
  if (contentLengthHeader !== null) {
    const contentLength = Number(contentLengthHeader);
    if (!Number.isFinite(contentLength) || contentLength < 0) {
      return error(400, "Invalid Content-Length");
    }
    if (contentLength > maxInquiryBodyBytes) {
      return error(413, "Payload too large");
    }
  }

  let rawBody;
  try {
    rawBody = await readLimitedBody(request, maxInquiryBodyBytes);
  } catch (failure) {
    if (failure instanceof PayloadTooLargeError) return error(413, "Payload too large");
    if (failure instanceof InvalidUTF8Error) return error(400, "Invalid UTF-8 body");
    throw failure;
  }

  let parsed;
  try {
    parsed = JSON.parse(rawBody);
  } catch {
    return error(400, "Invalid JSON body");
  }

  const validated = validateInquiryPayload(parsed);
  if (validated.error) {
    return error(422, validated.error);
  }

  const { success: writeAllowed } = await env.INQUIRY_WRITE_LIMITER.limit({ key: "inquiry-writes" });
  if (!writeAllowed) return tooManyRequests();

  const id = "inq_" + (submissionKey?.toLowerCase() ?? crypto.randomUUID());
  const now = Date.now();
  const createdAt = new Date(now).toISOString();
  const entry = validated.value;
  const trip = entry.trip;
  const requestHash = submissionKey ? await sha256(JSON.stringify(entry)) : null;

  // A single write enforces the cross-location quotas and deduplicates concurrent attempts.
  const stored = await env.DB.prepare(
    "INSERT INTO inquiries " +
    "(id, category, message, route_id, route_name, trip_stops, service_date, departure_time, arrival_time, app_version, locale, status, created_at, request_hash) " +
    "SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'new', ?, ? " +
    "WHERE (SELECT COUNT(*) FROM inquiries WHERE created_at > ?) < ? " +
    "AND (SELECT COUNT(*) FROM inquiries WHERE created_at > ?) < ? " +
    "ON CONFLICT(id) DO NOTHING"
  ).bind(
    id,
    entry.category,
    entry.message,
    trip?.route_id ?? null,
    trip?.route_name ?? null,
    trip?.trip_stops ?? null,
    trip?.service_date ?? null,
    trip?.departure_time ?? null,
    trip?.arrival_time ?? null,
    entry.app_version,
    entry.locale,
    createdAt,
    requestHash,
    new Date(now - hourInMilliseconds).toISOString(),
    inquiryHourlyLimit,
    new Date(now - 24 * hourInMilliseconds).toISOString(),
    inquiryDailyLimit
  ).run();

  if (stored.meta.changes === 0) {
    const existing = submissionKey
      ? await env.DB.prepare("SELECT request_hash, created_at FROM inquiries WHERE id = ?").bind(id).first()
      : null;
    if (existing) {
      if (existing.request_hash !== requestHash) return error(409, "Idempotency-Key already used");
      return inquiryReceipt(id, existing.created_at, 200);
    }
    return error(429, "Inquiry capacity reached. Try again later.", { "Retry-After": "3600" });
  }

  const record = { id, created_at: createdAt, ...entry };
  ctx.waitUntil(notifyInquiry(env, record));
  return inquiryReceipt(id, createdAt, 201);
}

function inquiryReceipt(id, createdAt, status) {
  return Response.json(
    { id, status: "received", created_at: createdAt },
    { status, headers: { ...securityHeaders, "Cache-Control": "no-store" } }
  );
}

async function sha256(value) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}

const etagNamespace = "r2";
const publicCacheControl = "public, max-age=600";
// Marks a cached lookup that found no such version. Never sent to clients.
const missingVersionHeader = "X-Timetable-Missing-Version";

async function reply(payload) {
  const body = JSON.stringify(payload);
  // The namespace prefix rotates validators: snapshots stored by clients under earlier
  // ETags (which could pair a newer catalog ETag with stale data) no longer match and get a 200.
  const etag = '"' + etagNamespace + "-" + await sha256(body) + '"';
  return new Response(body, {
    headers: { ...securityHeaders, "Cache-Control": publicCacheControl, ETag: etag },
  });
}

function cacheKeyRequest(url) {
  const cacheURL = new URL(url);
  // Versioned cache entries prevent catalog and route snapshots from drifting across updates.
  cacheURL.pathname = "/__timetable_cache/v6" + cacheURL.pathname;
  return new Request(cacheURL, { method: "GET" });
}

// A cache is not certain to keep a 422 (the local Workers runtime drops it), so a missing
// version is stored as an empty 200 with a marker and turned back into the 422 here.
function fromCacheEntry(response, hit) {
  const result = response.headers.has(missingVersionHeader)
    ? versionUnavailable() : new Response(response.body, response);
  result.headers.set("X-Timetable-Cache", hit ? "HIT" : "MISS");
  return result;
}

// The key excludes caller headers and unvalidated parameters. Store a complete
// response so conditional requests and HEAD cannot poison the cached body.
async function cached(url, ctx, load) {
  const key = cacheKeyRequest(url);
  let response = await caches.default.match(key).catch(() => undefined);
  const hit = response !== undefined;
  if (!response) {
    response = await load();
    if (response.status === 200) {
      ctx.waitUntil(caches.default.put(key, response.clone()).catch(() => {}));
    }
  }
  return fromCacheEntry(response, hit);
}

async function routeCatalog(url, env, ctx) {
  const catalogURL = new URL("/api/v1/routes", url);
  return cached(catalogURL, ctx, async () => {
    await allowDatabaseRead(env);
    const { results: routes } = await env.DB.prepare(
      "SELECT route_id AS id, route_name AS name, origin_stop_id, destination_stop_id, version, updated_at, source_revised_on, " +
      "(SELECT max(r.version) FROM route_revisions r WHERE r.route_id = t.route_id) AS trip_version, " +
      "(SELECT max(version) FROM service_calendar) AS calendar_version, " +
      "(SELECT closures FROM service_calendar ORDER BY version DESC LIMIT 1) AS closures " +
      "FROM current_timetables t ORDER BY route_id",
    ).all();
    if (routes.length === 0) return error(503, "Timetable data has not been published");
    const closures = routes[0].closures;
    const calendarVersion = routes[0].calendar_version;
    for (const route of routes) {
      delete route.closures;
      delete route.calendar_version;
    }
    return reply({ schema_version: schemaVersion, routes,
      ...(closures ? { calendar_version: calendarVersion, closures: JSON.parse(closures) } : {}) });
  });
}

function parseRoutePayload(route) {
  return {
    schema_version: schemaVersion,
    route_id: route.route_id,
    route_name: route.route_name,
    version: route.version,
    updated_at: route.updated_at,
    source_revised_on: route.source_revised_on ?? null,
    schedules: JSON.parse(route.schedules),
    buses: JSON.parse(route.buses),
  };
}

async function queryTimetablePayload(env, routeId, targetVersion = null) {
  await allowDatabaseRead(env);
  const route = targetVersion === null
    ? await env.DB.prepare("SELECT * FROM current_timetables WHERE route_id = ?").bind(routeId).first()
    : await env.DB.prepare("SELECT * FROM timetable_revisions WHERE route_id = ? AND version = ?")
        .bind(routeId, targetVersion).first();
  return route ? parseRoutePayload(route) : null;
}

function versionedCacheURL(url, targetVersion) {
  const cacheURL = new URL(url);
  cacheURL.searchParams.set("target_version", String(targetVersion));
  return cacheURL;
}

async function cachedRouteVersion(url, routeId) {
  const catalogURL = new URL("/api/v1/routes", url);
  const cachedCatalog = await caches.default.match(cacheKeyRequest(catalogURL)).catch(() => undefined);
  if (!cachedCatalog) return null;
  const catalog = await cachedCatalog.json().catch(() => null);
  const route = catalog?.routes?.find(entry => entry.id === routeId);
  return Number.isSafeInteger(route?.version) && route.version > 0 ? route.version : null;
}

async function currentTimetable(url, env, ctx, routeId, targetVersion = null) {
  const baseFullURL = new URL(`/api/v1/timetables/${routeId}`, url);
  if (targetVersion !== null) {
    return cached(versionedCacheURL(baseFullURL, targetVersion), ctx, async () => {
      const payload = await queryTimetablePayload(env, routeId, targetVersion);
      return payload ? reply(payload) : error(404, "Unknown route");
    });
  }
  // Never serve or store an unversioned entry. If the catalog was evicted, rebuild it
  // (one shared D1 read, cached for all routes) and pin the route to its catalog version.
  let catalogVersion = await cachedRouteVersion(url, routeId);
  if (catalogVersion === null) {
    const catalogResponse = await routeCatalog(url, env, ctx);
    if (catalogResponse.status !== 200) return catalogResponse;
    const route = (await catalogResponse.json()).routes.find(entry => entry.id === routeId);
    if (!route) return error(404, "Unknown route");
    catalogVersion = route.version;
  }
  return currentTimetable(url, env, ctx, routeId, catalogVersion);
}

async function cachedDelta(url, env, ctx, routeId, since, currentResponse) {
  if (currentResponse.status !== 200) return currentResponse;
  const { version } = await currentResponse.clone().json();
  if (since > version) return versionUnavailable();
  const deltaResponse = await cached(versionedCacheURL(url, version), ctx,
    () => timetableChanges(env, routeId, since, currentResponse));
  if (deltaResponse.headers.get("X-Timetable-Cache") !== "HIT" &&
      currentResponse.headers.get("X-Timetable-Cache") === "HIT" &&
      (since === 0 || since === version)) {
    deltaResponse.headers.set("X-Timetable-Cache", "HIT");
  }
  return deltaResponse;
}

async function timetableChanges(env, routeId, since, currentResponse) {
  if (currentResponse.status !== 200) return currentResponse;
  const { buses, ...snapshot } = await currentResponse.json();
  if (since > snapshot.version) return versionUnavailable();
  if (since === 0) return reply({ ...snapshot, upserts: buses, deleted_ids: [] });
  if (since === snapshot.version) return reply({ ...snapshot, upserts: [], deleted_ids: [] });

  if (!await allowHistoryRead(env)) return versionUnavailable();
  const previous = await env.DB.prepare("SELECT buses FROM timetable_revisions WHERE route_id = ? AND version = ?")
    .bind(routeId, since).first();
  // A gap below the current version is never filled later, so remember it like a result.
  if (!previous) {
    return new Response(null, { headers: { "Cache-Control": publicCacheControl, [missingVersionHeader]: "1" } });
  }
  const oldBuses = new Map(JSON.parse(previous.buses).map(bus => [bus.id, JSON.stringify(bus)]));
  const currentIds = new Set(buses.map(bus => bus.id));
  return reply({
    ...snapshot,
    upserts: buses.filter(bus => oldBuses.get(bus.id) !== JSON.stringify(bus)),
    deleted_ids: [...oldBuses.keys()].filter(id => !currentIds.has(id)),
  });
}

async function serve(url, env, ctx, match, since, targetVersion = null) {
  switch (url.pathname) {
    case "/health":
      // Liveness only. Timetable readiness can be checked through /api/v1/routes.
      return Response.json({ status: "ok", schema_version: schemaVersion }, {
        headers: { ...securityHeaders, "Cache-Control": "no-store" },
      });
    case "/api/v1/routes":
      return routeCatalog(url, env, ctx);
    case "/api/v1/stops":
      return cached(url, ctx, async () => {
        await allowDatabaseRead(env);
        const { results: stops } = await env.DB.prepare(
          "SELECT id, name, latitude, longitude FROM stops ORDER BY id",
        ).all();
        return reply({ stops });
      });
    default: {
      if (targetVersion === null) {
        targetVersion = await cachedRouteVersion(url, match[1]);
      }
      if (url.pathname.startsWith("/api/v1/trips/")) {
        // Use the same cache entry and expiry as the corresponding v1 snapshot.
        const original = new URL(url);
        original.pathname = original.pathname.replace("/trips/", "/timetables/");
        const response = await serve(original, env, ctx, match, since, targetVersion);
        if (response.status !== 200) return response;
        const compact = await reply({ ...await response.json(), schedules: [] });
        compact.headers.set("X-Timetable-Cache", response.headers.get("X-Timetable-Cache"));
        return compact;
      }
      if (match[2]) {
        if (targetVersion !== null) {
          const preCached = await caches.default.match(cacheKeyRequest(versionedCacheURL(url, targetVersion)))
            .catch(() => undefined);
          if (preCached) return fromCacheEntry(preCached, true);
        }
        const current = await currentTimetable(url, env, ctx, match[1], targetVersion);
        return cachedDelta(url, env, ctx, match[1], since, current);
      }
      return currentTimetable(url, env, ctx, match[1], targetVersion);
    }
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
      if (request.url.length > 2048) return error(414, "URL too long");
      const url = new URL(request.url);
      if (url.protocol !== "https:" && !["localhost", "127.0.0.1", "[::1]"].includes(url.hostname)) {
        url.protocol = "https:";
        return new Response(null, { status: 308, headers: { ...securityHeaders, Location: url.href } });
      }
      if (url.pathname === "/api/v1/inquiries") {
        return await handleInquiry(request, env, ctx, client, url);
      }
      const { success } = await env.REQUEST_LIMITER.limit({ key: client });
      if (!success) return tooManyRequests();
      if (request.method !== "GET" && request.method !== "HEAD") {
        return error(405, "Read-only timetable API", { Allow: "GET, HEAD" });
      }
      if ((request.headers.get("If-None-Match") || "").length > 2048) {
        return error(431, "Request headers too large");
      }
      const match = url.pathname.match(/^\/api\/v1\/(?:timetables|trips)\/([a-z0-9-]{1,80})(\/changes)?$/);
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
