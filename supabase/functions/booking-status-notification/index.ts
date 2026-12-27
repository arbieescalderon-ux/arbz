import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "https://arbieescalderon-ux.github.io",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return json({ error: "Method not allowed." }, 405);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Sign in to manage bookings." }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendApiKey = Deno.env.get("RESEND_API_KEY");
  const sender = Deno.env.get("RESEND_FROM_EMAIL");
  const adminEmail = Deno.env.get("BOOKING_ADMIN_EMAIL") ?? "arbieescalderon@gmail.com";
  if (!supabaseUrl || !anonKey || !serviceRoleKey || !resendApiKey || !sender) {
    return json({ error: "Booking email service is not configured." }, 503);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
  });
  const { data: userData, error: authError } = await userClient.auth.getUser();
  if (authError || userData.user?.email?.toLowerCase() !== adminEmail.toLowerCase()) {
    return json({ error: "You are not authorized to update bookings." }, 403);
  }

  let payload: { bookingId?: string; status?: string };
  try {
    payload = await request.json();
  } catch {
    return json({ error: "Invalid request body." }, 400);
  }
  if (!payload.bookingId || !["pending", "confirmed", "cancelled"].includes(payload.status ?? "")) {
    return json({ error: "A booking and valid status are required." }, 400);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: booking, error: lookupError } = await admin.from("bookings")
    .select("id, booking_code, customer_name, customer_email, service_id, barber_id, booking_date, start_time, price, status")
    .eq("id", payload.bookingId)
    .maybeSingle();
  if (lookupError) return json({ error: "Could not load booking." }, 500);
  if (!booking) return json({ error: "Booking not found." }, 404);

  const nextStatus = payload.status as "pending" | "confirmed" | "cancelled";
  if (booking.status === nextStatus) {
    return json({ statusUpdated: true, emailSent: false, unchanged: true });
  }

  const { error: updateError } = await admin.from("bookings")
    .update({ status: nextStatus })
    .eq("id", booking.id);
  if (updateError) return json({ error: "Could not update booking status." }, 500);
  if (!booking.customer_email) {
    return json({
      statusUpdated: true,
      emailSent: false,
      error: "Status updated, but this older booking has no customer email address.",
    });
  }

  const statusText = {
    pending: "is awaiting confirmation",
    confirmed: "has been confirmed",
    cancelled: "has been cancelled",
  }[nextStatus];
  const appointment = `${booking.booking_date} at ${booking.start_time.slice(0, 5)}`;
  const serviceNames: Record<string, string> = {
    cut: "Classic cut",
    fade: "Skin fade",
    beard: "Beard trim and shape",
    shave: "Hot towel shave",
    combo: "Cut and beard",
    stache: "Mustache trim",
    kids: "Kids cut, under 12",
  };
  const barberNames: Record<string, string> = {
    dom: "Dom Alvarez",
    ray: "Ray Okafor",
    teo: "Teo Brandt",
  };
  const message = [
    `Hello ${booking.customer_name},`,
    "",
    `Your booking ${booking.booking_code} ${statusText}.`,
    `Service: ${serviceNames[booking.service_id] ?? booking.service_id}`,
    `Barber: ${barberNames[booking.barber_id] ?? booking.barber_id}`,
    `When: ${appointment}`,
    `Total: $${Number(booking.price).toFixed(2)} (pay in shop)`,
    "",
    "Mustache Barbershop",
    "212 Mercer Street",
    "(555) 014-2020",
  ].join("\n");

  try {
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${resendApiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: sender,
        to: [booking.customer_email],
        subject: `Booking ${booking.booking_code} ${nextStatus}`,
        text: message,
      }),
    });
    if (!response.ok) {
      return json({
        statusUpdated: true,
        emailSent: false,
        error: "Status updated, but Resend could not send the customer email.",
      });
    }
  } catch {
    return json({
      statusUpdated: true,
      emailSent: false,
      error: "Status updated, but the email provider could not be reached.",
    });
  }

  return json({ statusUpdated: true, emailSent: true });
});
