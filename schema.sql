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
  tipo text not null check (tipo in ('novo_lancamento','alteracao_lancamento','alteracao_configuracao')),
  titulo text not null,
  corpo text not null,
  dados jsonb not null default '{}'::jsonb,
  lida boolean not null default false,
  criado_em timestamptz not null default now()
);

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
