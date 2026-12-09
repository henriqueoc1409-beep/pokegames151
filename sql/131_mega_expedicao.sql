-- 131_mega_expedicao.sql
-- Pedido do dono em 09/12/2026 (a partir de imagens de propaganda de outro jogo, que NÃO foram copiadas: a masmorra, as
-- placas, os guardiões e o chefe são nossos): a MEGA EXPEDIÇÃO "Cripta do Rei Sombrio", feita em GRUPO de 2 ou 3 jogadores
-- JUNTOS NA HORA (decisão do dono: "Juntos na hora").
-- • O líder cria o grupo e convida 1 ou 2 amigos; quem aceita entra; o líder começa quando tem gente suficiente.
-- • Na masmorra (região "cripta" da Aventura, desenhada pelo site) cada um anda e vê os outros do grupo.
-- • Portas com PLACAS no chão: a porta só abre com UMA PESSOA DIFERENTE em cima de cada placa ao mesmo tempo
--   (mega_placas: cada jogador ocupa no máximo uma placa; a placa vale por placa_seg segundos e o site renova enquanto
--   a pessoa está em cima). As do caminho pedem 2; o Cofre dos Três Selos (opcional, com o tesouro) pede 3.
-- • Guardiões (sentinelas) fecham passagens: qualquer um do grupo vence e a passagem abre para todos.
-- • O Rei Sombrio (chefe) tem uma barra de vida do GRUPO (vida × barras × quantos são); cada um tem algumas lutas.
-- • Venceu: todos ganham o prêmio (e o tesouro, se o grupo abriu o Cofre). Perdeu: consolo. Prazo: expira_horas.
-- Lutas = a batalha da Aventura (modo treino, XP do treino_after, como o Chefe da rota). Ninguém lê as tabelas direto.
-- Números em game_config.config.mega (mega_cfg, Ajustes do jogo → 💀 Mega Expedição). Novas admin_cfg_efetiva (versão do
-- 125) e rpg_after (versão do 113, + o fim das lutas da Mega Expedição).

create or replace function public.mega_cfg() returns jsonb
language sql stable security definer set search_path = public, extensions as $$
  select '{"on": true, "nome": "Cripta do Rei Sombrio", "limite_semana": 2, "min_membros": 2, "max_membros": 3, "convite_min": 60, "expira_horas": 3, "placa_seg": 15,
    "portas": {"portao": {"nome": "Portão das Duas Tochas", "placas": 2, "precisa": []},
               "grade": {"nome": "Grade de Ferro", "placas": 2, "precisa": ["portao", "ossos"]},
               "cofre": {"nome": "Cofre dos Três Selos", "placas": 3, "precisa": ["grade"], "opcional": true},
               "trono": {"nome": "Porta do Trono", "placas": 2, "precisa": ["grade", "sombra"]}},
    "sentinelas": {"ossos": {"nome": "Guardião de Ossos", "especies": [104, 105, 228, 229], "delta": [1, 3], "precisa": ["portao"]},
                   "sombra": {"nome": "Sombra do Corredor", "especies": [92, 93, 200, 198], "delta": [2, 4], "precisa": ["grade"]}},
    "chefe": {"nome": "Rei Sombrio", "especie": 94, "delta": 5, "vida_luta": 1.6, "barras": 2, "lutas": 3, "precisa": ["trono"]},
    "premio": {"moedas": 300, "doces": 2, "pecas": 1, "itens": {"max_pocao": 2, "reviver": 2}},
    "tesouro": {"moedas": 300, "doces": 2, "pecas": 1, "itens": {"restaurar_tudo": 1}},
    "consolo_moedas": 50}'::jsonb || coalesce(public.cfg()->'mega', '{}'::jsonb)
$$;
revoke execute on function public.mega_cfg() from public, anon, authenticated;

-- ---------- tabelas (sem leitura para o site: tudo passa pelo mega_estado) ----------
create table if not exists public.mega_grupos (
  id bigserial primary key, lider uuid not null references auth.users(id) on delete cascade,
  membros uuid[] not null, convidados uuid[] not null default '{}',
  status text not null default 'formando' check (status in ('formando', 'andando', 'concluida', 'falhou', 'expirou', 'cancelada')),
  portas text[] not null default '{}', sentinelas text[] not null default '{}', tesouro boolean not null default false,
  chefe_especie int, chefe_nivel int, chefe_max int, chefe_dano int not null default 0,
  lutas jsonb not null default '{}'::jsonb, dano jsonb not null default '{}'::jsonb, log jsonb not null default '[]'::jsonb,
  criado timestamptz not null default now(), comecou timestamptz, expira timestamptz not null, fim timestamptz, entregue_em timestamptz, resultado jsonb);
create index if not exists mega_grupos_status on public.mega_grupos(status);
alter table public.mega_grupos enable row level security;

create table if not exists public.mega_placas (
  grupo bigint not null references public.mega_grupos(id) on delete cascade, user_id uuid not null references auth.users(id) on delete cascade,
  placa text not null, visto timestamptz not null default now(), primary key (grupo, user_id));
alter table public.mega_placas enable row level security;

insert into public.moedas_origens(padrao, origem, tipo, prioridade) values ('mega_finalizar', 'Mega Expedição', 'aventura', 30) on conflict do nothing;

-- ---------- ajudantes (não são chamados pelo site) ----------
create or replace function public.mega_ativo(_uid uuid) returns public.mega_grupos
language sql stable security definer set search_path = public, extensions as $$
  select * from mega_grupos where _uid = any(membros) and status in ('formando', 'andando') order by id desc limit 1
