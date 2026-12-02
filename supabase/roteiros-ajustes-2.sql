-- ==========================================================================
-- roteiros-ajustes-2.sql — Painel da Rayra: formatos e nichos próprios +
-- conferência do acesso da dona do painel
--
-- Como usar: Supabase > SQL Editor > New query > cole tudo > Run.
-- Pode rodar mais de uma vez e não apaga dados.
-- No fim aparece uma tabelinha de conferência: mande um print dela.
-- ==========================================================================

begin;

-- --------------------------------------------------------------------------
-- 1. Acesso da dona: o painel só lê/grava quando public.is_owner() é verdade
--    para quem está logado. Se a função aponta para um usuário que não existe
--    e o projeto tem um único login, passa a apontar para esse login.
-- --------------------------------------------------------------------------
do $$
declare
  v_def text;
  v_uid uuid;
  v_qtd int;
  v_unico uuid;
begin
  select count(*) into v_qtd from auth.users;
  begin
    v_def := pg_get_functiondef('public.is_owner()'::regprocedure);
  exception when others then
    v_def := null;
  end;
  v_uid := nullif(substring(coalesce(v_def, '') from '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})'), '')::uuid;

  if v_qtd = 1 and (v_def is null or v_uid is null or not exists (select 1 from auth.users where id = v_uid)) then
    select id into v_unico from auth.users;
    execute format(
      'create or replace function public.is_owner() returns boolean language sql stable as %L',
      format('select auth.uid() = %L::uuid', v_unico)
    );
    raise notice 'is_owner() agora aponta para o único login do projeto.';
  end if;
end $$;

-- --------------------------------------------------------------------------
-- 2. Nichos dos roteiros: lista própria, que a Rayra monta e fica salva
-- --------------------------------------------------------------------------
create table if not exists public.ugc_nichos (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  nome text not null
);
alter table public.ugc_nichos enable row level security;
drop policy if exists "Painel: leitura de nichos" on public.ugc_nichos;
drop policy if exists "Painel: criação de nichos" on public.ugc_nichos;
drop policy if exists "Painel: atualização de nichos" on public.ugc_nichos;
drop policy if exists "Painel: exclusão de nichos" on public.ugc_nichos;
create policy "Painel: leitura de nichos"
  on public.ugc_nichos for select to authenticated using (public.is_owner());
create policy "Painel: criação de nichos"
  on public.ugc_nichos for insert to authenticated with check (public.is_owner());
create policy "Painel: atualização de nichos"
  on public.ugc_nichos for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "Painel: exclusão de nichos"
  on public.ugc_nichos for delete to authenticated using (public.is_owner());

-- começa com os nichos que já estão no portfólio dela (só os que faltam)
insert into public.ugc_nichos (nome)
select distinct on (lower(trim(p.titulo))) trim(p.titulo)
from public.portfolio_itens p
where p.tipo = 'nicho'
  and coalesce(trim(p.titulo), '') <> ''
  and not exists (select 1 from public.ugc_nichos n where lower(n.nome) = lower(trim(p.titulo)));

-- --------------------------------------------------------------------------
-- 3. Formatos de vídeo: garante a tabela, a leitura e a gravação pela dona
-- --------------------------------------------------------------------------
create table if not exists public.ugc_formatos_video (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  nome text not null
);
alter table public.ugc_formatos_video enable row level security;
drop policy if exists "Painel: leitura de formatos de vídeo" on public.ugc_formatos_video;
drop policy if exists "Painel: criação de formatos de vídeo" on public.ugc_formatos_video;
drop policy if exists "Painel: atualização de formatos de vídeo" on public.ugc_formatos_video;
drop policy if exists "Painel: exclusão de formatos de vídeo" on public.ugc_formatos_video;
create policy "Painel: leitura de formatos de vídeo"
  on public.ugc_formatos_video for select to authenticated using (public.is_owner());
create policy "Painel: criação de formatos de vídeo"
  on public.ugc_formatos_video for insert to authenticated with check (public.is_owner());
create policy "Painel: atualização de formatos de vídeo"
  on public.ugc_formatos_video for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "Painel: exclusão de formatos de vídeo"
  on public.ugc_formatos_video for delete to authenticated using (public.is_owner());

grant select, insert, update, delete on public.ugc_nichos to authenticated;
grant select, insert, update, delete on public.ugc_formatos_video to authenticated;

commit;

notify pgrst, 'reload schema';

-- --------------------------------------------------------------------------
-- 4. Conferência (só leitura): mande um print desta tabela
-- --------------------------------------------------------------------------
select 'logins no projeto' as item, count(*)::text as resultado from auth.users
union all
select 'login ' || row_number() over (order by u.created_at),
       coalesce(u.email, '(sem e-mail)') || ' | último acesso: ' || coalesce(to_char(u.last_sign_in_at, 'DD/MM/YYYY HH24:MI'), 'nunca')
       || ' | é a dona do painel? ' || case when pg_get_functiondef('public.is_owner()'::regprocedure) ilike '%' || u.id::text || '%' then 'SIM' else 'não' end
from auth.users u
union all
select 'regra de acesso (is_owner)', regexp_replace(pg_get_functiondef('public.is_owner()'::regprocedure), '\s+', ' ', 'g')
union all
select 'policies em portfolio_itens', coalesce(string_agg(policyname || ' [' || cmd || ']: ' || coalesce(qual, with_check, ''), ' / '), 'nenhuma')
from pg_policies where schemaname = 'public' and tablename = 'portfolio_itens'
union all
select 'policies em ugc_roteiros', coalesce(string_agg(policyname || ' [' || cmd || ']: ' || coalesce(qual, with_check, ''), ' / '), 'nenhuma')
from pg_policies where schemaname = 'public' and tablename = 'ugc_roteiros'
union all
select 'RLS ' || c.relname, case when c.relrowsecurity then 'ligado' else 'DESLIGADO' end
       || ' | policies: ' || coalesce((select string_agg(p.policyname || ' [' || p.cmd || ']', ', ') from pg_policies p where p.schemaname = 'public' and p.tablename = c.relname), 'nenhuma')
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname in ('ugc_formatos_video', 'ugc_nichos')
union all
select 'roteiros salvos', count(*)::text from public.ugc_roteiros
union all
select 'nichos na lista', count(*)::text from public.ugc_nichos
union all
select 'formatos na lista', count(*)::text from public.ugc_formatos_video;
