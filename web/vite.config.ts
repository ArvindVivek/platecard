import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vite";

// The engine imports the iOS app's data files (App/Resources) directly so both platforms read one
// copy; the dev server must be allowed to serve files above web/.
const platecard = fileURLToPath(new URL("..", import.meta.url));

/** Reads one key from ../web.env.local (git-ignored). Vite only auto-loads `.env*` files. */
function localSecret(key: string): string {
  const file = `${platecard}/web.env.local`;
  if (!existsSync(file)) return "";
  const line = readFileSync(file, "utf8").split(/\r?\n/).find((l) => l.startsWith(`${key}=`));
  return line ? line.slice(key.length + 1).trim().replace(/^["']|["']$/g, "") : "";
}

export default defineConfig(({ mode }) => ({
  // The App Check debug token is baked in only for `vite` (dev) and `--mode localhost` builds, which
  // are served on localhost. The hosted build (`vite build`, mode production) gets "".
  define: {
    __APPCHECK_DEBUG_TOKEN__: JSON.stringify(mode === "production" ? "" : localSecret("PLATECARD_WEB_JUDGE_DEBUG_TOKEN")),
  },
  server: { fs: { allow: [platecard] } },
  preview: { port: 4173, strictPort: true },
  build: { outDir: mode === "localhost" ? "dist-local" : "dist", emptyOutDir: true, target: "es2022", sourcemap: false },
}));
