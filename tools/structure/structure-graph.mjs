// graph.json の機械的な部分（ノード・辺・overview）を生成する。モデルは使わない。
// 使い方: node tools/structure/structure-graph.mjs [出力先] [基準リビジョン] [--exclude=<正規表現>] [--previous=<前回の graph.json>]
//   既定の出力先は .claude-artifacts/reports/graph.json.tmp（整合チェック後に graph.json へ置き換える）。
//   対象ファイルは tools/structure/structure-snapshot.ps1 と同じ除外規則で列挙する。
//   --exclude は追加の除外。省略時は .claude-cache/file-snapshot.json に保存された除外を使う（解除は --exclude=）。
// 対応: .js/.mjs/.ts/.vue（.vue は <script> の中）の import・公開している関数・クラス、.html の src/href、.css の @import、.ps1 の関数、.py の import と公開関数・クラス、docs/*.md への文字列参照。
// 限界: Nuxt の自動 import（import 文の無い参照）は辺にならない。文字列のスクリプト名は invokes の辺にする（名前が1つに決まるときだけ。拡張子の無いモジュール名は追わない。overview には数えない）。description は見出し・先頭コメントから機械的に取る。他言語（C# 等）はパーサーを追加するまで file ノードのみになる。
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const args = process.argv.slice(2);
const excludeArg = args.find(a => a.startsWith('--exclude='));
const previousPath = args.find(a => a.startsWith('--previous='))?.slice('--previous='.length) ?? '.claude-artifacts/reports/graph.json';
const [outArg, revArg] = args.filter(a => !a.startsWith('--'));
let exclude = excludeArg?.slice('--exclude='.length);
if (exclude === undefined) { try { exclude = JSON.parse(fs.readFileSync('.claude-cache/file-snapshot.json', 'utf8').replace(/^\uFEFF/, '')).exclude; } catch { /* 保存された除外が無い */ } }
const outPath = outArg || '.claude-artifacts/reports/graph.json.tmp';
let rev = revArg;
if (!rev) { const r = spawnSync('git', ['rev-parse', '--short', 'HEAD'], { encoding: 'utf8' }); rev = r.status === 0 ? r.stdout.trim() : 'なし'; }

// 走査するのは作業ツリーなので、未コミットの変更の有無も記録する（git が使えなければ null）
const status = spawnSync('git', ['status', '--porcelain', '--', '.', ':(exclude).claude-artifacts', ':(exclude).claude-cache'], { encoding: 'utf8' });
const uncommitted = status.status === 0 ? status.stdout.trim() !== '' : null;

// ファイル一覧は snapshot スクリプトの除外規則に揃える。一覧は <出力先>.snapshot に残し、
// 整合チェックが OK なら structure-snapshot.ps1 -Accept でそのまま保存する（解析後の編集を見落とさない）
const listPath = outPath + '.snapshot';
fs.rmSync(listPath, { force: true });   // 残っていると、その除外を引き継いでしまう
const ps = spawnSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(path.dirname(fileURLToPath(import.meta.url)), 'structure-snapshot.ps1'), '-SnapshotPath', listPath, '-Write', ...(exclude ? ['-Exclude', exclude] : [])], { encoding: 'utf8' });
if (ps.status !== 0) { console.error('NG: ファイル一覧を作れない\n' + (ps.stderr || ps.stdout)); process.exit(1); }
const files = Object.keys(JSON.parse(fs.readFileSync(listPath, 'utf8').replace(/^\uFEFF/, '')).files).sort();
const fileSet = new Set(files);
const text = {};
for (const f of files) { try { text[f] = fs.readFileSync(f, 'utf8'); } catch { text[f] = ''; } }

const clip = (s, n = 40) => { s = s.replace(/\s+/g, ' ').trim(); return s.length > n ? s.slice(0, n - 1) + '…' : s; };
const ext = f => (path.extname(f) || path.basename(f)).toLowerCase();
// .vue は <script> ブロックの中身だけを JS として扱う（<template> と <style> は対象外）
const vueScript = t => [...t.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].map(m => m[1]).join('\n');
const jsSource = f => ext(f) === '.vue' ? vueScript(text[f]) : text[f];

