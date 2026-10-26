-- **Las iglesias nacen en dólares** (Iván, 25-oct). Ya aplicada: la pegó Iván
-- en el SQL Editor; este archivo es el registro.
--
-- `crear_perfil_al_registrarse` crea la iglesia sin decir moneda, y la columna
-- traía `'MXN'` de cuando Tamio empezó con iglesias de México. La primera
-- iglesia que compró Tamio (Iglesia Cristiana Porque de Dios es el Poder, en
-- EE. UU.) nació así en pesos, y en pesos la app no enseña el banco
-- (`Permisos.veBanco`): con Plaid recién encendido para todas
-- (`20261025_el_banco_se_enciende`), las iglesias nuevas nunca lo habrían visto.
--
-- Tamio se vende en dólares y Plaid solo cubre EE. UU. Una iglesia de otro país
-- cambia la moneda en Ajustes › Iglesia.
--
-- Esa iglesia se pasó a mano a USD con el banco encendido; solo tenía un
-- movimiento, así que nada se reinterpretó:
--
--   update public.iglesias set moneda = 'USD', banco_habilitado = true
--   where id = 'a4cdbfc8-1dfa-4b57-a2fb-e05ea702831f' and moneda = 'MXN';

alter table public.iglesias alter column moneda set default 'USD';
