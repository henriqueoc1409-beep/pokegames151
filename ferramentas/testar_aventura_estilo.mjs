// Testa o arquivo 130 (Aventura com cara de RPG clássico): os interruptores novos em Ajustes do jogo → Visual,
// os antigos preservados, só o admin lê, aviso no Jornal uma vez e igual ao do site, e o site com a vista de
// cima como padrão, o HUD novo (retrato, barras, atalhos de 1 a 0, zoom), as fichas por raridade e a Biblioteca.
// Uso (na pasta ferramentas, uma vez: npm install):  node testar_aventura_estilo.mjs ..
import { PGlite } from "@electric-sql/pglite";
import { citext } from "@electric-sql/pglite/contrib/citext";
import { pgcrypto } from "@electric-sql/pglite/contrib/pgcrypto";
import fs from "fs"; import path from "path";
const root = process.argv[2];
const db = new PGlite({ extensions: { citext, pgcrypto } });
await db.exec(fs.readFileSync(path.join(root, "ferramentas/supabase_simulado.sql"), "utf8"));
for (const f of fs.readdirSync(path.join(root, "sql")).filter(f => f.endsWith(".sql") && f !== "14_recomecar_do_zero.sql").sort((a, b) => parseInt(a) - parseInt(b) || a.localeCompare(b))) await db.exec(fs.readFileSync(path.join(root, "sql", f), "utf8"));
let ok = 0, fail = 0;
const check = (n, c, x = "") => { if (c) { ok++; console.log("  OK  ", n); } else { fail++; console.log("  FALHOU", n, x); } };
const sys = async (q, p = []) => (await db.query(q, p)).rows;
const as = async (uid, q, p = []) => { await db.exec(`set role authenticated; select set_config('request.jwt.claim.sub', '${uid}', false);`); try { return { rows: (await db.query(q, p)).rows }; } catch (e) { return { error: e.message }; } finally { await db.exec("reset role;"); } };
const A = "11111111-1111-1111-1111-111111111111", ADM = "99999999-9999-9999-9999-999999999999";
for (const [u, n] of [[A, "ana"], [ADM, "chefe"]]) await sys(`insert into auth.users(id, email, raw_user_meta_data) values ($1, $2, $3)`, [u, n + "@t.l", JSON.stringify({ username: n })]);
await sys(`insert into user_roles(user_id, role) values ($1, 'admin') on conflict do nothing`, [ADM]);
for (const [u, n] of [[A, "Ana"], [ADM, "Chefe"]]) await as(u, `select public.create_character($1, 'mago')`, [n]);

console.log("\n1. Ajustes do jogo e Jornal");
const v = (await sys(`select config->'visual' v from game_config where active`))[0].v;
check("visual novo ligado e 3D não é o padrão; os outros ajustes continuam", v.aventura_estilo === true && v.aventura_iso_padrao === false && v.aventura_iso === true && v.on === true && v.vila_nova === true && v.mapa_novo === true, JSON.stringify(v));
check("aparece em Ajustes do jogo para o admin", (await as(ADM, `select public.admin_cfg_efetiva() e`)).rows?.[0]?.e?.visual?.aventura_estilo === true);
check("jogador comum não lê os Ajustes", !!(await as(A, `select public.admin_cfg_efetiva()`)).error);
await sys(`update game_config set config = jsonb_set(config, '{visual,aventura_estilo}', 'false') where active`);
check("o admin desliga e fica guardado", (await sys(`select public.visual_cfg() v`))[0].v.aventura_estilo === false);
check("aviso no Jornal uma vez", (await sys(`select count(*)::int n from posts where title = '🎮 Aventura com cara de RPG clássico'`))[0].n === 1);

console.log("\n2. Site");
const html = fs.readFileSync(path.join(root, "deploy/index.html"), "utf8");
check("o site tem a mesma novidade", html.includes('title: "🎮 Aventura com cara de RPG clássico"'));
check("vista de cima é a padrão (3D só por escolha ou pelo admin)", html.includes('AV.isoPref == null ? S.cfg?.visual?.aventura_iso_padrao === true : AV.isoPref === "1"'));
check("HUD novo: retrato, barras, atalhos de 1 a 0 e zoom", ["function rpgPerfilRender", "function rpgBarraRender", 'data-slot="${n}"', "function rpgZoom", "rx-bar hp", "rx-bar mp"].every(t => html.includes(t)));
check("fichas por raridade sem chance na tela", html.includes("function rpgItemCard") && html.includes("function rpgEqCard") && !/rpgEqCard[\s\S]{0,1200}%/.test(html.slice(html.indexOf("function rpgEqCard"), html.indexOf("function rpgEqCard") + 1200).replace(/\$\{[^}]*\}/g, "")));
check("Biblioteca explica a tela nova", html.includes("A tela da Aventura:"));
check("o interruptor tem nome em português em Ajustes", html.includes('aventura_estilo: "Aventura no estilo RPG clássico'));
console.log(`\n${ok} verificações passaram, ${fail} falharam.`);
process.exit(fail ? 1 : 0);
