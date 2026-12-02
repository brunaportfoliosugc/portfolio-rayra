-- ==========================================================================
-- Painel da Rayra: aba UGC/Publi atualizada
--   * Roteiros em blocos de cena, ganchos, moodboard, paleta e direção de cena
--   * Respostas da marca por cena (aprovar / pedir ajuste / comentar)
--   * Link público /roteiro/ servido por funções do banco (sem Edge Functions)
--   * Abordagens: data de envio, resposta, follow-up e encerramento
--   * Contratos e campanhas: pasta privada de arquivos (ugc-arquivos)
--
-- Como usar: Supabase > SQL Editor > cole tudo > Run.
-- Pode rodar mais de uma vez: só cria o que falta e não apaga dados.
-- ==========================================================================

begin;

-- --------------------------------------------------------------------------
-- 1. Roteiros: colunas novas
-- --------------------------------------------------------------------------
alter table public.ugc_roteiros
  add column if not exists conteudo text,
  add column if not exists categoria text,
  add column if not exists nicho text,
  add column if not exists formato_video text,
  add column if not exists marca_cor text,
  add column if not exists pontos_importantes text,
  add column if not exists sugestao_legenda text,
  add column if not exists status text not null default 'Rascunho',
  add column if not exists share_token uuid not null default gen_random_uuid(),
  add column if not exists share_expira_em timestamptz,
  add column if not exists moodboard_imagens jsonb not null default '[]'::jsonb,
  add column if not exists cores jsonb not null default '[]'::jsonb,
  add column if not exists conceito text,
  add column if not exists direcao_cenario text,
  add column if not exists direcao_luz text,
  add column if not exists direcao_figurino text,
  add column if not exists direcao_edicao text,
  add column if not exists rascunho text,
  add column if not exists tags_conceito text,
  add column if not exists formatos text[] not null default '{}',
  add column if not exists modelo_blocos boolean not null default false,
  add column if not exists ganchos text[] not null default '{}',
  add column if not exists gancho_escolhido int,
  add column if not exists novidade_marca text,
  add column if not exists novidade_marca_em timestamptz;

