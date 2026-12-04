/** OpenAI-compatible chat call (OpenRouter by default; several keys may be given separated by commas). Keys come from env only. */
const BASE = (process.env.AI_BASE_URL || "https://openrouter.ai/api/v1").replace(/\/$/, "");
const MODELS = [
  process.env.AI_MODEL_SITE || process.env.AI_MODEL_USER || "nvidia/nemotron-3-ultra-550b-a55b:free",
  process.env.AI_MODEL_FALLBACK || "nvidia/nemotron-3-ultra-550b-a55b:free",
];

export function aiConfigured(): boolean {
  return Boolean(process.env.AI_API_KEY_SITE || process.env.AI_API_KEY_USER);
}

function keyList(): string[] {
  return (process.env.AI_API_KEY_SITE || process.env.AI_API_KEY_USER || "").split(",").map((k) => k.trim()).filter(Boolean);
}

export async function askModel(system: string, question: string): Promise<string> {
  const keys = keyList();
  if (!keys.length) throw new Error("not configured");
  const start = Math.floor(Math.random() * keys.length);
  let lastError = "failed";
  for (const [index, model] of MODELS.entries()) {
    const key = keys[(start + index) % keys.length];
    try {
      const response = await fetch(`${BASE}/chat/completions`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
        body: JSON.stringify({
          model,
          messages: [{ role: "system", content: system }, { role: "user", content: question }],
          max_tokens: 1200,
          temperature: 0.2,
          stream: false,
        }),
        signal: AbortSignal.timeout(40_000),
      });
      if (!response.ok) {
        lastError = `${model} HTTP ${response.status}`;
        continue;
      }
      const data = await response.json();
      const text = String(data?.choices?.[0]?.message?.content ?? "").trim();
      if (text) return text;
      // Reasoning models can burn the whole budget on thinking and return no text.
      lastError = `${model} ${data?.choices?.[0]?.finish_reason === "length" ? "token budget used up" : "empty answer"}`;
    } catch (error) {
      lastError = error instanceof Error ? error.name : "error";
    }
  }
  // Status/class only, never headers or keys: this is what shows up in Vercel runtime logs.
  console.error("[ai] all models failed:", lastError);
  throw new Error(lastError);
}