$$;

-- quantas Mega Expedições a pessoa começou nos últimos 7 dias
create or replace function public.mega_semana(_uid uuid) returns int
language sql stable security definer set search_path = public, extensions as $$
  select count(*)::int from mega_grupos where _uid = any(membros) and comecou > now() - interval '7 days'
$$;

-- o que é preciso (portas abertas e guardiões vencidos) já está feito?
create or replace function public.mega_ok(_g public.mega_grupos, _precisa jsonb) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select not exists (select 1 from jsonb_array_elements_text(coalesce(_precisa, '[]'::jsonb)) x where not (x = any(_g.portas) or x = any(_g.sentinelas)))
$$;

-- confere as portas: abre as que têm uma pessoa diferente em cada placa agora
create or replace function public.mega_portas(_gid bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare g mega_grupos; c jsonb := public.mega_cfg(); k text; p jsonb; n int; nomes text;
begin
  select * into g from mega_grupos where id = _gid for update;
  if g.id is null or g.status <> 'andando' then return; end if;
  for k, p in select key, value from jsonb_each(c->'portas') loop
    if k = any(g.portas) or not public.mega_ok(g, p->'precisa') then continue; end if;
    select count(distinct mp.user_id), string_agg(distinct ch.name, ', ' order by ch.name) into n, nomes
      from mega_placas mp join characters ch on ch.user_id = mp.user_id
     where mp.grupo = _gid and split_part(mp.placa, ':', 1) = k and split_part(mp.placa, ':', 2)::int between 1 and (p->>'placas')::int
       and mp.visto > now() - make_interval(secs => (c->>'placa_seg')::int);
    if n >= (p->>'placas')::int then
      g.portas := array_append(g.portas, k);
      update mega_grupos set portas = g.portas, log = log || jsonb_build_array(jsonb_build_object('txt', '🔓 ' || (p->>'nome') || ' abriu! (' || nomes || ')', 'em', now())) where id = _gid;
    end if;
  end loop;
end $$;

-- entrega os prêmios (uma vez só) e fecha o grupo
create or replace function public.mega_finalizar(_gid bigint, _status text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare g mega_grupos; c jsonb := public.mega_cfg(); u uuid; pr jsonb; n int; nm text; nomes text;
begin
  select * into g from mega_grupos where id = _gid for update;
  if g.id is null or g.entregue_em is not null then return; end if;
  update mega_grupos set status = _status, fim = now(), entregue_em = now() where id = _gid;
  delete from mega_placas where grupo = _gid;
  if _status in ('concluida', 'falhou') then
    foreach u in array g.membros loop
      if _status = 'concluida' then
        for pr in select x from (values (c->'premio'), (case when g.tesouro then c->'tesouro' end)) v(x) where x is not null loop
          perform public.rpg_premiar(u, coalesce((pr->>'moedas')::int, 0), pr->'itens');
          if coalesce((pr->>'doces')::int, 0) > 0 then
            insert into equip_doces(user_id, qty) values (u, (pr->>'doces')::int) on conflict (user_id) do update set qty = equip_doces.qty + (pr->>'doces')::int;
          end if;
          for n in 1 .. coalesce((pr->>'pecas')::int, 0) loop
            insert into equip_pecas(user_id, slot, origem) values (u, (array['capacete', 'luvas', 'calca', 'peitoral', 'botas'])[1 + floor(random() * 5)::int], 'mega');
          end loop;
        end loop;
      elsif coalesce((c->>'consolo_moedas')::int, 0) > 0 then
        perform public.rpg_premiar(u, (c->>'consolo_moedas')::int, null);
      end if;
    end loop;
  end if;
  select string_agg(name, ', ' order by name) into nomes from characters where user_id = any(g.membros);
  if _status = 'concluida' then
    insert into event_log(user_id, kind, message) values (g.lider, 'mega', '💀 ' || nomes || ' derrotaram o ' || (c->'chefe'->>'nome') || ' na ' || (c->>'nome') || '!'
      || case when g.tesouro then ' E ainda abriram o Cofre dos Três Selos!' else '' end);
  end if;
  update mega_grupos set resultado = jsonb_build_object('status', _status, 'premio', case when _status = 'concluida' then c->'premio' end,
    'tesouro', case when _status = 'concluida' and g.tesouro then c->'tesouro' end, 'consolo', case when _status = 'falhou' then (c->>'consolo_moedas')::int end) where id = _gid;
end $$;

-- grupos que passaram do prazo
create or replace function public.mega_tick() returns void
language plpgsql security definer set search_path = public, extensions as $$
declare g mega_grupos;
begin
  for g in select * from mega_grupos where status in ('formando', 'andando') and expira < now() loop
    if g.status = 'formando' then update mega_grupos set status = 'cancelada', fim = now() where id = g.id;
    else perform public.mega_finalizar(g.id, 'expirou'); end if;
  end loop;
end $$;

-- o que o site vê do grupo (sem nada escondido além do necessário)
create or replace function public.mega_pub(_g public.mega_grupos, _uid uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare c jsonb := public.mega_cfg();
begin
  if _g.id is null then return null; end if;
  return jsonb_build_object('id', _g.id, 'status', _g.status, 'lider', _g.lider, 'sou_lider', _g.lider = _uid, 'expira', _g.expira, 'comecou', _g.comecou,
    'membros', (select coalesce(jsonb_agg(jsonb_build_object('id', ch.user_id, 'nome', ch.name, 'classe', ch.class, 'lider', ch.user_id = _g.lider,
        'placa', (select mp.placa from mega_placas mp where mp.grupo = _g.id and mp.user_id = ch.user_id and mp.visto > now() - make_interval(secs => (c->>'placa_seg')::int)),
        'lutas', coalesce((_g.lutas->>ch.user_id::text)::int, 0), 'dano', coalesce((_g.dano->>ch.user_id::text)::int, 0)) order by array_position(_g.membros, ch.user_id)), '[]'::jsonb)
      from characters ch where ch.user_id = any(_g.membros)),
    'convidados', (select coalesce(jsonb_agg(jsonb_build_object('id', ch.user_id, 'nome', ch.name)), '[]'::jsonb) from characters ch where ch.user_id = any(_g.convidados)),
    'portas', (select jsonb_object_agg(k, jsonb_build_object('nome', p->>'nome', 'placas', (p->>'placas')::int, 'opcional', coalesce((p->>'opcional')::boolean, false),
        'aberta', k = any(_g.portas), 'pronta', public.mega_ok(_g, p->'precisa'),
        'ocupadas', (select count(*) from mega_placas mp where mp.grupo = _g.id and split_part(mp.placa, ':', 1) = k and mp.visto > now() - make_interval(secs => (c->>'placa_seg')::int))))
      from jsonb_each(c->'portas') x(k, p)),
    'sentinelas', (select jsonb_object_agg(k, jsonb_build_object('nome', p->>'nome', 'especie', (p->'especies'->>0)::int, 'vencida', k = any(_g.sentinelas), 'pronta', public.mega_ok(_g, p->'precisa')))
      from jsonb_each(c->'sentinelas') x(k, p)),
    'chefe', jsonb_build_object('nome', c->'chefe'->>'nome', 'especie', coalesce(_g.chefe_especie, (c->'chefe'->>'especie')::int), 'nivel', _g.chefe_nivel,
      'max', _g.chefe_max, 'dano', _g.chefe_dano, 'pronto', public.mega_ok(_g, c->'chefe'->'precisa'), 'lutas_max', (c->'chefe'->>'lutas')::int),
    'tesouro', _g.tesouro, 'log', coalesce((select jsonb_agg(x) from (select x from jsonb_array_elements(_g.log) with ordinality t(x, o) order by o desc limit 8) s), '[]'::jsonb),
    'resultado', _g.resultado, 'placa_seg', (c->>'placa_seg')::int);
end $$;
revoke execute on function public.mega_ativo(uuid), public.mega_semana(uuid), public.mega_ok(public.mega_grupos, jsonb), public.mega_portas(bigint),
  public.mega_finalizar(bigint, text), public.mega_tick(), public.mega_pub(public.mega_grupos, uuid) from public, anon, authenticated;

-- ---------- funções do site ----------
create or replace function public.mega_estado() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := auth.uid(); c jsonb := public.mega_cfg(); g mega_grupos; ult mega_grupos;
begin
  if uid is null then raise exception 'Entre no jogo primeiro.'; end if;
  perform public.mega_tick();
  g := public.mega_ativo(uid);
  select * into ult from mega_grupos where uid = any(membros) and status in ('concluida', 'falhou', 'expirou') order by id desc limit 1;
  return jsonb_build_object('on', coalesce((c->>'on')::boolean, true), 'nome', c->>'nome', 'min', (c->>'min_membros')::int, 'max', (c->>'max_membros')::int,
    'limite_semana', (c->>'limite_semana')::int, 'semana', public.mega_semana(uid), 'expira_horas', (c->>'expira_horas')::int,
    'premio', c->'premio', 'tesouro', c->'tesouro', 'consolo', (c->>'consolo_moedas')::int,
    'grupo', public.mega_pub(g, uid), 'ultimo', case when ult.id is null then null else public.mega_pub(ult, uid) end,
    'convites', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'lider', ch.name, 'membros', array_length(x.membros, 1), 'expira', x.expira) order by x.id), '[]'::jsonb)
      from mega_grupos x join characters ch on ch.user_id = x.lider where x.status = 'formando' and uid = any(x.convidados) and x.expira > now()));
