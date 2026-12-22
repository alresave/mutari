import { Injectable } from '@angular/core';
import { createClient, SupabaseClient } from '@supabase/supabase-js';

declare global { interface Window { MUTARI_SUPABASE_CONFIG?: { url: string; anonKey: string }; } }

@Injectable({ providedIn: 'root' })
export class MutariService {
  private client?: SupabaseClient;
  private config = window.MUTARI_SUPABASE_CONFIG ?? { url: 'https://zbufjnwfrsymatviaeln.supabase.co', anonKey: 'sb_publishable_-aWrj1q2_SdPZNKvPSJ_iA_AMEwb22e' };
  supabase() { return this.client ??= createClient(this.config.url, this.config.anonKey); }
  async session() { return (await this.supabase().auth.getSession()).data.session; }
  async signedIn() { return !!await this.session(); }
  async signOut() { await this.supabase().auth.signOut(); }
  async request(scope: 'mcp' | 'teams' | 'admin', path = '', init: RequestInit = {}) {
    const session = await this.session();
    if ((scope === 'teams' || scope === 'admin') && !session) throw new Error('Authentication required');
    const headers = new Headers(init.headers); headers.set('apikey', this.config.anonKey);
    if (session) headers.set('Authorization', `Bearer ${session.access_token}`);
    const endpoint = scope === 'admin' ? 'admin' : `${scope}${path}`;
    return fetch(`${this.config.url}/functions/v1/${endpoint}`, { ...init, headers });
  }
  async json<T>(scope: 'mcp' | 'teams' | 'admin', path = '', init: RequestInit = {}): Promise<T> {
    const response = await this.request(scope, path, init); const body = await response.json();
    if (!response.ok) throw new Error(body.error || 'No fue posible completar la operación.');
    return body.data ?? body;
  }
}
