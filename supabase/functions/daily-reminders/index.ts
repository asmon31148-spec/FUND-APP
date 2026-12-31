// Supabase Edge Function: daily-reminders
// Invoke via Supabase Scheduled Job (pg_cron or external cron) daily at 10:00 IST (04:30 UTC).
// Calls public.run_daily_reminders(), which is idempotent via notifications.dedup_key.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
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
