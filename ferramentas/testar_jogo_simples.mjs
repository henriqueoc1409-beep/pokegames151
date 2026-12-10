// Testa o arquivo 133 (jogo mais simples e mapa da bandeira do Brasil) com dados de TESTE: Cartas desligadas (o servidor recusa
// e não entrega cartas), PIX escondido em Ajustes, "Rei das Cartas" fora dos prêmios só com as Cartas desligadas, o mapa novo
// guardado sem mudar o atual, jogador não lê o mapa guardado, a troca na virada (542 casas, desenho da bandeira, todo caminho
// chega ao Castelo, todos na largada, casas especiais, HMs e o Red de novo, aviso no Jornal uma vez) e o aviso do jogo simples.
// Uso (na pasta ferramentas, uma vez: npm install):  node testar_jogo_simples.mjs ..
import { PGlite } from "@electric-sql/pglite";
import { citext } from "@electric-sql/pglite/contrib/citext";
import { pgcrypto } from "@electric-sql/pglite/contrib/pgcrypto";
import fs from "fs"; import path from "path";
const root = process.argv[2];
const db = new PGlite({ extensions: { citext, pgcrypto } });
await db.exec(fs.readFileSync(path.join(root, "ferramentas/supabase_simulado.sql"), "utf8"));
const arqs = fs.readdirSync(path.join(root, "sql")).filter(f => f.endsWith(".sql") && f !== "14_recomecar_do_zero.sql").sort((a, b) => parseInt(a) - parseInt(b) || a.localeCompare(b));
let ok = 0, fail = 0;
const check = (n, c, x = "") => { if (c) { ok++; console.log("  OK  ", n); } else { fail++; console.log("  FALHOU", n, x); } };
const sys = async (q, p = []) => (await db.query(q, p)).rows;
const as = async (uid, q, p = []) => { await db.exec(`set role authenticated; select set_config('request.jwt.claim.sub', '${uid}', false);`); try { return { rows: (await db.query(q, p)).rows }; } catch (e) { return { error: e.message }; } finally { await db.exec("reset role;"); } };
for (const f of arqs.filter(f => parseInt(f) < 133)) await db.exec(fs.readFileSync(path.join(root, "sql", f), "utf8"));
const A = "11111111-1111-1111-1111-111111111111", ADM = "99999999-9999-9999-9999-999999999999";
for (const [u, n] of [[A, "Ana"], [ADM, "Chefe"]]) { await sys(`insert into auth.users(id, email, raw_user_meta_data) values ($1, $2, $3)`, [u, n + "@t.l", JSON.stringify({ username: n })]); await as(u, `select public.create_character($1, 'guerreiro')`, [n]); }
await sys(`insert into user_roles(user_id, role) values ($1, 'admin') on conflict do nothing`, [ADM]);
await sys(`update characters set node = 40 where user_id = $1`, [A]);
const antes = (await sys(`select count(*)::int n, sum(x + y)::int h from board_nodes`))[0];
for (const f of arqs.filter(f => parseInt(f) >= 133)) await db.exec(fs.readFileSync(path.join(root, "sql", f), "utf8"));

console.log("\nCartas e PIX");
const cfg = (await sys(`select config from game_config where active`))[0].config;
check("as Cartas ficam desligadas no config", cfg.cartas?.on === false);
check("o PIX fica escondido (simples.pix = false) e a tela limpa ligada", cfg.simples?.pix === false && cfg.simples?.on === true && cfg.simples?.avisos_mapa === 1, JSON.stringify(cfg.simples));
let r = await as(A, `select public.tcg_desafiar($1, 10)`, [ADM]);
check("jogador não desafia nas Cartas (fechadas)", !!r.error && /fechadas/i.test(r.error), JSON.stringify(r));
await sys(`select public.tcg_tick($1)`, [A]);
check("o jogo não entrega mais cartas sozinho", (await sys(`select count(*)::int n from tcg_aberturas where user_id = $1`, [A]))[0].n === 0);
const cats = c => c.map(x => x.id);
check("'Rei das Cartas' sai dos prêmios da temporada", !cats((await sys(`select public.season_award_cats() c`))[0].c).includes("cartas"));
check("as outras categorias continuam (21)", (await sys(`select jsonb_array_length(public.season_award_cats()) n`))[0].n === 21);
await sys(`update game_config set config = jsonb_set(config, '{cartas,on}', 'true') where active`);
check("religando as Cartas, a categoria volta", cats((await sys(`select public.season_award_cats() c`))[0].c).includes("cartas"));
await sys(`update game_config set config = jsonb_set(config, '{cartas,on}', 'false') where active`);
r = await as(ADM, `select public.admin_cfg_efetiva() c`);
check("Ajustes do jogo mostram o grupo 'simples'", r.rows?.[0]?.c?.simples?.pix === false, JSON.stringify(r).slice(0, 200));
check("jogador não lê os ajustes do admin", !!(await as(A, `select public.admin_cfg_efetiva()`)).error);

