export const STEPS = ["signup", "verify_email", "shipping_address", "done"];

// ── bearer token ────────────────────────────────────────────────────
// Auth is a stateless JWT now (no cookie session). The token is issued by the
// backend on signup/login and refreshed on every response that returns a user,
// so the SPA always holds up-to-date claims (role/step changes take effect at
// once). We persist it so a page reload stays signed in.
const TOKEN_KEY = "basic4_token";

export const getToken   = () => localStorage.getItem(TOKEN_KEY);
export const setToken   = (t) => { if (t) localStorage.setItem(TOKEN_KEY, t); };
export const clearToken = () => localStorage.removeItem(TOKEN_KEY);

const authHeader = () => {
  const t = getToken();
  return t ? { Authorization: `Bearer ${t}` } : {};
};

// Stash a refreshed token whenever a response carries one.
const captureToken = (data) => { if (data && data.token) setToken(data.token); };

export const api = async (path, opts = {}) => {
  const res = await fetch(path, {
    headers: { "Content-Type": "application/json", ...authHeader() },
    credentials: "same-origin",
    ...opts,
    body: opts.body ? JSON.stringify(opts.body) : undefined
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw Object.assign(new Error(data.error || "request failed"), { field: data.field });
  }
  captureToken(data);
  return data;
};

// Multipart upload — let the browser set the Content-Type boundary, so we do
// NOT spread the JSON headers from `api` (but we still send the bearer token).
export const apiUpload = async (path, formData) => {
  const res = await fetch(path, {
    method: "POST",
    headers: { ...authHeader() },
    credentials: "same-origin",
    body: formData
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw Object.assign(new Error(data.error || "upload failed"), { field: data.field });
  }
  captureToken(data);
  return data;
};
