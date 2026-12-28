// 複製したページの置き換え漏れを調べる。data-todo（置き換え前の印）と初期値（example.com・Example Inc.）が残っていれば終了コード1
// 未使用のアイコン（<symbol id> のうち use で参照されないもの）は、警告として一覧する（終了コードには影響しない）
// 使い方: node tools/maintenance/check-todo.mjs <file.html> ...   （複製元の base.html は対象外）
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";

const files = process.argv.slice(2);
if (files.length === 0) {
  console.error("使い方: node tools/maintenance/check-todo.mjs <file.html> ...");
  process.exit(2);
}

// 初期値の検査対象。置き換え忘れが公開物に残ると困る語だけを挙げる
const DEFAULTS = /example\.com|Example Inc\./;

let count = 0;
for (const file of files) {
  const text = readFileSync(file, "utf8");
  const lines = text.split(/\r?\n/);
  lines.forEach((line, i) => {
    if (!line.includes("data-todo") && !DEFAULTS.test(line)) return;
    console.log(`${file}:${i + 1}: ${line.trim()}`);
    count++;
  });

  // 未使用アイコン: 実サイトでは使うものだけに整理する（web-ui.md A-5）
  // JS が実行時に差し込むアイコン（テーマ・トーストなど）も使用中に数えるため、
  // <script src> で読むファイルと、同じ階層の js/*.js も読む
  const defined = [...text.matchAll(/<symbol\s+id="([^"]+)"/g)].map((m) => m[1]);
  const jsDir = join(dirname(file), "js");
  const sources = existsSync(jsDir)
    ? readdirSync(jsDir)
        .filter((f) => f.endsWith(".js"))
        .map((f) => join(jsDir, f))
    : [];
  for (const [, src] of text.matchAll(/<script\b[^>]*\ssrc=["']([^"']+)["']/g)) {
    if (/^([a-z][a-z0-9+.-]*:|\/\/)/i.test(src)) continue; // 外部 URL は読まない
    const path = join(dirname(file), src.split(/[?#]/)[0]);
    if (path.endsWith(".js") && existsSync(path)) sources.push(path);
  }
  const jsText = sources.map((f) => readFileSync(f, "utf8")).join("\n");
  const used = new Set(
    [...text.matchAll(/<use\s+(?:xlink:)?href="#([^"]+)"/g)].map((m) => m[1]),
  );
  const unused = defined.filter(
    (id) => !used.has(id) && !jsText.includes(id),
  );
  if (unused.length > 0) {
    console.warn(`${file}: 未使用のアイコンが ${unused.length} 件あります（${unused.join(", ")}）。`);
  }
}

if (count > 0) {
  console.error(`置き換え漏れ（data-todo・初期値）が ${count} 件残っています。公開前に置き換えてください。`);
  process.exit(1);
}
console.log("OK: 置き換え漏れはありません。");
