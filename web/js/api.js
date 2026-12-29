// Talks to the page's server.
let onLogin = () => {};
export const whenLoggedOut = work => { onLogin = work };

export async function request(path, data) {
  let r;
  try {
    r = await fetch(path, data === undefined ? {} : {
      method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(data) });
  } catch { throw new Error("Can't reach the server. Check that the machine is on.") }
  if (r.status === 401) { onLogin(); throw new Error("Log in to continue") }
  if (!r.ok) throw new Error((await r.json().catch(() => ({}))).error || "Something went wrong");
  return r;
}
export const api = async (path, data) => (await request(path, data)).json();
