// SwimHQ "send-push" Edge Function.
//
// Sends waiting notifications to the phones and browsers that turned them
// on (web push). It runs:
//   * every time a notification is added (a Database Webhook calls it), and
//   * when the app needs the push key the first time.
// The first time it runs it makes its own push keys (VAPID keys) and keeps
// them in the database, so there are no secrets to copy by hand.
//
// To put it on Supabase: Edge Functions > Deploy a new function > Via
// Editor, name it send-push, paste this whole file, Deploy.

import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import webpush from "npm:web-push@3.6.7";

// Where tapping a notification takes you. Also tells the push services
// who is sending.
const APP_URL = "https://maibazeta-tsmc.github.io/SwimHQ-SwimBase/";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

type Device = { endpoint: string; p256dh: string; auth: string };
type Item = { id: number; title: string; body: string; kind: string; devices: Device[] | null };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );

  try {
    // 1. The push keys: made once, then reused.
    let { data: keys, error } = await db.rpc("get_push_keys");
    if (error) throw error;
    if (!keys || keys.length === 0) {
      const made = webpush.generateVAPIDKeys();
      const saved = await db.rpc("set_push_keys", {
        p_public_key: made.publicKey,
        p_private_key: made.privateKey,
      });
      if (saved.error) throw saved.error;
      ({ data: keys, error } = await db.rpc("get_push_keys"));
      if (error) throw error;
    }
    webpush.setVapidDetails(APP_URL, keys[0].public_key, keys[0].private_key);

    // 2. Send everything that is waiting, a batch at a time.
    let sent = 0;
    const dead: string[] = [];
    for (let round = 0; round < 20; round++) {
      const { data, error } = await db.rpc("claim_push_batch", { p_limit: 200 });
      if (error) throw error;
      const batch = (data ?? []) as Item[];
      if (batch.length === 0) break;

      const jobs: Promise<void>[] = [];
      for (const item of batch) {
        const payload = JSON.stringify({
          title: item.title,
          body: item.body,
          tag: `${item.kind}-${item.id}`,
          url: APP_URL,
        });
        for (const device of item.devices ?? []) {
          jobs.push(
            webpush
              .sendNotification(
                { endpoint: device.endpoint, keys: { p256dh: device.p256dh, auth: device.auth } },
                payload,
                { TTL: 60 * 60 * 24, urgency: item.kind === "session_cancelled" ? "high" : "normal" },
              )
              .then(() => {
                sent++;
              })
              .catch((e: { statusCode?: number }) => {
                // 404/410: the phone or browser turned notifications off.
                if (e?.statusCode === 404 || e?.statusCode === 410) dead.push(device.endpoint);
                else console.error("push failed", e?.statusCode, e);
              }),
          );
        }
      }
      await Promise.all(jobs);
    }

    if (dead.length > 0) {
      await db.rpc("remove_dead_push_subscriptions", { p_endpoints: dead });
    }
    return Response.json(
      { ok: true, sent, removed: dead.length, public_key: keys[0].public_key },
      { headers: cors },
    );
  } catch (e) {
    console.error(e);
    return Response.json({ ok: false, error: String((e as Error)?.message ?? e) }, {
      status: 500,
      headers: cors,
    });
  }
});
