// Testa o arquivo 131 (Mega Expedição: Cripta do Rei Sombrio) com dados de TESTE, como jogadores comuns: grupo de 2 ou 3
// (criar, convidar, aceitar, recusar, começar só com 2), portas que só abrem com uma pessoa DIFERENTE em cada placa ao
// mesmo tempo (uma pessoa sozinha não abre, a placa vencida não conta), Cofre dos Três Selos só com 3, guardiões pela
// batalha da Aventura, Rei Sombrio com a barra do grupo e lutas limitadas, prêmio para todos uma vez só (com o tesouro),
// derrota com consolo, prazo, limite da semana, tabelas fechadas, Ajustes e Jornal.
// Uso (na pasta ferramentas, uma vez: npm install):  node testar_mega.mjs ..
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
const A = "11111111-1111-1111-1111-111111111111", B = "22222222-2222-2222-2222-222222222222", C = "33333333-3333-3333-3333-333333333333", D = "44444444-4444-4444-4444-444444444444", ADM = "99999999-9999-9999-9999-999999999999";
for (const [u, n] of [[A, "Ana"], [B, "Beto"], [C, "Caio"], [D, "Duda"], [ADM, "Chefe"]]) { await sys(`insert into auth.users(id, email, raw_user_meta_data) values ($1, $2, $3)`, [u, n + "@t.l", JSON.stringify({ username: n })]); await as(u, `select public.create_character($1, 'guerreiro')`, [n]); }
await sys(`insert into user_roles(user_id, role) values ($1, 'admin') on conflict do nothing`, [ADM]);
await sys(`update monsters set team_slot = null where true`);
const mk = async (u, sp, lv, slot) => { const id = (await sys(`select (public.pk_new_monster($1, $2, $3)).id id`, [u, sp, lv]))[0].id; if (slot) await sys(`update monsters set team_slot = $2 where id = $1`, [id, slot]); return id; };
for (const u of [A, B, C, D]) await mk(u, 59, 100, 1);
const coins = async u => (await sys(`select coins from characters where user_id = $1`, [u]))[0].coins;
const est = async u => (await as(u, `select public.mega_estado() e`)).rows[0].e;
const call = async (u, q, p = []) => { const r = await as(u, `select ${q} e`, p); return r.error ? { error: r.error } : r.rows[0].e; };
async function luta(u, bid) {
  for (let i = 0; i < 80; i++) { const b = (await sys(`select * from battles where id = $1`, [bid]))[0]; if (!b || b.status !== "ativa") return b;
    const mv = b.state.sides[0].mons[0].moves, pw = await sys(`select id, coalesce(power, 0) p from pk_moves where id = any($1::int[])`, [mv.map(x => x.id)]);
    const ord = mv.map((x, k) => [k, (pw.find(q => q.id === x.id)?.p || 0) * (x.pp > 0 ? 1 : 0)]).sort((a, c) => c[1] - a[1]).map(x => x[0]);
    let r; for (const k of [...ord, -1]) { r = await as(u, `select public.battle_act($1, $2, 'move', $3)`, [bid, b.turn, k]); if (!r.error) break; } if (r.error) return b; }
}
// termina a luta na hora: o inimigo cai (venceu) ou o seu cai (perdeu), e roda o fim de sempre
async function acaba(bid, venceu, dano = null) {
  const b = (await sys(`select state from battles where id = $1`, [bid]))[0];
  const st = b.state; const w = st.sides[1].mons[0];
  if (venceu) w.hp = 0; else { st.sides[0].mons[0].hp = 0; if (dano != null) w.hp = Math.max(1, w.maxhp - dano); }
  await sys(`update battles set state = $2, status = 'encerrada', ended_at = now(), end_reason = 'ko' where id = $1`, [bid, JSON.stringify(st)]);
  await sys(`select public.treino_after($1)`, [bid]); return (await sys(`select public.rpg_after($1) r`, [bid]))[0].r;
}

