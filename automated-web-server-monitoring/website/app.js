// The control node publishes status.json once a minute. Polling keeps the UI current.
const REFRESH_SEC = 30;
const STALE_THRESHOLD_SEC = 180;
const MAX_SPARK_POINTS = 20;
const SPARK_STORAGE_KEY = "devops_metric_history";
const byId = (id) => document.getElementById(id);
const metrics = [
  { id: "cpu", field: "cpu", description: "Processor usage" },
  { id: "mem", field: "memory", description: "Physical memory" },
  { id: "disk", field: "disk", description: "Root filesystem (/)" },
];
const services = ["http", "nginx", "nrpe", "ssh", "puppet"];
const views = {
  overview: ["Infrastructure overview", "System health and resource utilization for your managed web server."],
  recovery: ["Recovery activity", "Outcomes and restore times for automated Nginx recovery attempts."],
  architecture: ["System architecture", "Deployment, monitoring, and self-healing across the two-node infrastructure."],
};

let countdown = REFRESH_SEC;
let paused = false;
let fetching = false;
let lastSnapshot = null;

function loadHistory() {
  try {
    const stored = JSON.parse(sessionStorage.getItem(SPARK_STORAGE_KEY));
    if (stored && metrics.every(({ id }) => Array.isArray(stored[id]))) return stored;
  } catch (_) {}
  return { cpu: [], mem: [], disk: [] };
}
const historySamples = loadHistory();

function recordSamples(snapshot, resources) {
  if (snapshot && historySamples.snapshot === snapshot) return;
  for (const { id, field } of metrics) {
    const value = resources[field + "_percent"];
    if (Number.isFinite(value)) {
      const series = historySamples[id];
      series.push(Math.min(100, Math.max(0, value)));
      historySamples[id] = series.slice(-MAX_SPARK_POINTS);
    }
  }
  historySamples.snapshot = snapshot;
  try { sessionStorage.setItem(SPARK_STORAGE_KEY, JSON.stringify(historySamples)); } catch (_) {}
}

function drawSparkline(id, values) {
  const svg = byId(id);
  svg.replaceChildren();
  if (!values.length) return;
  const points = values.map((value, index) => {
    const x = values.length === 1 ? 116 : 3 + 113 * index / (values.length - 1);
    return [x, 25 - value * .22];
  });
  const ns = "http://www.w3.org/2000/svg";
  const line = document.createElementNS(ns, "polyline");
  line.setAttribute("points", points.map(point => point.join(",")).join(" "));
  line.setAttribute("fill", "none");
  line.setAttribute("stroke", "currentColor");
  line.setAttribute("stroke-width", "2");
  line.setAttribute("stroke-linejoin", "round");
  const dot = document.createElementNS(ns, "circle");
  const [x, y] = points[points.length - 1];
  dot.setAttribute("cx", x);
  dot.setAttribute("cy", y);
  dot.setAttribute("r", "2.5");
  dot.setAttribute("fill", "currentColor");
  svg.append(line, dot);
}

function tone(state) {
  switch (state) {
    case "UP": case "OK": case "HEALTHY": case "SUCCESS": return "ok";
    case "WARNING": case "COOLDOWN_SKIPPED": return "warn";
    case "CRITICAL": case "DOWN": case "UNREACHABLE": case "FAILED": case "ESCALATED": return "crit";
    default: return "idle";
  }
}
function stateLabel(state) {
  if (state === "OK") return state;
  const label = (state || "UNKNOWN").toLowerCase().replace(/_/g, " ");
  return label[0].toUpperCase() + label.slice(1);
}
function setBadge(element, state) {
  element.className = "badge badge-" + tone(state);
  element.textContent = stateLabel(state);
}

function renderResources(resources) {
  for (const { id, field, description } of metrics) {
    const value = resources[field + "_percent"];
    const state = resources[field + "_state"];
    const pct = Number.isFinite(value) ? Math.min(100, Math.max(0, value)) : null;
    setBadge(byId(id + "-badge"), state);
    byId(id + "-pct").textContent = pct ?? "—";
    const progress = byId(id + "-progress");
    if (pct === null) progress.removeAttribute("aria-valuenow");
    else progress.setAttribute("aria-valuenow", String(pct));
    const bar = byId(id + "-bar");
    bar.style.width = (pct ?? 0) + "%";
    bar.dataset.tone = tone(state);
    drawSparkline(id + "-spark", historySamples[id]);
    byId(id + "-detail").textContent = resources[field + "_detail"] || description;
  }
  const uptime = resources.uptime || "";
  const detail = byId("uptime-detail");
  byId("uptime-value").textContent = formatUptime(uptime);
  detail.textContent = uptime.split("|")[0].replace(/^OK\s*-\s*System\s+/i, "").trim() || "Time since last boot";
  detail.title = uptime;
}

