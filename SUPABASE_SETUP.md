# Booking and dashboard setup

The public site is hosted on GitHub Pages and uses Supabase for live availability,
booking storage, and the private dashboard at `dashboard.html`. The Supabase
project must be configured before online booking can be used.

## 1. Create the Supabase project

1. Create a project at [supabase.com](https://supabase.com/) and wait for it to finish provisioning.
2. In **SQL Editor**, run the full contents of `supabase-schema.sql`. If you already
   installed the earlier booking schema, run the updated file again to add the
   customer email field and updated booking function.
3. In **Project Settings → API**, copy the **Project URL** and the **anon/public key**.
   Never put a `service_role` or secret key in this website.
4. Put those two public values in `supabase-config.js`:

   ```js
   window.APP_CONFIG = {
     supabaseUrl: 'https://YOUR-PROJECT.supabase.co',
     supabaseAnonKey: 'YOUR-PUBLIC-ANON-KEY',
     adminEmail: 'arbieescalderon@gmail.com'
   };
   ```

5. In **Authentication → URL Configuration**, set the site URL to
   `https://arbieescalderon-ux.github.io/arbz/` and add this redirect URL:
   `https://arbieescalderon-ux.github.io/arbz/dashboard.html`.
6. Enable email sign-in. The dashboard sends a one-time sign-in link to the shop
   email; only `arbieescalderon@gmail.com` is permitted to read or update bookings
   by the database row-level security policies.
7. Commit and push the configured `supabase-config.js` to deploy the live site.

The public anon key is designed to be included in a browser app. Database row-level
security is what protects customer details. Do not disable RLS or add a service-role
key to the website.

## Booking behavior

Customers can view open slots and submit a request without creating an account.
The database assigns the service price and duration, assigns a free barber for
“First available,” and prevents overlapping active appointments even if two
customers submit at nearly the same time. New bookings start as **pending**.
The shop can review, confirm, or cancel them in the dashboard.

The existing email button opens a prefilled message in the customer's email app.
It does not send automatically; automated email notifications need an email
provider configured separately.

## Customer email and status notifications

The booking form collects a customer email address, saves it with the booking,
and shows it in the dashboard. To enable automatic status-change messages:

1. Verify a sending domain with [Resend](https://resend.com/domains).
2. In the Supabase project, open **Edge Functions → Secrets** and add:
   - `RESEND_API_KEY`: the Resend API key (keep it in Supabase; never put it in this repository).
   - `RESEND_FROM_EMAIL`: a sender address on the verified domain, such as
     `Mustache Barbershop <bookings@your-verified-domain.example>`.
   - `BOOKING_ADMIN_EMAIL`: `arbieescalderon@gmail.com`.
3. Deploy `supabase/functions/booking-status-notification/index.ts` as an Edge
   Function named `booking-status-notification`.

   **In the Supabase dashboard:** open **Edge Functions**, choose **Deploy a new
   function** (or **Create function**), name it `booking-status-notification`,
   copy the contents of
   [`index.ts`](https://github.com/arbieescalderon-ux/arbz/blob/main/supabase/functions/booking-status-notification/index.ts)
   into the editor, and deploy it.

   **Using the CLI instead:** from a machine with the Supabase CLI linked and
   authenticated, run:

   ```sh
   supabase functions deploy booking-status-notification --project-ref YOUR_PROJECT_ID
   ```

The Supabase Edge Function runtime supplies `SUPABASE_URL`, `SUPABASE_ANON_KEY`,
and `SUPABASE_SERVICE_ROLE_KEY` automatically. Do not copy the service-role key
into the site or GitHub.

When the shop changes a booking status in the dashboard, the status is saved and
the Edge Function sends a plain-text email to the customer. If the function is
not deployed or Resend cannot deliver, the status remains saved and the dashboard
reports that the notification was not sent.