end $$;

create or replace function public.mega_criar() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); c jsonb := public.mega_cfg();
begin
  if not coalesce((c->>'on')::boolean, true) and not public.is_admin() then raise exception 'A Mega Expedição está fechada no momento.'; end if;
  perform public.mega_tick();
  if (public.mega_ativo(uid)).id is not null then raise exception 'Você já está num grupo da Mega Expedição.'; end if;
  if public.mega_semana(uid) >= (c->>'limite_semana')::int then raise exception 'Você já fez % Mega Expedições nos últimos 7 dias. Volte depois!', c->>'limite_semana'; end if;
  insert into mega_grupos(lider, membros, expira) values (uid, array[uid], now() + make_interval(mins => (c->>'convite_min')::int));
  return public.mega_estado();
end $$;

create or replace function public.mega_convidar(_user uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); c jsonb := public.mega_cfg(); g mega_grupos;
begin
  perform public.mega_tick();
  g := public.mega_ativo(uid);
  if g.id is null or g.lider <> uid or g.status <> 'formando' then raise exception 'Só o líder convida, antes de começar.'; end if;
  if _user is null or _user = uid or not exists (select 1 from characters where user_id = _user) then raise exception 'Escolha outro jogador.'; end if;
  if _user = any(g.membros) or _user = any(g.convidados) then raise exception 'Essa pessoa já está no grupo ou já foi convidada.'; end if;
  if coalesce(array_length(g.membros, 1), 0) + coalesce(array_length(g.convidados, 1), 0) >= (c->>'max_membros')::int then
    raise exception 'O grupo já tem % lugares ocupados ou convidados.', c->>'max_membros'; end if;
  update mega_grupos set convidados = array_append(convidados, _user) where id = g.id;
  return public.mega_estado();
