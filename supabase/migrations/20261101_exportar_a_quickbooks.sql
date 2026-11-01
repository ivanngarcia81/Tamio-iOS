-- **Exportar a QuickBooks: el mapeo y lo exportado** · 1-nov-2026.
-- Plan en `docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md` §2; diseño Q1–Q5 en
-- `docs/diseno-fondos/`. Decisiones de Iván del 31-oct: resumen mensual por
-- omisión (2.a), sin nombres de aportantes (2.b), solo administrador y
-- tesorero (2.c).
--
-- Tamio no se conecta a QuickBooks: prepara un CSV de asientos de diario que
-- el contador sube a QuickBooks Online. Para eso hace falta saber a qué cuenta
-- de QuickBooks va cada categoría, cada método de pago y cada fondo (Class), y
-- eso se configura una vez y lo comparte la iglesia: lo que pone el tesorero
-- en el Mac lo ve el iPhone.
--
-- **Las apps publicadas no se enteran**: no leen estas tablas ni la columna
-- nueva de `iglesias`, y su upsert de la iglesia no la toca.

-- ─── El mapeo ───────────────────────────────────────────────────────────────
--
-- Una fila por cosa de Tamio: `tipo` dice qué es y `origen` cuál (la clave de
-- la categoría como `transactions.categoria`, la clave del método, o el uid
-- del fondo; "" para el Fondo general). **El uid ES la cosa**
-- («<church_id>:<tipo>:<origen>»), como `fondo_categorias`: dos aparatos sin
-- conexión que mapean la misma categoría escriben la misma fila, gana el
-- último y la cola nunca se atasca con un 23505.
--
-- `sugerida`: la puso Tamio y nadie la ha cambiado. Da el «Sugerida /
-- Cambiada» del diseño, y «Restaurar las sugerencias» solo toca estas.

create table if not exists public.quickbooks_mapeo (
  uid         text primary key,
  church_id   uuid not null references public.iglesias(id) on delete cascade,
  tipo        text not null,
  origen      text not null,
  -- La cuenta (o la Class) tal como está en QuickBooks; las subcuentas con dos
  -- puntos, «Cuenta:Subcuenta». Vacía = sin asignar: va a «Uncategorized».
  cuenta_qb   text not null default '',
  sugerida    boolean not null default true,
  updated_at  timestamptz not null default now(),
  deleted     boolean not null default false,
  constraint quickbooks_mapeo_tipo check (tipo in ('categoria', 'metodo', 'fondo')),
  constraint quickbooks_mapeo_uid_es_la_cosa
    check (uid = church_id::text || ':' || tipo || ':' || origen)
);

create index if not exists idx_quickbooks_mapeo_church on public.quickbooks_mapeo (church_id, updated_at);

-- ─── Lo que se exportó ──────────────────────────────────────────────────────
--
-- Una fila por archivo generado. La lista dice qué meses ya se mandaron, y
-- `cambios_vistos_en` es el «Ya se corrigió en QuickBooks» del diseño (Q3):
-- los cambios a movimientos de esos meses anteriores a esa hora dejan de
-- avisar. QuickBooks no deshace importaciones: este aviso es lo que evita que
-- los dos libros se separen sin que nadie lo sepa.

create table if not exists public.exportaciones_contables (
  uid               text primary key,
  church_id         uuid not null references public.iglesias(id) on delete cascade,
  -- `"YYYY-MM-DD"`, el primer y el último día exportados.
  desde             text not null,
  hasta             text not null,
  forma             text not null default 'resumen',
  movimientos       integer not null default 0,
  asientos          integer not null default 0,
  archivo           text,
  creada_por        text,
  -- Quién la hizo, por su id: lo pone el servidor, como en los traspasos.
  creada_por_id     uuid,
  cambios_vistos_en timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted           boolean not null default false,
  constraint exportaciones_contables_forma check (forma in ('resumen', 'detalle'))
);

create index if not exists idx_exportaciones_contables_church
  on public.exportaciones_contables (church_id, updated_at);

create or replace function public.exportacion_fijar_autor()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then new.creada_por_id := auth.uid(); end if;
  else
    new.creada_por_id := old.creada_por_id;
    new.created_at := old.created_at;
  end if;
  return new;
end $$;

drop trigger if exists a2_exportacion_fijar_autor on public.exportaciones_contables;
create trigger a2_exportacion_fijar_autor before insert or update on public.exportaciones_contables
  for each row execute function public.exportacion_fijar_autor();

-- ─── Permisos y disparadores de siempre ─────────────────────────────────────
--
-- **Solo el administrador y el tesorero, también para leer** (decisión 2.c):
-- es Tesorería, y la secretaria no ve ni la exportación ni el mapeo.

do $$
declare
  t text;
begin
  foreach t in array array['quickbooks_mapeo', 'exportaciones_contables'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);

    execute format('drop policy if exists %I on public.%I', t || '_select', t);
    execute format($p$create policy %I on public.%I for select
      using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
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

-- ─── «Separar fondos con Class» ─────────────────────────────────────────────
--
-- Las clases solo existen en QuickBooks Online Plus y Advanced. Encendido por
-- omisión; apagado, el archivo va sin Class y la hoja de exportar avisa que
-- QuickBooks no separará los fondos.
alter table public.iglesias add column if not exists qb_separar_fondos boolean not null default true;
