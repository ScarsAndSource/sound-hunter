// The preview is only useful if it places things where the engine would, so its rules are pinned here.
import assert from "node:assert/strict";
import { gradientCss, renderGuis, richText } from "../../tools/preview/html.mjs";
import { SCENES, SIZES } from "../../tools/preview/scenes.mjs";

const node = (cls, box, props = {}, children = []) => ({ cls, name: cls, path: cls, x: box[0], y: box[1], w: box[2], h: box[3], scale: 1, props, children });
const render = (children, warn) => renderGuis([node("ScreenGui", [0, 0, 100, 100], {}, children)], { width: 100, height: 100, warn, names: false });

export default {
  "children are placed relative to their parent": async () => {
    const child = node("Frame", [30, 45, 10, 10], { BackgroundColor3: [1, 0, 0] });
    const html = render([node("Frame", [20, 40, 50, 50], { BackgroundTransparency: 1 }, [child])]);
    assert.match(html, /left:20px;top:40px;.*left:10px;top:5px;.*background:rgb\(255,0,0\)/s);
  },
  "hidden and fully transparent objects are not drawn": async () => {
    const html = render([
      node("Frame", [0, 0, 5, 5], { Visible: false, BackgroundColor3: [1, 1, 1] }),
      node("Frame", [0, 0, 5, 5], { BackgroundTransparency: 1 }),
      node("TextLabel", [0, 0, 5, 5], { BackgroundTransparency: 1, TextTransparency: 1, Text: "gone" }),
    ]);
    assert.doesNotMatch(html, /class="o"/);
  },
  "gradient rotation, offset and transparency follow UIGradient": async () => {
    const css = gradientCss({ props: { Rotation: 90, Offset: [0, 0.25], Transparency: [[0, 0], [1, 1]] } }, 100, 40, [1, 1, 1], 1);
    assert.equal(css, "linear-gradient(180deg,rgb(255,255,255) 25%,rgba(255,255,255,0) 125%)");
  },
  "a scaled path keeps offsets and scales apart": async () => {
    const path = node("Path2D", [0, 0, 0, 0], { Color3: [1, 1, 1], Thickness: 2, ControlPoints: [{ position: [0, 5, 0.5, 0] }, { position: [1, 0, 0.5, 0] }] });
    const holder = { ...node("Frame", [0, 0, 80, 40], { BackgroundTransparency: 1 }, [path]), scale: 2 };
    assert.match(render([holder]), /d="M10 20L80 20".*stroke-width="4"/);
  },
  "text is escaped, and broken rich text is shown raw": async () => {
    assert.match(render([node("TextLabel", [0, 0, 50, 20], { Text: "<script>&", TextColor3: [1, 1, 1] })]), /&lt;script&gt;&amp;/);
    assert.equal(richText("<b>x</i>", 1, 1), null);
    assert.equal(richText("<b>x</b>", 1, 1), '<span style="font-weight:700">x</span>');
  },
  "clipping a rotated child is reported, because the engine will not do it": async () => {
    const warnings = [];
    render([node("Frame", [0, 0, 50, 50], { ClipsDescendants: true }, [node("Frame", [0, 0, 5, 5], { Rotation: 10, BackgroundColor3: [1, 1, 1] })])], (m) => warnings.push(m));
    assert.equal(warnings.length, 1);
  },
  "scene ids are unique and every size is covered": async () => {
    assert.equal(new Set(SCENES.map((scene) => scene.id)).size, SCENES.length);
    assert.deepEqual(SIZES.map((size) => size.name), ["1280x720", "1920x1080", "812x375"]);
  },
};
