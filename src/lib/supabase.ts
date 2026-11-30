import { createClient, type SupabaseClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const publishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

/** Online mode is only shown when both build-time values are present. */
export const isOnlineAvailable = Boolean(url && publishableKey)

/**
 * Placeholder values keep module import safe when the app is built without
 * Supabase configuration (e.g. a plain local-only build).
 */
export const supabase: SupabaseClient = createClient(
  url ?? 'http://localhost:54321',
  publishableKey ?? 'local-build-placeholder-key',
  {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: false,
    },
  },
)