end $$;

create or replace function public.mega_entrar(_grupo bigint) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); c jsonb := public.mega_cfg(); g mega_grupos;
begin
  perform public.mega_tick();
  select * into g from mega_grupos where id = _grupo for update;
  if g.id is null or g.status <> 'formando' or not (uid = any(g.convidados)) then raise exception 'Esse convite não vale mais.'; end if;
  if (public.mega_ativo(uid)).id is not null then raise exception 'Você já está num grupo da Mega Expedição. Saia dele antes.'; end if;
  if public.mega_semana(uid) >= (c->>'limite_semana')::int then raise exception 'Você já fez % Mega Expedições nos últimos 7 dias.', c->>'limite_semana'; end if;
  if coalesce(array_length(g.membros, 1), 0) >= (c->>'max_membros')::int then raise exception 'O grupo já está cheio.'; end if;
  update mega_grupos set membros = array_append(membros, uid), convidados = array_remove(convidados, uid) where id = g.id;
  return public.mega_estado();
end $$;

create or replace function public.mega_recusar(_grupo bigint) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active();
begin
  update mega_grupos set convidados = array_remove(convidados, uid) where id = _grupo and uid = any(convidados);
  return public.mega_estado();
end $$;

create or replace function public.mega_sair() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); g mega_grupos;
begin
  g := public.mega_ativo(uid);
  if g.id is null then raise exception 'Você não está em nenhum grupo.'; end if;
  if exists (select 1 from battles where mode = 'treino' and p1 = uid and status = 'ativa' and (state->'treino'->>'mega')::bigint = g.id) then raise exception 'Termine a luta primeiro.'; end if;
  delete from mega_placas where grupo = g.id and user_id = uid;
  if g.status = 'formando' and g.lider = uid then
    update mega_grupos set status = 'cancelada', fim = now() where id = g.id;
  else
    g.membros := array_remove(g.membros, uid);
    update mega_grupos set membros = g.membros, lider = case when lider = uid then g.membros[1] else lider end,
           log = log || jsonb_build_array(jsonb_build_object('txt', '🚪 ' || (select name from characters where user_id = uid) || ' saiu do grupo.', 'em', now())) where id = g.id;
    if coalesce(array_length(g.membros, 1), 0) = 0 then
      if g.status = 'andando' then perform public.mega_finalizar(g.id, 'falhou'); else update mega_grupos set status = 'cancelada', fim = now() where id = g.id; end if;
    end if;
  end if;
  return public.mega_estado();
end $$;

create or replace function public.mega_comecar() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); c jsonb := public.mega_cfg(); g mega_grupos; u uuid; nv int; base int; nomes text;
begin
  perform public.mega_tick();
  g := public.mega_ativo(uid);
  if g.id is null or g.lider <> uid or g.status <> 'formando' then raise exception 'Só o líder começa a Mega Expedição.'; end if;
  if coalesce(array_length(g.membros, 1), 0) < (c->>'min_membros')::int then raise exception 'Chame pelo menos % jogadores no total (você e mais alguém) para começar.', c->>'min_membros'; end if;
  foreach u in array g.membros loop
    if public.mega_semana(u) >= (c->>'limite_semana')::int then
      raise exception '% já fez % Mega Expedições nos últimos 7 dias.', (select name from characters where user_id = u), c->>'limite_semana'; end if;
  end loop;
  -- o Rei Sombrio fica no nível médio do 1º da equipe de cada um, um pouco acima; a barra cresce com o tamanho do grupo
  select round(avg(x.lv))::int into nv from (select (select level from monsters m where m.user_id = mm and m.team_slot is not null order by team_slot limit 1) lv
     from unnest(g.membros) mm) x;
  nv := greatest(5, least(100, coalesce(nv, 10) + coalesce((c->'chefe'->>'delta')::int, 5)));
  base := (public.ia_mon((c->'chefe'->>'especie')::int, nv)->>'maxhp')::int;
  select string_agg(name, ', ' order by name) into nomes from characters where user_id = any(g.membros);
  update mega_grupos set status = 'andando', comecou = now(), expira = now() + make_interval(hours => (c->>'expira_horas')::int), convidados = '{}',
         chefe_especie = (c->'chefe'->>'especie')::int, chefe_nivel = nv,
         chefe_max = ceil(base * coalesce((c->'chefe'->>'barras')::numeric, 2) * array_length(g.membros, 1))::int,
         log = log || jsonb_build_array(jsonb_build_object('txt', '💀 O grupo (' || nomes || ') entrou na ' || (c->>'nome') || '!', 'em', now()))
   where id = g.id;
  return public.mega_estado();
end $$;

