-- **El presupuesto del año** · 1-nov-2026. Plan en
-- `docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md` §3; diseño P1–P8 en
-- `docs/diseno-fondos/`. Decisiones de Iván del 31-oct: año calendario (3.a),
-- editan administrador y tesorero y solo el administrador aprueba y reabre
-- (3.b), un aviso por categoría y mes en Por revisar (3.c), la línea puede
-- llevar fondo (3.d).
--
-- Cuánto piensa la iglesia recibir y gastar en el año, por categoría, y cómo
-- va contra lo real. **Lo real no se guarda**: sale de `transactions`, solo lo
-- aprobado, como en Reportes.
--
-- **Las apps publicadas no se enteran**: no leen estas tablas.

-- ─── El presupuesto de un año ───────────────────────────────────────────────
--
-- Uno por año y por iglesia: el `uid` ES el año («<church_id>:<anio>»), como
-- `fondo_categorias`, para que dos aparatos sin conexión que empiezan el mismo
-- año no creen dos.
--
-- `aprobado_lineas`: la copia de las líneas al aprobarse (diseño). Mientras un
-- presupuesto reabierto se edita, la pantalla, los avisos y el PDF comparan
-- contra esa copia, no contra el borrador a medias.

create table if not exists public.presupuestos (
  uid              text primary key,
  church_id        uuid not null references public.iglesias(id) on delete cascade,
  anio             integer not null,
  estado           text not null default 'borrador',
  aprobado_en      text,
  -- El acta que lo aprobó (de tipo Presupuesto), si la hay. Opcional.
  acta_uid         text,
  aprobado_por     text,
  notas            text,
  aprobado_lineas  jsonb,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted          boolean not null default false,
  constraint presupuestos_estado check (estado in ('borrador', 'aprobado')),
  constraint presupuestos_uid_es_el_anio check (uid = church_id::text || ':' || anio::text)
);

create index if not exists idx_presupuestos_church on public.presupuestos (church_id, updated_at);

-- ─── Las líneas ─────────────────────────────────────────────────────────────
--
-- Una por tipo, categoría y fondo. `categoria` codificada como
-- `transactions.categoria`; `fondo` el uid del fondo, null = sin fondo (cuenta
-- en el General). `meses`: los doce montos en centavos, o null si va repartido
-- igual (los centavos que sobran, a diciembre).

create table if not exists public.presupuesto_lineas (
  uid              text primary key,
  church_id        uuid not null references public.iglesias(id) on delete cascade,
  presupuesto_uid  text not null,
  tipo             text not null,
  categoria        text not null,
  fondo            text,
  monto_anual      bigint not null default 0,
  meses            bigint[],
  orden            integer not null default 0,
  updated_at       timestamptz not null default now(),
  deleted          boolean not null default false,
  constraint presupuesto_lineas_tipo check (tipo in ('ingreso', 'gasto')),
  constraint presupuesto_lineas_monto check (monto_anual >= 0),
  constraint presupuesto_lineas_doce_meses check (meses is null or array_length(meses, 1) = 12)
);

create index if not exists idx_presupuesto_lineas_church on public.presupuesto_lineas (church_id, updated_at);

-- ─── Los avisos de Por revisar que ya se vieron ─────────────────────────────
--
-- El aviso «Se pasó del presupuesto» se calcula (uno por categoría y mes,
-- decisión 3.c); aquí solo se guarda que alguien pulsó «Enterado». El `uid` es
-- el aviso («<church_id>:<YYYY-MM>:<categoria>»): pulsarlo en dos aparatos
-- escribe la misma fila.

create table if not exists public.presupuesto_avisos (
  uid         text primary key,
  church_id   uuid not null references public.iglesias(id) on delete cascade,
  mes         text not null,
  categoria   text not null,
  updated_at  timestamptz not null default now(),
  deleted     boolean not null default false,
  constraint presupuesto_avisos_uid_es_el_aviso
    check (uid = church_id::text || ':' || mes || ':' || categoria)
);

create index if not exists idx_presupuesto_avisos_church on public.presupuesto_avisos (church_id, updated_at);

-- ─── Aprobar y reabrir: solo el administrador (decisión 3.b) ────────────────
--
-- El tesorero edita el borrador, pero no lo aprueba ni lo reabre. La pantalla
-- le apaga los botones; esto es la barrera.

create or replace function public.presupuesto_estado_solo_admin()
returns trigger language plpgsql set search_path = '' as $$
begin
  if (tg_op = 'INSERT' and new.estado = 'aprobado')
     or (tg_op = 'UPDATE' and new.estado is distinct from old.estado) then
    if (select public.mi_rol()) is distinct from 'administrador' then
      raise exception 'Solo el administrador aprueba o reabre el presupuesto'
        using errcode = '42501';
    end if;
  end if;
  if tg_op = 'UPDATE' then new.created_at := old.created_at; end if;
  return new;
end $$;

drop trigger if exists a2_presupuesto_estado_solo_admin on public.presupuestos;
create trigger a2_presupuesto_estado_solo_admin before insert or update on public.presupuestos
  for each row execute function public.presupuesto_estado_solo_admin();

-- ─── Permisos y disparadores de siempre ─────────────────────────────────────
--
-- Los ve toda la iglesia: la secretaria ve el presupuesto aprobado en
-- Reportes (diseño, P1 nota 8). Los escriben el administrador y el tesorero.

do $$
declare
  t text;
begin
  foreach t in array array['presupuestos', 'presupuesto_lineas', 'presupuesto_avisos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);

    execute format('drop policy if exists %I on public.%I', t || '_select', t);
    execute format($p$create policy %I on public.%I for select
      using (church_id = (select public.mi_iglesia()))$p$,
      t || '_select', t);
    execute format('drop policy if exists %I on public.%I', t || '_insert', t);
    execute format($p$create policy %I on public.%I for insert
      with check (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
      t || '_insert', t);
    execute format('drop policy if exists %I on public.%I', t || '_update', t);
    execute format($p$create policy %I on public.%I for update
      using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))
      with check (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
      t || '_update', t);
    execute format('drop policy if exists %I on public.%I', t || '_delete', t);
    execute format($p$create policy %I on public.%I for delete
      using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
      t || '_delete', t);

    execute format('drop trigger if exists a0_marcar_updated_at on public.%I', t);
    execute format('create trigger a0_marcar_updated_at before update on public.%I
      for each row execute function public.marcar_updated_at()', t);
    execute format('drop trigger if exists a0_solo_lectura_por_suscripcion on public.%I', t);
    execute format('create trigger a0_solo_lectura_por_suscripcion before insert or delete or update on public.%I
      for each row execute function public.frenar_escritura_en_solo_lectura()', t);
    execute format('drop trigger if exists a1_solo_se_borra_lo_enterrado on public.%I', t);
    execute format('create trigger a1_solo_se_borra_lo_enterrado before delete on public.%I
      for each row execute function public.solo_se_borra_lo_enterrado()', t);
  end loop;
end $$;
