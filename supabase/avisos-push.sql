-- Avisos no celular do painel. Rodar no SQL Editor do Supabase, o arquivo inteiro.
-- Pode rodar de novo sem problema. Não apaga dados.
-- Antes ou depois deste, rodar também o arquivo das chaves (não fica no repositório).

create extension if not exists pg_cron;
create extension if not exists pg_net;

create table if not exists public.painel_push_assinaturas (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  aparelho text
);

create table if not exists public.painel_avisos (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  chave text not null,
  titulo text not null,
  corpo text,
  quando timestamptz not null,
  ativo boolean not null default true,
  enviado_em timestamptz
);
alter table public.painel_avisos add column if not exists corpo text;
create unique index if not exists painel_avisos_chave_idx on public.painel_avisos (chave);

alter table public.painel_push_assinaturas enable row level security;
alter table public.painel_avisos enable row level security;

drop policy if exists "Painel: assinaturas push" on public.painel_push_assinaturas;
create policy "Painel: assinaturas push" on public.painel_push_assinaturas
  for all to authenticated using (public.is_owner()) with check (public.is_owner());
drop policy if exists "Painel: avisos" on public.painel_avisos;
create policy "Painel: avisos" on public.painel_avisos
  for all to authenticated using (public.is_owner()) with check (public.is_owner());

grant select, insert, update, delete on public.painel_push_assinaturas, public.painel_avisos to authenticated, service_role;

-- A função lê as chaves guardadas no cofre (Vault). Só o servidor pode chamar.
create or replace function public.push_segredos()
returns json language sql security definer set search_path = '' as $$
  select json_object_agg(name, decrypted_secret) from vault.decrypted_secrets
  where name in ('push_vapid_publica', 'push_vapid_privada', 'push_cron_secret');
$$;
revoke all on function public.push_segredos() from public, anon, authenticated;
grant execute on function public.push_segredos() to service_role;

-- Mensagem nova no formulário do portfólio vira um aviso na hora.
create or replace function public.painel_aviso_de_mensagem()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.painel_avisos (chave, titulo, corpo, quando)
  values ('mensagem:' || gen_random_uuid(), 'Nova mensagem no portfólio', left(new.name, 120), now());
  return new;
exception when others then
  return new; -- o aviso nunca pode impedir a mensagem de ser salva
end $$;
drop trigger if exists painel_aviso_de_mensagem on public.portfolio_leads;
create trigger painel_aviso_de_mensagem after insert on public.portfolio_leads
  for each row execute function public.painel_aviso_de_mensagem();

-- O relógio: a cada minuto pergunta à função se tem aviso vencendo.
do $$ begin
  if exists (select 1 from cron.job where jobname = 'push-avisos-periodico') then
    perform cron.unschedule('push-avisos-periodico');
  end if;
end $$;
select cron.schedule('push-avisos-periodico', '* * * * *', $$
  select net.http_post(
    url := 'https://ayhgsfccyxkxklkiqloz.supabase.co/functions/v1/push-avisos',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'push_cron_secret'),
      'Content-Type', 'application/json'),
    body := '{}'::jsonb);
$$);
