// Small helpers used by every page.
export const $ = id => document.getElementById(id);

export function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text != null) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}

let timer;
export function note(text, bad) {
  $("note").textContent = text; $("note").className = bad ? "bad" : ""; $("note").hidden = false;
  clearTimeout(timer); timer = setTimeout(() => { $("note").hidden = true }, bad ? 9000 : 4000);
}

// Runs an action with its button disabled, and shows any error.
export async function act(button, work) {
  if (button) button.disabled = true;
  try { await work() } catch (e) { note(e.message, true) } finally { if (button) button.disabled = false }
}

export function ask(title, text, yes) {
  $("ask-title").textContent = title; $("ask-text").textContent = text; $("ask-yes").textContent = yes;
  $("ask").returnValue = ""; $("ask").showModal();
  return new Promise(done => $("ask").addEventListener("close", () => done($("ask").returnValue === "yes"), { once: true }));
}

export const submit = (id, work) => $(id).addEventListener("submit", e => {
  e.preventDefault(); work(e.target, e.submitter || e.target.querySelector("button"));
});

export async function copy(text) {
  try { await navigator.clipboard.writeText(text); return true } catch { /* blocked on plain http */ }
  const t = el("textarea"); t.value = text; t.className = "sr"; document.body.append(t); t.select();
  const ok = document.execCommand("copy"); t.remove(); return ok;
}
