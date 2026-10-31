-- **Deshacer una importación devuelve el saldo de apertura** · 31-oct-2026.
--
-- Al importar meses anteriores a lo que ya había, la app ofrece ajustar la
-- apertura (5,000 → 5,250 si en esos meses salió $250 más de lo que entró).
-- Deshacer daba de baja los movimientos pero dejaba la apertura ajustada:
-- Reportes contaba esos $250 de menos para siempre (visto el 31-oct en el Mac
-- con la maqueta; el código es el mismo en el iPhone y el iPad).
--
-- Iván eligió (31-oct) que la importación guarde **cuánto movió la apertura**
-- y que deshacer reste justo eso, sin preguntar. Es la diferencia y no la
-- cifra de antes: si alguien cambió la apertura a mano después, su cambio se
-- respeta.
--
-- En centavos, como `iglesias.saldo_inicial`. Null si la importación no tocó
-- la apertura, que es todo lo de antes de hoy. Las versiones publicadas ni la
-- leen ni la mandan; la app nueva solo la manda cuando hay ajuste, así que
-- sin esta migración lo demás sigue subiendo.

alter table public.importaciones add column if not exists ajuste_apertura bigint;

comment on column public.importaciones.ajuste_apertura is
  'Centavos que esta importación sumó al saldo de apertura (nueva − anterior). Deshacer los resta. Null si no la tocó.';
