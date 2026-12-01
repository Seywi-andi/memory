import { createClient, type SupabaseClient } from '@supabase/supabase-js'

/**
 * The URL and publishable key are public values, so they are safe to compile
 * into the static bundle. Environment variables still take precedence, e.g.
 * when deploying against a different Supabase project.
 */
const url =
  import.meta.env.VITE_SUPABASE_URL || 'https://ynklipfrocyfarxlbmzk.supabase.co'
const publishableKey =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  'sb_publishable_V7TsxtsJOUQDIghjNgGJ4g_WqOZy7Uf'

export const isOnlineAvailable = Boolean(url && publishableKey)

export const supabase: SupabaseClient = createClient(url, publishableKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: false,
  },
})