-- pisar numa placa (_placa = "porta:número") ou sair dela (_placa = null). O site renova enquanto a pessoa está em cima.
create or replace function public.mega_placa(_placa text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); c jsonb := public.mega_cfg(); g mega_grupos; k text; n int;
begin
  perform public.mega_tick();
  g := public.mega_ativo(uid);
  if g.id is null or g.status <> 'andando' then raise exception 'Você não está numa Mega Expedição em andamento.'; end if;
  if _placa is null or _placa = '' then
    delete from mega_placas where grupo = g.id and user_id = uid;
  else
    k := split_part(_placa, ':', 1); n := nullif(split_part(_placa, ':', 2), '')::int;
    if not (c->'portas' ? k) or n is null or n < 1 or n > (c->'portas'->k->>'placas')::int then raise exception 'Essa placa não existe.'; end if;
    insert into mega_placas(grupo, user_id, placa, visto) values (g.id, uid, _placa, now())
    on conflict (grupo, user_id) do update set placa = excluded.placa, visto = now();
    perform public.mega_portas(g.id);
  end if;
  return public.mega_estado();
end $$;

-- abrir o baú do Cofre dos Três Selos (o tesouro vai para todos no fim)
create or replace function public.mega_bau() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); g mega_grupos;
begin
  g := public.mega_ativo(uid);
  if g.id is null or g.status <> 'andando' then raise exception 'Você não está numa Mega Expedição em andamento.'; end if;
  if not ('cofre' = any(g.portas)) then raise exception 'O Cofre dos Três Selos ainda está fechado.'; end if;
  if not g.tesouro then
    update mega_grupos set tesouro = true, log = log || jsonb_build_array(jsonb_build_object('txt', '💎 ' || (select name from characters where user_id = uid) || ' abriu o tesouro do Cofre! Ele vai para todos no fim.', 'em', now())) where id = g.id;
  end if;
  return public.mega_estado();
end $$;

