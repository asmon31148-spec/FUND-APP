// Supabase Edge Function: daily-reminders
// Requires Authorization: Bearer <CRON_SECRET> (constant-time comparison).
// Calls public.run_daily_reminders(), which is restricted to service_role and idempotent via dedup_key.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  if (ab.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ab.length; i++) {
    diff |= ab[i] ^ bb[i];
  }
  return diff === 0;
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }

  const cronSecret = Deno.env.get('CRON_SECRET') ?? '';
  if (!cronSecret) {
    return new Response(
      JSON.stringify({ error: 'CRON_SECRET is not configured' }),
      { status: 500, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const authHeader = req.headers.get('authorization') ?? '';
  const expected = `Bearer ${cronSecret}`;
  if (!timingSafeEqual(authHeader, expected)) {
    return new Response(JSON.stringify({ error: 'Unauthorized' }), {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

  if (!supabaseUrl || !serviceRoleKey) {
    return new Response(
      JSON.stringify({ error: 'Missing Supabase server credentials' }),
      { status: 500, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const client = createClient(supabaseUrl, serviceRoleKey);
  const { data, error } = await client.rpc('run_daily_reminders');

  if (error) {
    return new Response(JSON.stringify({ error: error.message }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  return new Response(JSON.stringify({ inserted: data ?? 0 }), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
});
