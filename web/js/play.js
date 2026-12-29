// The Play page: preview a campaign, choose a chapter, start it.
import { api } from "./api.js";
import { show } from "./pictures.js";
import { store, campaignOf, chapterOf, interrupts } from "./store.js";
import { $, act, ask, el, note, submit } from "./ui.js";

let map = "", byHand = false, refresh;   // map: the chosen chapter. byHand: you picked it, so don't follow the game.

export function setup(refreshState) {
  refresh = refreshState;
  submit("stage", (_, button) => play(button));
  $("chapters").addEventListener("change", e => { map = e.target.value; byHand = true; render() });
}

// Fills the shelves after the list of campaigns changes.
export function fill() {
  for (const [id, custom] of [["shelf-own", true], ["shelf-game", false]]) {
    const list = store.campaigns.filter(c => c.custom === custom);
    $(id).hidden = !list.length;
    $(id).querySelector(".shelf").replaceChildren(...list.map(tile));
  }
  $("stage").dataset.shown = "";
  if (!campaignOf(map)) { map = ""; byHand = false }
}

function tile(c) {
  const b = el("button"), picture = el("canvas");
  b.type = "button"; b.dataset.map = c.map;
  show(picture, "tile", c.map);
  b.append(picture, el("span", c.title), el("small"));
  b.onclick = () => {
    map = c.map; byHand = true; render();
    if ($("stage").getBoundingClientRect().top < 0) $("stage").scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
  };
  return b;
}

export function render() {
  const { power, map: now, next } = store.game, playing = power === "on" ? now : "";
  if (!byHand || !map) {
    const follow = [next, playing, store.settings.START_MAP, store.campaigns[0]?.map].find(m => m && campaignOf(m));
    if (!follow) return;
    map = follow;
  }
  const c = campaignOf(map), current = campaignOf(playing);
  if ($("stage").dataset.shown !== c.map) stage(c);
  for (const label of $("chapters").querySelectorAll("label")) {
    const input = label.querySelector("input");
    input.checked = input.value === map;
    label.querySelector("small").className = input.value === playing ? "playing" : "";
    label.querySelector("small").textContent = input.value === playing ? "Playing now" : "";
  }
  for (const b of document.querySelectorAll(".shelf button")) {
    b.setAttribute("aria-pressed", b.dataset.map === c.map);
    const small = b.querySelector("small"), on = b.dataset.map === current?.map;
    small.className = on ? "playing" : ""; small.textContent = on ? "Playing now" : "";
  }
  const first = map === c.map;
  $("play").disabled = power === "starting";
  $("play").textContent = power === "starting" ? "Server is starting" : power === "off" ? "Start server and play"
    : map === playing ? "Restart this chapter" : first ? `Play ${c.title}` : `Play from ${chapterOf(map).name}`;
}

function stage(c) {
  $("stage").dataset.shown = c.map;
  show($("poster"), "poster", c.map, `${c.title} poster`);
  $("title").textContent = c.title;
  $("tagline").textContent = c.tagline; $("tagline").hidden = !c.tagline;
  $("chapters").replaceChildren($("chapters").firstElementChild, ...c.chapters.map((ch, i) => {
    const label = el("label"), input = el("input", null, "sr"), picture = el("canvas"), text = el("span", `${i + 1}. ${ch.name}`);
    input.type = "radio"; input.name = "chapter"; input.value = ch.map;
    show(picture, "chapter", ch.map);
    text.append(el("small")); label.append(input, picture, text);
    return label;
  }));
}

async function play(button) {
  const { power, players } = store.game, target = map;
  if (power === "on" && players.length && !await ask(`Switch to ${campaignOf(target).title}?`, interrupts(), "Switch")) return;
  await act(button, async () => {
    await api("/api/play", { map: target });
    byHand = false;
    note(power === "on" ? "Changing the map" : "Starting the server. This takes about a minute.");
    if (power === "on") await new Promise(done => setTimeout(done, 3000));
    await refresh();
  });
  render();
}
