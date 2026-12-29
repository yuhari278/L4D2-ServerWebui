// Starts the page, switches between its parts and keeps it up to date.
import { api, whenLoggedOut } from "./api.js";
import * as log from "./console.js";
import * as maps from "./maps.js";
import * as play from "./play.js";
import * as players from "./players.js";
import * as recap from "./recap.js";
import * as settings from "./settings.js";
import { store, interrupts, placeName } from "./store.js";
import { $, act, ask, submit } from "./ui.js";

const VIEWS = ["play", "maps", "recap", "settings", "console"];
let build, poll, lastJob = "", closedJob = 0;

function route() {
  const view = VIEWS.includes(location.hash.slice(1)) ? location.hash.slice(1) : "play";
  for (const v of VIEWS) $("view-" + v).hidden = v !== view;
  for (const a of document.querySelectorAll("nav a")) {
    if (a.hash === "#" + view) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
  }
  scrollTo(0, 0);
  if (view === "console" && !$("app").hidden) act(null, log.load);
  if (view === "recap" && !$("app").hidden) act(null, recap.load);
}

function status() {
  const { power, map, next, players, stops_in: left } = store.game;
  if (power === "off") return store.game.wakes ? "Off. It turns on when someone joins." : "Off";
  if (power === "starting") return next ? `Starting, then ${placeName(next)}` : "Starting. This can take a minute.";
  if (next && next !== map) return `Moving to ${placeName(next)}`;
  const idle = players.length || left == null ? "" : left < 1 ? ". Nobody is on, so it stops within a minute." : `. Nobody is on, so it stops in ${left} min.`;
  return `Playing ${placeName(map)}${idle}`;
}

function render() {
  const { power, name } = store.game;
  $("app").className = power;
  $("name").textContent = document.title = name;
  $("status").textContent = status();
  $("update").hidden = !store.game.update;
  $("restart").hidden = $("stop").hidden = power === "off";
  play.render(); players.render(refresh); settings.render(); job();
  document.documentElement.style.setProperty("--hud", document.querySelector("footer").offsetHeight + "px");
}

function job() {
  const { job } = store.game;
  $("job").hidden = !job?.id || job.id === closedJob;
  if (!job?.id) return;
  $("job").className = job.running ? "" : job.ok ? "done" : "bad";
  $("job-title").textContent = job.title + (job.running ? "…" : job.ok ? ": done" : ": failed");
  $("job-close").hidden = job.running;
  if (!job.running && !job.ok) $("job").querySelector("details").open = true;
  if ($("job-output").textContent !== job.output) { $("job-output").textContent = job.output; $("job-output").scrollTop = 1e9 }
  if (lastJob === job.id + "running" && !job.running) Promise.all([loadCampaigns(), settings.load()]).then(render, () => {});
  lastJob = job.id + (job.running ? "running" : "");
}

async function loadCampaigns() {
  store.campaigns = (await api("/api/maps")).campaigns;
  play.fill(); maps.fill(); settings.fillCampaigns();
}

async function refresh() {
  clearTimeout(poll);
  await act(null, async () => { store.game = await api("/api/state"); render() });
  // The page was updated on the server. Load the new one, but never lose changes that aren't saved.
  if (build && store.game.build !== build && !settings.changed().length) return location.reload();
  build ??= store.game.build;
  const busy = store.game.job?.running || store.game.power === "starting" || store.game.next;
  if (!$("app").hidden && !document.hidden) poll = setTimeout(refresh, busy ? 2000 : 8000);
}

function showLogin() { clearTimeout(poll); $("app").hidden = true; $("login").hidden = false; $("password").focus() }

async function open() {
  try {
    store.game = await api("/api/state");
    await loadCampaigns(); await settings.load();
  } catch { return showLogin() }
  $("login").hidden = $("note").hidden = true; $("app").hidden = false;
  route(); refresh();
}

whenLoggedOut(showLogin);
play.setup(refresh); maps.setup(refresh); settings.setup(refresh); recap.setup(); log.setup();
addEventListener("hashchange", route);
document.addEventListener("visibilitychange", () => { if (!document.hidden && !$("app").hidden) refresh() });
submit("login-form", (_, button) => act(button, async () => {
  const r = await fetch("/api/login", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ password: $("password").value }) });
  if (!r.ok) throw new Error((await r.json()).error);
  $("password").value = ""; await open();
}));
for (const [id, title, yes] of [["restart", "Restart the server?", "Restart"], ["stop", "Stop the server?", "Stop"]])
  $(id).onclick = async () => {
    if (store.game.players.length && !await ask(title, interrupts(), yes)) return;
    act($(id), async () => { await api("/api/power", { action: id }); await refresh() });
  };
$("job-close").onclick = () => { closedJob = store.game.job.id; render() };
$("logout").onclick = () => act(null, async () => { await api("/api/logout", {}); showLogin() });
open();
