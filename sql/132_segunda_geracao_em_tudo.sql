-- 132: a 2ª geração em todo lugar do jogo (pedido do dono em 09/12/2026: "onde tem Pokémon tem que ter da 2ª").
-- O interruptor do 28 já faz a 2ª aparecer nos encontros do tabuleiro, na Aventura, nos treinadores, na Liga, nas
-- evoluções, na loja e (a partir do dia seguinte) nos desafios do dia. Este arquivo cobre o que tinha lista fixa da 1ª:
--   • Cartas Pokegames: as 100 cartas da 2ª (mesma conta das 151), que só saem nos pacotes com ela ligada;
--   • Equipe Rocket: Spinarak/Ariados, Houndour/Houndoom, Murkrow, Snubbull/Granbull e Sneasel nas ondas;
--   • Lendário do mapa: Raikou, Entei e Suicune;
--   • Chefe da Aventura: Tyranitar, Steelix, Heracross, Ursaring, Houndoom e Donphan;
--   • Mina Esquecida: às vezes um Pokémon da 2ª do mesmo tipo no lugar do selvagem;
--   • Iniciais de quem chega: Chikorita, Cyndaquil e Totodile.
-- (A Mega Expedição, arquivo 131, já sai com guardiões da 2ª.) Todas as listas ficam em Ajustes do jogo → "2ª geração:
-- listas" (gen2_cfg). Com o interruptor desligado, nada da 2ª aparece em nenhum desses lugares.
-- Em produção (onde existe sql_aplicados) o arquivo liga a 2ª geração (desafios do dia com ela a partir de amanhã).

create or replace function public.gen2_cfg() returns jsonb
language sql stable security definer set search_path = public, extensions as $$
  select '{"rocket": true, "lendarios_mapa": [243, 244, 245], "chefes": [248, 208, 214, 217, 229, 232],
           "mina": [169, 185, 202, 206, 207, 213, 219, 220, 231, 246, 200, 224, 222, 226], "mina_pct": 35,
           "iniciais": [152, 155, 158]}'::jsonb || coalesce(public.cfg()->'gen2_listas', '{}'::jsonb)
$$;
revoke execute on function public.gen2_cfg() from public, anon, authenticated;

-- ---------- Cartas: as 100 da 2ª geração ----------
insert into public.tcg_cartas (species, nome, t1, t2, pv, raridade, fraco_nome, fraco_dano, forte_nome, forte_dano, fraqueza, resistencia)
select p.id, p.name, p.g1_type1, nullif(p.g1_type2, p.g1_type1),
  least(300, greatest(30, round(p.base_hp * 1.5 / 10.0) * 10))::int,
  case when p.id in (144, 145, 146, 150, 151, 243, 244, 245, 249, 250, 251) then 'ultra' else case public.pk_rarity(p.catch_rate) when 'comum' then 'comum' when 'incomum' then 'incomum' when 'raro' then 'rara' else 'ultra' end end,
  coalesce((select m.name from pk_moves m where m.power > 0 and (m.id = any(p.start_moves) or m.id in (select move_id from pk_learnset l where l.species_id = p.id))
            order by (m.type = p.g1_type1) desc, (m.power >= 30) desc, m.power, m.id limit 1), 'Struggle'),
  greatest(10, round(greatest(p.base_atk, p.base_spc) * 0.35 / 10.0) * 10)::int,
  coalesce((select m.name from pk_moves m where m.power > 0 and (m.id = any(p.start_moves) or m.id in (select move_id from pk_learnset l where l.species_id = p.id))
            order by (m.name <> coalesce((select m2.name from pk_moves m2 where m2.power > 0 and (m2.id = any(p.start_moves) or m2.id in (select move_id from pk_learnset l2 where l2.species_id = p.id))
                                         order by (m2.type = p.g1_type1) desc, (m2.power >= 30) desc, m2.power, m2.id limit 1), '')) desc,
                     (m.type = p.g1_type1) desc, m.power desc, m.id limit 1), 'Struggle'),
  greatest(20, round(greatest(p.base_atk, p.base_spc) * 1.05 / 10.0) * 10)::int,
  (select tc.atk from pk_type_chart tc where tc.def = p.g1_type1 and tc.mult > 1 order by tc.atk limit 1),
  (select tc.atk from pk_type_chart tc where tc.def = p.g1_type1 and tc.mult < 1 order by tc.mult, tc.atk limit 1)
