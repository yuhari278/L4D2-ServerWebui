// The Recap page: who shot their friends the most, everyone's stats, and every match of a month.
import { api } from "./api.js";
import { placeName, campaignOf } from "./store.js";
import { $, act, copy, el, note } from "./ui.js";

let data = { months: [], people: [], matches: [] };
const RESULTS = { won: "Finished", done: "Stopped after", lost: "Lost at", left: "Left at" };
const AWARDS = [["zombies", "Most zombies"], ["specials", "Most special infected"], ["revives", "Most friends picked up"],
  ["heals", "Most friends healed"], ["saves", "Saved the most friends from special infected"], ["headshots", "Most headshots"],
  ["accuracy", "Best aim"], ["tank_damage", "Most damage to Tanks"], ["witches_startled", "Startled the most Witches"],
  ["caught", "Caught by special infected the most"], ["falls", "Most times down"], ["deaths", "Most deaths"]];
const STATS = {
  "Shooting": [["zombies", "Zombies killed"], ["headshots", "Headshot kills"], ["accuracy", "Shots that hit"], ["weapon", "Favourite weapon"],
    ["shoves", "Shoves"]],
  "Special infected": [["specials", "Killed in total"], ["smokers", "Smokers"], ["boomers", "Boomers"], ["hunters", "Hunters"],
    ["spitters", "Spitters"], ["jockeys", "Jockeys"], ["chargers", "Chargers"], ["tanks", "Tanks"], ["witches", "Witches"],
    ["special_damage", "Damage to special infected"], ["tank_damage", "Damage to Tanks"], ["witch_damage", "Damage to Witches"]],
  "Helping": [["revives", "Friends picked up"], ["saves", "Saved from special infected"], ["heals", "Friends healed"],
    ["gifts", "Pills and adrenaline given"], ["defibs", "Brought back with a defibrillator"], ["closets", "Let out of a rescue closet"]],
  "Items used": [["medkits", "First aid kits"], ["pills", "Pain pills"], ["adrenaline", "Adrenaline"], ["molotovs", "Molotovs"],
    ["pipe_bombs", "Pipe bombs"], ["bile_jars", "Bile jars"]],
  "Trouble": [["taken", "Health lost to zombies"], ["falls", "Times down"], ["deaths", "Deaths"], ["caught", "Caught by special infected"],
    ["ledges", "Hung from a ledge"], ["biled", "Covered in bile"], ["witches_startled", "Witches startled"]],
  "Playing": [["seconds", "Time played"], ["chapters", "Chapters"], ["survived", "Chapters survived"], ["jumps", "Jumps"]],
};
const WEAPONS = { smg: "Uzi", smg_silenced: "Silenced SMG", smg_mp5: "MP5", pumpshotgun: "Pump shotgun", shotgun_chrome: "Chrome shotgun",
  autoshotgun: "Auto shotgun", shotgun_spas: "Combat shotgun", rifle: "M16", rifle_ak47: "AK-47", rifle_desert: "Combat rifle",
  rifle_sg552: "SG 552", rifle_m60: "M60", sniper_military: "Military sniper", sniper_awp: "AWP", sniper_scout: "Scout",
  pistol_magnum: "Magnum", melee: "Melee weapon", inferno: "Fire", explosion: "Explosions" };
const ENOUGH_SHOTS = 100;   // fewer than this says nothing about someone's aim
const weaponName = w => WEAPONS[w] || w[0].toUpperCase() + w.slice(1).replaceAll("_", " ");
const time = s => s < 3600 ? `${Math.round(s / 60)} min` : `${Math.floor(s / 3600)} h ${Math.round(s % 3600 / 60)} min`;
const format = (key, n) => key === "accuracy" ? n + "%" : key === "seconds" ? time(n) : n.toLocaleString("en");
const monthName = m => new Date(`${m}-15T12:00`).toLocaleDateString("en", { month: "long", year: "numeric" });
const count = (n, one, many = one + "s") => `${n.toLocaleString("en")} ${n === 1 ? one : many}`;
const titleOf = map => campaignOf(map)?.title || map;

export function setup() {
  $("month").onchange = () => act($("month"), load);
  $("copy-recap").onclick = async () => note(await copy(asText()) ? "Recap copied" : "Your browser blocked copying", false);
}

export async function load() {
  data = await api("/api/recap" + ($("month").value ? "?month=" + $("month").value : ""));
  for (const p of data.people) {
    Object.assign(p, p.stat);
    if (p.shots >= ENOUGH_SHOTS) p.accuracy = Math.min(100, Math.round(100 * (p.hits || 0) / p.shots));
    [p.weapon] = Object.entries(p.weapon).filter(([w]) => w !== "other").sort((a, b) => b[1] - a[1]).map(([w]) => weaponName(w));
  }
  $("month").replaceChildren(...data.months.map(m => new Option(monthName(m), m)));
  $("month").value = data.month;
  render();
}

