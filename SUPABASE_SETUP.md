# Booking and dashboard setup

The public site is hosted on GitHub Pages and uses Supabase for live availability,
booking storage, and the private dashboard at `dashboard.html`. The Supabase
project must be configured before online booking can be used.

## 1. Create the Supabase project

1. Create a project at [supabase.com](https://supabase.com/) and wait for it to finish provisioning.
2. In **SQL Editor**, run the full contents of `supabase-schema.sql`.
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
