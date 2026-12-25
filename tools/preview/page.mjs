import { readFileSync } from "node:fs";
import { GUI_CSS, GUI_SCRIPT, escapeHtml } from "./html.mjs";

export const GL_SOURCE = readFileSync(new URL("./gl.js", import.meta.url), "utf8");

// "<" is escaped so scene data can never close the script element early.
export const inlineJson = (value) => JSON.stringify(value).replace(/</g, "\\u003c");

export function scenePage({ title, width, height, gui, scene, tags = [], notes = "" }) {
  return `<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>${escapeHtml(title)}</title>
<!-- The game's two fonts, from Google Fonts. Offline the page falls back to the nearest installed ones. -->
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Merriweather:wght@400;700&family=Patrick+Hand&family=Titillium+Web:wght@400;600;700&display=swap">
<style>html,body{margin:0;background:#000;height:100%;overflow:hidden}
#stage{width:${width}px;height:${height}px;transform-origin:0 0}
canvas,#still{position:absolute;inset:0;width:100%;height:100%}
#tags{position:absolute;inset:0;overflow:hidden;pointer-events:none}#tags>div{position:absolute;left:0;top:0;transform-origin:0 0}
${GUI_CSS}</style>
<div class="stage" id="stage"><canvas width="${width}" height="${height}"></canvas><div id="tags">${tags.map((tag) => `<div>${tag.html}</div>`).join("")}</div>
${gui}
</div>
<!-- ${escapeHtml(notes).replace(/--/g, "- -")} -->
<script>
const stage = document.getElementById("stage"), canvas = stage.querySelector("canvas");
const fit = () => { const k = Math.min(1, innerWidth / ${width}, innerHeight / ${height}); stage.style.transform = k < 1 ? "scale(" + k + ")" : ""; };
addEventListener("resize", fit); fit();
${GUI_SCRIPT}
</script>
${scene ? `<script>
${GL_SOURCE}
const scene = ${inlineJson(scene)};
const tagData = ${inlineJson(tags.map(({ p, studs }) => ({ p, studs })))};
const tagElements = [...document.querySelectorAll("#tags>div")];
try {
  const view = createView(canvas, scene, { surface: stage, tags: tagData.map((tag, i) => ({ ...tag, el: tagElements[i] })) });
  view?.draw();
  const written = view && scene.panels?.length ? document.fonts.load('40px "Patrick Hand"').then(() => { view.writePanels(); view.draw(); }, () => {}) : Promise.resolve();
  if (view && window !== top) written.then(() => {
    // Browsers allow about 16 live WebGL views, so inside the index each one becomes a still picture.
    const still = new Image(); still.id = "still"; still.src = canvas.toDataURL("image/jpeg", 0.92); canvas.replaceWith(still); view.release();
  });
} catch (error) { document.title = "GL ERROR " + error.message; console.error(error); }
</script>` : ""}
</html>
`;
}