console.log("\nMapa da bandeira guardado");
const agora = (await sys(`select count(*)::int n, sum(x + y)::int h from board_nodes`))[0];
check("o mapa de agora não muda ao rodar", agora.n === antes.n && agora.h === antes.h, JSON.stringify([antes, agora]));
check("542 casas guardadas para a próxima temporada", (await sys(`select count(*)::int n from board_next`))[0].n === 542);
check("o desenho da bandeira fica guardado", (await sys(`select meta from board_next_meta`))[0]?.meta?.bandeira === true);
check("jogador não lê o mapa guardado", ((await as(A, `select count(*)::int n from board_next_meta`)).rows?.[0]?.n ?? 0) === 0);
check("o personagem continua onde estava", (await sys(`select node from characters where user_id = $1`, [A]))[0].node === 40);

console.log("\nTroca na virada da temporada");
check("board_swap troca o mapa", (await sys(`select public.board_swap() v`))[0].v === true);
const nos = await sys(`select * from board_nodes`);
check("agora são 542 casas", nos.length === 542, nos.length);
const by = Object.fromEntries(nos.map(n => [n.id, n]));
const castelo = nos.find(n => n.kind === "castelo");
let chegam = true;
for (const n of nos) { let i = n, k = 0; while (i && i.kind !== "castelo" && k < 2000) { i = by[i.next_a]; k++; } if (!i) { chegam = false; break; } }
check("todo caminho chega ao Castelo", chegam && !!castelo);
check("o Castelo fica no meio do círculo azul", castelo && castelo.x === 1700 && castelo.y === 1190, JSON.stringify(castelo));
check("9 bifurcações", nos.filter(n => n.next_b !== null).length === 9);
const mm = (await sys(`select config->'map_meta' m from game_config where active`))[0].m;
check("o desenho do mapa vira a bandeira (map_meta)", mm?.bandeira === true && mm.w === 3400 && mm.h === 2380 && mm.losango?.length === 4, JSON.stringify(mm).slice(0, 120));
check("o desenho guardado sai depois da troca", (await sys(`select count(*)::int n from board_next_meta`))[0].n === 0 && (await sys(`select count(*)::int n from board_next`))[0].n === 0);
check("todos na largada", (await sys(`select count(*)::int n from characters where node <> 0`))[0].n === 0);
check("casas especiais espalhadas de novo", ["mina", "desafio", "ladrao", "fonte", "treinador"].every(k => nos.some(n => n.kind === k)));
check("obstáculos das HMs de novo", (await sys(`select count(distinct hm)::int n from board_nodes where hm is not null`))[0].n >= 3);
check("o Red perto do Castelo", nos.some(n => n.npc === "red" && n.dist >= 4 && n.dist <= 12));
check("aviso do mapa novo no Jornal, uma vez", (await sys(`select count(*)::int n from posts where title like '🇧🇷 Mapa novo%'`))[0].n === 1);
await sys(`select public.board_swap()`);
check("sem mapa guardado, a troca não faz nada", (await sys(`select count(*)::int n from board_nodes`))[0].n === 542 && (await sys(`select count(*)::int n from posts where title like '🇧🇷 Mapa novo%'`))[0].n === 1);

console.log("\nJornal");
check("aviso do jogo simples no Jornal", (await sys(`select count(*)::int n from posts where title = '🧹 Jogo mais simples'`))[0].n === 1);
await db.exec(fs.readFileSync(path.join(root, "sql", arqs.find(f => parseInt(f) === 133)), "utf8"));
check("rodar de novo não repete o aviso", (await sys(`select count(*)::int n from posts where title = '🧹 Jogo mais simples'`))[0].n === 1);

console.log(`\n${ok} OK, ${fail} falharam`);
process.exit(fail ? 1 : 0);
