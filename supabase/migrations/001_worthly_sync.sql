-- Worthly Optional Cloud Sync Schema (PostgreSQL / Supabase)
-- Matches the 2-endpoint Pull/Push LWW + Tombstone contract in docs/04-TECH-ARCHITECTURE.md

create sequence if not exists public.worthly_sync_seq;

create table if not exists public.worthly_sync_entities (
  user_id uuid not null references auth.users (id) on delete cascade,
  entity_type text not null check (entity_type in ('recurring_rules', 'wishlist_items', 'transactions')),
  entity_id text not null,
  operation text not null check (operation in ('upsert', 'delete')),
  payload jsonb not null,
  client_updated_at bigint not null,
  server_seq bigint not null default nextval('public.worthly_sync_seq'),
  updated_at timestamptz not null default now(),
  primary key (user_id, entity_type, entity_id)
);

create index if not exists idx_worthly_sync_user_seq
  on public.worthly_sync_entities (user_id, server_seq asc);

create table if not exists public.worthly_sync_batches (
  user_id uuid not null references auth.users (id) on delete cascade,
  client_batch_id text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, client_batch_id)
);

alter table public.worthly_sync_entities enable row level security;
alter table public.worthly_sync_batches enable row level security;

create policy "Users manage own sync entities"
  on public.worthly_sync_entities
  for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users manage own sync batches"
  on public.worthly_sync_batches
  for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
