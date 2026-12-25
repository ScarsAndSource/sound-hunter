// Serves web/ and tools/keyart/ on 127.0.0.1 and writes posted PNGs to assets/marketing.
//   node tools/keyart/server.mjs [port]
//   open http://127.0.0.1:8177/tools/keyart/ and press "Save all", or add ?save to the address
import { createServer } from "node:http";
import { readFile, writeFile, mkdir } from "node:fs/promises";
import { extname, join, normalize, sep, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const root = normalize(join(dirname(fileURLToPath(import.meta.url)), "..", ".."));
const out = join(root, "assets", "marketing");
const port = Number(process.argv[2]) || 8177;
const types = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".png": "image/png", ".ogg": "audio/ogg" };
const origins = new Set([`http://127.0.0.1:${port}`, `http://localhost:${port}`]);

createServer(async (req, res) => {
	const url = new URL(req.url, "http://127.0.0.1");
	const reply = (code, body, type = "text/plain") => { res.writeHead(code, { "content-type": type, "cache-control": "no-store" }); res.end(body); };
	try {
		if (req.method === "POST" && url.pathname === "/save") {
			const name = url.searchParams.get("name") || "";
			if (!origins.has(req.headers.origin) || !/^[a-z0-9-]+\.png$/.test(name)) return reply(403, "no");
			const parts = [];
			let size = 0;
			for await (const part of req) {
				size += part.length;
				if (size > 20e6) return reply(413, "too large");
				parts.push(part);
			}
			const data = Buffer.concat(parts);
			if (data.readUInt32BE(0) !== 0x89504e47) return reply(400, "not a png");
			await mkdir(out, { recursive: true });
			await writeFile(join(out, name), data);
			console.log("saved", name, data.length);
			return reply(200, "ok");
		}
		let path = decodeURIComponent(url.pathname);
		if (path === "/") path = "/web/";
		if (path.endsWith("/")) path += "index.html";
		const file = normalize(join(root, path));
		const allowed = ["web", join("tools", "keyart"), join("assets", "marketing"), join("assets", "audio")].some((d) => file.startsWith(join(root, d) + sep));
		if (!allowed) return reply(404, "not found");
		reply(200, await readFile(file), types[extname(file)] || "application/octet-stream");
	} catch (error) {
		reply(error.code === "ENOENT" ? 404 : 500, String(error.code || error));
	}
}).listen(port, "127.0.0.1", () => console.log(`http://127.0.0.1:${port}/`));
