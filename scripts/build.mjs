// Builds the site into dist/ for Vercel. Supabase settings come from Vercel's environment
// variables (SUPABASE_URL, SUPABASE_ANON_KEY, ALLOWED_DOMAIN), so no keys live in the code.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const src = path.join(root, 'public');
const out = path.join(root, 'dist');

fs.rmSync(out, { recursive: true, force: true });
fs.cpSync(src, out, { recursive: true });

const url = (process.env.SUPABASE_URL || '').trim();
const key = (process.env.SUPABASE_ANON_KEY || '').trim();
const domain = (process.env.ALLOWED_DOMAIN || '1buy.ai').trim().replace(/^@/, '').toLowerCase();

if (url && key) {
  const conf = JSON.stringify({ supabaseUrl: url, supabaseAnonKey: key, allowedDomain: domain }, null, 2).replace(/</g, '\\u003c');
  fs.writeFileSync(path.join(out, 'config.js'), `window.MEETING_ROOMS_CONFIG = ${conf};\n`);
  console.log(`Built dist/ - connected to ${url}, sign-in limited to @${domain}`);
} else {
  console.warn('\nWARNING: SUPABASE_URL and SUPABASE_ANON_KEY are not set, so the site will say "Not connected yet".');
  console.warn('Add them in Vercel -> Project -> Settings -> Environment Variables, then redeploy.\n');
}

// A new cache name on every build, so installed apps pick up updates.
const sw = path.join(out, 'sw.js');
fs.writeFileSync(sw, fs.readFileSync(sw, 'utf8').replace('__BUILD__', Date.now().toString(36)));
