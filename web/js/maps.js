// The Maps page: Workshop links and what is on the server.
import { api } from "./api.js";
import { show } from "./pictures.js";
import { store, interrupts } from "./store.js";
import { $, act, ask, el, submit } from "./ui.js";

export function setup(refresh) {
  submit("maps-form", async (form, button) => {
    if (store.game.players.length && !await ask("Download maps?", "The server restarts when the download is done. " + interrupts(), "Download")) return;
    act(button, async () => {
      await api("/api/settings", { WORKSHOP: form.elements.WORKSHOP.value });
      await api("/api/sync", {}); await refresh();
    });
  });
}

export function fill() {
  const own = store.campaigns.filter(c => c.custom);
  $("installed").replaceChildren(...own.map(c => {
    const li = el("li"), picture = el("canvas"), text = el("div");
    show(picture, "tile", c.map);
    text.append(el("b", c.title), el("small", c.chapters.length === 1 ? "1 chapter" : `${c.chapters.length} chapters`));
    li.append(picture, text); return li;
  }), ...own.length ? [] : [el("li", "No custom maps yet. Paste a link to add one.", "dim")]);
}
