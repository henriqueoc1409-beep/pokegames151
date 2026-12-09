-- =====================================================================
-- POKEGAMES 130 — Aventura com cara de RPG clássico (pedido do dono em 09/12/2026, a partir de uma imagem
-- de referência que não foi copiada: os desenhos são nossos).
-- Tudo no site: vista de cima como padrão, cores quentes, retrato do herói, barras de vida e EXP,
-- barra de atalhos de 1 a 0, zoom, janelas escuras com moldura dourada e fichas de item por raridade.
-- Este arquivo só:
--   (1) acrescenta em Ajustes do jogo → Visual: "aventura_estilo" (o visual novo, ligado) e
--       "aventura_iso_padrao" (3D diagonal como padrão; desligado = vista de cima). O "aventura_iso"
--       continua deixando cada jogador escolher o 3D no atalho 9;
--   (2) publica a novidade sozinha no Jornal.
-- Não muda nenhuma regra, moeda, XP nem limite.
-- =====================================================================

-- visual (versão do 126 + aventura_estilo e aventura_iso_padrao)
create or replace function public.visual_cfg() returns jsonb
language sql stable security definer set search_path = public, extensions as $$
  select '{"on": true, "tela_cheia_padrao": true, "chat_fixo": true, "herois_novos": true, "mapa_novo": true, "corrida": true, "vila_nova": true, "aventura_viva": true, "tabuleiro_vivo": true, "telas_compactas": true, "aventura_iso": true, "aventura_iso_padrao": false, "aventura_estilo": true}'::jsonb || coalesce(public.cfg()->'visual', '{}'::jsonb)
$$;
revoke execute on function public.visual_cfg() from public, anon, authenticated;
update public.game_config set config = jsonb_set(config, '{visual}', public.visual_cfg()) where active;

-- novidade no Jornal (regra 10)
insert into public.posts(kind, title, body, created_by)
select 'novidade', x.title, x.body, coalesce((select user_id from public.user_roles where role = 'admin' order by user_id limit 1), '00000000-0000-0000-0000-000000000000'::uuid)
  from (values ('🎮 Aventura com cara de RPG clássico', 'A Aventura ganhou cara de RPG clássico!
• Vista de cima de novo, com cores mais quentes e vivas. Quem gostava do 3D diagonal ainda pode trocar no atalho 9.
• No canto de cima: o seu retrato com o nível do herói, as moedas, as lutas que ainda restam hoje e o lugar onde você está.
• Embaixo: a barra vermelha mostra a vida do 1º da equipe e a azul, a experiência do herói.
• Barra de atalhos de 1 a 0 (aperte o número no teclado ou toque): Equipe, Equipamentos, Mochila, Missões, Mapa, Suporte, Chat, Chefe, 3D e Sair.
• Aproxime ou afaste com a rodinha do mouse ou as teclas + e −.
• Janelas escuras com moldura dourada e fichas de item coloridas pela raridade: comum, incomum, raro, épico e lendário.')) x(title, body)
 where not exists (select 1 from public.posts p where p.title = x.title);
