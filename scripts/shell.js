// Lists the files the service worker keeps offline. Run: npm run shell
import { readdirSync, writeFileSync } from "node:fs";

export const shellFiles = () =>
  readdirSync("src", { recursive: true })
    .map((file) => `./src/${file.replaceAll("\\", "/")}`)
    .filter((file) => /\.(js|css)$/.test(file))
    .sort();

if (process.argv[1]?.endsWith("shell.js")) {
  writeFileSync("shell.json", `${JSON.stringify(shellFiles(), null, 2)}\n`);
}
