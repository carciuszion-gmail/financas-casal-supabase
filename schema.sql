-- Finanças do Casal — schema Supabase (Postgres)
-- Rodar no SQL Editor do projeto Supabase.

create table public.casais (
  id uuid primary key default gen_random_uuid(),
  nome text,
  criado_em timestamptz default now()
);

create table public.membros (
  id uuid primary key default gen_random_uuid(),
  casal_id uuid not null references public.casais(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  nome text not null,
  email text,
  cor text default '#2563eb',
  divisao_pct numeric not null default 50,
  fechamento_dia int,
  vencimento_dia int,
  ordem int,
  codigo_convite text,
  criado_em timestamptz default now()
);

create table public.configuracoes (
  casal_id uuid primary key references public.casais(id) on delete cascade,
  orcamento_mensal numeric default 20000
);

create table public.categorias (
  id uuid primary key default gen_random_uuid(),
  casal_id uuid not null references public.casais(id) on delete cascade,
  nome text not null,
  unique (casal_id, nome)
);

create table public.lancamentos (
  id uuid primary key default gen_random_uuid(),
  casal_id uuid not null references public.casais(id) on delete cascade,
  membro_id uuid references public.membros(id) on delete set null,
  data date not null,
  tipo text not null check (tipo in ('entrada','saida','acerto')),
  descricao text not null,
  parcela text,
  valor numeric not null,
  categoria text,
  escopo text not null default 'casal' check (escopo in ('casal','individual')),
  divisao_pct numeric not null default 50,
  forma_pagamento text,
  data_compra date,
  criado_em timestamptz default now()
);

create index lancamentos_casal_data on public.lancamentos (casal_id, data);

-- Segurança por linha: cada usuário só acessa o próprio casal
alter table public.casais enable row level security;
alter table public.membros enable row level security;
alter table public.configuracoes enable row level security;
alter table public.categorias enable row level security;
alter table public.lancamentos enable row level security;

create or replace function public.meu_casal()
returns uuid language sql security definer stable as $$
  select casal_id from public.membros where user_id = auth.uid() limit 1
$$;

create policy "meu casal" on public.casais
  for all using (id = public.meu_casal()) with check (id = public.meu_casal());
create policy "membros do meu casal" on public.membros
  for all using (casal_id = public.meu_casal()) with check (casal_id = public.meu_casal());
create policy "config do meu casal" on public.configuracoes
  for all using (casal_id = public.meu_casal()) with check (casal_id = public.meu_casal());
create policy "categorias do meu casal" on public.categorias
  for all using (casal_id = public.meu_casal()) with check (casal_id = public.meu_casal());
create policy "lancamentos do meu casal" on public.lancamentos
  for all using (casal_id = public.meu_casal()) with check (casal_id = public.meu_casal());

-- Notificações internas entre os membros do casal
create or replace function public.meu_membro()
returns uuid language sql security definer stable
set search_path = public as $$
  select id from public.membros where user_id = auth.uid() limit 1
$$;

create table if not exists public.notificacoes (
  id uuid primary key default gen_random_uuid(),
  casal_id uuid not null references public.casais(id) on delete cascade,
  destinatario_membro_id uuid not null references public.membros(id) on delete cascade,
  autor_membro_id uuid references public.membros(id) on delete set null,
  tipo text not null check (tipo in ('novo_lancamento','alteracao_lancamento','exclusao_lancamento','alteracao_configuracao')),
  titulo text not null,
  corpo text not null,
  dados jsonb not null default '{}'::jsonb,
  lida boolean not null default false,
  criado_em timestamptz not null default now()
);

-- Mantém a constraint de tipo atualizada em bases já criadas
alter table public.notificacoes drop constraint if exists notificacoes_tipo_check;
alter table public.notificacoes add constraint notificacoes_tipo_check
  check (tipo in ('novo_lancamento','alteracao_lancamento','exclusao_lancamento','alteracao_configuracao'));

create index if not exists notificacoes_destinatario_criado
  on public.notificacoes (destinatario_membro_id, criado_em desc);
create index if not exists notificacoes_casal_criado
  on public.notificacoes (casal_id, criado_em desc);

alter table public.notificacoes enable row level security;

revoke all on public.notificacoes from anon, authenticated;
grant select, insert on public.notificacoes to authenticated;
grant update (lida) on public.notificacoes to authenticated;

drop policy if exists "ler minhas notificacoes" on public.notificacoes;
create policy "ler minhas notificacoes" on public.notificacoes
  for select using (destinatario_membro_id = public.meu_membro());

drop policy if exists "criar notificacao para o outro membro" on public.notificacoes;
create policy "criar notificacao para o outro membro" on public.notificacoes
  for insert with check (
    casal_id = public.meu_casal()
    and autor_membro_id = public.meu_membro()
    and destinatario_membro_id <> public.meu_membro()
    and exists (
      select 1 from public.membros m
      where m.id = destinatario_membro_id
        and m.casal_id = notificacoes.casal_id
        and m.user_id is not null
    )
  );

drop policy if exists "marcar minhas notificacoes como lidas" on public.notificacoes;
create policy "marcar minhas notificacoes como lidas" on public.notificacoes
  for update using (destinatario_membro_id = public.meu_membro())
  with check (destinatario_membro_id = public.meu_membro());

-- Pronto para Realtime/push futuro; a interface atual também consulta por REST.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'notificacoes'
     ) then
    alter publication supabase_realtime add table public.notificacoes;
  end if;
