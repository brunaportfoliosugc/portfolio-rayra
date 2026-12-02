-- ==========================================================================
-- liberar-login.sql — libera mais um login como dono do painel da Rayra,
-- sem tirar o acesso de quem já é dono.
--
-- Como usar:
--   1. Troque o e-mail entre aspas na linha "v_email" pelo e-mail que você
--      usa para entrar no painel.
--   2. Supabase > SQL Editor > New query > cole tudo > Run.
-- Pode rodar mais de uma vez. Não apaga dados.
-- ==========================================================================

do $$
declare
  v_email text := 'COLOQUE_AQUI_O_EMAIL_DO_LOGIN';
  v_novo uuid;
  v_def text;
  v_donos uuid[];
begin
  select id into v_novo from auth.users where lower(email) = lower(trim(v_email));
  if v_novo is null then
    raise exception 'Não achei o e-mail % nos logins deste projeto (Authentication > Users). Confira e rode de novo.', v_email;
  end if;

  v_def := pg_get_functiondef('public.is_owner()'::regprocedure);

  -- donos que já estão na regra (e existem como login), mais o novo
  select coalesce(array_agg(distinct u.id), '{}')
    into v_donos
  from regexp_matches(v_def, '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})', 'g') as m(x)
  join auth.users u on u.id = m.x[1]::uuid;

  if not (v_novo = any (v_donos)) then
    v_donos := v_donos || v_novo;
  end if;

  execute format(
    'create or replace function public.is_owner() returns boolean language sql stable as %L',
    format('select auth.uid() = any (%L::uuid[])', v_donos)
  );
end $$;

notify pgrst, 'reload schema';

-- Conferência: quem pode usar o painel
select coalesce(u.email, '(sem e-mail)') as login,
       case when pg_get_functiondef('public.is_owner()'::regprocedure) ilike '%' || u.id::text || '%' then 'SIM' else 'não' end as dono_do_painel
from auth.users u
order by u.created_at;
