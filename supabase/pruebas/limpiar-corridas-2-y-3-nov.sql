-- Limpia en la Iglesia de prueba lo que dejaron las corridas del presupuesto
-- del 2 y 3-nov (§0.-64 y §0.-68): lápidas (deleted = true) y las filas de
-- `registro` que escribieron. Todo lleva «PRUEBA» o salió de esas corridas.
-- `a1_solo_se_borra_lo_enterrado` solo deja borrar lo que ya es lápida.
-- Esperado: registro 15, líneas 27, fondo_categorias 1, traspasos 3, gastos 4,
-- presupuestos 2 (2027 y 2028), fondos 3 («PRUEBA Misiones»).
begin;
with ch as (select '84c92ad0-5362-49f8-8962-0c7b8c34b858'::uuid id),
r  as (delete from registro where church_id=(select id from ch) and creado_en>='2026-11-02 14:00' and creado_en<'2026-11-04' and tipo in ('presupuestoReabierto','movEliminado','traspasoEliminado') returning 1),
l  as (delete from presupuesto_lineas where church_id=(select id from ch) and deleted and updated_at>='2026-11-02' returning 1),
fc as (delete from fondo_categorias where church_id=(select id from ch) and deleted and updated_at>='2026-11-02' returning 1),
tr as (delete from traspasos_fondo where church_id=(select id from ch) and deleted and updated_at>='2026-11-02' returning 1),
tx as (delete from transactions where church_id=(select id from ch) and deleted and updated_at>='2026-11-02' and concepto like 'PRUEBA%' returning 1)
select (select count(*) from r) registro, (select count(*) from l) lineas, (select count(*) from fc) fondo_cat,
       (select count(*) from tr) traspasos, (select count(*) from tx) gastos;
delete from presupuestos where church_id='84c92ad0-5362-49f8-8962-0c7b8c34b858' and deleted and anio in (2027,2028);
delete from fondos where church_id='84c92ad0-5362-49f8-8962-0c7b8c34b858' and deleted and nombre='PRUEBA Misiones';
commit;
