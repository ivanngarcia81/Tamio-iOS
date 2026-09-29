-- El banco de la iglesia: lo que dice Plaid, junto a los libros.
--
-- Fase 1 de `docs/PLAID.md`. Solo las tablas y sus permisos; las funciones
-- que las llenan (`banco-conectar`, `banco-webhook`…) son la fase 2 y 3.
--
-- ── Las cuatro tablas, y quién escribe en cada una ─────────────────────────
--
--   | tabla              | qué es                          | la app lee | la app escribe            |
--   |--------------------|---------------------------------|------------|---------------------------|
--   | `banco_conexiones` | un banco conectado (un *Item*)  | sí         | nada                      |
--   | `banco_llaves`     | su `access_token` y su cursor   | **NO**     | nada                      |
--   | `banco_cuentas`    | las cuentas de ese banco        | sí         | `cuenta_banco_tamio`      |
--   | `banco_movimientos`| lo que dice el banco            | sí         | las 4 columnas de pareja  |
--
-- Todo lo demás lo escribe **solo el servidor** (`service_role`, desde las
-- Edge Functions). Lo que dice el banco no se edita: si está mal, está mal en
-- el banco.
--
-- ── La llave va en su propia tabla ─────────────────────────────────────────
--
-- El plan la ponía dentro de `banco_conexiones` y la escondía con una función.
-- Se separó: con la llave aparte, `banco_conexiones` se lee con una política
-- normal, como cualquier otra tabla, y `banco_llaves` no tiene NI política NI
-- permiso para `anon` y `authenticated`. No hay forma de pedirla por la API,
-- ni equivocándose al escribir un `select`. Con la llave en la misma tabla, un
-- `select=*` la habría traído el día que alguien añadiera una política de
-- lectura sin pensar en ella.
--
-- ── El dinero, en céntimos y con el signo de Tamio ─────────────────────────
--
-- `monto` y los saldos son `bigint` en **céntimos**, como `iglesias
-- .saldo_inicial` y como el contrato de `ACUERDO-CON-EL-WEB.md` §1.
-- **Positivo = entra dinero.** Plaid manda dólares en decimal con el signo al
-- revés (positivo = sale). La conversión se hace en UN sitio, la función que
-- escribe aquí, y esta tabla ya no sabe nada de Plaid.
--
-- ── Sin claves foráneas entre estas tablas y los libros ────────────────────
--
-- `emparejado_uid` apunta a `depositos_bancarios` o a `transactions` según
-- `emparejado_tipo`, y eso una clave foránea no lo expresa. Lo comprueba el
-- disparador `a2_banco_pareja_valida`, que además mira la iglesia, el sentido
-- del dinero y que el apunte esté vivo. Y como en el §5, **entre las tablas
-- con lápida no hay `on delete cascade`**: `banco_cuentas` y
-- `banco_movimientos` apuntan a su conexión por texto. La única cascada nueva
-- es la de `banco_llaves` a su conexión, y ninguna de las dos se puede borrar
-- desde la API.
--
-- ── Lo que ya existe y las abraza ──────────────────────────────────────────
--
-- Las cuatro tienen `church_id` y `updated_at`, y dos tienen `deleted`, así
-- que entran en los tres guardas que se aplican a todas las tablas:
--
--   * `a0_marcar_updated_at` (10-sep) — el cursor de la sincronización.
--   * `a0_solo_lectura_por_suscripcion` (28-sep) — con el plan vencido, un
--     usuario no empareja. El webhook sí sigue escribiendo: es `service_role`.
--   * `a1_solo_se_borra_lo_enterrado` (19-sep) — en las dos con lápida.
--
-- Las migraciones de esos guardas **se plantan si cuentan otro número de
-- tablas** (23 y 20). Eso ya está aplicado y no se vuelve a correr; lo que
-- caza una tabla nueva sin guarda son las filas de COBERTURA de sus pruebas,
-- que buscan en vez de contar. Después de esto tienen que seguir dando 0.
--
-- ── Cómo se comprueba ──────────────────────────────────────────────────────
--
-- `supabase/pruebas/banco.sql`, que acaba en `rollback`. Y otra vez
-- `pruebas/solo_lectura.sql` y `pruebas/borrado_de_verdad.sql`: su cobertura
-- tiene que seguir en 0 con las tablas nuevas.

