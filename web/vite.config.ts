import { fileURLToPath } from "node:url";
import { defineConfig } from "vite";

// The engine imports the iOS app's data files (App/Resources) directly so both platforms read one
// copy; the dev server must be allowed to serve files above web/.
const platecard = fileURLToPath(new URL("..", import.meta.url));

export default defineConfig({
  // Vite reads VITE_* from ../web.env.local (the App Check debug token, never committed).
  envDir: platecard,
  server: { fs: { allow: [platecard] } },
  preview: { port: 4173, strictPort: true },
  build: { outDir: "dist", emptyOutDir: true, target: "es2022", sourcemap: false },
});