end $$;

-- Push FCM: dispositivos, trava anti-reenvio e trigger pg_net -> edge function
create extension if not exists pg_net;

create table if not exists public.dispositivos_push (
  id uuid primary key default gen_random_uuid(),
  membro_id uuid not null references public.membros(id) on delete cascade,
  token text not null unique,
  plataforma text not null default 'android',
  atualizado_em timestamptz not null default now()
);
create index if not exists dispositivos_push_membro on public.dispositivos_push (membro_id);
alter table public.dispositivos_push enable row level security;
revoke all on public.dispositivos_push from anon, authenticated;
grant select, insert, update, delete on public.dispositivos_push to authenticated;
drop policy if exists "meus dispositivos push" on public.dispositivos_push;
create policy "meus dispositivos push" on public.dispositivos_push
  for all using (membro_id = public.meu_membro())
  with check (membro_id = public.meu_membro());

alter table public.notificacoes add column if not exists push_enviado_em timestamptz;

create or replace function public.disparar_push_notificacao()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform net.http_post(
    url := 'https://jkvgtyligybzzfkptfoo.supabase.co/functions/v1/notificar-push-financas',
    headers := jsonb_build_object(
      'Content-Type','application/json',
      'apikey','eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imprdmd0eWxpZ3lienpma3B0Zm9vIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTczNTA2MjUsImV4cCI6MjExMjkyNjYyNX0.DC_gwPCzb0b2plaKHLoVryWGhAU8WLndkBw_zxsnoOM',
      'Authorization','Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imprdmd0eWxpZ3lienpma3B0Zm9vIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTczNTA2MjUsImV4cCI6MjExMjkyNjYyNX0.DC_gwPCzb0b2plaKHLoVryWGhAU8WLndkBw_zxsnoOM'),
    body := jsonb_build_object('notificacao_id', new.id),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new;
end $$;

drop trigger if exists trg_push_notificacao on public.notificacoes;
create trigger trg_push_notificacao
  after insert on public.notificacoes
  for each row execute function public.disparar_push_notificacao();

-- Registro de token push: security definer para o token do aparelho passar
-- para o membro logado mesmo se já estava ligado a outra conta no mesmo
-- aparelho (o upsert direto esbarrava na policy de dispositivos_push).
create or replace function public.registrar_dispositivo_push(p_token text)
returns void language plpgsql security definer set search_path = public as $$
declare v_membro uuid := public.meu_membro();
begin
  if v_membro is null then
    raise exception 'sem membro para o usuário logado';
  end if;
  if p_token is null or length(trim(p_token)) = 0 then
    raise exception 'token vazio';
  end if;
  insert into public.dispositivos_push (membro_id, token, plataforma, atualizado_em)
  values (v_membro, p_token, 'android', now())
  on conflict (token) do update
    set membro_id = excluded.membro_id,
        plataforma = excluded.plataforma,
        atualizado_em = now();
end $$;
revoke all on function public.registrar_dispositivo_push(text) from public, anon;
grant execute on function public.registrar_dispositivo_push(text) to authenticated;
