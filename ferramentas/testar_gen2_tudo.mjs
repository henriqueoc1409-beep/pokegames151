// Testa o arquivo 132 (a 2ª geração em todo lugar) com dados de TESTE: com o interruptor desligado nada da 2ª aparece nas
// Cartas, na Rocket, no lendário do mapa, no Chefe da Aventura, na Mina e nos iniciais; ligado, todos eles trazem os da 2ª.
// Também: as 100 cartas novas, listas em Ajustes do jogo, jogador não lê as listas, em produção o arquivo liga a 2ª
// (desafios a partir de amanhã) e o aviso no Jornal uma vez só.
// Uso (na pasta ferramentas, uma vez: npm install):  node testar_gen2_tudo.mjs ..
import { PGlite } from "@electric-sql/pglite";
import { citext } from "@electric-sql/pglite/contrib/citext";
import { pgcrypto } from "@electric-sql/pglite/contrib/pgcrypto";
import fs from "fs"; import path from "path";
const root = process.argv[2];
const db = new PGlite({ extensions: { citext, pgcrypto } });
await db.exec(fs.readFileSync(path.join(root, "ferramentas/supabase_simulado.sql"), "utf8"));
const arqs = fs.readdirSync(path.join(root, "sql")).filter(f => f.endsWith(".sql") && f !== "14_recomecar_do_zero.sql").sort((a, b) => parseInt(a) - parseInt(b) || a.localeCompare(b));
for (const f of arqs) await db.exec(fs.readFileSync(path.join(root, "sql", f), "utf8"));
let ok = 0, fail = 0;
const check = (n, c, x = "") => { if (c) { ok++; console.log("  OK  ", n); } else { fail++; console.log("  FALHOU", n, x); } };
const sys = async (q, p = []) => (await db.query(q, p)).rows;
const as = async (uid, q, p = []) => { await db.exec(`set role authenticated; select set_config('request.jwt.claim.sub', '${uid}', false);`); try { return { rows: (await db.query(q, p)).rows }; } catch (e) { return { error: e.message }; } finally { await db.exec("reset role;"); } };
const A = "11111111-1111-1111-1111-111111111111", ADM = "99999999-9999-9999-9999-999999999999";
for (const [u, n] of [[A, "Ana"], [ADM, "Chefe"]]) { await sys(`insert into auth.users(id, email, raw_user_meta_data) values ($1, $2, $3)`, [u, n + "@t.l", JSON.stringify({ username: n })]); await as(u, `select public.create_character($1, 'guerreiro')`, [n]); }
await sys(`insert into user_roles(user_id, role) values ($1, 'admin') on conflict do nothing`, [ADM]);
const liga = async on => sys(`update game_config set config = config || jsonb_build_object('gen2', $1::boolean) where active`, [on]);
const varias = async (n, q) => { const out = []; for (let i = 0; i < n; i++) out.push((await sys(q))[0].v); return out; };
const g2 = xs => xs.filter(x => x > 151);

console.log("\nCartas");
check("251 cartas no catálogo", (await sys(`select count(*)::int n from tcg_cartas`))[0].n === 251);
const chik = (await sys(`select * from tcg_cartas where species = 152`))[0];
check("a carta do Chikorita tem tipo, PV e 2 ataques", chik && chik.t1 === "PLANTA" && chik.pv >= 30 && chik.fraco_nome && chik.forte_nome && chik.forte_dano > chik.fraco_dano, JSON.stringify(chik));
check("Lugia e Celebi são ultra", (await sys(`select count(*)::int n from tcg_cartas where species in (249, 251) and raridade = 'ultra'`))[0].n === 2);
check("as cartas da 1ª não mudaram", (await sys(`select count(*)::int n from tcg_cartas where species <= 151`))[0].n === 151);
await liga(false);
check("desligada: os pacotes só têm a 1ª", !g2(await varias(300, `select (public.tcg_sorteia('comum')->>'s')::int v`)).length);
check("desligada: o computador do treino só usa a 1ª", !(await sys(`select public.tcg_lado(null, true) l`))[0].l.mao?.some?.(x => x.s > 151) && !JSON.stringify((await sys(`select public.tcg_lado(null, true) l`))[0].l).match(/"s": ?(1[5-9][2-9]|2[0-5]\d)\b/));
await liga(true);
check("ligada: os pacotes trazem cartas da 2ª", g2(await varias(300, `select (public.tcg_sorteia('comum')->>'s')::int v`)).length > 0);

console.log("\nEquipe Rocket");
await liga(false);
let r = (await sys(`select public.rocket_especies_nivel(30) v`))[0].v;
check("desligada: só os da 1ª nas ondas", r.length > 0 && !g2(r).length, JSON.stringify(r));
await liga(true);
r = (await sys(`select public.rocket_especies_nivel(30) v`))[0].v;
check("ligada: Ariados, Houndoom, Murkrow, Granbull e Sneasel entram", [168, 229, 198, 210, 215].every(x => r.includes(x)), JSON.stringify(r));
check("evoluem pelo nível (Spinarak no 15)", (await sys(`select public.rocket_especies_nivel(15) v`))[0].v.includes(167));
await sys(`update game_config set config = config || '{"gen2_listas": {"rocket": false}}'::jsonb where active`);
check("o admin pode tirar a 2ª da Rocket", !g2((await sys(`select public.rocket_especies_nivel(30) v`))[0].v).length);
await sys(`update game_config set config = config - 'gen2_listas' where active`);