console.log("\nGrupo");
let e = await call(A, `public.mega_criar()`);
check("o líder cria o grupo", e.grupo?.status === "formando" && e.grupo.sou_lider && e.grupo.membros.length === 1, JSON.stringify(e).slice(0, 200));
check("só um grupo por vez", /já está num grupo/.test((await call(A, `public.mega_criar()`)).error || ""));
check("não dá para começar sozinho", /pelo menos 2/.test((await call(A, `public.mega_comecar()`)).error || ""));
check("só o líder convida", !!(await call(B, `public.mega_convidar($1)`, [C])).error);
e = await call(A, `public.mega_convidar($1)`, [B]); e = await call(A, `public.mega_convidar($1)`, [C]);
check("convidar dois amigos", e.grupo?.convidados?.length === 2);
check("o 4º não cabe (máximo 3)", /lugares/.test((await call(A, `public.mega_convidar($1)`, [D])).error || ""));
check("o convidado vê o convite", (await est(B)).convites.length === 1);
check("quem não foi convidado não entra", /não vale/.test((await call(D, `public.mega_entrar($1)`, [e.grupo.id])).error || ""));
const gid = e.grupo.id;
e = await call(B, `public.mega_recusar($1)`, [gid]);
check("recusar some com o convite", e.convites.length === 0 && (await est(A)).grupo.convidados.length === 1);
await call(A, `public.mega_convidar($1)`, [B]);
await call(B, `public.mega_entrar($1)`, [gid]); e = await call(C, `public.mega_entrar($1)`, [gid]);
check("os dois aceitam e o grupo fica com 3", e.grupo?.membros?.length === 3 && e.grupo.convidados.length === 0);
check("o site não lê as tabelas direto", !((await as(A, `select * from mega_grupos`)).rows?.length) && !((await as(A, `select * from mega_placas`)).rows?.length));
check("antes de começar não dá para pisar nas placas", !!(await call(A, `public.mega_placa('portao:1')`)).error);
e = await call(A, `public.mega_comecar()`);
check("o líder começa: o Rei Sombrio ganha nível e a barra do grupo", e.grupo?.status === "andando" && e.grupo.chefe.max > 0 && e.grupo.chefe.nivel > 0, JSON.stringify(e.grupo?.chefe));

console.log("\nPlacas e portas");
e = await call(A, `public.mega_placa('portao:1')`);
check("uma pessoa sozinha não abre a porta de 2 placas", !e.grupo.portas.portao.aberta && e.grupo.portas.portao.ocupadas === 1);
e = await call(A, `public.mega_placa('portao:2')`);
check("a mesma pessoa trocando de placa continua sendo uma só", !e.grupo.portas.portao.aberta && e.grupo.portas.portao.ocupadas === 1);
check("placa que não existe é recusada", /não existe/.test((await call(A, `public.mega_placa('portao:7')`)).error || ""));
await sys(`update mega_placas set visto = now() - interval '1 minute' where user_id = $1`, [A]);
e = await call(B, `public.mega_placa('portao:1')`);
check("placa abandonada há muito tempo não conta", !e.grupo.portas.portao.aberta);
await call(A, `public.mega_placa('portao:2')`); e = await est(B);
check("duas pessoas diferentes juntas abrem o Portão", e.grupo.portas.portao.aberta && /Portão/.test(JSON.stringify(e.grupo.log)));
await call(A, `public.mega_placa('grade:1')`); e = await call(B, `public.mega_placa('grade:2')`);
check("a Grade não abre antes de vencer o Guardião de Ossos", !e.grupo.portas.grade.aberta && !e.grupo.portas.grade.pronta);

console.log("\nGuardiões");
check("o guardião da frente ainda não pode ser enfrentado", /ainda não chegaram/.test((await call(A, `public.mega_lutar('sombra')`)).error || ""));
let r = await call(C, `public.mega_lutar('ossos')`);
check("lutar contra o Guardião de Ossos abre a batalha da Aventura", !!r.battle, JSON.stringify(r));
const bt = (await sys(`select state from battles where id = $1`, [r.battle]))[0].state;
check("é um Cubone ou Marowak", [104, 105].includes(bt.sides[1].mons[0].species), bt.sides[1].mons[0].species);
let pos = await acaba(r.battle, false);
check("perder não abre a passagem", pos?.mega && !pos.venceu && !(await est(A)).grupo.sentinelas.ossos.vencida);
await sys(`update monsters set tr_hp = 100 where user_id = $1`, [C]);
for (let k = 0; k < 6 && !(await est(A)).grupo.sentinelas.ossos.vencida; k++) { await sys(`update monsters set tr_hp = 100 where user_id = $1`, [C]); r = await call(C, `public.mega_lutar('ossos')`); await luta(C, r.battle); }
if (!(await est(A)).grupo.sentinelas.ossos.vencida) {   // o guardião é mais forte e o sorteio pode perder sempre: a última luta termina pelo fim de sempre
  await sys(`update monsters set tr_hp = 100 where user_id = $1`, [C]); r = await call(C, `public.mega_lutar('ossos')`); if (r.battle) await acaba(r.battle, true); }
