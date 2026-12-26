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
-- Desfazer o vínculo + data de entrada do convidado
alter table public.membros add column if not exists entrou_em date;

create or replace function public.aceitar_convite(p_email text, p_codigo text)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.membros
     set user_id = auth.uid(), entrou_em = coalesce(entrou_em, current_date)
   where lower(email) = lower(p_email) and codigo_convite = p_codigo and user_id is null;
  get diagnostics n = row_count;
  return n > 0;
end $$;

-- Convidado só vê lançamentos da data que entrou pra frente (entrou_em nulo = desde sempre)
drop policy if exists "lancamentos do meu casal" on public.lancamentos;
create policy "lancamentos do meu casal" on public.lancamentos
  for all
  using (casal_id = public.meu_casal()
         and data >= coalesce((select entrou_em from public.membros where user_id = auth.uid() limit 1), date '-infinity'))
  with check (casal_id = public.meu_casal()
         and data >= coalesce((select entrou_em from public.membros where user_id = auth.uid() limit 1), date '-infinity'));

alter table public.notificacoes drop constraint if exists notificacoes_tipo_check;
alter table public.notificacoes add constraint notificacoes_tipo_check
  check (tipo in ('novo_lancamento','alteracao_lancamento','exclusao_lancamento','alteracao_configuracao','separacao'));

-- Saldo do acerto do casal logado (positivo: participante 2 deve ao 1)
create or replace function public.saldo_acerto_casal()
returns numeric language plpgsql security definer stable set search_path = public as $$
declare v_casal uuid := public.meu_casal(); v_a uuid; v_saldo numeric;
begin
  if v_casal is null then return 0; end if;
  select id into v_a from public.membros where casal_id = v_casal order by ordem nulls last, criado_em limit 1;
  select coalesce(sum(case
      when tipo = 'acerto' then case when membro_id = v_a then valor else -valor end
      when tipo <> 'entrada' and escopo = 'casal' then
        case when membro_id = v_a then valor * (1 - divisao_pct/100) else -valor * divisao_pct/100 end
      else 0 end), 0)
    into v_saldo from public.lancamentos where casal_id = v_casal;
  return v_saldo;
end $$;
revoke all on function public.saldo_acerto_casal() from public, anon;
grant execute on function public.saldo_acerto_casal() to authenticated;

create or replace function public.desfazer_vinculo()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  eu public.membros; outro public.membros;
  v_novo_casal uuid; eu_novo uuid; outro_ph uuid;
  v_saldo numeric; v_texto_saldo text; v_data text := to_char(current_date, 'DD/MM/YYYY');
  eu_era_b boolean;
begin
  select * into eu from public.membros where user_id = auth.uid() limit 1;
  if eu.id is null then raise exception 'sem membro para o usuário logado'; end if;
  select * into outro from public.membros
   where casal_id = eu.casal_id and id <> eu.id and user_id is not null
   order by ordem nulls last, criado_em limit 1;
  if outro.id is null then raise exception 'não há outro participante com conta neste casal'; end if;
  perform 1 from public.casais where id = eu.casal_id for update;
  eu_era_b := (select id from public.membros where casal_id = eu.casal_id
                order by ordem nulls last, criado_em limit 1) <> eu.id;
  v_saldo := public.saldo_acerto_casal();
  if abs(v_saldo) < 0.005 then
    v_texto_saldo := 'Vocês estavam quites, sem diferença pendente.';
  elsif v_saldo > 0 then
    v_texto_saldo := (select nome from public.membros where casal_id = eu.casal_id order by ordem nulls last, criado_em offset 1 limit 1)
      || ' devia R$ ' || replace(to_char(abs(v_saldo), 'FM999G999G990D00'), '.', ',')
      || ' para ' || (select nome from public.membros where casal_id = eu.casal_id order by ordem nulls last, criado_em limit 1)
      || ' e essa diferença ficou sem acerto.';
  else
    v_texto_saldo := (select nome from public.membros where casal_id = eu.casal_id order by ordem nulls last, criado_em limit 1)
      || ' devia R$ ' || replace(to_char(abs(v_saldo), 'FM999G999G990D00'), '.', ',')
      || ' para ' || (select nome from public.membros where casal_id = eu.casal_id order by ordem nulls last, criado_em offset 1 limit 1)
      || ' e essa diferença ficou sem acerto.';
  end if;

  -- Novo casal de quem sai, com cópia do histórico
  insert into public.casais (nome) values (eu.nome) returning id into v_novo_casal;
  insert into public.configuracoes (casal_id, orcamento_mensal)
    select v_novo_casal, orcamento_mensal from public.configuracoes where casal_id = eu.casal_id
    on conflict (casal_id) do nothing;
  insert into public.categorias (casal_id, nome)
    select v_novo_casal, nome from public.categorias where casal_id = eu.casal_id
    on conflict (casal_id, nome) do nothing;
  insert into public.membros (casal_id, user_id, nome, email, cor, divisao_pct, fechamento_dia, vencimento_dia, ordem, entrou_em)
    values (v_novo_casal, eu.user_id, eu.nome, eu.email, eu.cor, eu.divisao_pct, eu.fechamento_dia, eu.vencimento_dia, 1, null)
    returning id into eu_novo;
  insert into public.membros (casal_id, user_id, nome, email, cor, divisao_pct, fechamento_dia, vencimento_dia, ordem, entrou_em)
    values (v_novo_casal, null, outro.nome, null, outro.cor, outro.divisao_pct, outro.fechamento_dia, outro.vencimento_dia, 2, null)
    returning id into outro_ph;
  insert into public.lancamentos (casal_id, membro_id, data, tipo, descricao, parcela, valor, categoria, escopo, divisao_pct, forma_pagamento, data_compra, criado_em)
    select v_novo_casal,
           case when membro_id = eu.id then eu_novo when membro_id = outro.id then outro_ph else null end,
           data, tipo, descricao, parcela, valor, categoria, escopo,
           case when eu_era_b then 100 - divisao_pct else divisao_pct end,
           forma_pagamento, data_compra, criado_em
      from public.lancamentos where casal_id = eu.casal_id;
  update public.dispositivos_push set membro_id = eu_novo where membro_id = eu.id;

  -- Notifica quem fica (push + sino pelo trigger existente)
  insert into public.notificacoes (casal_id, destinatario_membro_id, autor_membro_id, tipo, titulo, corpo, dados)
  values (eu.casal_id, outro.id, eu.id, 'separacao', 'Separação das contas',
    eu.nome || ' desfez o vínculo em ' || v_data || '. A partir dessa data as contas estão separadas: '
    || 'você não verá os próximos lançamentos de ' || eu.nome || ' e ' || eu.nome
    || ' não verá os seus. O histórico até aqui foi copiado para os dois. ' || v_texto_saldo,
    jsonb_build_object('deep_link','financasdocasal://notificacoes','data',current_date,'saldo',v_saldo));

  -- Casal atual: quem fica vira participante 1; quem saiu vira espaço do participante 2
  if not eu_era_b then
    update public.lancamentos set divisao_pct = 100 - divisao_pct where casal_id = eu.casal_id;
  end if;
  update public.membros set ordem = 1 where id = outro.id;
  update public.membros set user_id = null, email = null, codigo_convite = null, ordem = 2, entrou_em = null
   where id = eu.id;
  update public.casais set nome = outro.nome where id = eu.casal_id;

  return jsonb_build_object('novo_casal', v_novo_casal, 'saldo', v_saldo, 'data', current_date);
