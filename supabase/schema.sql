begin;

create table if not exists public.smartkitchen_households (
  id uuid primary key default gen_random_uuid(),
  revision bigint not null default 0 check (revision >= 0),
  snapshot jsonb,
  constraint smartkitchen_snapshot_format check (
    snapshot is null or (
      jsonb_typeof(snapshot) = 'object'
      and snapshot->>'format' = 'smartkitchen'
      and snapshot->'version' = '1'::jsonb
      and jsonb_typeof(snapshot->'tables') = 'object'
      and octet_length(snapshot::text) <= 33554432
    ) is true
  )
);

create table if not exists public.smartkitchen_members (
  household_id uuid not null references public.smartkitchen_households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (household_id, user_id)
);
create index if not exists smartkitchen_user_lookup on public.smartkitchen_members (user_id);

alter table public.smartkitchen_households enable row level security;
alter table public.smartkitchen_members enable row level security;

revoke all on public.smartkitchen_households from public, anon, authenticated;
revoke all on public.smartkitchen_members from public, anon, authenticated;
grant select on public.smartkitchen_households, public.smartkitchen_members to authenticated;
grant update (revision, snapshot) on public.smartkitchen_households to authenticated;

drop policy if exists smartkitchen_own_membership on public.smartkitchen_members;
create policy smartkitchen_own_membership on public.smartkitchen_members
for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists smartkitchen_read_household on public.smartkitchen_households;
create policy smartkitchen_read_household on public.smartkitchen_households
for select to authenticated
using (exists (
  select 1 from public.smartkitchen_members m
  where m.household_id = smartkitchen_households.id and m.user_id = (select auth.uid())
));

drop policy if exists smartkitchen_update_household on public.smartkitchen_households;
create policy smartkitchen_update_household on public.smartkitchen_households
for update to authenticated
using (exists (
  select 1 from public.smartkitchen_members m
  where m.household_id = smartkitchen_households.id and m.user_id = (select auth.uid())
))
with check (exists (
  select 1 from public.smartkitchen_members m
  where m.household_id = smartkitchen_households.id and m.user_id = (select auth.uid())
));

create or replace function public.smartkitchen_next_revision()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.revision <> old.revision + 1 then
    raise exception 'A SmartKitchen update must advance the revision by one';
  end if;
  return new;
end;
$$;
revoke execute on function public.smartkitchen_next_revision() from public, anon, authenticated;

drop trigger if exists smartkitchen_check_revision on public.smartkitchen_households;
create trigger smartkitchen_check_revision
before update on public.smartkitchen_households
for each row execute function public.smartkitchen_next_revision();

commit;