// .py: 三重引用符の文字列を空白にし（行数は保つ）、その中の import や def を拾わないようにする
const pyCode = {};
const pySource = f => pyCode[f] ??= text[f].replace(/\r\n/g, '\n').replace(/#[^\n]*|("""|''')[\s\S]*?\1|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'/g, (s, q) => q ? '""' + '\n'.repeat(s.split('\n').length - 1) : s[0] === '#' ? '' : s);
// 関数の引数部分を、かっこの対応を数えて取り出す（引数の既定値にかっこがあってもよい）
const pyArgs = (t, open) => {
  let depth = 0;
  for (let i = open; i < t.length; i++) {
    const s = t.slice(i).match(/^(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')/);
    if (s) { i += s[0].length - 1; continue; }
    if ('([{'.includes(t[i])) depth++;
    else if (')]}'.includes(t[i]) && --depth === 0) return t.slice(open + 1, i);
  }
  return '';
};
// .py の import を { level, module, names } で返す（level は相対 import の点の数）
function pyImports(f) {
  const t = pySource(f).replace(/\\\n/g, ' '); const out = [];
  const names = s => s.split(',').map(x => x.trim().split(/\s+/)[0]).filter(Boolean);
  for (const m of t.matchAll(/^[ \t]*import[ \t]+([^\n;]+)/gm)) for (const n of names(m[1])) out.push({ level: 0, module: n, names: [] });
  for (const m of t.matchAll(/^[ \t]*from[ \t]+(\.*)([\w.]*)[ \t]+import[ \t]*(?:\(([^)]*)\)|([^\n;]+))/gm)) out.push({ level: m[1].length, module: m[2], names: names(m[3] ?? m[4]) });
  return out;
}
// import 先のファイル。相対は点の数だけ上がる。絶対は自分のフォルダから親へ順に探す（sys.path の追加は追わない）
function resolvePy(f) {
  const found = new Set();
  const pick = (dir, mod) => { const b = path.posix.join(dir, mod.replaceAll('.', '/')); return [b + '.py', b + '/__init__.py'].find(c => fileSet.has(c)); };
  for (const { level, module, names } of pyImports(f)) {
    const mods = [module, ...names.map(n => (module ? module + '.' : '') + n)].filter(Boolean);
    let dirs = [];
    let dir = path.posix.dirname(f);
    if (level) { for (let i = 1; i < level; i++) dir = path.posix.dirname(dir); dirs = [dir]; }
    else { for (;; dir = path.posix.dirname(dir)) { dirs.push(dir); if (dir === '.') break; } }
    for (const mod of mods) { const to = dirs.map(d => pick(d, mod)).find(Boolean); if (to) found.add(to); }
  }
  return found;
}

// 1行説明（先頭の見出し・コメント・title から機械的に取る）
function describe(f) {
  const t = text[f]; const e = ext(f);
  let m;
  if (e === '.md' && (m = t.match(/^#\s+(.+)$/m))) return clip(m[1]);
  if (e === '.html' && (m = t.match(/<title>([^<]*)<\/title>/i))) return clip(m[1]);
  if (['.ps1'].includes(e) && (m = t.replace(/^﻿/, '').match(/^#\s*(.+)$/m))) return clip(m[1]);
  if (['.bat', '.cmd'].includes(e) && (m = t.match(/^(?:rem|::)\s*(.+)$/im))) return clip(m[1]);
  if (['.js', '.mjs', '.ts', '.css'].includes(e) && (m = t.match(/^\s*(?:\/\/|\/\*+)\s*(.+?)(?:\*\/)?$/m))) return clip(m[1]);
  if (e === '.py' && (m = t.match(/^(?:\uFEFF)?(?:\s*#[^\n]*\n|\s*\n)*\s*[rR]?(?:"""|''')\s*(.+?)\s*(?:"""|'''|$)/m) || t.match(/^#(?!!|\s*-\*-)\s*(.+)$/m))) return clip(m[1]);
  if (e === '.vue' && (m = t.match(/<!--\s*(.+?)\s*-->/))) return clip(m[1]);
  if (e === '.json') return '設定ファイル';
  return '';
}

// JS の公開名（export 宣言・export { } の一覧・export default 名・CommonJS の代入）。export の無いファイルは空になる
function jsExports(t) {
  const names = new Set();
  for (const m of t.matchAll(/^export\s+(?:default\s+)?(?:async\s+)?(?:function\b\s*\*?|class\b|const\b|let\b|var\b)\s*(\w+)/gm)) names.add(m[1]);
  for (const m of t.matchAll(/^export\s*\{([^}]*)\}(?!\s*from)/gm)) for (const n of m[1].split(',')) names.add(n.trim().split(/\s+as\s+/)[0]);
  for (const m of t.matchAll(/^(?:export\s+default|module\.exports\s*=)\s*(\w+)\s*;?\s*$/gm)) names.add(m[1]);
  for (const m of t.matchAll(/^module\.exports\s*=\s*\{([^}]*)\}/gm)) for (const n of m[1].split(',')) names.add(n.split(':').pop().trim());
  for (const m of t.matchAll(/^(?:module\.)?exports\.\w+\s*=\s*(\w+)/gm)) names.add(m[1]);
  return names;
}

// 公開シンボル（関数・クラス。1ファイル10件まで）
function symbols(f) {
  const t = jsSource(f); const e = ext(f); const out = [];
  const isJs = ['.js', '.mjs', '.ts', '.vue'].includes(e);
  const exported = isJs ? jsExports(t) : null;
  const add = (type, name, sig) => { if ((!exported || name === 'default' || exported.has(name)) && out.length < 10 && !out.some(s => s.name === name)) out.push({ type, name, sig: clip(sig, 80) }); };
  if (isJs) {
    for (const m of t.matchAll(/^(?:export\s+)?(?:async\s+)?function\s+(\w+)\s*\(([^)]*)\)/gm)) add('function', m[1], `${m[1]}(${m[2]})`);
    for (const m of t.matchAll(/^(?:export\s+)?class\s+(\w+)/gm)) add('class', m[1], `class ${m[1]}`);
    for (const m of t.matchAll(/^export\s+const\s+(\w+)\s*=\s*(?:async\s+)?(?:\(([^)]*)\)|(\w+))\s*=>/gm)) add('function', m[1], `${m[1]}(${m[2] ?? m[3]})`);
    for (const m of t.matchAll(/^export\s+default\s+(?:async\s+)?function\b\s*(\w*)\s*\(([^)]*)\)/gm)) add('function', m[1] || 'default', `${m[1] || 'default'}(${m[2]})`);
  } else if (e === '.ps1') {
    for (const m of t.matchAll(/^function\s+([\w-]+)/gm)) add('function', m[1], `function ${m[1]}`);
  } else if (e === '.py') {
    const p = pySource(f);   // 先頭が _ の名前は非公開とみなす
    for (const m of p.matchAll(/^(?:(?:async[ \t]+)?def|(class))[ \t]+([A-Za-z]\w*)[ \t]*(\()?/gm)) add(m[1] ? 'class' : 'function', m[2], m[1] ? `class ${m[2]}` : `${m[2]}(${m[3] ? pyArgs(p, m.index + m[0].length - 1) : ''})`);
  }
  return out;
}

const resolveRel = (from, rel) => {
  rel = rel.split(/[?#]/)[0];
  const base = path.posix.normalize(path.posix.join(path.posix.dirname(from), rel));
  return candidates(base).find(c => fileSet.has(c));
};
// TypeScript の ESM では './x.js' と書いて x.ts を指すため、.ts も候補にする
const candidates = base => [base, ...['.js', '.mjs', '.ts', '.tsx', '.vue', '/index.js', '/index.ts', '/index.vue'].map(s => base + s), ...(/\.m?js$/.test(base) ? [base.replace(/js$/, 'ts')] : [])];
// ~/ @/ は直近の package.json のフォルダ（直下・app/・src/ の順）、~~/ @@/ はそのフォルダ直下を指す
const packageDirs = files.filter(f => path.posix.basename(f) === 'package.json').map(f => path.posix.dirname(f));
const resolveAlias = (from, spec) => {
  const m = spec.split(/[?#]/)[0].match(/^(~~|@@|~|@)\/(.+)$/);
  if (!m) return undefined;
  const dir = packageDirs.filter(d => d === '.' || from.startsWith(d + '/')).sort((a, b) => b.length - a.length)[0] || '.';
  for (const sub of m[1].length === 2 ? [''] : ['', 'app', 'src']) {
    const to = candidates(path.posix.join(dir, sub, m[2])).find(c => fileSet.has(c));
    if (to) return to;
  }
  return undefined;
};

// tsconfig の paths と Vite / Nuxt の alias を読む。scope はその設定が効くフォルダ
const readJsonc = f => {
  try {
    const s = fs.readFileSync(f, 'utf8').replace(/^\uFEFF/, '').replace(/("(?:\\.|[^"\\])*")|\/\/[^\n]*|\/\*[\s\S]*?\*\//g, (m, q) => q || '');
    return JSON.parse(s.replace(/,(\s*[}\]])/g, '$1'));
  } catch { return undefined; }
};
// extends は相対パスだけを追う。paths と baseUrl は、書かれた設定ファイルの位置を基準にする
const tsOptions = (file, depth = 0) => {
  const json = readJsonc(file);
  if (!json || depth > 5) return {};
  const dir = path.posix.dirname(file);
  let out = {};
  for (const x of [json.extends].flat().filter(x => typeof x === 'string' && x.startsWith('.'))) {
    const base = path.posix.join(dir, x);
    out = { ...out, ...tsOptions(base.endsWith('.json') ? base : base + '.json', depth + 1) };
  }
  const o = json.compilerOptions || {};
  if (o.baseUrl !== undefined) out.baseUrl = path.posix.join(dir, o.baseUrl);
  if (o.paths) { out.paths = o.paths; out.pathsDir = dir; }
  return out;
};
const aliasRules = [];   // { scope, prefix, suffix, targets }
for (const f of files) {
  const name = path.posix.basename(f); const scope = path.posix.dirname(f);
  if (/^(ts|js)config[^/]*\.json$/.test(name)) {
    const o = tsOptions(f);
    for (const [key, list] of Object.entries(o.paths || {})) {
      const [prefix, suffix] = key.split('*');
      aliasRules.push({ scope, prefix, suffix, targets: list.map(t => path.posix.join(o.baseUrl ?? o.pathsDir, t)) });
    }
  }
  if (/^(vite|vitest|nuxt)\.config\.\w+$/.test(name)) {
    // alias: { '@x': 値 } と [{ find: '@x', replacement: 値 }] の形。値の中の最後の文字列をパスとみなす
    for (const block of text[f].matchAll(/\balias\s*:\s*(\{[^}]*\}|\[[^\]]*\])/g)) {
      const entries = block[1][0] === '['
        ? block[1].matchAll(/find\s*:\s*['"]([^'"]+)['"]\s*,\s*replacement\s*:\s*([^}]+)/g)
        : block[1].matchAll(/['"]?([\w@~$#/.-]+)['"]?\s*:\s*((?:[^,\n()]|\((?:[^()]|\([^()]*\))*\))+)/g);
      for (const [, key, value] of entries) {
        const target = [...value.matchAll(/['"]([^'"]*)['"]/g)].pop()?.[1];
        if (target === undefined) continue;
        const to = path.posix.join(scope, target.replace(/^\//, ''));
        aliasRules.push({ scope, prefix: key, suffix: undefined, targets: [to] });
        aliasRules.push({ scope, prefix: key + '/', suffix: '', targets: [to + '/*'] });
      }
    }
  }
}
// 一致した設定がなければ undefined。一致すれば候補の一覧（近いフォルダ・長い prefix の順）
const aliasTargets = (from, spec) => {
  const hits = aliasRules.filter(r => (r.scope === '.' || from.startsWith(r.scope + '/'))
    && (r.suffix === undefined ? spec === r.prefix : spec.startsWith(r.prefix) && spec.endsWith(r.suffix) && spec.length >= r.prefix.length + r.suffix.length));
  if (!hits.length) return undefined;
  hits.sort((a, b) => b.scope.length - a.scope.length || b.prefix.length - a.prefix.length);
  return hits.flatMap(r => r.targets.map(t => t.replace('*', () => r.suffix === undefined ? '' : spec.slice(r.prefix.length, spec.length - r.suffix.length))));
};
// JS の import 先。file が無く unresolved が true なら解決漏れ（除外されたが実在するファイルと、外部パッケージは数えない）
const resolveJs = (from, spec) => {
  const bare = spec.split(/(?!^)[?#]/)[0];   // 先頭の # は alias の一部
  let bases = /^\.{1,2}(\/|$)/.test(bare) ? [path.posix.join(path.posix.dirname(from), bare)] : aliasTargets(from, bare);
  const fixed = /^(~~|@@|~|@)\//.test(bare);
  const to = bases?.flatMap(candidates).find(c => fileSet.has(c)) ?? (fixed ? resolveAlias(from, bare) : undefined);
  if (to) return { to };
  const onDisk = bases?.flatMap(candidates).some(c => fs.existsSync(c));
  return { unresolved: !onDisk && (bases !== undefined || fixed) };
};
// import / export ... from / import() / require()。import type と export type は型だけの参照
const JS_IMPORT = /(?:\b(?:import|export)\s+(type\s+(?!from\s*['"]))?(?:\*(?:\s*as\s+[\w$]+)?|\{[^}]*\}|[\w$]+(?:\s*,\s*(?:\{[^}]*\}|\*\s*as\s+[\w$]+))?)\s*from\s*|\bimport\s*\(\s*|\brequire\s*\(\s*|\bimport\s*)['"]([^'"\n]+)['"]/g;

const nodes = [], edges = [];
const unresolved = [];
const docsFiles = files.filter(f => /(^|\/)docs\/.*\.md$/.test(f));
// 直下以外の docs/ は、その docs を持つフォルダ配下のファイルからの「docs/…」という書き方でも拾う
const refersDoc = (f, t, d) => {
  if (t.includes(d)) return true;
  const at = d.search(/(?<=\/)docs\//);
  if (at < 0 || !f.startsWith(d.slice(0, at))) return false;
  const rel = d.slice(at).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return new RegExp(`(?<![\\w/.-])(?:\\./)?${rel}`).test(t);
};
for (const f of files) {
  const syms = symbols(f);
  const exportsList = syms.map(s => s.name);
  nodes.push({ id: f, type: 'file', lines: text[f].split('\n').length, description: describe(f), exports: exportsList });
  for (const s of syms) {
    nodes.push({ id: `${f}#${s.name}`, type: s.type, file: f, signature: s.sig });
    edges.push({ from: f, to: `${f}#${s.name}`, type: 'defines' });
  }
}
const seen = new Set();
const addEdge = (from, to, type, typeOnly) => { const k = `${from}|${to}|${type}`; if (from !== to && !seen.has(k)) { seen.add(k); edges.push({ from, to, type, ...(typeOnly && { typeOnly }) }); } };
// 文字列で書かれたスクリプト名（別プロセス起動・importlib など）。同じ名前のファイルが1つに決まるときだけ辺にする
const CALLERS = ['.py', '.mjs', '.ps1', '.bat', '.cmd'];
const SCRIPT_REF = /(["'`])([^"'`\n]*?[\w-]+\.(?:py|mjs|js|ps1|bat|cmd))\1/g;
const scripts = files.filter(f => /\.(py|mjs|js|ps1|bat|cmd)$/.test(f));
function invoked(f) {
  const out = new Set();
  const code = text[f].replace(/^[ \t]*(?:#|\/\/|rem\b|::).*$/gim, '');
  for (const m of code.matchAll(SCRIPT_REF)) {
    const ref = m[2].replace(/\\/g, '/').replace(/^.*[%$}]\w*\/?/, '').replace(/^(\.\.?\/)+/, '');
    const hit = scripts.filter(s => s === ref || s.endsWith(`/${ref}`));
    if (hit.length === 1) out.add(hit[0]);
  }
  return out;
}
for (const f of files) {
  const t = text[f]; const e = ext(f);
  const rels = [];
  if (['.js', '.mjs', '.ts', '.vue'].includes(e)) {
    const targets = new Map();   // import 先 → 型だけの参照か
    const code = jsSource(f).replace(/^[ \t]*(?:\/\/|\*|\/\*).*$/gm, '');   // コメント行の例示は数えない
    for (const m of code.matchAll(JS_IMPORT)) {
      const r = resolveJs(f, m[2]);
      if (r.to) targets.set(r.to, (targets.get(r.to) ?? true) && Boolean(m[1]));
      else if (r.unresolved) unresolved.push(`${f} -> ${m[2]}`);
    }
    for (const [to, typeOnly] of targets) addEdge(f, to, 'imports', typeOnly);
  }
  if (e === '.html') for (const m of t.matchAll(/(?:src|href)=["'](?!https?:|\/\/|#|data:)([^"']+)["']/g)) rels.push(m[1]);
  if (e === '.css') for (const m of t.matchAll(/@import\s+(?:url\()?['"]?([^'")]+)/g)) rels.push(m[1]);
  for (const r of rels) { const to = /^(~~|@@|~|@)\//.test(r) ? resolveAlias(f, r) : resolveRel(f, r); if (to && fileSet.has(to)) addEdge(f, to, 'imports'); }
  if (e === '.py') for (const to of resolvePy(f)) addEdge(f, to, 'imports');
  if (CALLERS.includes(e)) for (const to of invoked(f)) if (!seen.has(`${f}|${to}|imports`)) addEdge(f, to, 'invokes');
  // documented_by: 本文に docs のパスが文字列として含まれるときだけ
  for (const d of docsFiles) if (d !== f && refersDoc(f, t, d)) addEdge(f, d, 'documented_by');
}

// 前回の graph.json でモデルが補った値（estimated: true）を引き継ぐ。全体を作り直すと消えるため
const PARSED = ['.js', '.mjs', '.ts', '.vue', '.ps1', '.py', '.html', '.css'];   // この言語の辺とシンボルはパーサーの結果を正とする
const previous = readJsonc(previousPath);
const byId = new Map(nodes.map(n => [n.id, n]));
const estimatedFiles = new Set();
for (const old of previous?.nodes || []) {
  if (!old.estimated) continue;
  const now = byId.get(old.id);
  if (now) {   // パーサーが取れなかった項目だけを埋める
    for (const key of ['description', 'exports', 'signature']) if (old[key]?.length && !now[key]?.length) { now[key] = old[key]; now.estimated = true; }
    if (now.type === 'file') estimatedFiles.add(now.id);
  } else if (old.file && fileSet.has(old.file) && !PARSED.includes(ext(old.file))) {
    nodes.push(old); byId.set(old.id, old);
    edges.push({ from: old.file, to: old.id, type: 'defines' });
    estimatedFiles.add(old.file);
  }
}
for (const e of previous?.edges || []) {
  if (e.type === 'imports' && estimatedFiles.has(e.from) && !PARSED.includes(ext(e.from)) && byId.has(e.to)) addEdge(e.from, e.to, 'imports', e.typeOnly);
}
// サイズ上限: 全ノードが5000を超えるときはシンボルを全件省く（file ノードと exports は残る）
let omittedSymbols = 0;
if (nodes.length > 5000) {
  const all = nodes.splice(0);
  for (const n of all) if (n.type === 'file') nodes.push(n);
  omittedSymbols = all.length - nodes.length;
  const kept = edges.splice(0);
  for (const e of kept) if (e.type !== 'defines') edges.push(e);
}
const estimated = nodes.filter(n => n.estimated).length;

// overview（imports の辺だけから算出）
const imp = edges.filter(e => e.type === 'imports');
const deg = {}; imp.forEach(e => { deg[e.from] = (deg[e.from] || 0) + 1; deg[e.to] = (deg[e.to] || 0) + 1; });
const ranked = Object.entries(deg).filter(([, d]) => d >= 3).sort((a, b) => b[1] - a[1]).map(([id, degree]) => ({ id, degree }));
// テストは本体の枠を使わないように分ける
const isTest = f => /(^|\/)(tests?|__tests__|specs?)\/|\.(test|spec)\.\w+$|(^|\/)test_[^/]*\.py$|Tests?\.cs$/.test(f);
const godNodes = ranked.filter(n => !isTest(n.id)).slice(0, 10);
const testGodNodes = ranked.filter(n => isTest(n.id)).slice(0, 10);
const adj = {}; imp.filter(e => !e.typeOnly).forEach(e => (adj[e.from] ||= []).push(e.to));   // 型だけの import は実行時の循環にならない
const cycles = []; const state = {}; const stack = [];
const dfs = n => { state[n] = 1; stack.push(n);
  for (const m of adj[n] || []) { if (state[m] === 1) cycles.push([...stack.slice(stack.indexOf(m)), m]); else if (!state[m]) dfs(m); }
  stack.pop(); state[n] = 2; };
Object.keys(adj).forEach(n => { if (!state[n]) dfs(n); });
// モジュールは先頭2階層。20ファイルを超えてサブフォルダがあれば1段ずつ分け、直下のファイルは元の名前に残す
const modules = [];
const splitModule = (name, list, depth) => {
  const rest = [], subs = new Map();
  for (const f of list) {
    const dirs = f.split('/').slice(0, -1);
    if (list.length <= 20 || dirs.length <= depth) { rest.push(f); continue; }
    const sub = dirs.slice(0, depth + 1).join('/');
    subs.set(sub, [...(subs.get(sub) || []), f]);
  }
  if (rest.length) modules.push({ name, path: name, fileCount: rest.length });
  for (const [sub, files] of subs) splitModule(sub, files, depth + 1);
};
const top = new Map();
for (const f of files) { const name = f.split('/').slice(0, -1).slice(0, 2).join('/') || '(root)'; top.set(name, [...(top.get(name) || []), f]); }
for (const [name, list] of top) splitModule(name, list, name === '(root)' ? 0 : name.split('/').length);
modules.sort((a, b) => b.fileCount - a.fileCount);
const now = new Date();   // 現地時刻で記録する（スナップショットと repo-map.md に揃える）
const generatedAt = new Date(now - now.getTimezoneOffset() * 60000).toISOString().slice(0, 16).replace('T', ' ');
const g = {
  meta: { generated_at: generatedAt, base_revision: rev, uncommitted, root: '.', method: estimated ? 'mixed' : 'parser', truncated: omittedSymbols > 0 },
  nodes, edges,
  overview: { counts: { nodes: nodes.length, edges: edges.length, cycles: cycles.length, godNodes: godNodes.length, estimated, unresolved: unresolved.length }, unresolved: unresolved.slice(0, 20), modules, godNodes, testGodNodes, cycles, ...(omittedSymbols && { omitted: { symbols: omittedSymbols } }) }
};
fs.writeFileSync(outPath, JSON.stringify(g, null, 1), 'utf8');
console.log(JSON.stringify(g.overview.counts), 'edgeTypes', JSON.stringify(edges.reduce((a, e) => (a[e.type] = (a[e.type] || 0) + 1, a), {})));
