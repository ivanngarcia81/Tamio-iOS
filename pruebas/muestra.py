"""La fecha y el nombre de ejemplo, en la COPIA de donde salen las capturas.

Uso:  python3 pruebas/muestra.py <copia>

Lo usan `capturas-tienda.sh` y `capturas-mac.sh`: una sola versión, para que el
iPhone, el iPad y el Mac enseñen el mismo día y a la misma persona. Nunca sobre
el repo.

- **Hoy es el viernes 6 de noviembre de 2026.** La maqueta tiene sus movimientos
  en octubre y noviembre de 2026: sacadas en enero, Inicio sale en $0.00 y las
  actas con fecha de agosto que viene.
- **Abel Ramos en vez de Iván**, como en el manual.
"""
import pathlib
import re
import sys

copia = pathlib.Path(sys.argv[1]).resolve()
if (copia / ".git").exists():
    sys.exit(f"!! {copia} es un repo, no una copia: no se toca")

perfil = copia / "Tamio/Support/SesionSupabase.swift"
s = perfil.read_text()
viejo = 'Perfil(nombre: "Iván García", correo: "ig07644@gmail.com",'
if viejo not in s:
    sys.exit(f"!! el perfil de ejemplo ya no está en {perfil}: saldría el nombre de Iván")
perfil.write_text(s.replace(viejo, 'Perfil(nombre: "Abel Ramos", correo: "pastor@newlifechurch.org",', 1))

for carpeta in ("Tamio", "TamioMac"):
    for f in (copia / carpeta).rglob("*.swift"):
        s = f.read_text()
        n = re.sub(r"\bDate\(\)", "Date.deMuestra", s)
        n = re.sub(r"isDateInToday\(([^()]*)\)", r"isDate(\1, inSameDayAs: .deMuestra)", n)
        n = re.sub(r"isDateInYesterday\(([^()]*)\)",
                   r"isDate(\1, inSameDayAs: Date.deMuestra.addingTimeInterval(-86400))", n)
        if f.parent.name == "Data":
            n = n.replace("Iván García", "Abel Ramos")
        if n != s:
            f.write_text(n)

f = copia / "Tamio/Support/ModoRevision.swift"
f.write_text(f.read_text() + """
extension Date {
    private static let arranque = Date(timeIntervalSinceNow: 0)
    private static let muestra = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 9, minute: 41))!
    static var deMuestra: Date { muestra.addingTimeInterval(Date(timeIntervalSinceNow: 0).timeIntervalSince(arranque)) }
}
""")
print("    parchado en la copia: 6 de noviembre de 2026, Abel Ramos")
