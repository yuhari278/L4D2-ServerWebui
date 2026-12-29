// The Recap page: who shot their friends the most, and every match of a month.
import { api } from "./api.js";
import { placeName, campaignOf } from "./store.js";
import { $, act, copy, el, note } from "./ui.js";

let data = { months: [], people: [], matches: [] };
const RESULTS = { won: "Finished", done: "Stopped after", lost: "Lost at", left: "Left at" };
const AWARDS = [["zombies", "Most zombies"], ["specials", "Most special infected"], ["revives", "Most friends picked up"],
  ["heals", "Most friends healed"], ["falls", "Most times down"], ["deaths", "Most deaths"]];
const monthName = m => new Date(`${m}-15T12:00`).toLocaleDateString("en", { month: "long", year: "numeric" });
const count = (n, one, many = one + "s") => `${n.toLocaleString("en")} ${n === 1 ? one : many}`;
const titleOf = map => campaignOf(map)?.title || map;

export function setup() {
  $("month").onchange = () => act($("month"), load);
  $("copy-recap").onclick = async () => note(await copy(asText()) ? "Recap copied" : "Your browser blocked copying", false);
}

export async function load() {
  data = await api("/api/recap" + ($("month").value ? "?month=" + $("month").value : ""));
  $("month").replaceChildren(...data.months.map(m => new Option(monthName(m), m)));
  $("month").value = data.month;
  render();
}

const winners = key => {
  const most = Math.max(0, ...data.people.map(p => p[key]));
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
    return w ? [el("dt", label), el("dd", `${w.names}, ${w.most.toLocaleString("en")}`)] : [];
  }));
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

function asText() {
  const [title, text] = headline(), lines = [`L4D2 recap, ${monthName(data.month)}`, "", `${title}! ${text}`, "", "Friendly fire:"];
  data.people.forEach((p, i) => lines.push(`${i + 1}. ${p.name}: ${p.damage} damage, ${p.downs} downed, ${p.kills} killed`));
  lines.push("");
  for (const [key, label] of AWARDS) { const w = winners(key); if (w) lines.push(`${label}: ${w.names} (${w.most})`) }
  lines.push("", `${count(data.matches.length, "match", "matches")} played.`);
  return lines.join("\n");
}