await call(A, `public.mega_placa('grade:1')`); await call(B, `public.mega_placa('grade:2')`);   // os dois continuam em cima (o site renova a placa)
let s = (await est(A)).grupo;
check("vencendo de verdade, a passagem abre para todos", s.sentinelas.ossos.vencida, JSON.stringify(s.sentinelas));
check("e a Grade abre com os dois em cima das placas", s.portas.grade.aberta);
check("vencido não se luta de novo", /já foi vencido/.test((await call(B, `public.mega_lutar('ossos')`)).error || ""));

console.log("\nCofre dos Três Selos");
await call(A, `public.mega_placa('cofre:1')`); e = await call(B, `public.mega_placa('cofre:2')`);
check("o Cofre não abre com 2", !e.grupo.portas.cofre.aberta && e.grupo.portas.cofre.placas === 3);
check("o baú não abre com o Cofre fechado", /fechado/.test((await call(A, `public.mega_bau()`)).error || ""));
e = await call(C, `public.mega_placa('cofre:3')`);
check("com os 3 juntos, o Cofre abre", e.grupo.portas.cofre.aberta);
e = await call(B, `public.mega_bau()`);
check("o tesouro fica do grupo", e.grupo.tesouro === true);

console.log("\nRei Sombrio");
check("o Rei não aparece antes da Porta do Trono", /Porta do Trono/.test((await call(A, `public.mega_lutar('chefe')`)).error || ""));
await sys(`update monsters set tr_hp = 100 where true`);
r = await call(A, `public.mega_lutar('sombra')`); await acaba(r.battle, true);
await call(A, `public.mega_placa('trono:1')`); e = await call(C, `public.mega_placa('trono:2')`);
check("vencida a Sombra, a Porta do Trono abre com 2", e.grupo.portas.trono.aberta && e.grupo.chefe.pronto);
const antes = { A: await coins(A), B: await coins(B), C: await coins(C), D: await coins(D) };
const max = e.grupo.chefe.max;
r = await call(A, `public.mega_lutar('chefe')`);
const bc = (await sys(`select state from battles where id = $1`, [r.battle]))[0].state;
check("o Rei luta como um Gengar com mais vida", bc.sides[1].mons[0].species === 94 && bc.sides[1].mons[0].maxhp > 0);
pos = await acaba(r.battle, false, 10);
check("o dano entra na barra do grupo", pos.dano === 10 && pos.total === 10 && pos.status === "andando", JSON.stringify(pos));
for (let k = 0; k < 2; k++) { await sys(`update monsters set tr_hp = 100 where true`); r = await call(A, `public.mega_lutar('chefe')`); await acaba(r.battle, false, 1); }
await sys(`update monsters set tr_hp = 100 where true`);
check("cada um tem 3 lutas contra o Rei", /3 lutas/.test((await call(A, `public.mega_lutar('chefe')`)).error || ""));
await sys(`update mega_grupos set chefe_dano = chefe_max - 5 where id = $1`, [gid]);
r = await call(B, `public.mega_lutar('chefe')`); pos = await acaba(r.battle, false, 5);
check("a barra zera: o grupo vence", pos.status === "concluida", JSON.stringify(pos));
e = await est(A);
check("terminou: sem grupo ativo e com o resultado", !e.grupo && e.ultimo?.status === "concluida" && e.ultimo.resultado?.tesouro);
check("todos ganham prêmio + tesouro (300 + 300 moedas)", (await coins(A)) - antes.A === 600 && (await coins(B)) - antes.B === 600 && (await coins(C)) - antes.C === 600, `${await coins(A) - antes.A}`);
check("quem não estava no grupo não ganha", (await coins(D)) === antes.D);
check("Doces de Forja e peças para cada um", (await sys(`select qty from equip_doces where user_id = $1`, [C]))[0]?.qty >= 4 && (await sys(`select count(*)::int n from equip_pecas where user_id = $1 and origem = 'mega'`, [C]))[0].n === 2);
check("itens da bolsa entregues", (await sys(`select qty from bag_items where user_id = $1 and item = 'reviver'`, [A]))[0]?.qty >= 2);
await sys(`select public.mega_finalizar($1, 'concluida')`, [gid]);
check("o prêmio é entregue uma vez só", (await coins(A)) - antes.A === 600);
check("aparece nos Acontecimentos", (await sys(`select count(*)::int n from event_log where kind = 'mega'`))[0].n === 1);
check("o extrato mostra Mega Expedição", (await sys(`select count(*)::int n from moedas_extrato where user_id = $1 and origem = 'Mega Expedição'`, [A]))[0].n >= 1);

