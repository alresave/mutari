-- Only the owner may invoke this internal SECURITY DEFINER helper directly.
-- submit_mcp_answers invokes it with owner privileges after authenticating.
revoke execute on function public.rebuild_mcp_profile(uuid) from public, anon, authenticated;
