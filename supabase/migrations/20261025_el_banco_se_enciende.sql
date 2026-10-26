-- **El banco se enciende** (Iván, 25-oct: «Encender plaid»).
--
-- Plaid aprobó producción el 6-oct y la función `banco` lleva las llaves de
-- producción desde el 7-oct; la privacidad con el banco está publicada. Lo
-- que quedaba era el interruptor de `20261001_el_banco_tiene_interruptor`.
--
-- **Todas las iglesias en dólares menos New Life Church**, que es la del
-- revisor de Apple: con el banco a la vista se toparía con Plaid y con el
-- segundo factor obligatorio, y la revisión no tiene por qué pasar por ahí.
-- Si se rehace esa cuenta, apagarle el banco a mano.
--
-- Y encendido por omisión para las que nazcan. No hace falta mirar la moneda:
-- la app solo enseña el banco en dólares (`Permisos.veBanco`), y una iglesia
-- en pesos con el interruptor encendido no ve nada distinto.

update public.iglesias set banco_habilitado = true
where moneda = 'USD'
  and id <> '809d3b50-810f-433b-a0d2-f3413ca49637'::uuid;  -- New Life Church

alter table public.iglesias alter column banco_habilitado set default true;