console.log("\nDerrota, prazo e limites");
await call(D, `public.mega_criar()`); await call(D, `public.mega_convidar($1)`, [A]); await call(A, `public.mega_entrar($1)`, [(await sys(`select id from mega_grupos where lider = $1 and status = 'formando'`, [D]))[0].id]);
e = await call(D, `public.mega_comecar()`);
const g2 = e.grupo.id;
await sys(`update mega_grupos set portas = array['portao','grade','trono'], sentinelas = array['ossos','sombra'], lutas = jsonb_build_object($2::text, 3, $3::text, 2) where id = $1`, [g2, D, A]);
const cA = await coins(A);
await sys(`update monsters set tr_hp = 100 where true`);
r = await call(A, `public.mega_lutar('chefe')`); pos = await acaba(r.battle, false, 1);
check("todos sem lutas e a barra de pé: o grupo perde e ganha o consolo", pos.status === "falhou" && (await coins(A)) - cA === 50, JSON.stringify(pos));
check("limite da semana (2)", /últimos 7 dias/.test((await call(A, `public.mega_criar()`)).error || ""));
await call(B, `public.mega_criar()`); await call(B, `public.mega_convidar($1)`, [C]);
await sys(`update mega_grupos set expira = now() - interval '1 minute' where lider = $1`, [B]);
check("grupo que não começou no prazo some", !(await est(B)).grupo);
await sys(`update mega_grupos set comecou = now() - interval '8 days' where true`);
await call(B, `public.mega_criar()`); await call(B, `public.mega_convidar($1)`, [C]); await call(C, `public.mega_entrar($1)`, [(await sys(`select id from mega_grupos where lider = $1 and status = 'formando'`, [B]))[0].id]);
await call(B, `public.mega_comecar()`);
await sys(`update mega_grupos set expira = now() - interval '1 minute' where lider = $1 and status = 'andando'`, [B]);
const cB = await coins(B);
e = await est(B);
check("passou o prazo dentro da cripta: acaba sem prêmio", !e.grupo && e.ultimo.status === "expirou" && (await coins(B)) === cB);
await call(C, `public.mega_criar()`); await call(C, `public.mega_convidar($1)`, [B]);
e = await call(C, `public.mega_sair()`);
check("o líder sai antes de começar: o grupo acaba", !e.grupo && (await est(B)).convites.length === 0);

console.log("\nAdmin");
check("aparece em Ajustes do jogo", (await as(ADM, `select public.admin_cfg_efetiva() c`)).rows[0].c.mega?.max_membros === 3);
await sys(`update game_config set config = jsonb_set(config, '{mega}', '{"on": false}') where active`);
check("o admin fecha a Mega Expedição", /fechada/.test((await call(D, `public.mega_criar()`)).error || ""));
check("aviso publicado no Jornal uma vez", (await sys(`select count(*)::int n from posts where title = '💀 Mega Expedição: a Cripta do Rei Sombrio'`))[0].n === 1);
console.log(`\n${ok} verificações passaram, ${fail} falharam.`);
process.exit(fail ? 1 : 0);