-- ===========================================================================
-- Las tablas
-- ===========================================================================

create table public.banco_conexiones (
  uid              text primary key default gen_random_uuid()::text,
  church_id        uuid not null references public.iglesias (id) on delete cascade,
  plaid_item_id    text not null unique,
  institucion      text not null default '',
  -- `pide_login`: el banco pidió volver a entrar (ITEM_LOGIN_REQUIRED).
  -- `desconectada`: se quitó en Plaid. La fila se queda, y sus movimientos
  -- también: son historia de los libros.
  estado           text not null default 'activa'
                   check (estado in ('activa', 'pide_login', 'desconectada')),
  -- El último error de Plaid, en claro, para enseñarlo en Ajustes → Banco.
  error            text,
  conectada_por    text not null default '',
  sincronizada_en  timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

comment on table public.banco_conexiones is
  'Un banco conectado por Plaid (un Item). La lee la iglesia; la escribe solo el servidor. La llave va en banco_llaves.';

create table public.banco_llaves (
  conexion_uid  text primary key references public.banco_conexiones (uid) on delete cascade,
  church_id     uuid not null references public.iglesias (id) on delete cascade,
  access_token  text not null,
  -- Por dónde va `/transactions/sync`. Vacío = desde el principio.
  cursor        text,
  updated_at    timestamptz not null default now()
);

comment on table public.banco_llaves is
  'El access_token de Plaid y el cursor de /transactions/sync. Sin política ni permiso para anon y authenticated: solo service_role.';

create table public.banco_cuentas (
  uid                 text primary key default gen_random_uuid()::text,
  church_id           uuid not null references public.iglesias (id) on delete cascade,
  conexion_uid        text not null,
  plaid_account_id    text not null unique,
  nombre              text not null default '',
  mascara             text not null default '',   -- «1234», los últimos dígitos
  tipo                text not null default '',   -- depository, credit…
  subtipo             text not null default '',   -- checking, savings…
  moneda              text not null default 'USD',
  saldo_actual        bigint,                     -- céntimos
  saldo_disponible    bigint,                     -- céntimos
  saldo_en            timestamptz,
  -- A cuál de las cuentas que ya usa Tamio (`cortes.cuenta_banco`,
  -- `depositos_bancarios.cuenta_banco`) corresponde. Lo único que escribe la
  -- app. Vacío = sin asignar, y entonces no se empareja por cuenta.
  cuenta_banco_tamio  text,
  updated_at          timestamptz not null default now(),
  deleted             boolean not null default false
);

create index banco_cuentas_church_updated on public.banco_cuentas (church_id, updated_at);

comment on table public.banco_cuentas is
  'Las cuentas de un banco conectado, con su saldo en céntimos. La app solo escribe cuenta_banco_tamio.';

create table public.banco_movimientos (
  uid                   text primary key default gen_random_uuid()::text,
  church_id             uuid not null references public.iglesias (id) on delete cascade,
  cuenta_uid            text not null,
  plaid_transaction_id  text not null unique,
  fecha                 date not null,
  monto                 bigint not null,          -- céntimos; POSITIVO = ENTRA
  moneda                text not null default 'USD',
  nombre                text not null default '',
  comercio              text not null default '',
  -- Plaid manda primero el pendiente y, al asentarse, lo QUITA y manda otro
  -- con id nuevo. El quitado queda con lápida. No se empareja un pendiente.
  pendiente             boolean not null default false,

  -- La pareja. Lo único que la app escribe aquí.
  emparejado_tipo       text check (emparejado_tipo in ('deposito', 'movimiento')),
  emparejado_uid        text,
  emparejado_por        text,                     -- 'auto' o quién lo hizo
  -- «No es de los libros»: un traspaso entre cuentas propias, por ejemplo.
  ignorado              boolean not null default false,

  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  deleted               boolean not null default false,

  constraint banco_movimientos_pareja_entera
    check ((emparejado_tipo is null) = (emparejado_uid is null)),
  constraint banco_movimientos_pareja_o_ignorado
    check (not (ignorado and emparejado_uid is not null))
);

create index banco_movimientos_church_updated on public.banco_movimientos (church_id, updated_at);
create index banco_movimientos_church_fecha   on public.banco_movimientos (church_id, fecha);

-- **Un apunte de Tamio, una sola línea del banco.** Emparejar el mismo
-- depósito con dos entradas del banco es contar el dinero dos veces.
create unique index banco_movimientos_una_pareja
  on public.banco_movimientos (church_id, emparejado_tipo, emparejado_uid)
  where emparejado_uid is not null and not deleted;

comment on table public.banco_movimientos is
  'Lo que dice el banco (Plaid), en céntimos y positivo = entra. La app solo escribe la pareja: emparejado_tipo, emparejado_uid, emparejado_por, ignorado.';

-- ===========================================================================
-- Permisos
-- ===========================================================================
--
-- Supabase concede TODO a `anon` y `authenticated` en cada tabla nueva de
-- `public` (privilegios por defecto). Se quita todo y se da solo lo que hace
-- falta. Las columnas que la app puede cambiar van **por columna**: si intenta
-- tocar otra, Postgres contesta 42501 en vez de descartarlo en silencio.

revoke all on public.banco_conexiones, public.banco_llaves,
              public.banco_cuentas,    public.banco_movimientos
  from anon, authenticated;

grant all on public.banco_conexiones, public.banco_llaves,
             public.banco_cuentas,    public.banco_movimientos
  to service_role;

grant select on public.banco_conexiones, public.banco_cuentas, public.banco_movimientos
  to authenticated;

grant update (cuenta_banco_tamio) on public.banco_cuentas to authenticated;
grant update (emparejado_tipo, emparejado_uid, emparejado_por, ignorado)
  on public.banco_movimientos to authenticated;

alter table public.banco_conexiones  enable row level security;
alter table public.banco_llaves      enable row level security;
alter table public.banco_cuentas     enable row level security;
alter table public.banco_movimientos enable row level security;

-- **Leer: los tres roles**, como el resto de Tesorería (la secretaria lee para
-- Reportes; ver el §2 de `PERMISOS-EN-EL-SERVIDOR.md`).
create policy banco_conexiones_select on public.banco_conexiones for select
  using (church_id = (select public.mi_iglesia()));
create policy banco_cuentas_select on public.banco_cuentas for select
  using (church_id = (select public.mi_iglesia()));
create policy banco_movimientos_select on public.banco_movimientos for select
  using (church_id = (select public.mi_iglesia()));

-- **Emparejar y asignar cuentas: administrador y tesorero.**
create policy banco_cuentas_update on public.banco_cuentas for update
  using (church_id = (select public.mi_iglesia())
         and (select public.mi_rol()) in ('administrador', 'tesorero'))
  with check (church_id = (select public.mi_iglesia())
              and (select public.mi_rol()) in ('administrador', 'tesorero'));
create policy banco_movimientos_update on public.banco_movimientos for update
  using (church_id = (select public.mi_iglesia())
         and (select public.mi_rol()) in ('administrador', 'tesorero'))
  with check (church_id = (select public.mi_iglesia())
              and (select public.mi_rol()) in ('administrador', 'tesorero'));

-- `banco_llaves`: RLS encendido y NINGUNA política. Con eso y sin permisos,
-- `authenticated` no la ve ni aunque alguien le conceda `select` algún día.

-- ===========================================================================
-- La pareja tiene que tener sentido
-- ===========================================================================
--
-- Lo comprueba el servidor para los dos que emparejan —la app y el
-- emparejamiento automático—, porque una pareja mal hecha no falla: se queda
-- ahí diciendo que el dinero llegó. Solo mira cuando la pareja CAMBIA.
--
--   * El apunte existe, está vivo y es de la MISMA iglesia.
--   * Un depósito solo va con dinero que ENTRA.
--   * Un ingreso con dinero que entra; un gasto con dinero que sale.
--   * Un movimiento devuelto al tesorero (`rechazado`) no cuenta en ningún
--     sitio, así que tampoco se empareja.
--   * La línea del banco no está pendiente ni con lápida.
--
-- **El monto no se exige igual.** El automático solo empareja montos exactos;
-- a mano, el tesorero puede emparejar un depósito al que el banco le quitó una
-- comisión. La diferencia la enseña la pantalla, no la esconde la base.

create or replace function public.banco_pareja_valida()
returns trigger
language plpgsql
security definer   -- tiene que ver el apunte aunque RLS se lo esconda a quien escribe
set search_path = ''
as $fn$
declare
  v_ok boolean;
begin
  if new.emparejado_uid is null
     or (tg_op = 'UPDATE'
         and new.emparejado_tipo is not distinct from old.emparejado_tipo
         and new.emparejado_uid  is not distinct from old.emparejado_uid) then
    return new;
  end if;

  if new.pendiente or new.deleted then
    raise exception 'Una línea del banco pendiente o quitada no se empareja · A pending or removed bank line can''t be matched'
      using errcode = '23514';
  end if;

  if new.emparejado_tipo = 'deposito' then
    select new.monto > 0 into v_ok
    from public.depositos_bancarios d
    where d.uid = new.emparejado_uid and d.church_id = new.church_id and not d.deleted;
  else
    select coalesce(t.estado, '') <> 'rechazado'
           and ((t.tipo = 'ingreso' and new.monto > 0) or (t.tipo = 'gasto' and new.monto < 0))
      into v_ok
    from public.transactions t
    where t.uid = new.emparejado_uid and t.church_id = new.church_id and not t.deleted;
  end if;

  if v_ok is null then
    raise exception 'El apunte % no existe en esta iglesia o tiene lápida · Record not found', new.emparejado_uid
      using errcode = '23503';
  end if;
  if not v_ok then
    raise exception 'La pareja no tiene sentido: el dinero va en otra dirección, o el movimiento fue devuelto · Mismatched direction or returned record'
      using errcode = '23514';
  end if;

  return new;
end
$fn$;

revoke all on function public.banco_pareja_valida() from public, anon, authenticated;

comment on function public.banco_pareja_valida() is
  'Disparador de banco_movimientos: la pareja apunta a un apunte vivo de la misma iglesia, en el mismo sentido del dinero, y no rechazado.';

-- `a2_`: después de `a0_marcar_updated_at` y `a0_solo_lectura…` (con el plan
-- vencido, el motivo que se lee es ese) y de `a1_`.
create trigger a2_banco_pareja_valida
  before insert or update on public.banco_movimientos
  for each row execute function public.banco_pareja_valida();

-- ===========================================================================
-- Los tres guardas de siempre
-- ===========================================================================
--
-- Por nombre, no buscando: son estas cuatro y no otras. Las funciones ya
-- existen; solo se enchufan.

do $$
declare
  t text;
begin
  foreach t in array array['banco_conexiones', 'banco_llaves', 'banco_cuentas', 'banco_movimientos']
  loop
    execute format('create trigger a0_marcar_updated_at before update on public.%I '
                   'for each row execute function public.marcar_updated_at()', t);
    execute format('create trigger a0_solo_lectura_por_suscripcion '
                   'before insert or update or delete on public.%I '
                   'for each row execute function public.frenar_escritura_en_solo_lectura()', t);
  end loop;

  foreach t in array array['banco_cuentas', 'banco_movimientos']
  loop
    execute format('create trigger a1_solo_se_borra_lo_enterrado before delete on public.%I '
                   'for each row execute function public.solo_se_borra_lo_enterrado()', t);
  end loop;
end $$;