-- lutar contra um guardião ("ossos", "sombra") ou contra o Rei Sombrio ("chefe")
create or replace function public.mega_lutar(_alvo text, _comp uuid default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := public.assert_active(); c jsonb := public.mega_cfg(); g mega_grupos; me characters; m monsters; bid uuid; s jsonb; sp int; lv int; d0 int; d1 int;
  wild jsonb; mine jsonb; s0 jsonb; s1 jsonb; chefe boolean := _alvo = 'chefe'; frase text;
begin
  perform public.mega_tick();
  select * into me from characters where user_id = uid for update;
  g := public.mega_ativo(uid);
  if g.id is null or g.status <> 'andando' then raise exception 'Você não está numa Mega Expedição em andamento.'; end if;
  bid := public.treino_batalha(uid);
  if bid is not null then return jsonb_build_object('battle', bid); end if;
  select * into g from mega_grupos where id = g.id for update;
  if chefe then
    if not public.mega_ok(g, c->'chefe'->'precisa') then raise exception 'A Porta do Trono ainda está fechada.'; end if;
    if coalesce((g.lutas->>uid::text)::int, 0) >= (c->'chefe'->>'lutas')::int then raise exception 'Você já usou as suas % lutas contra o %. Agora é com o grupo!', c->'chefe'->>'lutas', c->'chefe'->>'nome'; end if;
  else
    s := c->'sentinelas'->_alvo;
    if s is null then raise exception 'Esse guardião não existe.'; end if;
    if _alvo = any(g.sentinelas) then raise exception 'Esse guardião já foi vencido.'; end if;
    if not public.mega_ok(g, s->'precisa') then raise exception 'Vocês ainda não chegaram até esse guardião.'; end if;
  end if;
  perform public.treino_autocura(uid);
  select * into m from monsters where user_id = uid and team_slot is not null and tr_hp > 0 order by team_slot limit 1;
  if m.id is null then raise exception 'Todos os Pokémon da sua equipe estão desmaiados. Peça ajuda ao grupo ou leve ao Centro Pokémon.'; end if;
  if _comp is not null and (_comp = m.id or not exists (select 1 from monsters where id = _comp and user_id = uid)
     or coalesce((select tr_hp from monsters where id = _comp), 100) <= 0) then _comp := null; end if;
  if chefe then
    sp := g.chefe_especie; lv := g.chefe_nivel;
    wild := public.ia_mon(sp, lv);
    wild := jsonb_set(jsonb_set(wild, '{maxhp}', to_jsonb(ceil((wild->>'maxhp')::int * coalesce((c->'chefe'->>'vida_luta')::numeric, 1.6))::int)),
                      '{hp}', to_jsonb(ceil((wild->>'maxhp')::int * coalesce((c->'chefe'->>'vida_luta')::numeric, 1.6))::int));
    frase := '👑 O ' || (c->'chefe'->>'nome') || ' (' || (wild->>'name') || ', nível ' || lv || ') se levanta do trono! Cada ponto de dano conta para o grupo.';
  else
    -- só os Pokémon da geração liberada (os da 2ª entram com o interruptor ligado)
    sp := coalesce((select x::int from jsonb_array_elements_text(s->'especies') x where public.gen_ok(x::int) order by random() limit 1), (s->'especies'->>0)::int);
    d0 := coalesce((s->'delta'->>0)::int, 0); d1 := coalesce((s->'delta'->>1)::int, d0);
    lv := greatest(3, least(100, m.level + d0 + floor(random() * (d1 - d0 + 1))::int));
    wild := public.ia_mon(sp, lv);
    frase := '💀 ' || (s->>'nome') || ': um ' || (wild->>'name') || ' (nível ' || lv || ') fecha a passagem!';
  end if;
  delete from battles where mode = 'treino' and p1 = uid and status <> 'ativa';
  mine := public.rpg_mine(m.id, uid, m.tr_hp);
  s0 := jsonb_build_object('user', uid, 'name', me.name, 'active', 0, 'need_switch', false, 'mons', jsonb_build_array(mine));
  s1 := jsonb_build_object('user', uid, 'name', case when chefe then c->'chefe'->>'nome' else s->>'nome' end, 'npc', true, 'active', 0, 'need_switch', false, 'mons', jsonb_build_array(wild));
  insert into battles(p1, p2, mode, size, status, turn, phase, started_at, state, log)
  values (uid, uid, 'treino', 1, 'ativa', 1, 'normal', now(),
          jsonb_build_object('sides', jsonb_build_array(s0, s1), 'xp', '{}'::jsonb,
            'treino', jsonb_build_object('mon', m.id, 'forte', chefe, 'comp', _comp, 'mega', g.id, 'alvo', _alvo)),
          jsonb_build_array(jsonb_build_object('turn', 0, 'lines', jsonb_build_array(jsonb_build_object('txt', frase),
            jsonb_build_object('txt', 'Vai, ' || (mine->>'name') || '!' || case when m.tr_hp < 100 then ' (com ' || m.tr_hp || '% da vida)' else '' end)))))
  returning id into bid;
  if chefe then update mega_grupos set lutas = jsonb_set(lutas, array[uid::text], to_jsonb(coalesce((lutas->>uid::text)::int, 0) + 1)) where id = g.id; end if;
  return jsonb_build_object('battle', bid);
end $$;

-- fim de uma luta da Mega Expedição (chamado pelo rpg_after)
create or replace function public.mega_pos_batalha(_bid uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare b battles; t jsonb; c jsonb := public.mega_cfg(); g mega_grupos; wi jsonb; me0 jsonb; won boolean; dn int; nm text; alvo text; st text;
begin
  select * into b from battles where id = _bid;
  t := b.state->'treino'; alvo := t->>'alvo';
  me0 := b.state->'sides'->0->'mons'->0; wi := b.state->'sides'->1->'mons'->0;
  won := (wi->>'hp')::int <= 0 and (me0->>'hp')::int > 0;
  select * into g from mega_grupos where id = (t->>'mega')::bigint for update;
  if g.id is null then return null; end if;
  select name into nm from characters where user_id = b.p1;
  if g.status <> 'andando' then return jsonb_build_object('mega', g.id, 'alvo', alvo, 'venceu', won, 'status', g.status); end if;
  if alvo = 'chefe' then
    dn := greatest(0, (wi->>'maxhp')::int - greatest(0, (wi->>'hp')::int));
    update mega_grupos set chefe_dano = least(chefe_max, chefe_dano + dn), dano = jsonb_set(dano, array[b.p1::text], to_jsonb(coalesce((dano->>b.p1::text)::int, 0) + dn)),
           log = log || jsonb_build_array(jsonb_build_object('txt', '⚔️ ' || nm || ' causou ' || dn || ' de dano no ' || (c->'chefe'->>'nome') || '.', 'em', now()))
     where id = g.id returning * into g;
    if g.chefe_dano >= g.chefe_max then
      perform public.mega_finalizar(g.id, 'concluida'); st := 'concluida';
    elsif not exists (select 1 from unnest(g.membros) u where coalesce((g.lutas->>u::text)::int, 0) < (c->'chefe'->>'lutas')::int)
      and not exists (select 1 from battles x where x.mode = 'treino' and x.status = 'ativa' and x.id <> b.id and (x.state->'treino'->>'mega')::bigint = g.id) then
      perform public.mega_finalizar(g.id, 'falhou'); st := 'falhou';
    else st := 'andando'; end if;
    return jsonb_build_object('mega', g.id, 'alvo', alvo, 'venceu', won, 'dano', dn, 'total', least(g.chefe_max, g.chefe_dano), 'max', g.chefe_max, 'status', st);
  end if;
  if won and not (alvo = any(g.sentinelas)) then
    update mega_grupos set sentinelas = array_append(sentinelas, alvo),
           log = log || jsonb_build_array(jsonb_build_object('txt', '🏆 ' || nm || ' venceu o ' || (c->'sentinelas'->alvo->>'nome') || '! A passagem abriu.', 'em', now())) where id = g.id;
    perform public.mega_portas(g.id);
  end if;
  return jsonb_build_object('mega', g.id, 'alvo', alvo, 'venceu', won, 'nome', c->'sentinelas'->alvo->>'nome', 'status', 'andando');
end $$;
revoke execute on function public.mega_pos_batalha(uuid) from public, anon, authenticated;

grant execute on function public.mega_estado(), public.mega_criar(), public.mega_convidar(uuid), public.mega_entrar(bigint), public.mega_recusar(bigint),
  public.mega_sair(), public.mega_comecar(), public.mega_placa(text), public.mega_bau(), public.mega_lutar(text, uuid) to authenticated;

-- admin_cfg_efetiva: versão do 125 + mega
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
    'extrato', public.extrato_cfg(), 'mega', public.mega_cfg()
  );
end $$;

-- rpg_after: versão do 113 + o fim das lutas da Mega Expedição
create or replace function public.rpg_after(_bid uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare b battles; t jsonb; me0 jsonb; wi jsonb; won boolean; res jsonb := '{}'::jsonb; tt rpg_gin_tent; l jsonb; c jsonb := public.rpg_cfg();
  dn int; ch rpg_chefes; er rpg_elite_run; el rpg_elite; ne int; hpme int; prox int; nome text; z jsonb; p pokemon; total int; n int;
begin
  select * into b from battles where id = _bid for update;
  if b.id is null or b.mode <> 'treino' or b.status = 'ativa' then return null; end if;
  t := b.state->'treino';
  if coalesce((t->>'pos_feito')::boolean, false) then return t->'pos'; end if;
  me0 := b.state->'sides'->0->'mons'->0; wi := b.state->'sides'->1->'mons'->0;
  won := (wi->>'hp')::int <= 0 and (me0->>'hp')::int > 0;
  if t ? 'gym' and t ? 'multi' then   -- arquivo 113: Ginásio em batalha única
    select * into tt from rpg_gin_tent where id = (t->>'gym_try')::bigint for update;
    select to_jsonb(x) into l from rpg_lideres x where regiao = t->>'gym';
    total := jsonb_array_length(b.state->'sides'->1->'mons');
    dn := (select count(*) from jsonb_array_elements(b.state->'sides'->1->'mons') x where (x->>'hp')::int <= 0);
    if tt.id is not null and tt.status = 'andando' then
      if coalesce(b.end_reason, '') not in ('desistencia', 'tempo') and dn >= total then
        tt.status := 'venceu';
        res := res || jsonb_build_object('drop', public.rpg_gin_vitoria(b.p1, t->>'gym', l->>'nome'));
      else
        tt.status := 'perdeu';
      end if;
      update rpg_gin_tent set status = tt.status, idx = dn where id = tt.id;
    end if;
    res := res || jsonb_build_object('gym', t->>'gym', 'status', tt.status, 'idx', dn, 'total', total, 'lider', l->>'nome', 'multi', true, 'tempo', b.end_reason = 'tempo');
  elsif t ? 'gym' then
    select * into tt from rpg_gin_tent where id = (t->>'gym_try')::bigint for update;
    select to_jsonb(x) into l from rpg_lideres x where regiao = t->>'gym';
    total := jsonb_array_length(l->'time');
    if tt.id is not null and tt.status = 'andando' then
      if b.end_reason = 'desistencia' then
        update rpg_gin_tent set status = 'perdeu' where id = tt.id; tt.status := 'perdeu';
      elsif (wi->>'hp')::int <= 0 then
        tt.hp := jsonb_set(tt.hp, array[tt.idx::text], '0'); tt.idx := tt.idx + 1;
        if tt.idx >= total then
          tt.status := 'venceu';
          insert into rpg_insignias(user_id, regiao) values (b.p1, t->>'gym') on conflict do nothing;
          perform public.rpg_premiar(b.p1, (c->'ginasios'->>'moedas')::int, c->'ginasios'->'itens');
          res := res || jsonb_build_object('drop', public.equip_drop(b.p1, 'ginasio'));   -- arquivo 103
          select name into nome from characters where user_id = b.p1;
          insert into event_log(user_id, kind, message) values (b.p1, 'ginasio', '🏅 ' || nome || ' venceu ' || (l->>'nome') || ' e ganhou a insígnia do Ginásio!');
          select count(*) into n from rpg_insignias where user_id = b.p1;
          if n >= (select count(*) from rpg_lideres) then
            perform public.rpg_premiar(b.p1, (c->'ginasios'->>'todas_moedas')::int, c->'ginasios'->'todas_itens');
            insert into event_log(user_id, kind, message) values (b.p1, 'ginasio', '👑 ' || nome || ' juntou TODAS as insígnias da Aventura!');
          end if;
        end if;
        update rpg_gin_tent set idx = tt.idx, hp = tt.hp, status = tt.status where id = tt.id;
      else
        tt.hp := jsonb_set(tt.hp, array[tt.idx::text], to_jsonb(greatest(1, ceil((wi->>'hp')::numeric * 100 / greatest(1, (wi->>'maxhp')::int)))::int));
        if not exists (select 1 from monsters where user_id = b.p1 and tr_hp > 0 and id::text in (select jsonb_array_elements_text(coalesce(tt.meus, '[]'::jsonb)))) then tt.status := 'perdeu'; end if;   -- arquivo 101: só os escolhidos
        update rpg_gin_tent set hp = tt.hp, status = tt.status where id = tt.id;
      end if;
    end if;
    res := res || jsonb_build_object('gym', t->>'gym', 'status', tt.status, 'idx', tt.idx, 'total', total, 'lider', l->>'nome');
  elsif t ? 'elite' then   -- arquivo 106: a Liga (a vida dos escolhidos fica guardada na tentativa e não volta)
    select * into er from rpg_elite_run where id = (t->>'elite')::bigint for update;
    select count(*) into ne from rpg_elite;
    if er.id is not null and er.status = 'andando' then
      select * into el from rpg_elite where ordem = er.etapa + 1;
      total := jsonb_array_length(el.time);
      hpme := greatest(0, least(100, floor((me0->>'hp')::numeric * 100 / greatest(1, (me0->>'maxhp')::int))))::int;
      if (me0->>'hp')::int > 0 then hpme := greatest(1, hpme); end if;
      er.vida := jsonb_set(er.vida, array[t->>'mon'], to_jsonb(hpme));
      if b.end_reason = 'desistencia' then
        er.status := 'perdeu';   -- fugir na Liga é desistir
      elsif (wi->>'hp')::int <= 0 then
        er.hp := jsonb_set(er.hp, array[er.idx::text], '0'); er.idx := er.idx + 1;
        if er.idx >= total then
          select name into nome from characters where user_id = b.p1;
          er.etapa := er.etapa + 1; er.idx := 0;
          if er.etapa >= ne then
            er.status := 'venceu';
          else
            insert into event_log(user_id, kind, message) values (b.p1, 'elite', '⚔️ ' || nome || ' venceu ' || el.nome || ' no Desafio do Planalto (' || er.etapa || ' de ' || ne || ')!');
            select jsonb_array_length(time) into prox from rpg_elite where ordem = er.etapa + 1;
            er.hp := (select jsonb_agg(100) from generate_series(1, prox));
          end if;
        end if;
      else
        er.hp := jsonb_set(er.hp, array[er.idx::text], to_jsonb(greatest(1, ceil((wi->>'hp')::numeric * 100 / greatest(1, (wi->>'maxhp')::int)))::int));
      end if;
      if er.status = 'andando' and not exists (select 1 from jsonb_each_text(er.vida) x join monsters mm on mm.id::text = x.key and mm.user_id = b.p1 where x.value::int > 0) then
        er.status := 'perdeu';
      end if;
      update rpg_elite_run set etapa = er.etapa, idx = er.idx, hp = er.hp, vida = er.vida, status = er.status,
             fim = case when er.status <> 'andando' then now() end where id = er.id;
      if er.status = 'venceu' then perform public.rpg_elite_coroar(b.p1, er.id); end if;
    end if;
    select * into el from rpg_elite where ordem = least(ne, er.etapa + 1);
    res := jsonb_build_object('elite', true, 'status', er.status, 'etapa', er.etapa, 'idx', er.idx, 'n_etapas', ne,
      'total', jsonb_array_length(el.time), 'membro', el.nome);
  elsif t ? 'mega' then   -- arquivo 131: luta da Mega Expedição (guardiões e o Rei Sombrio)
    res := coalesce(public.mega_pos_batalha(b.id), '{}'::jsonb);
  elsif t ? 'exp' then   -- arquivo 111: luta da Expedição
    res := coalesce(public.exp_pos_batalha((t->>'exp')::bigint, b.id, won), '{}'::jsonb);
  elsif t ? 'chefe' then
    dn := greatest(0, (wi->>'maxhp')::int - greatest(0, (wi->>'hp')::int));
    select * into ch from rpg_chefes where id = (t->>'chefe')::bigint for update;
    if ch.id is not null and ch.status = 'ativo' then
      update rpg_chefes set dano = least(hp_total, rpg_chefes.dano + dn) where id = ch.id returning * into ch;
      update rpg_chefe_dano set dano = rpg_chefe_dano.dano + dn where chefe_id = ch.id and user_id = b.p1;
      if ch.dano >= ch.hp_total then perform public.rpg_chefe_premiar(ch.id); ch.status := 'vencido'; end if;
    end if;
    res := jsonb_build_object('chefe', ch.id, 'dano', dn, 'total_dano', ch.dano, 'hp_total', ch.hp_total, 'status', ch.status);
  elsif t->>'rpg' is not null and won then
    z := c->'zonas'->(t->>'rpg');
    select * into p from pokemon where id = (wi->>'species')::int;
    update rpg_missoes set prog = least(meta, prog + 1)
     where user_id = b.p1 and dia = public.game_today() and not resgatada and prog < meta
       and ((tipo = 'regiao' and alvo = z->>'regiao') or (tipo = 'tipo' and alvo in (p.g1_type1, coalesce(p.g1_type2, ''))));
    update rpg_missoes set prog = meta
     where user_id = b.p1 and dia = public.game_today() and not resgatada and tipo = 'nivel' and (wi->>'level')::int >= alvo::int;
    res := jsonb_build_object('missoes', (select count(*) from rpg_missoes where user_id = b.p1 and dia = public.game_today() and not resgatada and prog >= meta),
      'drop', public.equip_drop(b.p1, 'mato'));   -- arquivo 103: Doce de Forja e peças
  end if;
  update battles set state = jsonb_set(jsonb_set(state, '{treino,pos}', res), '{treino,pos_feito}', 'true') where id = b.id;
  return res;
end $$;

-- novidade no Jornal (regra 10)
insert into public.posts(kind, title, body, created_by)
select 'novidade', x.title, x.body, coalesce((select user_id from public.user_roles where role = 'admin' order by user_id limit 1), '00000000-0000-0000-0000-000000000000'::uuid)
  from (values ('💀 Mega Expedição: a Cripta do Rei Sombrio', 'Chegou a primeira expedição que ninguém faz sozinho!
• Monte um grupo de 2 ou 3 jogadores (menu Competir → 💀 Mega Expedição): o líder convida e começa.
• Dentro da cripta, todos andam juntos e se veem. Algumas portas só abrem com uma pessoa em cima de cada placa AO MESMO TEMPO: as do caminho pedem 2.
• O Cofre dos Três Selos pede os 3 juntos e guarda um tesouro a mais para todo o grupo.
• Guardiões fecham passagens: quando alguém do grupo vence, a passagem abre para todos.
• No fim, o Rei Sombrio tem uma barra de vida do grupo: cada um tem algumas lutas, e todo dano conta.
• Venceu: todos levam moedas, Doces de Forja, peça de equipamento e itens. Combine com os amigos e boa sorte!')) x(title, body)
 where not exists (select 1 from public.posts p where p.title = x.title);