from public.pokemon p where p.id between 152 and 251
on conflict (species) do update set nome = excluded.nome, t1 = excluded.t1, t2 = excluded.t2, pv = excluded.pv, raridade = excluded.raridade,
  fraco_nome = excluded.fraco_nome, fraco_dano = excluded.fraco_dano, forte_nome = excluded.forte_nome, forte_dano = excluded.forte_dano,
  fraqueza = excluded.fraqueza, resistencia = excluded.resistencia;

create or replace function public.tcg_sorteia(_min text default 'comum') returns jsonb
language plpgsql volatile security definer set search_path = public, extensions as $$
declare c jsonb := public.tcg_cfg(); ords text[] := array['comum', 'incomum', 'rara', 'ultra']; mi int := coalesce(array_position(ords, _min), 1);
  tot numeric := 0; x numeric; acc numeric := 0; r text; i int; sp int;
begin
  for i in mi .. 4 loop tot := tot + coalesce((c->'chances'->>ords[i])::numeric, 0); end loop;
  x := random() * greatest(tot, 0.0001); r := ords[4];
  for i in mi .. 4 loop acc := acc + coalesce((c->'chances'->>ords[i])::numeric, 0); if x < acc then r := ords[i]; exit; end if; end loop;
  select species into sp from tcg_cartas where raridade = r and public.gen_ok(species) order by random() limit 1;
  if sp is null then select species into sp from tcg_cartas where public.gen_ok(species) order by random() limit 1; end if;
  return jsonb_build_object('s', sp, 'b', random() * 100 < coalesce((c->>'brilhante_pct')::numeric, 1));
end $$;

create or replace function public.tcg_lado(_uid uuid, _cpu boolean default false) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare c jsonb := public.tcg_cfg(); cs jsonb; dk jsonb; r record; mao int := (c->>'mao')::int;
begin
  if _cpu then
    select jsonb_agg(jsonb_build_object('s', species, 'b', false)) into cs from (
      (select species from tcg_cartas where raridade in ('comum', 'incomum') and public.gen_ok(species) order by random() limit 8)
      union all (select species from tcg_cartas where raridade = 'rara' and public.gen_ok(species) order by random() limit 2)) x;
  else
    select cartas into cs from tcg_decks where user_id = _uid;
    if cs is null or jsonb_array_length(cs) <> (c->>'deck')::int then
      raise exception 'Monte seu deck de % cartas na aba Cartas → Deck antes de duelar.', c->>'deck'; end if;
    for r in select (x->>'s')::int s, coalesce((x->>'b')::boolean, false) b, count(*) n from jsonb_array_elements(cs) x group by 1, 2 loop
      if coalesce((select qtd from tcg_colecao where user_id = _uid and species = r.s and brilhante = r.b), 0) < r.n then
        raise exception 'Seu deck tem cartas que você não tem mais. Monte o deck de novo na aba Cartas → Deck.'; end if;
    end loop;
  end if;
  select jsonb_agg(public.tcg_inst((x->>'s')::int, (x->>'b')::boolean) order by random()) into dk from jsonb_array_elements(cs) x;
  return jsonb_build_object('user', _uid, 'nome', case when _cpu then 'Treinador do computador' else (select name from characters where user_id = _uid) end,
    'ativo', dk->0,
    'mao', coalesce((select jsonb_agg(v order by o) from jsonb_array_elements(dk) with ordinality t(v, o) where o between 2 and 1 + mao), '[]'::jsonb),
    'pilha', coalesce((select jsonb_agg(v order by o) from jsonb_array_elements(dk) with ordinality t(v, o) where o > 1 + mao), '[]'::jsonb),
    'energia', 0, 'perdidos', 0);
