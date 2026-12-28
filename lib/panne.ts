// Envoie une panne à l'équipe. Au plus 5 par page ouverte, jamais deux fois la même, et rien pour une simple coupure de réseau.
const sent = new Set<string>();
const NOISE = /^Script error\.?$|ResizeObserver|Failed to fetch|Load failed|NetworkError|network error|ChunkLoadError|Loading chunk|AbortError|aborted|extension:\/\/|NEXT_REDIRECT|NEXT_NOT_FOUND|délai/i;
export function reportError(kind: "page" | "script" | "action" | "lecture", message: string, stack = "") {
  if (typeof window === "undefined" || !message || NOISE.test(message) || /extension:\/\//.test(stack)) return;
  const page = window.location.pathname, key = kind + page + message;
  if (sent.has(key) || sent.size >= 5) return;
  sent.add(key);
  void fetch("/api/panne", { method: "POST", keepalive: true, headers: { "Content-Type": "application/json" }, body: JSON.stringify({ kind, page, message: message.slice(0, 300) }) }).catch(() => undefined);
}
