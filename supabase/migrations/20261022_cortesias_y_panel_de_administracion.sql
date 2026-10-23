-- Las cortesías, apuntadas, y lo que necesita el panel de administración
-- (tamio.church/admin, función `admin-tamio`) · 22-oct-2026.
--
-- **Por qué una tabla aparte y no un estado nuevo.** Una cortesía PARA SIEMPRE
-- sigue siendo lo de siempre: `iglesias.sub_estado = 'cortesia'` sin fecha. Una
-- cortesía POR UN TIEMPO se escribe como `activa` hasta esa fecha, porque la
-- app (`ConfiguracionIglesia.vigencia`) y el servidor (`iglesia_en_solo_lectura`)
-- ya saben qué hacer cuando vence: diez días de gracia y luego solo lectura.
-- Con `cortesia` la fecha se ignora en los dos sitios, y cambiar eso pedía una
-- versión nueva de la app. Lo que se pierde así es saber, mirando `iglesias`,
-- que esa iglesia no paga: eso es lo que guarda esta tabla, con la nota de por
-- qué se dio.
--
-- Solo la lee y la escribe el servidor (`service_role`): sin políticas.

create table if not exists public.cortesias (
  church_id uuid primary key references public.iglesias(id) on delete cascade,
  hasta     date,                               -- null = para siempre
  nota      text not null default '',
  dada_por  text not null default '',
  dada_en   timestamptz not null default now()
);

alter table public.cortesias enable row level security;
revoke all on public.cortesias from anon, authenticated;

-- Las tres que ya estaban en cortesía antes del panel, para que salgan como
-- tales y no como «sin apuntar».
insert into public.cortesias (church_id, hasta, nota, dada_por)
select id, null, 'Dada antes del panel', 'sql'
from public.iglesias
where sub_estado = 'cortesia'
on conflict (church_id) do nothing;

-- **Cuánto usa cada iglesia la app**, para el panel: si una cortesía se está
-- aprovechando o se quedó en una cuenta vacía. Solo el servidor la ejecuta:
-- las funciones de `public` se pueden llamar con la clave pública, y esto
-- cuenta datos de todas las iglesias.
create or replace function public.admin_uso_por_iglesia()
returns table (church_id uuid, miembros bigint, movimientos bigint, ultimo_movimiento timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select i.id,
         (select count(*) from public.members m
           where m.church_id = i.id and not m.deleted),
         (select count(*) from public.transactions t
           where t.church_id = i.id and not t.deleted),
         (select max(t.updated_at) from public.transactions t
           where t.church_id = i.id)
  from public.iglesias i
$$;

revoke execute on function public.admin_uso_por_iglesia() from public, anon, authenticated;
grant execute on function public.admin_uso_por_iglesia() to service_role;