end $$;

-- ---------- Equipe Rocket: 5 linhas novas, só com a 2ª ligada (versão do 125) ----------
create or replace function public.rocket_especie_linha(_linha int, _lv int) returns int
language sql immutable as $$
  select case _linha
    when 1  then case when _lv < 20 then 19  else 20  end                                    -- Rattata -> Raticate: 20
    when 2  then case when _lv < 21 then 69  when _lv < 35 then 70 else 71 end               -- Bellsprout -> Weepinbell: 21 -> Victreebel: 35
    when 3  then case when _lv < 22 then 23  else 24  end                                    -- Ekans -> Arbok: 22
    when 4  then case when _lv < 22 then 41  else 42  end                                    -- Zubat -> Golbat: 22
    when 5  then case when _lv < 22 then 27  else 28  end                                    -- Sandshrew -> Sandslash: 22
    when 6  then case when _lv < 26 then 96  else 97  end                                    -- Drowzee -> Hypno: 26
    when 7  then case when _lv < 28 then 104 else 105 end                                    -- Cubone -> Marowak: 28
    when 8  then case when _lv < 28 then 52  else 53  end                                    -- Meowth -> Persian: 28
    when 9  then case when _lv < 28 then 66  else 67  end                                    -- Machop -> Machoke: 28
    when 10 then case when _lv < 30 then 81  else 82  end                                    -- Magnemite -> Magneton: 30
    when 11 then case when _lv < 35 then 109 else 110 end                                    -- Koffing -> Weezing: 35
    when 12 then case when _lv < 35 then 58  else 59  end                                    -- Growlithe -> Arcanine: 35
    when 13 then case when _lv < 38 then 88  else 89  end                                    -- Grimer -> Muk: 38
    when 14 then case when _lv < 16 then null when _lv < 40 then 64 else 65 end              -- Kadabra: 16..39, Alakazam: 40+
    when 15 then 108                                                                         -- Lickitung: qualquer nível
    when 16 then case when _lv < 22 then 167 else 168 end                                    -- 2ª: Spinarak -> Ariados: 22
    when 17 then case when _lv < 24 then 228 else 229 end                                    -- 2ª: Houndour -> Houndoom: 24
    when 18 then 198                                                                         -- 2ª: Murkrow
    when 19 then case when _lv < 23 then 209 else 210 end                                    -- 2ª: Snubbull -> Granbull: 23
    when 20 then 215                                                                         -- 2ª: Sneasel
    else null end
$$;

create or replace function public.rocket_especies_nivel(_lv int) returns int[]
language sql stable security definer set search_path = public, extensions as $$
  select coalesce(array_agg(s order by i), '{}')
    from generate_series(1, case when public.gen2_on() and coalesce((public.gen2_cfg()->>'rocket')::boolean, true) then 20 else 15 end) i,
         lateral (select public.rocket_especie_linha(i, _lv) s) q
   where s is not null
$$;
revoke execute on function public.rocket_especie_linha(integer, integer) from public, anon, authenticated;
revoke execute on function public.rocket_especies_nivel(integer) from public, anon, authenticated;

