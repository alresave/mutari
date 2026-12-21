import { projectKey } from './keys.ts';

Deno.test('reads named keys and rejects missing or malformed configuration', () => {
  const variable = 'SUPABASE_PUBLISHABLE_KEYS';
  const previous = Deno.env.get(variable);
  try {
    Deno.env.set(variable, JSON.stringify({ default: 'test-publishable-key' }));
    if (projectKey('publishable') !== 'test-publishable-key') throw new Error('incorrect key');
    for (const value of ['{', '{}']) {
      Deno.env.set(variable, value);
      let rejected = false;
      try { projectKey('publishable'); } catch { rejected = true; }
      if (!rejected) throw new Error('invalid configuration was accepted');
    }
  } finally {
    if (previous === undefined) Deno.env.delete(variable);
    else Deno.env.set(variable, previous);
  }
});
