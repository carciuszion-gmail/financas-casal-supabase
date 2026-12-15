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
