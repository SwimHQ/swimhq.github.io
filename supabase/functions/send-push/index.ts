// SwimHQ "send-push" Edge Function.
//
// Sends waiting notifications to the phones and browsers that turned them
// on (web push). It runs:
//   * every time a notification is added (a Database Webhook calls it), and
//   * when the app needs the push key the first time.
// The first time it runs it makes its own push keys (VAPID keys) and keeps
// them in the database, so there are no secrets to copy by hand.
//
// The Android app gets its notifications through Firebase Cloud Messaging
// (FCM). Its devices are saved with an address starting with
// FCM_PREFIX, and are sent through FCM. That needs one secret: in Supabase,
// Edge Functions > Secrets, FCM_SERVICE_ACCOUNT = the whole JSON file from
// Firebase > Project settings > Service accounts > Generate new private
// key. Without it, phone app devices are skipped (websites still work).
//
// To put it on Supabase: Edge Functions > Deploy a new function > Via
// Editor, name it send-push, paste this whole file, Deploy.

import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import webpush from "npm:web-push@3.6.7";
import { importPKCS8, SignJWT } from "npm:jose@5.9.6";

// Where tapping a notification takes you. Also tells the push services
// who is sending.
const APP_URL = "https://swimhq.github.io/";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

type Device = { endpoint: string; p256dh: string; auth: string };

// Must match lib/notifications/push_io.dart.
const FCM_PREFIX = "https://fcm.googleapis.com/fcm/send/";

type ServiceAccount = { client_email: string; private_key: string; project_id: string };

function fcmAccount(): ServiceAccount | null {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) return null;
  try {
    const a = JSON.parse(raw);
    if (a.client_email && a.private_key && a.project_id) return a;
  } catch (_) {
    // fall through
  }
  console.error("FCM_SERVICE_ACCOUNT is not the Firebase service account JSON file");
  return null;
}

// A short-lived Google sign-in for sending through FCM.
async function fcmAccessToken(a: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const key = await importPKCS8(a.private_key, "RS256");
  const jwt = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(a.client_email)
    .setSubject(a.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const data = await res.json();
  if (!res.ok || !data.access_token) {
    throw new Error(`Firebase sign-in failed: ${res.status} ${JSON.stringify(data)}`);
  }
  return data.access_token;
}

// Sends one notification to one Android phone. Returns "dead" when the
// phone has uninstalled SwimHQ or turned notifications off.
async function sendFcm(
  a: ServiceAccount,
  accessToken: string,
  token: string,
  item: { id: number; title: string; body: string; kind: string },
): Promise<"ok" | "dead"> {
  const res = await fetch(
    `https://fcm.googleapis.com/v1/projects/${a.project_id}/messages:send`,
    {
      method: "POST",
      headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: item.title, body: item.body },
          data: { kind: item.kind, url: APP_URL },
          android: {
            priority: item.kind === "session_cancelled" ? "HIGH" : "NORMAL",
            ttl: `${60 * 60 * 24}s`,
            notification: { tag: `${item.kind}-${item.id}` },
          },
        },
      }),
    },
  );
  if (res.ok) return "ok";
  const text = await res.text();
  if (res.status === 404 || text.includes("UNREGISTERED")) return "dead";
  if (res.status === 400 && text.includes("registration token")) return "dead";
  throw new Error(`FCM ${res.status}: ${text}`);
}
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
    const fcm = fcmAccount();
    let fcmToken: Promise<string> | null = null;
    let fcmSkipped = 0;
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
          if (device.endpoint.startsWith(FCM_PREFIX)) {
            if (!fcm) {
              fcmSkipped++;
              continue;
            }
            const account = fcm;
            fcmToken ??= fcmAccessToken(account);
            const phone = device.endpoint.slice(FCM_PREFIX.length);
            jobs.push(
              fcmToken
                .then((t) => sendFcm(account, t, phone, item))
                .then((r) => {
                  if (r === "dead") dead.push(device.endpoint);
                  else sent++;
                })
                .catch((e) => console.error("phone app push failed", e)),
            );
            continue;
          }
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
    if (fcmSkipped > 0) {
      console.error(`${fcmSkipped} phone app notification(s) skipped: FCM_SERVICE_ACCOUNT secret is not set`);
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
