// Builds every art_src/models/*.sculta into assets/models/<name>.glb
// and a preview PNG into art_src/previews/<name>.png.
// Usage: npm run models            (all models)
//        npm run models -- fan     (only files whose name contains "fan")
import { readdirSync, mkdirSync } from "node:fs";
import { join, basename, dirname } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const srcDir = join(root, "art_src", "models");
const outDir = join(root, "assets", "models");
const previewDir = join(root, "art_src", "previews");
const sculta = join(root, "node_modules", "sculta-3d", "bin", "sculta.mjs");
const filter = process.argv[2] ?? "";

mkdirSync(outDir, { recursive: true });
mkdirSync(previewDir, { recursive: true });

const files = readdirSync(srcDir).filter((f) => f.endsWith(".sculta") && f.includes(filter));
let failed = 0;
for (const f of files) {
  const name = basename(f, ".sculta");
  const args = [
    sculta, "eval", "--scene",
    "--out", join(outDir, `${name}.glb`),
    "--render", join(previewDir, `${name}.png`), "--view", "iso",
    join(srcDir, f),
  ];
  const r = spawnSync(process.execPath, args, { encoding: "utf8" });
  if (r.status === 0) {
    console.log(`ok    ${name}`);
  } else {
    failed++;
    console.log(`FAIL  ${name}\n${(r.stderr || r.stdout).trim()}`);
  }
}
console.log(`${files.length - failed}/${files.length} models built`);
process.exit(failed ? 1 : 0);