-- status: inclui "Entregue" (troca a regra antiga, se houver)
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'public.ugc_roteiros'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%Rascunho%'
  loop
    execute format('alter table public.ugc_roteiros drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.ugc_roteiros
  add constraint ugc_roteiros_status_check
  check (status in ('Rascunho', 'Enviado', 'Aprovado', 'Ajustes pedidos', 'Entregue')) not valid;

alter table public.ugc_roteiros drop constraint if exists ugc_roteiros_gancho_escolhido_check;
alter table public.ugc_roteiros
  add constraint ugc_roteiros_gancho_escolhido_check
  check (gancho_escolhido is null or gancho_escolhido between 0 and 2) not valid;

alter table public.ugc_roteiros drop constraint if exists ugc_roteiros_novidade_marca_check;
alter table public.ugc_roteiros
  add constraint ugc_roteiros_novidade_marca_check
  check (novidade_marca is null or novidade_marca in ('comentario', 'aprovado', 'gancho')) not valid;

-- --------------------------------------------------------------------------
-- 2. Cenas do roteiro (uma linha por cena, com id estável entre salvamentos)
-- --------------------------------------------------------------------------
create table if not exists public.ugc_roteiro_cenas (
  id uuid primary key default gen_random_uuid(),
  roteiro_id uuid not null references public.ugc_roteiros(id) on delete cascade,
  ordem int not null default 0
);
alter table public.ugc_roteiro_cenas
  add column if not exists fala text,
  add column if not exists o_que_fazer text,
  add column if not exists tipo_cena text,
  add column if not exists descricao_cena text,
  add column if not exists funcao_cena text,
  add column if not exists faixa_tempo text,
  add column if not exists cena_gravada boolean not null default false,
  add column if not exists cena_conferida boolean not null default false,
  add column if not exists referencias_imagens jsonb not null default '[]'::jsonb,
  add column if not exists enquadramento text,
  add column if not exists broll text,
  add column if not exists texto_tela text,
  add column if not exists status_marca text;

alter table public.ugc_roteiro_cenas drop constraint if exists ugc_roteiro_cenas_status_marca_check;
alter table public.ugc_roteiro_cenas
  add constraint ugc_roteiro_cenas_status_marca_check
  check (status_marca is null or status_marca in ('aprovada', 'ajuste')) not valid;

create index if not exists ugc_roteiro_cenas_roteiro_idx on public.ugc_roteiro_cenas (roteiro_id, ordem);

alter table public.ugc_roteiro_cenas enable row level security;
drop policy if exists "Painel: leitura de cenas de roteiro" on public.ugc_roteiro_cenas;
drop policy if exists "Painel: criação de cenas de roteiro" on public.ugc_roteiro_cenas;
drop policy if exists "Painel: atualização de cenas de roteiro" on public.ugc_roteiro_cenas;
drop policy if exists "Painel: exclusão de cenas de roteiro" on public.ugc_roteiro_cenas;
create policy "Painel: leitura de cenas de roteiro"
  on public.ugc_roteiro_cenas for select to authenticated using (public.is_owner());
create policy "Painel: criação de cenas de roteiro"
  on public.ugc_roteiro_cenas for insert to authenticated with check (public.is_owner());
create policy "Painel: atualização de cenas de roteiro"
  on public.ugc_roteiro_cenas for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "Painel: exclusão de cenas de roteiro"
  on public.ugc_roteiro_cenas for delete to authenticated using (public.is_owner());

-- --------------------------------------------------------------------------
-- 3. Respostas da marca por cena (comentário / sugestão)
-- --------------------------------------------------------------------------
create table if not exists public.ugc_roteiro_respostas (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  roteiro_id uuid not null references public.ugc_roteiros(id) on delete cascade,
  cena_id uuid not null references public.ugc_roteiro_cenas(id) on delete cascade,
  tipo text not null check (tipo in ('comentario', 'sugestao')),
  texto text not null check (char_length(texto) <= 2000),
  autor text,
  resolvida_em timestamptz
);
create index if not exists ugc_roteiro_respostas_roteiro_idx on public.ugc_roteiro_respostas (roteiro_id, created_at);

alter table public.ugc_roteiro_respostas enable row level security;
drop policy if exists "Painel: leitura de respostas de roteiro" on public.ugc_roteiro_respostas;
drop policy if exists "Painel: atualização de respostas de roteiro" on public.ugc_roteiro_respostas;
drop policy if exists "Painel: exclusão de respostas de roteiro" on public.ugc_roteiro_respostas;
create policy "Painel: leitura de respostas de roteiro"
  on public.ugc_roteiro_respostas for select to authenticated using (public.is_owner());
create policy "Painel: atualização de respostas de roteiro"
  on public.ugc_roteiro_respostas for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "Painel: exclusão de respostas de roteiro"
  on public.ugc_roteiro_respostas for delete to authenticated using (public.is_owner());

-- --------------------------------------------------------------------------
-- 4. Comentários gerais e visualizações do link (tabelas já existem)
-- --------------------------------------------------------------------------
create table if not exists public.ugc_roteiro_comentarios (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  roteiro_id uuid not null references public.ugc_roteiros(id) on delete cascade,
  autor text,
  mensagem text not null
);
create table if not exists public.ugc_roteiro_visualizacoes (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  roteiro_id uuid not null references public.ugc_roteiros(id) on delete cascade
);
alter table public.ugc_roteiro_comentarios enable row level security;
alter table public.ugc_roteiro_visualizacoes enable row level security;
drop policy if exists "Painel: leitura de comentários de roteiro (v2)" on public.ugc_roteiro_comentarios;
drop policy if exists "Painel: exclusão de comentários de roteiro (v2)" on public.ugc_roteiro_comentarios;
drop policy if exists "Painel: leitura de visualizações de roteiro (v2)" on public.ugc_roteiro_visualizacoes;
drop policy if exists "Painel: exclusão de visualizações de roteiro (v2)" on public.ugc_roteiro_visualizacoes;
create policy "Painel: leitura de comentários de roteiro (v2)"
  on public.ugc_roteiro_comentarios for select to authenticated using (public.is_owner());
create policy "Painel: exclusão de comentários de roteiro (v2)"
  on public.ugc_roteiro_comentarios for delete to authenticated using (public.is_owner());
create policy "Painel: leitura de visualizações de roteiro (v2)"
  on public.ugc_roteiro_visualizacoes for select to authenticated using (public.is_owner());
create policy "Painel: exclusão de visualizações de roteiro (v2)"
  on public.ugc_roteiro_visualizacoes for delete to authenticated using (public.is_owner());

-- --------------------------------------------------------------------------
-- 5. Funções usadas pelo painel ao salvar
-- --------------------------------------------------------------------------

-- Roteiro antigo (texto único): as cenas são recriadas a partir do texto.
create or replace function public.ugc_substituir_cenas(p_roteiro_id uuid, p_cenas jsonb)
returns void
language plpgsql
as $$
begin
  delete from public.ugc_roteiro_cenas where roteiro_id = p_roteiro_id;
  insert into public.ugc_roteiro_cenas (roteiro_id, ordem, fala, o_que_fazer, tipo_cena, descricao_cena, cena_gravada, cena_conferida, faixa_tempo, funcao_cena, referencias_imagens)
  select
    p_roteiro_id,
    (c->>'ordem')::int,
    c->>'fala',
    c->>'o_que_fazer',
    c->>'tipo_cena',
    c->>'descricao_cena',
    coalesce((c->>'cena_gravada')::boolean, false),
    coalesce((c->>'cena_conferida')::boolean, false),
    c->>'faixa_tempo',
    c->>'funcao_cena',
    coalesce(c->'referencias_imagens', '[]'::jsonb)
  from jsonb_array_elements(p_cenas) as c;
end;
$$;

-- Roteiro em blocos: grava cada cena pelo próprio id (upsert), sem apagar e
-- recriar tudo. Só remove as cenas que saíram do roteiro.
create or replace function public.ugc_salvar_blocos(p_roteiro_id uuid, p_cenas jsonb)
returns void
language plpgsql
as $$
begin
  delete from public.ugc_roteiro_cenas
  where roteiro_id = p_roteiro_id
    and id not in (
      select (c->>'id')::uuid from jsonb_array_elements(p_cenas) as c where c->>'id' is not null
    );
  insert into public.ugc_roteiro_cenas
    (id, roteiro_id, ordem, funcao_cena, faixa_tempo, fala, descricao_cena, enquadramento, broll, texto_tela, tipo_cena, referencias_imagens)
  select
    coalesce((c->>'id')::uuid, gen_random_uuid()),
    p_roteiro_id,
    (c->>'ordem')::int,
    c->>'funcao_cena',
    c->>'faixa_tempo',
    c->>'fala',
    c->>'descricao_cena',
    c->>'enquadramento',
    c->>'broll',
    c->>'texto_tela',
    c->>'tipo_cena',
    coalesce(c->'referencias_imagens', '[]'::jsonb)
  from jsonb_array_elements(p_cenas) as c
  on conflict (id) do update set
    ordem = excluded.ordem,
    funcao_cena = excluded.funcao_cena,
    faixa_tempo = excluded.faixa_tempo,
    fala = excluded.fala,
    descricao_cena = excluded.descricao_cena,
    enquadramento = excluded.enquadramento,
    broll = excluded.broll,
    texto_tela = excluded.texto_tela,
    tipo_cena = coalesce(excluded.tipo_cena, public.ugc_roteiro_cenas.tipo_cena),
    referencias_imagens = excluded.referencias_imagens
  where public.ugc_roteiro_cenas.roteiro_id = excluded.roteiro_id;
end;
$$;

-- Entregáveis da campanha (salvos juntos, numa operação só)
do $$
begin
  if to_regclass('public.ugc_trabalho_entregaveis') is not null then
    execute $f$
      create or replace function public.ugc_substituir_entregaveis(p_trabalho_id uuid, p_entregaveis jsonb)
      returns void
      language plpgsql
      as $body$
      begin
        delete from public.ugc_trabalho_entregaveis where trabalho_id = p_trabalho_id;
        insert into public.ugc_trabalho_entregaveis (trabalho_id, servico, quantidade, ordem)
        select p_trabalho_id, e->>'servico', coalesce((e->>'quantidade')::int, 1), (e->>'ordem')::int
        from jsonb_array_elements(p_entregaveis) as e;
      end;
      $body$;
    $f$;
  end if;
end $$;

-- Status geral do roteiro a partir das cenas + checklist da campanha vinculada:
-- alguma cena com ajuste -> "Ajustes pedidos"; todas aprovadas -> "Aprovado".
create or replace function public.ugc_recalcular_status_roteiro(p_roteiro_id uuid)
returns text
language plpgsql
as $$
declare
  v_atual text;
  v_novo text;
  v_trabalho uuid;
  v_total int;
  v_aprovadas int;
  v_ajustes int;
begin
  select status, trabalho_id into v_atual, v_trabalho
  from public.ugc_roteiros where id = p_roteiro_id;
  if not found then
    return null;
  end if;

  select count(*),
         count(*) filter (where status_marca = 'aprovada'),
         count(*) filter (where status_marca = 'ajuste')
    into v_total, v_aprovadas, v_ajustes
  from public.ugc_roteiro_cenas where roteiro_id = p_roteiro_id;

  v_novo := v_atual;
  if v_atual is distinct from 'Entregue' then
    if v_ajustes > 0 then
      v_novo := 'Ajustes pedidos';
    elsif v_total > 0 and v_aprovadas = v_total then
      v_novo := 'Aprovado';
    elsif v_atual in ('Aprovado', 'Ajustes pedidos') then
      v_novo := 'Enviado';
    end if;
  end if;

  if v_novo is distinct from v_atual then
    update public.ugc_roteiros set status = v_novo where id = p_roteiro_id;
    if v_trabalho is not null then
      if v_novo = 'Aprovado' then
        update public.ugc_trabalhos set roteiro_criado = true, roteiro_aprovado = true where id = v_trabalho;
      elsif v_atual = 'Aprovado' then
        update public.ugc_trabalhos set roteiro_aprovado = false where id = v_trabalho;
      end if;
    end if;
  end if;
  return v_novo;
end;
$$;

revoke execute on function public.ugc_substituir_cenas(uuid, jsonb) from public, anon;
revoke execute on function public.ugc_salvar_blocos(uuid, jsonb) from public, anon;
revoke execute on function public.ugc_recalcular_status_roteiro(uuid) from public, anon;
grant execute on function public.ugc_substituir_cenas(uuid, jsonb) to authenticated;
grant execute on function public.ugc_salvar_blocos(uuid, jsonb) to authenticated;
grant execute on function public.ugc_recalcular_status_roteiro(uuid) to authenticated;
do $$
begin
  if to_regprocedure('public.ugc_substituir_entregaveis(uuid, jsonb)') is not null then
    revoke execute on function public.ugc_substituir_entregaveis(uuid, jsonb) from public, anon;
    grant execute on function public.ugc_substituir_entregaveis(uuid, jsonb) to authenticated;
  end if;
end $$;

-- Formatos de vídeo sugeridos (só entram os que ainda não existem)
insert into public.ugc_formatos_video (nome)
select v
from unnest(array['9:16', '15s', '30s', '45s', '60s', 'Reels', 'TikTok', 'Ads']) as v
where not exists (select 1 from public.ugc_formatos_video f where lower(f.nome) = lower(v));

-- --------------------------------------------------------------------------
-- 6. Link público /roteiro/ (chamado sem login, só com id + token)
-- --------------------------------------------------------------------------

-- Acende o "tem novidade" no roteiro. Escolher gancho não passa por cima de um
-- aviso que ainda não foi visto. Uso interno (não é chamada pelo site).
create or replace function public.ugc_roteiro_marcar_novidade(p_roteiro_id uuid, p_tipo text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.ugc_roteiros
  set novidade_marca = p_tipo, novidade_marca_em = now()
  where id = p_roteiro_id
    and not (p_tipo = 'gancho' and novidade_marca is not null);
end;
$$;
revoke execute on function public.ugc_roteiro_marcar_novidade(uuid, text) from public, anon, authenticated;

-- Leitura da ficha. Lista cada campo que devolve; nunca devolve o token, a
-- validade, observações internas nem a campanha vinculada.
create or replace function public.roteiro_publico(p_id uuid, p_token uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_cenas jsonb;
  v_respostas jsonb;
  v_criadora jsonb := '{}'::jsonb;
begin
  select id, share_token, share_expira_em,
         marca, produto, campanha, tipo_conteudo, duracao_prevista, conteudo, marca_cor,
         moodboard_imagens, conceito, direcao_cenario, direcao_luz, direcao_figurino, direcao_edicao,
         cores, formato_video, formatos, tags_conceito, ganchos, modelo_blocos, status, gancho_escolhido
    into r
  from public.ugc_roteiros
  where id = p_id;

  if not found or p_token is null or r.share_token is distinct from p_token then
    return jsonb_build_object('ok', false, 'error', 'link inválido');
  end if;
  if r.share_expira_em is not null and r.share_expira_em < now() then
    return jsonb_build_object('ok', false, 'error', 'link expirado');
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'ordem', c.ordem, 'fala', c.fala, 'o_que_fazer', c.o_que_fazer,
           'tipo_cena', c.tipo_cena, 'descricao_cena', c.descricao_cena, 'faixa_tempo', c.faixa_tempo,
           'funcao_cena', c.funcao_cena, 'referencias_imagens', c.referencias_imagens,
           'enquadramento', c.enquadramento, 'broll', c.broll, 'texto_tela', c.texto_tela,
           'status_marca', c.status_marca
         ) order by c.ordem), '[]'::jsonb)
    into v_cenas
  from public.ugc_roteiro_cenas c
  where c.roteiro_id = p_id;

  select coalesce(jsonb_agg(jsonb_build_object(
           'cena_id', x.cena_id, 'tipo', x.tipo, 'texto', x.texto, 'autor', x.autor, 'created_at', x.created_at
         ) order by x.created_at), '[]'::jsonb)
    into v_respostas
  from public.ugc_roteiro_respostas x
  where x.roteiro_id = p_id;

  -- nome e @ da criadora, do que está cadastrado no portfólio
  begin
    select jsonb_build_object(
             'nome', (select nullif(trim(texto_pt), '') from public.portfolio_itens where tipo = 'texto' and categoria = 'nome' order by created_at desc limit 1),
             'instagram', (select nullif(trim(texto_pt), '') from public.portfolio_itens where tipo = 'contato' and categoria = 'instagram' order by created_at desc limit 1)
           )
      into v_criadora;
  exception when others then
    v_criadora := '{}'::jsonb;
  end;

  -- registra que a marca abriu o link (se falhar, a ficha abre do mesmo jeito)
  begin
    insert into public.ugc_roteiro_visualizacoes (roteiro_id) values (p_id);
  exception when others then
    null;
  end;

  return jsonb_build_object(
    'ok', true,
    'roteiro', jsonb_build_object(
      'marca', r.marca, 'produto', r.produto, 'campanha', r.campanha,
      'tipo_conteudo', r.tipo_conteudo, 'duracao_prevista', r.duracao_prevista,
      'conteudo', r.conteudo, 'marca_cor', r.marca_cor,
      'moodboard_imagens', r.moodboard_imagens, 'cores', r.cores, 'conceito', r.conceito,
      'direcao_cenario', r.direcao_cenario, 'direcao_luz', r.direcao_luz,
      'direcao_figurino', r.direcao_figurino, 'direcao_edicao', r.direcao_edicao,
      'formato_video', r.formato_video, 'formatos', to_jsonb(r.formatos), 'tags_conceito', r.tags_conceito,
      'ganchos', to_jsonb(r.ganchos), 'gancho_escolhido', r.gancho_escolhido,
      'modelo_blocos', r.modelo_blocos, 'status', r.status
    ),
    'cenas', v_cenas,
    'respostas', v_respostas,
    'respostas_ativas', (r.modelo_blocos and r.status is distinct from 'Entregue'),
    'criadora', v_criadora
  );
