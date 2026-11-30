import { defineConfig } from "vitest/config";

// Firestore rules tests; run inside the emulator by `npm run test:rules`.
export default defineConfig({
  test: { include: ["tests/rules/**/*.test.ts"], environment: "node", testTimeout: 20_000, fileParallelism: false },
});
