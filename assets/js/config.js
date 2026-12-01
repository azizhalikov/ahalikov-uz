// Supabase loyiha sozlamalari.
// Supabase → Project Settings → API (yoki "Connect") bo'limidan olinadi.
// Bu ikkala qiymat ham ochiq (public) — brauzerda ko'rinishi normal,
// ma'lumotlar xavfsizligini bazadagi RLS qoidalari ta'minlaydi.
// DIQQAT: bu yerga hech qachon "service_role" / "secret" kalitni qo'ymang!
export const SUPABASE_URL = '';
export const SUPABASE_ANON_KEY = '';

export const isConfigured = () => Boolean(SUPABASE_URL && SUPABASE_ANON_KEY);
