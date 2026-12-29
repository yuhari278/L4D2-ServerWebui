// The players along the bottom. The bar is the connection: long and green is good.
import { api } from "./api.js";
import { store } from "./store.js";
import { $, act, ask, el, note } from "./ui.js";

export function render(refresh) {
  const { players, slots, power } = store.game;
  $("players").replaceChildren(...players.map(p => {
    const li = el("li"), b = el("button", p.name), bar = el("div", null, "bar"), fill = el("i", null, p.ping > 200 ? "down" : p.ping > 110 ? "hurt" : "");
    fill.style.width = Math.max(12, 100 - p.ping / 3) + "%";
    b.setAttribute("aria-label", `${p.name}, ${p.ping} ms ping`); b.title = `${p.ping} ms ping`;
    b.onclick = async () => {
      if (await ask(p.name, `Ping ${p.ping} ms, here for ${p.time}. After a kick they can join again straight away.`, "Kick"))
        act(null, async () => { await api("/api/kick", { id: p.id }); note(`Kicked ${p.name}`); await refresh() });
    };
    bar.append(fill); li.append(b, bar); return li;
  }), ...Array.from({ length: power === "off" ? 0 : Math.max(0, slots - players.length) }, () => {
    const li = el("li"); li.append(el("span", power === "on" ? "Open" : "\u00a0", "open"), el("div", null, "bar")); return li;
  }));
}