function formatUptime(output) {
  const match = output.match(/\b(?:uptime=|up\s+)(\d+)s\b/i);
  if (!match) {
    // Nagios usually publishes the readable plugin output without performance data.
    const units = { year: "y", month: "mo", week: "w", day: "d", hour: "h", minute: "m", second: "s" };
    const duration = output.toLowerCase().split(/\bup\s+/)[1] || "";
    const parts = duration.matchAll(/(\d+)\s+(year|month|week|day|hour|minute|second)s?\b/g);
    return Array.from(parts, ([, value, unit]) => value + units[unit]).slice(0, 2).join(" ") || "—";
  }
  const seconds = Number(match[1]);
  const days = Math.floor(seconds / 86400);
  const hours = Math.floor(seconds / 3600) % 24;
  const minutes = Math.floor(seconds / 60) % 60;
  if (days) return days + "d " + hours + "h";
  if (hours) return hours + "h " + minutes + "m";
  return minutes ? minutes + "m" : seconds + "s";
}

function renderRecovery(recovery) {
  const values = {
    attempts: recovery.total_attempts ?? "—",
    rate: Number.isFinite(recovery.success_rate_percent) ? recovery.success_rate_percent + "%" : "—",
    mttr: Number.isFinite(recovery.mttr_seconds) ? recovery.mttr_seconds + "s" : "—",
    last: recovery.last_event ? stateLabel(recovery.last_event.outcome) : "None recorded",
  };
  for (const el of document.querySelectorAll("[data-recovery]")) {
    el.textContent = values[el.dataset.recovery];
    if (el.dataset.recovery === "last" && recovery.last_event?.timestamp) {
      const time = document.createElement("small");
      time.textContent = recovery.last_event.timestamp;
      el.append(time);
    }
  }

  const tbody = byId("recovery-history-body");
  tbody.replaceChildren();
  if (!Array.isArray(recovery.history) || !recovery.history.length) {
    const cell = tbody.insertRow().insertCell();
    cell.colSpan = 4;
    cell.className = "empty";
    cell.textContent = "No recovery events recorded.";
    return;
  }
  for (const event of recovery.history) {
    const row = tbody.insertRow();
    row.insertCell().textContent = event.timestamp || "—";
    const badge = document.createElement("span");
    setBadge(badge, event.outcome);
    row.insertCell().append(badge);
    row.insertCell().textContent = Number.isFinite(event.duration_sec) ? event.duration_sec + "s" : "—";
    row.insertCell().textContent = event.message || "—";
  }
}

function setHealth(title, detail, state) {
  byId("overall-title").textContent = title;
  byId("health-detail").textContent = detail;
  byId("overview-card").dataset.tone = tone(state);
}

const healthMessages = {
  HEALTHY: ["All systems operational", "The host and monitored resources are reporting healthy."],
  WARNING: ["Warning detected", "Review the latest resource and service checks below."],
  CRITICAL: ["Critical alert", "Nagios detected a critical resource, service, or host condition."],
  UNKNOWN: ["Health unknown", "Nagios has not confirmed the health of this server."],
};

function renderData(data) {
  const updated = data.generated_at ? "Last update · " + data.generated_at.replace("T", " ").replace(/Z$/, " UTC") : "Update time unavailable";
  byId("last-updated").textContent = updated;
  const age = Math.floor(Date.now() / 1000) - data.generated_epoch;
  const stale = Number.isFinite(data.generated_epoch) && age > STALE_THRESHOLD_SEC;
  const banner = byId("stale-banner");
  const state = data.overall_health || "UNKNOWN";
  if (stale) {
    setHealth("Telemetry is stale", "Last reported system health: " + stateLabel(state) + ".", "WARNING");
    banner.textContent = "Snapshot age: " + Math.floor(age / 60) + " min. Check devops-status-sync.timer on the control node.";
  } else {
    const [title, detail] = Object.hasOwn(healthMessages, state) ? healthMessages[state] : healthMessages.UNKNOWN;
    setHealth(title, detail, state);
  }
  banner.hidden = !stale;
  document.querySelector("[data-snapshot]").textContent = (stale ? "Stale snapshot · " : "") + updated;

  const checks = data.services || {};
  for (const service of services) {
    setBadge(byId("svc-" + service + "-badge"), checks[service]?.state);
    byId("svc-" + service + "-detail").textContent = checks[service]?.detail || "—";
  }
  for (const id of ["host", "nginx", "nrpe", "puppet"]) {
    const state = id === "host" ? data.host_state : checks[id]?.state;
    byId("ov-" + id).textContent = stateLabel(state);
    byId("ov-" + id).dataset.tone = tone(state);
  }
  const latency = checks.http?.response_ms;
  byId("ov-latency").textContent = (Number.isFinite(latency) ? latency : "—") + " ms";
  const resources = data.resources || {};
  recordSamples(data.generated_epoch ?? data.generated_at, resources);
  renderResources(resources);
  renderRecovery(data.recovery || {});
  lastSnapshot = data;
}

