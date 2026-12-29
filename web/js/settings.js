// The Settings page. Every field's name is the name used in settings.conf.
import { api, request } from "./api.js";
import { store, interrupts } from "./store.js";
import { $, act, ask, copy, el, note, submit } from "./ui.js";

// The same lists as in l4d2kit/api.py.
const LIVE = ["ZOMBIE_MODE", "ZOMBIE_PERCENT", "CHALLENGE", "SPECIALS", "MAP_VOTE", "MATCH_LOG"];   // changed in the running game
const NO_RESTART = ["SERVER_ADDRESS", "STOP_WHEN_EMPTY", "WAKE_ON_JOIN", ...LIVE];
const form = $("settings-form");
export const changed = () => [...new FormData(form)].filter(([k, v]) => v !== store.settings[k]);
const restarts = () => store.game.power !== "off" && changed().some(([k]) => !NO_RESTART.includes(k));

export function setup(refresh) {
  form.addEventListener("input", render);
  submit("settings-form", async (_, button) => {
    if (restarts() && store.game.players.length && !await ask("Save and restart the server?", interrupts(), "Save and restart")) return;
    act(button, async () => {
      const r = await api("/api/settings", Object.fromEntries(changed()));
      note(r.changed ? "Settings saved" : "Nothing to save"); await load(); await refresh();
    }).then(render);
  });
  $("invite-file").onclick = e => act(e.target, async () => {
    if (changed().length) throw new Error("Save your changes first");
    const a = el("a"); a.href = URL.createObjectURL(await (await request("/api/invite")).blob());
    a.download = "invite.html"; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    note("Saved to your downloads. Send it only to friends: it has the password.");
  });
  $("copy-link").onclick = async () => {
    if (await copy($("link").value)) note("Invite link copied");
    else { location.hash = "settings"; $("link").focus(); $("link").select(); note("Press Ctrl+C to copy the link") }
  };
}

function pick(field, value) {
  if (field.tagName === "SELECT" && ![...field.options].some(o => o.value === value)) field.append(new Option(value, value));
  field.value = value;
}

export function fillCampaigns() {
  const first = form.elements.START_MAP, keep = first.value;
  first.replaceChildren(...store.campaigns.map(c => new Option(c.title, c.map)));
  if (keep) pick(first, keep);
}

export async function load() {
  store.settings = await api("/api/settings");
  for (const [k, v] of Object.entries(store.settings)) if (form.elements[k]) pick(form.elements[k], v);
  $("maps-form").elements.WORKSHOP.value = store.settings.WORKSHOP.replaceAll(" ", "\n");
  const { url } = await api("/api/link");
  $("link").value = url; $("link-row").hidden = $("copy-link").hidden = !url;
  render();
}

function zombies() {
  const manual = form.elements.ZOMBIE_MODE.value === "manual", percent = +form.elements.ZOMBIE_PERCENT.value;
  $("zombies-auto").hidden = manual; $("zombies-manual").hidden = !manual;
  $("zombies-note").textContent = manual ? "The same for any number of players" : "Grows with the number of players";
  $("zombies-amount").textContent = percent === 100 ? "Normal" : `${percent / 100} times normal`;
  form.elements.ZOMBIE_PERCENT.setAttribute("aria-valuetext", $("zombies-amount").textContent);
}

export function render() {
  zombies();
  const { version, update, kit } = store.game;
  $("versions").textContent = `Game version ${version || "unknown"}${update ? ", an update is out" : update === false ? ", up to date" : ""}. Kit version ${kit}.`;
  const n = changed().length;
  $("save").disabled = !n;
  $("save").textContent = restarts() ? "Save and restart" : "Save";
  $("save-note").textContent = !n ? "" : restarts() ? "The server restarts to use these changes." : store.game.power === "off" ? "Used the next time the server starts." : changed().some(([k]) => LIVE.includes(k)) ? "Changes the game straight away. Nobody is disconnected." : "No restart needed.";
}