end;
$$;

-- Respostas da marca: escolher gancho, aprovar/desfazer aprovação de cena,
-- comentar ou sugerir texto numa cena. Só mexe nesse roteiro e só enquanto
-- ele estiver em blocos e não estiver "Entregue".
create or replace function public.roteiro_responder(
  p_id uuid,
  p_token uuid,
  p_tipo text,
  p_cena_id uuid default null,
  p_gancho int default null,
  p_texto text default null,
  p_autor text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_cena record;
  v_situacao text;
  v_texto text := trim(coalesce(p_texto, ''));
  v_autor text := nullif(left(trim(coalesce(p_autor, '')), 100), '');
  v_resposta jsonb;
  v_novo text;
  v_qtd int;
begin
  if p_tipo is null or p_tipo not in ('gancho', 'aprovar', 'desaprovar', 'comentario', 'sugestao') then
    return jsonb_build_object('ok', false, 'error', 'pedido inválido');
  end if;

  select share_token, share_expira_em, modelo_blocos, ganchos, gancho_escolhido, status
    into r
  from public.ugc_roteiros
  where id = p_id
  for update;

  if not found or p_token is null or r.share_token is distinct from p_token then
    return jsonb_build_object('ok', false, 'error', 'link inválido');
  end if;
  if r.share_expira_em is not null and r.share_expira_em < now() then
    return jsonb_build_object('ok', false, 'error', 'link expirado');
  end if;
  if not coalesce(r.modelo_blocos, false) or r.status = 'Entregue' then
    return jsonb_build_object('ok', false, 'error', 'este roteiro não recebe mais respostas');
  end if;

  if p_tipo = 'gancho' then
    if p_gancho is not null and not (p_gancho between 0 and 2 and coalesce(trim(r.ganchos[p_gancho + 1]), '') <> '') then
      return jsonb_build_object('ok', false, 'error', 'gancho inválido');
    end if;
    update public.ugc_roteiros set gancho_escolhido = p_gancho where id = p_id;
    if p_gancho is not null and p_gancho is distinct from r.gancho_escolhido then
      perform public.ugc_roteiro_marcar_novidade(p_id, 'gancho');
    end if;
    return jsonb_build_object('ok', true, 'gancho', p_gancho);
  end if;

  select id, status_marca into v_cena
  from public.ugc_roteiro_cenas
  where id = p_cena_id and roteiro_id = p_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'cena não encontrada');
  end if;

  v_situacao := v_cena.status_marca;
  if p_tipo = 'aprovar' then
    v_situacao := 'aprovada';
  elsif p_tipo = 'desaprovar' then
    if v_cena.status_marca = 'aprovada' then v_situacao := null; end if;
  else
    if v_texto = '' then
      return jsonb_build_object('ok', false, 'error', 'mensagem vazia');
    end if;
    if char_length(v_texto) > 2000 then
      return jsonb_build_object('ok', false, 'error', 'mensagem muito longa');
    end if;
    select count(*) into v_qtd from public.ugc_roteiro_respostas where roteiro_id = p_id;
    if v_qtd >= 200 then
      return jsonb_build_object('ok', false, 'error', 'limite de respostas atingido');
    end if;
    insert into public.ugc_roteiro_respostas (roteiro_id, cena_id, tipo, texto, autor)
    values (p_id, p_cena_id, p_tipo, v_texto, v_autor)
    returning jsonb_build_object('cena_id', cena_id, 'tipo', tipo, 'texto', texto, 'autor', autor, 'created_at', created_at)
      into v_resposta;
    v_situacao := 'ajuste';
  end if;

  update public.ugc_roteiro_cenas set status_marca = v_situacao where id = p_cena_id and roteiro_id = p_id;
  v_novo := public.ugc_recalcular_status_roteiro(p_id);

  if v_resposta is not null then
    perform public.ugc_roteiro_marcar_novidade(p_id, 'comentario');
  elsif v_novo = 'Aprovado' and r.status is distinct from 'Aprovado' then
    perform public.ugc_roteiro_marcar_novidade(p_id, 'aprovado');
  end if;

  return jsonb_build_object('ok', true, 'situacao', v_situacao, 'resposta', v_resposta);
