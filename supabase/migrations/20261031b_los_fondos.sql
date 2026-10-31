-- **Los fondos: dinero apartado con su propio saldo** · 31-oct-2026.
-- Plan en `docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md` §1; diseño en
-- `docs/diseno-fondos/` (F1–F12).
--
-- Una iglesia de EE. UU. lleva su dinero en fondos: el general, el de
-- construcción, el de misiones. Unos los aparta la junta (libres) y otros los
-- aparta el donante (restringidos), y el auditor pregunta por estos. Hasta hoy
-- Tamio solo tenía «Fondo de construcción» como nombre de categoría, sin saldo.
--
-- **Lo que NO cambia.** `iglesias.saldo_inicial` sigue siendo la apertura de
-- TODA la iglesia; la del Fondo general no se guarda: es esa menos las
-- aperturas de los demás. El Fondo general no tiene fila: un movimiento sin
-- fondo (`transactions.fondo` null) es del General. Así lo de antes, lo que
-- captura el web y lo que suben las versiones publicadas cae en el General sin
-- tocar nada, y una iglesia que no crea fondos sigue exactamente igual.
--
-- **Las apps publicadas no se enteran**: ni leen ni mandan las columnas nuevas,
-- y su upsert no las toca (PostgREST solo escribe lo que viene en el cuerpo),
-- como con `importacion` el 27-oct.

-- ─── Los fondos ─────────────────────────────────────────────────────────────

create table if not exists public.fondos (
  uid            text primary key,
  church_id      uuid not null references public.iglesias(id) on delete cascade,
  nombre         text not null,
  -- El donante dijo para qué (true) o lo apartó la junta (false).
  restringido    boolean not null default false,
  -- Para qué es, en una línea: «Templo nuevo · fase 2».
  proposito      text,
  -- Lo que el fondo ya tenía antes de usar Tamio, en centavos. Se descuenta
  -- del General, que no tiene apertura propia.
  saldo_inicial  bigint not null default 0,
  orden          integer not null default 0,
  -- Archivado = false. Un archivado no sale al capturar, pero sigue en los
  -- reportes de los periodos en que tuvo movimientos.
  activo         boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted        boolean not null default false
);

create index if not exists idx_fondos_church on public.fondos (church_id, updated_at);

-- ─── Qué categoría lleva dinero a qué fondo ─────────────────────────────────
--
-- **Una categoría lleva dinero a un solo fondo** (diseño, F2). No se guarda
-- como lista dentro de `fondos`, que no impediría repetir una categoría en dos.
-- Y tampoco con un índice único: dos aparatos sin conexión que ligan la misma
-- categoría a fondos distintos dejarían la segunda subida atascada para
-- siempre con un 23505. En vez de eso el `uid` ES la categoría
-- («<church_id>:<categoria>»): ligarla a otro fondo es un upsert sobre la misma
-- fila, gana el último, y la cola nunca se atasca.
--
-- `categoria` va codificada como `transactions.categoria`: la clave del
-- catálogo («misiones») o el nombre de una categoría propia.

create table if not exists public.fondo_categorias (
  uid         text primary key,
  church_id   uuid not null references public.iglesias(id) on delete cascade,
  categoria   text not null,
  fondo       text not null,
  updated_at  timestamptz not null default now(),
  deleted     boolean not null default false,
  constraint fondo_categorias_uid_es_la_categoria
    check (uid = church_id::text || ':' || categoria)
);

create index if not exists idx_fondo_categorias_church on public.fondo_categorias (church_id, updated_at);

-- ─── Los traspasos entre fondos ─────────────────────────────────────────────
--
-- Un traspaso NO es un movimiento: mueve saldo de un fondo a otro sin cambiar
-- el total, y no sale en ingresos y gastos, ni en el Estado financiero, ni en
-- el presupuesto. Null en `de_fondo` o `a_fondo` es el Fondo general.

create table if not exists public.traspasos_fondo (
  uid               text primary key,
  church_id         uuid not null references public.iglesias(id) on delete cascade,
  fecha             text not null,
  de_fondo          text,
  a_fondo           text,
  monto             bigint not null,
  motivo            text,
  -- El acta que lo aprobó, si la hay (opcional, decisión 1.d).
  acta_uid          text,
  registrado_por    text,
  -- Quién lo hizo, por su id: lo pone el servidor (abajo). Es lo que enseña
  -- el inspector del traspaso; un traspaso no pasa por `transaction_historial`.
  registrado_por_id uuid,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted           boolean not null default false,
  constraint traspasos_fondo_monto_positivo check (monto > 0),
  constraint traspasos_fondo_dos_fondos check (de_fondo is distinct from a_fondo)
);

create index if not exists idx_traspasos_fondo_church on public.traspasos_fondo (church_id, updated_at);

create or replace function public.traspaso_fijar_autor()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then new.registrado_por_id := auth.uid(); end if;
  else
    new.registrado_por_id := old.registrado_por_id;
    new.created_at := old.created_at;
  end if;
  return new;
end $$;

drop trigger if exists a2_traspaso_fijar_autor on public.traspasos_fondo;
create trigger a2_traspaso_fijar_autor before insert or update on public.traspasos_fondo
  for each row execute function public.traspaso_fijar_autor();

-- ─── Las tres tablas: permisos y disparadores de siempre ────────────────────
--
-- Las mismas reglas que `categorias_custom`: las ve toda la iglesia (la
-- secretaria ve los fondos en Reportes) y las escriben el administrador y el
-- tesorero. Y los tres disparadores que llevan todas las tablas que
-- sincronizan.

do $$
declare
  t text;
begin
  foreach t in array array['fondos', 'fondo_categorias', 'traspasos_fondo'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);

    execute format('drop policy if exists %I on public.%I', t || '_select', t);
    execute format($p$create policy %I on public.%I for select
      using (church_id = (select perfiles.church_id from public.perfiles where perfiles.id = auth.uid()))$p$,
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

-- ─── El fondo de cada movimiento y de cada recurrente ───────────────────────
--
-- El `uid` del fondo; null = Fondo general. A diferencia de `importacion`, el
-- fondo SÍ se cambia después: quien captura se equivoca de fondo y lo corrige,
-- y el aviso de «restringido en negativo» se arregla cambiando el fondo del
-- gasto (diseño, F10). Sin llave foránea, como `importacion`: el fondo y el
-- movimiento suben por la cola en el orden en que se hicieron, y una llave
-- haría fallar un movimiento cuyo fondo aún no llegó.
alter table public.transactions add column if not exists fondo text;
create index if not exists idx_transactions_fondo
  on public.transactions (church_id, fondo) where fondo is not null;

-- Cada movimiento que genera un recurrente hereda su fondo.
alter table public.movimientos_recurrentes add column if not exists fondo text;