end $$;
revoke all on function public.desfazer_vinculo() from public, anon;
grant execute on function public.desfazer_vinculo() to authenticated;
-- Life Management: Gestão de Planos (metas do ano + tarefas)
create table if not exists public.metas (
  id uuid primary key default gen_random_uuid(),
  casal_id uuid not null references public.casais(id) on delete cascade,
  ano int not null,
  titulo text not null,
  criado_por_membro_id uuid references public.membros(id) on delete set null,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index if not exists metas_casal_ano on public.metas (casal_id, ano);

create table if not exists public.tarefas (
  id uuid primary key default gen_random_uuid(),
  casal_id uuid not null references public.casais(id) on delete cascade,
  meta_id uuid not null references public.metas(id) on delete cascade,
  descricao text not null,
  responsavel_membro_id uuid references public.membros(id) on delete set null,
  data_inicio date,
  data_conclusao date,
  concluida boolean not null default false,
  concluida_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  check (data_inicio is null or data_conclusao is null or data_conclusao >= data_inicio)
);
create index if not exists tarefas_meta on public.tarefas (meta_id);
create index if not exists tarefas_casal on public.tarefas (casal_id);

alter table public.metas enable row level security;
alter table public.tarefas enable row level security;
revoke all on public.metas, public.tarefas from anon, authenticated;
grant select, insert, update, delete on public.metas, public.tarefas to authenticated;

drop policy if exists "metas do meu casal" on public.metas;
create policy "metas do meu casal" on public.metas
  for all using (casal_id = public.meu_casal())
  with check (casal_id = public.meu_casal());

drop policy if exists "tarefas do meu casal" on public.tarefas;
create policy "tarefas do meu casal" on public.tarefas
  for all using (casal_id = public.meu_casal()
                 and exists (select 1 from public.metas m
                              where m.id = tarefas.meta_id and m.casal_id = tarefas.casal_id))
  with check (casal_id = public.meu_casal()
              and exists (select 1 from public.metas m
                           where m.id = tarefas.meta_id and m.casal_id = tarefas.casal_id));

-- Notificações de planos ao parceiro (mesmo sino/push)
alter table public.notificacoes drop constraint if exists notificacoes_tipo_check;
alter table public.notificacoes add constraint notificacoes_tipo_check
  check (tipo in ('novo_lancamento','alteracao_lancamento','exclusao_lancamento',
                  'alteracao_configuracao','separacao','plano'));

-- desfazer_vinculo() tambem copia metas/tarefas para o novo casal de quem sai
-- (mapa temporario de ids de metas; responsavel remapeado eu/outro).

-- Ajustes Planos (26/12/2026): escopo individual/do casal, dono e área da meta.
-- Metas antigas ficam 'casal' sem área. Área é texto livre (criável no app:
-- Pessoal, Saúde, Educação, Espiritual + outras). Já aplicado no Supabase.
alter table public.metas add column if not exists escopo text not null default 'casal';
alter table public.metas add column if not exists dono_membro_id uuid references public.membros(id) on delete set null;
alter table public.metas add column if not exists area text;
alter table public.metas drop constraint if exists metas_escopo_check;
alter table public.metas add constraint metas_escopo_check check (escopo in ('individual','casal'));
alter table public.metas drop constraint if exists metas_individual_dono_check;
alter table public.metas add constraint metas_individual_dono_check
  check (escopo = 'casal' or dono_membro_id is not null);
create index if not exists metas_casal_area on public.metas (casal_id, area);
-- desfazer_vinculo(): a cópia de metas também leva escopo/área e remapeia
-- dono_membro_id (eu -> eu_novo, outro -> outro_ph; individual sem dono -> eu_novo).
