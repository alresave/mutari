import { createClient } from "jsr:@supabase/supabase-js@2";
import { createAdminHandler } from "./handler.ts";
import { projectKey } from "../_shared/keys.ts";

Deno.serve(createAdminHandler(
  (authorization) => createClient(Deno.env.get("SUPABASE_URL")!, projectKey("publishable"), { global: { headers: { Authorization: authorization } } }),
  () => createClient(Deno.env.get("SUPABASE_URL")!, projectKey("secret")),
  Deno.env.get("APP_URL") ?? "https://mutari-iota.vercel.app",
));