end;
$$;

-- Comentário geral no fim da ficha (mesmas regras de escrita).
create or replace function public.roteiro_comentar(p_id uuid, p_token uuid, p_mensagem text, p_autor text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_msg text := trim(coalesce(p_mensagem, ''));
  v_qtd int;
begin
  select share_token, share_expira_em, modelo_blocos, status into r
  from public.ugc_roteiros where id = p_id;

  if not found or p_token is null or r.share_token is distinct from p_token then
    return jsonb_build_object('ok', false, 'error', 'link inválido');
  end if;
  if r.share_expira_em is not null and r.share_expira_em < now() then
    return jsonb_build_object('ok', false, 'error', 'link expirado');
  end if;
  if not coalesce(r.modelo_blocos, false) or r.status = 'Entregue' then
    return jsonb_build_object('ok', false, 'error', 'este roteiro não recebe mais respostas');
  end if;
  if v_msg = '' then
    return jsonb_build_object('ok', false, 'error', 'mensagem vazia');
  end if;
  if char_length(v_msg) > 2000 then
    return jsonb_build_object('ok', false, 'error', 'mensagem muito longa');
  end if;
  select count(*) into v_qtd from public.ugc_roteiro_comentarios where roteiro_id = p_id;
  if v_qtd >= 200 then
    return jsonb_build_object('ok', false, 'error', 'limite de comentários atingido');
  end if;

  insert into public.ugc_roteiro_comentarios (roteiro_id, autor, mensagem)
  values (p_id, nullif(left(trim(coalesce(p_autor, '')), 100), ''), v_msg);
  perform public.ugc_roteiro_marcar_novidade(p_id, 'comentario');
  return jsonb_build_object('ok', true);
end;
$$;

revoke execute on function public.roteiro_publico(uuid, uuid) from public;
revoke execute on function public.roteiro_responder(uuid, uuid, text, uuid, int, text, text) from public;
revoke execute on function public.roteiro_comentar(uuid, uuid, text, text) from public;
grant execute on function public.roteiro_publico(uuid, uuid) to anon, authenticated;
grant execute on function public.roteiro_responder(uuid, uuid, text, uuid, int, text, text) to anon, authenticated;
grant execute on function public.roteiro_comentar(uuid, uuid, text, text) to anon, authenticated;

-- --------------------------------------------------------------------------
-- 7. Abordagens e base de contatos
-- --------------------------------------------------------------------------
alter table public.ugc_contato_abordagens
  add column if not exists enviada_em timestamptz,
  add column if not exists respondida_em timestamptz,
  add column if not exists followup_em timestamptz,
  add column if not exists encerrada_em timestamptz;

alter table public.ugc_base_contatos drop constraint if exists ugc_base_contatos_situacao_check;
alter table public.ugc_base_contatos
  add constraint ugc_base_contatos_situacao_check
  check (situacao in ('Lead', 'Abordagem enviada', 'Conversando', 'Cliente', 'Parada', 'Marca futura')) not valid;

-- --------------------------------------------------------------------------
-- 8. Pasta privada de arquivos (contratos e briefings das campanhas)
-- --------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('ugc-arquivos', 'ugc-arquivos', false)
on conflict (id) do nothing;

drop policy if exists "Painel: ler arquivos UGC" on storage.objects;
drop policy if exists "Painel: enviar arquivos UGC" on storage.objects;
drop policy if exists "Painel: alterar arquivos UGC" on storage.objects;
drop policy if exists "Painel: apagar arquivos UGC" on storage.objects;
create policy "Painel: ler arquivos UGC"
  on storage.objects for select to authenticated using (bucket_id = 'ugc-arquivos' and public.is_owner());
create policy "Painel: enviar arquivos UGC"
  on storage.objects for insert to authenticated with check (bucket_id = 'ugc-arquivos' and public.is_owner());
create policy "Painel: alterar arquivos UGC"
  on storage.objects for update to authenticated using (bucket_id = 'ugc-arquivos' and public.is_owner()) with check (bucket_id = 'ugc-arquivos' and public.is_owner());
create policy "Painel: apagar arquivos UGC"
  on storage.objects for delete to authenticated using (bucket_id = 'ugc-arquivos' and public.is_owner());

commit;

-- pede para a API reconhecer as tabelas e funções novas na hora
notify pgrst, 'reload schema';