-- ---------- Lendário do mapa (versão do 09) ----------
create or replace function public.boss_tick() returns void
language plpgsql security definer set search_path = public, extensions as $$
declare c jsonb := cfg(); t date := game_today(); b world_bosses; pid int; nid int; players int; hp int;
begin
  for b in select * from world_bosses where status = 'ativo' and ends_on < t loop
    update world_bosses set status = 'fugiu' where id = b.id;
    insert into event_log(kind, message) values ('lendario', (select name from pokemon where id = b.pokemon_id) || ' fugiu! O grupo não conseguiu derrotá-lo a tempo.');
  end loop;
  if exists (select 1 from world_bosses where status = 'ativo') then return; end if;
  insert into boss_rolls(d) values (t) on conflict do nothing;
  if not found then return; end if;
  if random() * 100 >= (c->>'boss_spawn_pct')::int then return; end if;
  -- arquivo 132: os lendários da 2ª geração (lista de Ajustes do jogo) entram quando ela está ligada
  select u.x into pid from (select (x)::int x from jsonb_array_elements_text(c->'boss_pool') x
                            union select (y)::int from jsonb_array_elements_text(public.gen2_cfg()->'lendarios_mapa') y where public.gen2_on()) u
   where public.gen_ok(u.x) order by random() limit 1;
  if pid is null then return; end if;
  select id into nid from board_nodes where branch = 'tronco' and kind = 'normal' and dist between 20 and 150 order by random() limit 1;
  players := (select count(distinct user_id) from daily_moves where move_date > t - 7);
  hp := greatest((c->>'boss_hp_min')::int, players * (c->>'boss_hp_per_player')::int);
  insert into world_bosses(pokemon_id, node, hp, max_hp, started_on, ends_on) values (pid, nid, hp, hp, t, t + (c->>'boss_days')::int - 1);
  insert into event_log(kind, message) values ('lendario', 'Um lendário apareceu no mapa: ' || (select name from pokemon where id = pid) || '! Passe por ele para poder atacar. Se o grupo vencer, todos ganham XP extra.');
end $$;

-- ---------- Chefe da Aventura (versão do 106) ----------
create or replace function public.rpg_chefe_criar(_regiao text, _especie int) returns rpg_chefes
language plpgsql security definer set search_path = public, extensions as $$
declare c jsonb := public.rpg_cfg()->'chefe'; regs text[] := array['bosque', 'praia', 'deserto', 'pedreira', 'charco', 'pico', 'vulcao', 'estrada']; r text; sp int; w jsonb; ch rpg_chefes;
begin
  update rpg_chefes set status = 'fugiu' where status = 'ativo';
  r := coalesce(_regiao, regs[1 + floor(random() * array_length(regs, 1))::int]);
  -- arquivo 132: os da 2ª geração (lista de Ajustes do jogo) entram quando ela está ligada
  sp := coalesce(_especie, (select u.x from (select (x)::int x from jsonb_array_elements_text(c->'especies') x
                                             union select (y)::int from jsonb_array_elements_text(public.gen2_cfg()->'chefes') y where public.gen2_on()) u
                            where public.gen_ok(u.x) order by random() limit 1), 143);
  w := public.npc_mon(sp, (c->>'nivel')::int);
  insert into rpg_chefes(regiao, especie, nivel, hp_total, fim)
  values (r, sp, (c->>'nivel')::int, (w->>'maxhp')::int * greatest(1, (c->>'vidas')::int), now() + make_interval(hours => (c->>'horas')::int))
  returning * into ch;
  insert into event_log(kind, message) values ('chefe', '👹 Um ' || (w->>'name') || ' gigante (nível ' || ch.nivel || ') apareceu na Aventura! Todos juntos contra ele por ' || (c->>'horas') || ' horas.');
  return ch;
end $$;