const winners = key => {
  const most = Math.max(0, ...data.people.map(p => p[key] || 0));
  return most ? { most, names: data.people.filter(p => p[key] === most).map(p => p.name).join(" and ") } : null;
};

function headline() {
  const [first, second] = data.people;
  if (!first?.damage) return ["Nobody shot a friend", "Not even once. Suspicious."];
  if (second?.damage === first.damage) return [`${first.name} and ${second.name} are tied`, `${first.damage} damage to friends each.`];
  const extra = [first.downs && `put friends on the ground ${count(first.downs, "time")}`, first.kills && `killed ${count(first.kills, "friend")}`].filter(Boolean);
  return [`${first.name} shot friends the most`, `${first.damage.toLocaleString("en")} damage to friends${extra.length ? ", " + extra.join(" and ") : ""}.`
    + (first.target ? ` Favourite target: ${first.target.name}.` : "")];
}

function render() {
  const any = data.matches.length > 0;
  $("recap-empty").hidden = any; $("recap-body").hidden = $("month").hidden = $("copy-recap").hidden = !any;
  if (!any) return;
  [$("recap-title").textContent, $("recap-text").textContent] = headline();
  const top = data.people[0].damage || 1;
  $("friendly-fire").replaceChildren(...data.people.map(p => {
    const row = el("tr"), name = el("th", p.name), bar = el("div", null, "bar"), fill = el("i");
    name.scope = "row"; fill.style.width = 100 * p.damage / top + "%";
    fill.className = p.damage > top * .66 ? "down" : p.damage > top * .33 ? "hurt" : "";
    bar.append(fill); name.append(bar);
    row.append(name, ...[p.damage, p.downs, p.kills].map(n => el("td", n.toLocaleString("en"))));
    return row;
  }));
  $("awards").replaceChildren(...AWARDS.flatMap(([key, label]) => {
    const w = winners(key);
    return w ? [el("dt", label), el("dd", `${w.names}, ${format(key, w.most)}`)] : [];
  }));
  renderStats();
  $("matches").replaceChildren(...data.matches.map(m => {
    const li = el("li"), when = new Date(m.start * 1000);
    const day = when.toLocaleDateString("en", { weekday: "short", day: "numeric", month: "short" });
    const how = m.result === "won" ? RESULTS.won : `${RESULTS[m.result] || "Played"} ${placeName(m.map).split(", ").pop()}`;
    li.append(el("b", titleOf(m.campaign)), el("span", `${day}, ${count(Math.max(1, Math.round((m.end - m.start) / 60)), "minute")}`, "dim"),
      el("span", how + (m.wipes ? `. The whole team died ${count(m.wipes, "time")}.` : ".")),
      el("small", m.people.join(", ") + (m.worst ? `. Most friendly fire: ${m.worst.name}, ${m.worst.damage}` : "")));
    return li;
  }));
}

// One column for each player. Leaves out what nobody did.
function renderStats() {
  const cell = (tag, text, scope) => { const c = el(tag, text); if (scope) c.scope = scope; return c };
  const head = el("thead"), names = el("tr");
  names.append(el("td"), ...data.people.map(p => cell("th", p.name, "col")));
  head.append(names);
  const groups = Object.entries(STATS).flatMap(([title, rows]) => {
    const used = rows.filter(([key]) => data.people.some(p => p[key]));
    if (!used.length) return [];
    const body = el("tbody"), first = el("tr"), name = cell("th", title, "rowgroup");
    name.colSpan = data.people.length + 1; first.append(name); first.className = "group";
    body.append(first, ...used.map(([key, label]) => {
      const row = el("tr"), most = Math.max(...data.people.map(p => +p[key] || 0));
      row.append(cell("th", label, "row"), ...data.people.map(p => {
        const value = p[key];
        const td = el("td", key === "weapon" ? value || "–" : value === undefined ? key === "accuracy" ? "–" : "0" : format(key, value));
        if (value && value === most && data.people.length > 1) td.className = "most";
        return td;
      }));
      return row;
    }));
    return [body];
  });
  $("stats").replaceChildren(head, ...groups);
  $("stats-old").hidden = data.people.some(p => Object.keys(p.stat).length);
}

function asText() {
  const [title, text] = headline(), lines = [`L4D2 recap, ${monthName(data.month)}`, "", `${title}! ${text}`, "", "Friendly fire:"];
  data.people.forEach((p, i) => lines.push(`${i + 1}. ${p.name}: ${p.damage} damage, ${p.downs} downed, ${p.kills} killed`));
  lines.push("");
  for (const [key, label] of AWARDS) { const w = winners(key); if (w) lines.push(`${label}: ${w.names} (${format(key, w.most)})`) }
  lines.push("", `${count(data.matches.length, "match", "matches")} played.`);
  return lines.join("\n");
}
