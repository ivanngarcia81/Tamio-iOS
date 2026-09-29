-- El banco dice si sigue trayendo, y la tarjeta cuánto crédito le queda.
--
-- Fase 3 de `docs/PLAID.md`. Dos columnas que pide el handoff de diseño del
-- 28-sep y que Plaid da con el producto que ya se contrató (Transactions):
--
-- ── `banco_conexiones.historial` ───────────────────────────────────────────
--
-- Justo al conectar, Plaid todavía no tiene los movimientos: la prueba del
-- 28-sep trajo 0 líneas y 194 un momento después. La pantalla H del iPad
-- («Trayendo movimientos…») necesita saber en qué punto está, y eso lo dice
-- Plaid, no se adivina contando líneas:
--
--   | valor      | qué significa (Plaid)                      | la bandeja            |
--   |------------|--------------------------------------------|-----------------------|
--   | `trayendo` | NOT_READY: aún no hay nada                 | esqueleto, sin contador|
--   | `inicial`  | INITIAL_UPDATE_COMPLETE: los últimos 30 días| usable, aviso de que falta|
--   | `completo` | HISTORICAL_UPDATE_COMPLETE: todo lo pedido  | normal                |
--
-- Lo escribe la función `banco` al sincronizar (`transactions_update_status`)
-- y al recibir el aviso `SYNC_UPDATES_AVAILABLE`. Nunca retrocede.
--
-- ── `banco_cuentas.saldo_limite` ───────────────────────────────────────────
--
-- El límite de una tarjeta, en céntimos, para el «Crédito libre» de la
-- pantalla F (límite − lo que se debe). Viene en `balances.limit`. Lo demás
-- que dibujó el diseño para la tarjeta (corte, pago mínimo, vencimiento) es
-- del producto Liabilities, que no se contrató: Iván decidió quitarlo.
--
-- ── Permisos ───────────────────────────────────────────────────────────────
--
-- Ninguno nuevo. `authenticated` lee estas tablas con un `grant select` de
-- tabla entera, que alcanza a las columnas nuevas, y no escribe ninguna de
-- las dos: su `grant update` es por columna y no las incluye.

alter table public.banco_conexiones
  add column historial text not null default 'trayendo'
    check (historial in ('trayendo', 'inicial', 'completo'));

comment on column public.banco_conexiones.historial is
  'En qué punto está Plaid trayendo los movimientos: trayendo (NOT_READY), inicial (30 días), completo (todo). Solo avanza.';

-- Lo que ya estaba conectado antes de esto ya trajo lo suyo.
update public.banco_conexiones set historial = 'completo';

alter table public.banco_cuentas
  add column saldo_limite bigint;

comment on column public.banco_cuentas.saldo_limite is
  'El límite de una tarjeta de crédito, en céntimos (balances.limit de Plaid). Crédito libre = saldo_limite − saldo_actual.';
