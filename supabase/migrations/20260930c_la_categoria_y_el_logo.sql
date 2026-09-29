-- La categoría que Plaid le pone a cada línea, y el logo del comercio.
--
-- Decidido por Iván el 29-sep. Plaid los manda en cada transacción
-- (`personal_finance_category` y `logo_url`) y hasta hoy se tiraban:
--
--   * **El logo del comercio** (`logo_url`, un PNG de 100×100; puede venir
--     vacío si Plaid no reconoce al comercio). Es lo que más ayuda a reconocer
--     una línea de un vistazo. Si la transacción no lo trae, se usa el de su
--     primera contraparte.
--   * **La categoría** (`categoria`: la general, `FOOD_AND_DRINK`;
--     `categoria_detalle`: `FOOD_AND_DRINK_RESTAURANT`). La app NO usa el
--     icono de Plaid (`personal_finance_category_icon_url`): pinta uno propio
--     a partir del código, para que siga el estilo de la app, se vea en oscuro
--     y funcione sin red. Y sirve para proponer la categoría de Tamio al crear
--     un movimiento desde una línea del banco.
--
-- Las escribe solo el servidor, como el resto de lo que dice el banco: la app
-- las lee con el `grant select` de tabla entera y no tiene `update` sobre
-- ellas. Las líneas que ya existen se rellenan cuando Plaid las vuelve a
-- mandar (sus cambios, o un cursor reiniciado).

alter table public.banco_movimientos
  add column categoria         text,
  add column categoria_detalle text,
  add column logo_url          text;

comment on column public.banco_movimientos.categoria is
  'La categoría general de Plaid (personal_finance_category.primary): FOOD_AND_DRINK, BANK_FEES… Nula si Plaid no la dio.';
comment on column public.banco_movimientos.categoria_detalle is
  'La categoría detallada de Plaid (personal_finance_category.detailed): FOOD_AND_DRINK_RESTAURANT…';
comment on column public.banco_movimientos.logo_url is
  'El logo del comercio (PNG de 100×100) que da Plaid, o el de su primera contraparte. Nulo si no lo reconoce.';