-- ---------- Mina Esquecida (versão do 113) ----------
create or replace function public.exp_batalha(_run bigint, _b jsonb) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare g2 jsonb := public.gen2_cfg(); s2 int; r exp_runs; c jsonb := public.exp_cfg(); m monsters; me characters; sp int; lv int; wild jsonb; mine jsonb; bid uuid; d0 int; d1 int; s0 jsonb; s1 jsonb;
begin
  select * into r from exp_runs where id = _run for update;
  select * into m from monsters where user_id = r.dono and team_slot is not null and tr_hp > 0 order by team_slot limit 1;
  if m.id is null then return null; end if;
  select * into me from characters where user_id = r.dono;
  sp := (_b->'especies'->>floor(random() * jsonb_array_length(_b->'especies'))::int)::int;
  -- arquivo 132: com a 2ª geração ligada, às vezes aparece um Pokémon da 2ª do mesmo tipo (nunca no guardião nem nos especiais)
  if public.gen2_on() and not coalesce((_b->>'chefe')::boolean, false) and not coalesce((_b->>'especial')::boolean, false)
     and not coalesce((_b->>'captura')::boolean, false) and random() * 100 < coalesce((g2->>'mina_pct')::numeric, 35) then
    select q.id into s2 from pokemon q, pokemon o
     where o.id = sp and q.id in (select x::int from jsonb_array_elements_text(g2->'mina') x)
       and (q.g1_type1 in (o.g1_type1, o.g1_type2) or q.g1_type2 in (o.g1_type1, o.g1_type2))
     order by random() limit 1;
    sp := coalesce(s2, sp);
  end if;
  d0 := coalesce((_b->'delta'->>0)::int, 0); d1 := coalesce((_b->'delta'->>1)::int, d0);
  lv := m.level + d0 + floor(random() * (d1 - d0 + 1))::int + round((coalesce((c->>'dificuldade')::numeric, 1) - 1) * 3)::int;
  lv := greatest((c->>'nivel_min')::int, least((c->>'nivel_max')::int, lv));
  wild := public.ia_mon(sp, lv);
  if coalesce((_b->>'chefe')::boolean, false) then
    wild := jsonb_set(jsonb_set(wild, '{maxhp}', to_jsonb(ceil((wild->>'maxhp')::int * (c->>'chefe_vida')::numeric)::int)), '{hp}', to_jsonb(ceil((wild->>'maxhp')::int * (c->>'chefe_vida')::numeric)::int));
  end if;
  mine := public.rpg_mine(m.id, r.dono, m.tr_hp);
  delete from battles where mode = 'treino' and p1 = r.dono and status <> 'ativa';
  s0 := jsonb_build_object('user', r.dono, 'name', me.name, 'active', 0, 'need_switch', false, 'mons', jsonb_build_array(mine));
  s1 := jsonb_build_object('user', r.dono, 'name', case when coalesce((_b->>'chefe')::boolean, false) then 'Guardião' else 'Selvagem' end, 'npc', true, 'active', 0, 'need_switch', false, 'mons', jsonb_build_array(wild));
  insert into battles(p1, p2, mode, size, status, turn, phase, started_at, state, log)
  values (r.dono, r.dono, 'treino', 1, 'ativa', 1, 'normal', now(),
          jsonb_build_object('sides', jsonb_build_array(s0, s1), 'xp', '{}'::jsonb, 'treino', jsonb_build_object('mon', m.id, 'forte', false, 'comp', null, 'exp', _run)),
          jsonb_build_array(jsonb_build_object('turn', 0, 'lines', jsonb_build_array(
            jsonb_build_object('txt', case when coalesce((_b->>'chefe')::boolean, false) then '⛏️ O guardião ' || (wild->>'name') || ' (nível ' || lv || ') acordou!' else '⛏️ Um ' || (wild->>'name') || ' (nível ' || lv || ') aparece na mina!' end),
            jsonb_build_object('txt', 'Vai, ' || (mine->>'name') || '!' || case when m.tr_hp < 100 then ' (com ' || m.tr_hp || '% da vida)' else '' end)))))
  returning id into bid;
  update exp_runs set batalha = bid, status = 'batalha', pendente = _b || jsonb_build_object('especie', sp, 'nivel', lv) where id = _run;
  return bid;
end $$;

-- ---------- Iniciais de quem chega (versão do 77) ----------
create or replace function public.inicial_sorteado() returns int
language sql volatile security definer set search_path = public, extensions as $$
  select u.x from (select x::int x from jsonb_array_elements_text(public.boas_vindas_cfg()->'iniciais') x
                   union select y::int from jsonb_array_elements_text(public.gen2_cfg()->'iniciais') y where public.gen2_on()) u
   where public.gen_ok(u.x) order by random() limit 1
