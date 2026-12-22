import { createClient } from "npm:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type" };
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return reply({ error: "Unauthorized" }, 401);
    const session = createClient(url, anon, { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false } });
    const service = createClient(url, secret, { auth: { persistSession: false } });
    const { data: { user: actor }, error: authError } = await session.auth.getUser();
    if (authError || !actor) return reply({ error: "Unauthorized" }, 401);
    const { data: profile, error: profileError } = await service.from("profiles").select("role,active").eq("id", actor.id).single();
    if (profileError || !profile?.active || profile.role !== "superAdmin") return reply({ error: "Forbidden" }, 403);
    const { user, password } = await req.json();
    if (!user || typeof user.name !== "string" || !user.name.trim() || typeof user.email !== "string" || !user.email.includes("@")
       || !["superAdmin","planner","supervisor","warehouse","qc","viewer"].includes(user.role) || typeof user.active !== "boolean") return reply({ error: "Invalid profile" }, 400);
    let id = user.id;
    if (password !== null && password !== undefined) {
      if (typeof password !== "string" || password.length < 10) return reply({ error: "Password must contain at least 10 characters" }, 400);
      const {data, error} = await service.auth.admin.createUser({ email: user.email, password, email_confirm: true });
      if (error || !data.user) return reply({ error: error?.message ?? "Creation failed" }, 400);
      id = data.user.id;
      const {error: insertError} = await service.from("profiles").insert({id, name:user.name, email:user.email, role:user.role, active:user.active});
      if (insertError) {
        await service.auth.admin.deleteUser(id);
        return reply({error:"Profile creation failed"}, 500);
      }
    } else {
      if (id === actor.id && (!user.active || user.role !== "superAdmin")) return reply({error:"Cannot remove own admin access"}, 400);
      const {data, error} = await service.from("profiles").update({ name:user.name, role:user.role, active:user.active }).eq("id", id).select("id").single();
      if(error || !data) return reply({error:"Profile update failed"}, 400);
    }
    return reply({ id });
  } catch (_) {
    return reply({ error: "Invalid request" }, 400);
  }
});