function renderUnavailable(missingFeed) {
  byId("stale-banner").hidden = true;
  if (lastSnapshot) {
    setHealth("Monitoring feed interrupted", "Showing the last received snapshot. Refresh to check for an update.", "WARNING");
    document.querySelector("[data-snapshot]").textContent = "Feed interrupted · " + byId("last-updated").textContent;
  } else if (missingFeed || location.protocol === "file:") {
    setHealth("Awaiting telemetry", "Waiting for the control node to publish monitoring data.", "UNKNOWN");
    document.querySelector("[data-snapshot]").textContent = "Recovery data will appear when the monitoring feed is available.";
  } else {
    setHealth("Monitoring feed unavailable", "Check the status.json feed on the managed web server.", "WARNING");
    document.querySelector("[data-snapshot]").textContent = "The monitoring feed is unavailable.";
  }
}

function updatePollControls() {
  const pause = byId("pause-btn");
  const action = paused ? "Resume automatic refresh" : "Pause automatic refresh";
  pause.setAttribute("aria-label", action);
  pause.title = action;
  pause.setAttribute("aria-pressed", String(paused));
  pause.querySelector("use").setAttribute("href", paused ? "#i-play" : "#i-pause");
  byId("poll-label").textContent = paused ? "Resume" : "Auto-refresh";
  byId("countdown-pill").textContent = countdown + "s";
  byId("countdown-pill").hidden = paused;
}

async function fetchStatus() {
  if (fetching) return;
  fetching = true;
  byId("refresh-btn").disabled = true;
  try {
    const response = await fetch("status.json?t=" + Date.now(), { cache: "no-store" });
    if (!response.ok) {
      renderUnavailable(response.status === 404);
      return;
    }
    const data = await response.json();
    if (!data || typeof data !== "object" || Array.isArray(data)) throw new Error("Invalid snapshot");
    renderData(data);
  } catch (_) {
    renderUnavailable();
  } finally {
    fetching = false;
    countdown = REFRESH_SEC;
    byId("refresh-btn").disabled = false;
    updatePollControls();
  }
}

function applyView(focusHeading) {
  const hash = location.hash.slice(1);
  const current = Object.hasOwn(views, hash) ? hash : "overview";
  document.querySelector(".actions").hidden = current === "architecture";
  for (const section of document.querySelectorAll("[data-view]")) section.hidden = section.dataset.view !== current;
  for (const link of document.querySelectorAll("[data-nav]")) {
    if (link.dataset.nav === current) link.setAttribute("aria-current", "page");
    else link.removeAttribute("aria-current");
  }
  const [title, description] = views[current];
  byId("page-title").textContent = title;
  byId("page-description").textContent = description;
  document.title = title + " · Stackwatch";
  if (focusHeading) {
    byId("page-title").focus({ preventScroll: true });
    window.scrollTo(0, 0);
  }
}

const systemTheme = window.matchMedia("(prefers-color-scheme: dark)");
function isDark() {
  const theme = document.documentElement.dataset.theme;
  return theme ? theme === "dark" : systemTheme.matches;
}
function updateThemeControl() {
  const action = "Switch to " + (isDark() ? "light" : "dark") + " theme";
  byId("theme-toggle").setAttribute("aria-label", action);
  byId("theme-toggle").title = action;
}

