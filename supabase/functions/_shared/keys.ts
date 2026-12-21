// Supabase provides named API keys as JSON objects in Edge Functions.
export function projectKey(kind: 'publishable' | 'secret'): string {
  const variable = kind === 'publishable' ? 'SUPABASE_PUBLISHABLE_KEYS' : 'SUPABASE_SECRET_KEYS';
  const value = Deno.env.get(variable);
  if (!value) throw new Error(`${variable} is not configured`);
  let keys: unknown;
  try { keys = JSON.parse(value); } catch { throw new Error(`${variable} is not valid JSON`); }
  const key = (keys as Record<string, unknown> | null)?.default;
  if (typeof key !== 'string' || !key) throw new Error(`${variable} has no default key`);
  return key;
}
