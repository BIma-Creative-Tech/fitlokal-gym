import { readFileSync } from 'node:fs';
import { z } from 'zod';
import { sha } from './util.js';

/** Membaca CSV dengan kolom: name, serving, serving_g, kcal, protein, carbs, fat, aliases (dipisah |). Kolom lain diabaikan. */
export function parseFoods(csv) {
  const cells = line => [...line.matchAll(/("(?:[^"]|"")*"|[^,]*)(?:,|$)/g)].map(m => m[1].startsWith('"') ? m[1].slice(1, -1).replace(/""/g, '"') : m[1].trim());
  const [head, ...rows] = csv.replace(/^\uFEFF/, '').split(/\r?\n/).filter(x => x.trim()), cols = cells(head), n = z.coerce.number().min(0).max(5000);
  const row = z.object({ name: z.string().min(1).max(80), serving: z.string().min(1).max(40), serving_g: n.positive(), kcal: n, protein: n, carbs: n, fat: n, aliases: z.string().default('') });
  return rows.map((l, i) => {
    const c = cells(l), r = row.safeParse(Object.fromEntries(cols.map((k, j) => [k, c[j]]))); if (!r.success) throw new Error(`Daftar makanan baris ${i + 2}: ${r.error.issues[0].path} ${r.error.issues[0].message}`);
    const { serving_g: grams, aliases, ...d } = r.data; return { ...d, grams, aliases: aliases.split('|').map(x => x.trim()).filter(Boolean) };
  });
}
/** `file` kosong berarti daftar contoh di repo ini. */
export function loadFoods(file) { const foods = parseFoods(readFileSync(file || new URL('../data/makanan.csv', import.meta.url), 'utf8')); return { version: sha(JSON.stringify(foods)).slice(0, 12), foods }; }

const norm = s => s.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
/** Nama yang sama persis dengan daftar memakai angka dari daftar, disesuaikan beratnya. Selain itu tetap perkiraan AI. */
export function calibrate(foods, item) {
  const k = norm(item.name), f = foods.find(x => [x.name, ...x.aliases].some(y => norm(y) === k)); if (!f || !item.grams) return { ...item, listed: false };
  const r = item.grams / f.grams, at = (v, d) => Math.round(v * r * d) / d; return { ...item, name: f.name, kcal: at(f.kcal, 1), protein: at(f.protein, 10), carbs: at(f.carbs, 10), fat: at(f.fat, 10), listed: true };
}