console.log("\nLendário do mapa");
await sys(`update game_config set config = config || '{"boss_pool": [144], "boss_spawn_pct": 100}'::jsonb where active`);
const lendarios = async () => { const out = []; for (let i = 0; i < 40; i++) { await sys(`delete from world_bosses where true`); await sys(`delete from boss_rolls where true`); await sys(`select public.boss_tick()`); const b = (await sys(`select pokemon_id from world_bosses`))[0]; if (b) out.push(b.pokemon_id); } return out; };
await liga(false);
let L = await lendarios();
check("desligada: só os da 1ª", L.length === 40 && L.every(x => x === 144), JSON.stringify([...new Set(L)]));
await liga(true);
L = await lendarios();
check("ligada: Raikou, Entei ou Suicune aparecem", L.some(x => [243, 244, 245].includes(x)) && L.includes(144), JSON.stringify([...new Set(L)]));
await sys(`delete from world_bosses where true`);

console.log("\nChefe da Aventura");
const chefes = async () => varias(40, `select (public.rpg_chefe_criar('bosque', null)).especie v`);
await liga(false);
check("desligada: só os da 1ª", !g2(await chefes()).length);
await liga(true);
const CH = await chefes();
check("ligada: chefes da 2ª aparecem (só os da lista)", g2(CH).length > 0 && g2(CH).every(x => [248, 208, 214, 217, 229, 232].includes(x)), JSON.stringify([...new Set(CH)]));
await sys(`update rpg_chefes set status = 'fugiu' where status = 'ativo'`);

console.log("\nMina Esquecida");
const mon = (await sys(`select (public.pk_new_monster($1, 59, 30)).id id`, [A]))[0].id;
await sys(`update monsters set team_slot = null where user_id = $1`, [A]); await sys(`update monsters set team_slot = 1, tr_hp = 100 where id = $1`, [mon]);
const run = (await sys(`insert into exp_runs(cenario, dono, membros, recursos, dia, expira) values ((select id from exp_cenarios limit 1), $1, array[$1]::uuid[], '{"energia": 5, "luz": 3}', current_date, now() + interval '1 day') returning id`, [A]))[0].id;
const mina = async (b) => { const out = []; for (let i = 0; i < 30; i++) { await sys(`select public.exp_batalha($1, $2::jsonb)`, [run, JSON.stringify(b)]); out.push((await sys(`select (pendente->>'especie')::int v from exp_runs where id = $1`, [run]))[0].v); await sys(`delete from battles where p1 = $1`, [A]); } return out; };
await sys(`update game_config set config = config || '{"gen2_listas": {"mina_pct": 100}}'::jsonb where active`);
await liga(false);
check("desligada: só o selvagem do roteiro", (await mina({ especies: [74] })).every(x => x === 74));
await liga(true);
const M = await mina({ especies: [74] });
const tiposOk = (await sys(`select array_agg(id) v from pokemon where id = any($1::int[]) and ('PEDRA' in (g1_type1, g1_type2) or 'TERRA' in (g1_type1, g1_type2))`, [M]))[0].v || [];
check("ligada: troca por um da 2ª do mesmo tipo (Geodude → pedra/terra)", g2(M).length > 0 && g2(M).every(x => tiposOk.includes(x)), JSON.stringify([...new Set(M)]));
check("o guardião nunca troca", (await mina({ especies: [95], chefe: true })).every(x => x === 95));
check("os especiais nunca trocam", (await mina({ especies: [147], especial: true })).every(x => x === 147));
await sys(`update game_config set config = config - 'gen2_listas' where active`);

console.log("\nIniciais");
await liga(false);
check("desligada: só os iniciais de sempre", !g2(await varias(60, `select public.inicial_sorteado() v`)).length);
await liga(true);
const I = await varias(80, `select public.inicial_sorteado() v`);
check("ligada: Chikorita, Cyndaquil ou Totodile também", g2(I).length > 0 && g2(I).every(x => [152, 155, 158].includes(x)), JSON.stringify([...new Set(I)]));

console.log("\nAdmin e produção");
const ef = await as(ADM, `select public.admin_cfg_efetiva() e`);
check("as listas aparecem em Ajustes do jogo", Array.isArray(ef.rows?.[0]?.e?.gen2_listas?.chefes), ef.error);
check("jogador comum não lê as listas", !!(await as(A, `select public.gen2_cfg()`)).error);
check("aviso no Jornal uma vez", (await sys(`select count(*)::int n from posts where title = '🌟 A 2ª geração chegou em todo o jogo!'`))[0].n === 1);
await liga(false); await sys(`update game_config set config = config - 'gen2_from' where active`);
await sys(`create table if not exists public.sql_aplicados (arquivo text primary key)`);
await db.exec(fs.readFileSync(path.join(root, "sql", arqs.find(f => parseInt(f) === 132)), "utf8"));
const cf = (await sys(`select config from game_config where active`))[0].config;
const amanha = (await sys(`select to_char(public.game_today() + 1, 'YYYY-MM-DD') d`))[0].d;
check("em produção o arquivo liga a 2ª geração", cf.gen2 === true);
check("os desafios do dia com a 2ª só a partir de amanhã", cf.gen2_from === amanha, cf.gen2_from);
check("rodar de novo não repete o aviso nem as cartas", (await sys(`select count(*)::int n from posts where title = '🌟 A 2ª geração chegou em todo o jogo!'`))[0].n === 1 && (await sys(`select count(*)::int n from tcg_cartas`))[0].n === 251);

console.log(`\n${ok} verificações passaram, ${fail} falharam.`);
process.exit(fail ? 1 : 0);
