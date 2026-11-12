-- **La suscripción también se compra en la app** (Iván, 12-nov). Ver
-- `docs/COMPRA-EN-LA-APP.md`.
--
-- Hasta hoy el plan lo escribía un solo sitio, `pago-webhook` (Lemon Squeezy,
-- tamio.church), más lo que se da a mano (cortesías, panel). Ahora hay un
-- segundo cobrador, la App Store, y los dos no se pueden pisar: si una iglesia
-- paga en el web, un aviso de Apple de «venció» no la puede dejar en solo
-- lectura, ni al revés. Para eso hace falta saber **de dónde viene** el plan
-- vigente: `sub_origen`.
--
--   web       → lo escribió `pago-webhook`.
--   apple     → lo escribió `apple-suscripcion`.
--   cortesia  → dado a mano (para siempre o por un tiempo, tabla `cortesias`).
--   null      → sin plan todavía, o de antes de esta migración sin pistas.
--
-- La app lo baja (no lo sube) para no ofrecer la compra a quien ya paga en el
-- web: así nadie paga dos veces.
--
-- `suscripciones_apple` guarda la compra de Apple de cada iglesia: el
-- `original_transaction_id` es lo que une los avisos de Apple (renovación,
-- cancelación, reembolso) con la iglesia. Solo la toca `service_role`.
-- Prueba: `supabase/pruebas/suscripcion_de_apple.sql`.

alter table public.iglesias
  add column if not exists sub_origen text
    check (sub_origen in ('web', 'apple', 'cortesia'));

comment on column public.iglesias.sub_origen is
  'De dónde viene el plan vigente: web (Lemon Squeezy), apple (App Store) o cortesia. Solo lo mueve el servidor.';

-- Lo que ya hay: las cortesías apuntadas, y lo demás con estado es del web
-- (hasta hoy no había otro cobrador).
update public.iglesias i set sub_origen = 'cortesia'
where i.sub_estado = 'cortesia'
   or exists (select 1 from public.cortesias c where c.church_id = i.id);

update public.iglesias set sub_origen = 'web'
where sub_origen is null
  and coalesce(sub_estado, '') in ('activa', 'prueba', 'vencida');

create table if not exists public.suscripciones_apple (
  original_transaction_id text primary key,
  church_id   uuid not null references public.iglesias(id) on delete cascade,
  producto    text not null,
  -- 1 activa · 2 vencida · 3 reintento de cobro · 4 periodo de gracia · 5 revocada
  -- (los `status` de la App Store Server API, tal cual).
  estado      smallint not null,
  expira      timestamptz,
  renovacion_automatica boolean,
  entorno     text not null check (entorno in ('Production', 'Sandbox', 'Xcode', 'LocalTesting')),
  -- Quien la conectó desde la app (el comprador según Tamio, no según Apple).
  conectada_por uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists suscripciones_apple_church on public.suscripciones_apple(church_id);

alter table public.suscripciones_apple enable row level security;
revoke all on public.suscripciones_apple from anon, authenticated;

-- El disparador que congela lo administrado: ahora también `sub_origen`.
create or replace function public.iglesias_congelar_administradas()
returns trigger
language plpgsql
set search_path to 'public'
as $$
begin
  new.id := old.id;

  -- El plan, la suscripción, su origen y el interruptor del banco los mueve
  -- SOLO el servidor: los dos cobradores (web y App Store) y lo que se da a
  -- mano. Desde el cliente, nunca.
  if current_user not in ('service_role', 'postgres') then
    new.plan             := old.plan;
    new.sub_estado       := old.sub_estado;
    new.sub_vence        := old.sub_vence;
    new.sub_origen       := old.sub_origen;
    new.banco_habilitado := old.banco_habilitado;
  end if;

  -- Los dos permisos siguen igual: solo se mueven por
  -- `fijar_permisos_tesoreria`, que se anuncia con esta marca local.
  if coalesce(current_setting('tamio.permisos_por_rpc', true), '') <> 'on' then
    new.tesorero_ve_padron      := old.tesorero_ve_padron;
    new.tesorero_puede_eliminar := old.tesorero_puede_eliminar;
  end if;

  new.updated_at := now();
  return new;
end;
$$;