$$;

-- admin_cfg_efetiva: versão do 131 + as listas da 2ª geração
create or replace function public.admin_cfg_efetiva() returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
begin
  perform public.assert_admin();
  return jsonb_build_object(
    'treino', public.treino_cfg(), 'pk', public.pk_cfg(), 'casas', public.casas_cfg(), 'itens', public.items_cfg(),
    'war', public.war_cfg(), 'rocket', public.rocket_cfg(), 'rocket_vila', public.rocket_vila_cfg(),
    'desafio', public.desafio_cfg(), 'creche', public.creche_cfg(), 'leilao', public.leilao_cfg(),
    'herois', public.herois_cfg(), 'temporada', public.temporada_cfg(), 'liga', public.liga_cfg(),
    'pausa', public.pausa_cfg(), 'teto', public.teto_cfg(), 'boas_vindas', public.boas_vindas_cfg(),
    'vila_bonus', public.vila_bonus_cfg(), 'tm_nivel', public.tm_nivel_cfg(), 'quiz_auto', public.quiz_auto_cfg(),
    'cartas', public.tcg_cfg(), 'pokebound', public.pokebound_cfg(), 'visual', public.visual_cfg(),
    'praca', public.praca_cfg(), 'rpg', public.rpg_cfg(), 'equip', public.equip_cfg(), 'base', public.cfg(),
    'exp', public.exp_cfg(), 'vale', public.vale_cfg(), 'fazenda', public.fazenda_cfg(), 'ia', public.ia_cfg(),
    'troca', public.troca_cfg(), 'guerra', public.guerra_cfg(), 'rocket_bases', public.rocket_bases_cfg(),
    'extrato', public.extrato_cfg(), 'mega', public.mega_cfg(), 'gen2_listas', public.gen2_cfg()
  );
end $$;

-- ---------- em produção: liga a 2ª geração (desafios do dia com ela a partir de amanhã) ----------
do $$
begin
  if to_regclass('public.sql_aplicados') is not null and not public.gen2_on() then
    update game_config set config = config || jsonb_build_object('gen2', true, 'gen2_from', to_char(public.game_today() + 1, 'YYYY-MM-DD'))
     where active;
  end if;
end $$;

-- novidade no Jornal (uma vez só)
insert into public.posts(kind, title, body, created_by)
select 'novidade', x.title, x.body, coalesce((select user_id from public.user_roles where role = 'admin' order by user_id limit 1), '00000000-0000-0000-0000-000000000000'::uuid)
  from (values ('🌟 A 2ª geração chegou em todo o jogo!', 'Os Pokémon da 2ª geração (do 152 ao 251) chegaram e aparecem em todo lugar:
• Encontros depois de andar no tabuleiro, Aventura (cada um na área do seu tipo), treinadores e Liga.
• Desafios do dia: a partir de amanhã os 4 modos também sorteiam os da 2ª. A Pokédex agora vai até o 251.
• Cartas Pokegames: 100 cartas novas nos pacotes.
• Equipe Rocket: Spinarak, Houndour, Murkrow, Snubbull e Sneasel entram nas ondas.
• Lendário do mapa: Raikou, Entei e Suicune também podem aparecer.
• Chefe da Aventura: Tyranitar, Steelix, Heracross, Ursaring, Houndoom e Donphan.
• Mina Esquecida e Mega Expedição: Pokémon da 2ª nas lutas.
• Quem começa agora pode ganhar Chikorita, Cyndaquil ou Totodile de inicial.
As evoluções novas também valem (Pikachu agora vem de Pichu, por exemplo). Boa caçada!')) x(title, body)
 where not exists (select 1 from public.posts p where p.title = x.title);