byId("theme-toggle").addEventListener("click", () => {
  const target = isDark() ? "light" : "dark";
  if ((target === "dark") === systemTheme.matches) delete document.documentElement.dataset.theme;
  else document.documentElement.dataset.theme = target;
  try {
    if (document.documentElement.dataset.theme) localStorage.setItem("color-scheme", target);
    else localStorage.removeItem("color-scheme");
  } catch (_) {}
  updateThemeControl();
});
systemTheme.addEventListener("change", updateThemeControl);
window.addEventListener("storage", (event) => {
  if (event.key !== "color-scheme" && event.key !== null) return;
  if (event.newValue === "light" || event.newValue === "dark") document.documentElement.dataset.theme = event.newValue;
  else delete document.documentElement.dataset.theme;
  updateThemeControl();
});
byId("refresh-btn").addEventListener("click", fetchStatus);
byId("pause-btn").addEventListener("click", () => {
  paused = !paused;
  updatePollControls();
});
window.addEventListener("hashchange", () => applyView(true));
document.querySelector(".skip-link").addEventListener("click", (event) => {
  event.preventDefault();
  byId("main-content").focus();
});
applyView(false);
updateThemeControl();
fetchStatus();
setInterval(() => {
  if (paused || fetching) return;
  countdown -= 1;
  if (countdown <= 0) fetchStatus();
  else byId("countdown-pill").textContent = countdown + "s";
}, 1000);

// A static isometric schematic of the two-node deployment.
function drawTopology(canvas) {
  const w = canvas.clientWidth;
  const h = canvas.clientHeight;
  if (!w || !h) return;
  const ratio = window.devicePixelRatio || 1;
  canvas.width = Math.round(w * ratio);
  canvas.height = Math.round(h * ratio);
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  ctx.scale(ratio, ratio);
  const scale = Math.min(w / 450, h / 164);
  ctx.translate((w - 450 * scale) * .59, (h - 164 * scale) / 2);
  ctx.scale(scale, scale);
  ctx.lineJoin = "round";
  function path(points, stroke, fill) {
    ctx.beginPath();
    points.forEach(([x, y], index) => index ? ctx.lineTo(x, y) : ctx.moveTo(x, y));
    if (fill) { ctx.closePath(); ctx.fillStyle = fill; ctx.fill(); }
    if (stroke) { ctx.strokeStyle = stroke; ctx.stroke(); }
  }
  for (let i = -480; i < 800; i += 25) {
    path([[i, -30], [i + 470, 205]], "#9bf4cf10");
    path([[i, -30], [i - 470, 205]], "#9bf4cf10");
  }
  function server(x, y, tiers, label) {
    // The footprint and the separate chassis faces share one isometric projection.
    path([[x-58,y], [x,y-27], [x+58,y], [x,y+27], [x-58,y]], "#70c5a84d", "#102b2c");
    for (let level = 0; level < tiers; level++) {
      const top = y - 11 - level * 12;
      const left = [x-41, top], front = [x, top+19], right = [x+41, top], back = [x, top-19];
      path([left, front, [x,top+28], [x-41,top+9]], "#72ad9c", "#204643");
      path([front, right, [x+41,top+9], [x,top+28]], "#659e90", "#143436");
      path([left, back, right, front], "#9bd6bd", level === tiers-1 ? "#365e55" : "#294b46");
      for (let slot = 0; slot < 4; slot++) {
        const offset = 7 + slot * 5;
        path([[x-41+offset, top+4+offset*.46],[x-41+offset,top+6.5+offset*.46]], "#a2cbb8");
      }
      path([[x+29,top+9.5],[x+35,top+6.8]], "#92f9c6");
    }
    const cap = y - 11 - (tiers-1)*12;
    path([[x-14,cap],[x,cap-6.5],[x+14,cap],[x,cap+6.5],[x-14,cap]], "#99caba");
    path([[x-6,cap],[x,cap-2.8],[x+6,cap],[x,cap+2.8]], null, "#97d3bb");
    ctx.font = "9px Consolas, monospace";
    ctx.textAlign = "center";
    ctx.fillStyle = "#acd1c2";
    ctx.fillText(label, x, y+42);
  }
  ctx.lineWidth = 1;
  // Route the link along the same grid as the footprints.
  ctx.setLineDash([4, 4]);
  path([[123,113],[181,84],[219,103],[283,71],[337,98]], "#88dbb2");
  ctx.setLineDash([]);
  for (const [x,y] of [[181,84],[219,103],[283,71]]) {
    path([[x-3,y],[x,y-1.6],[x+3,y],[x,y+1.6]], null, "#a4eac5");
  }
  server(112, 115, 3, "CONTROL NODE");
  server(337, 98, 4, "WEB SERVER");
}
const topologyCanvas = byId("topology-art");
new ResizeObserver(() => drawTopology(topologyCanvas)).observe(topologyCanvas);
