// The Console page: the server's output, and commands to it.
import { api } from "./api.js";
import { store } from "./store.js";
import { $, act, submit } from "./ui.js";

export async function load() {
  $("log").textContent = (await api("/api/logs")).text || "Nothing yet. Start the server to see its output.";
  $("log").scrollTop = 1e9;
}

export function setup() {
  $("reload-log").onclick = e => act(e.target, load);
  submit("command-form", (_, button) => act(button, async () => {
    const text = $("command").value.trim(); if (!text) return;
    if (store.game.power !== "on") throw new Error("Start the server first");
    const r = await api("/api/command", { command: text });
    $("log").textContent += `\n> ${text}\n${r.output || "(no reply)"}`; $("log").scrollTop = 1e9; $("command").value = "";
  }));
}
