// node tools/build.mjs [--watch] [--out file]   Writes SoundHunter.rbxlx, a place file Studio opens directly.
import { watch, writeFileSync, readFileSync, existsSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { loadProject, walk } from "./rbxlx/project.mjs";
import { writePlace } from "./rbxlx/write.mjs";

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");

export function buildPlace(projectPath = join(ROOT, "default.project.json")) {
  const { root, warnings } = loadProject(projectPath);
  // Studio adds missing services itself, but listing StarterGui keeps the file explicit.
  if (!root.children.some((child) => child.name === "StarterGui")) {
    root.children.push({ className: "StarterGui", name: "StarterGui", properties: {}, children: [] });
  }
  const scripts = [...walk(root)].filter(({ node }) => node.file);
  return { xml: writePlace(root), root, scripts, warnings };
}

function run(out) {
  const started = performance.now();
  const { xml, scripts, warnings } = buildPlace();
  for (const warning of warnings) console.warn(`warning: ${warning}`);
  const changed = !existsSync(out) || readFileSync(out, "utf8") !== xml;
  if (changed) writeFileSync(out, xml);
  const kilobytes = (Buffer.byteLength(xml) / 1024).toFixed(0);
  const time = (performance.now() - started).toFixed(0);
  console.log(`${relative(ROOT, out)}: ${scripts.length} scripts, ${kilobytes} KB, ${changed ? "written" : "unchanged"} (${time} ms)`);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const at = args.indexOf("--out");
  const out = resolve(at >= 0 ? args[at + 1] : join(ROOT, "SoundHunter.rbxlx"));
  run(out);
  if (args.includes("--watch")) {
    let timer;
    const again = () => {
      clearTimeout(timer);
      timer = setTimeout(() => {
        try {
          run(out);
        } catch (error) {
          console.error(`build failed: ${error.message}`); // a half-saved file must not end the watch
        }
      }, 120);
    };
    watch(join(ROOT, "src"), { recursive: true }, again);
    watch(join(ROOT, "default.project.json"), again);
    console.log("watching src and default.project.json");
  }
}
