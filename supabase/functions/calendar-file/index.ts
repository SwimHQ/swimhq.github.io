// SwimHQ "calendar-file" Edge Function.
//
// iPhones only offer "Add to Calendar" for a calendar file that comes from
// a real web address, not for one made inside the app. The app puts the
// event in the link (?ics=...) and this function hands it back as a
// calendar file. It reads nothing from the database and saves nothing.
//
// To put it on Supabase: see docs/calendar-setup.md.

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

Deno.serve((req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  // The app asks this first, and only shows the iPhone choice on a yes.
  if (req.method === "POST") return Response.json({ ok: true }, { headers: cors });

  const ics = new URL(req.url).searchParams.get("ics") ?? "";
  // Only a single, whole calendar event, nothing else.
  if (
    ics.length > 8000 ||
    !ics.startsWith("BEGIN:VCALENDAR\r\n") ||
    !ics.endsWith("END:VCALENDAR\r\n")
  ) {
    return new Response("This calendar link is not complete.", { status: 400 });
  }
  return new Response(ics, {
    headers: {
      "Content-Type": "text/calendar; charset=utf-8",
      "Content-Disposition": 'inline; filename="swimhq-event.ics"',
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": "no-store",
    },
  });
});
