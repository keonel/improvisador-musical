"""Prueba de humo: abre unos segundos el lanzador y el panel de una copia instalada.

    <python del entorno> mac/humo_ventanas.py <carpeta Programa> [carpeta para capturas]

No abre Max (el lanzador solo revisa). Si el Mac no tiene sesión gráfica (tkinter no puede
abrir ventanas), lo dice con «OMITIDA» y termina con 0. Termina con 1 si una ventana no se
puede construir o si fallan las revisiones que no dependen de Max ni del audio.
"""
import subprocess
import sys
import tempfile
import time
import traceback
from pathlib import Path

programa = Path(sys.argv[1]).resolve()
capturas = Path(sys.argv[2]) if len(sys.argv) > 2 else None
sys.path[:0] = [str(programa / "lanzador"), str(programa / "panel"), str(programa / "comun")]
sys.dont_write_bytecode = True

import tkinter as tk  # noqa: E402


def capturar(nombre):
    if not capturas:
        return
    try:
        subprocess.run(["screencapture", "-x", str(capturas / nombre)], timeout=20)
        print(f"  captura: {nombre}")
    except (OSError, subprocess.SubprocessError) as e:
        print(f"  sin captura ({e})")


def bombear(raiz, segundos, hasta=lambda: False):
    fin = time.monotonic() + segundos
    while time.monotonic() < fin:
        raiz.update()
        if hasta():
            return True
        time.sleep(0.05)
    return hasta()


def lanzador():
    import plataforma
    import tema
    from interfaz import BotonPlano, Lanzador
    raiz = tk.Tk()
    tema.preparar_ventana(raiz)
    v = Lanzador(raiz)
    tema.traer_al_frente(raiz)
    listo = bombear(raiz, 120, lambda: bool(v.requisitos) and not v.ocupado)
    print(f"Sistema: {plataforma.sistema()} · letra: {tema.TEXTO_BASE} / {tema.TITULAR} · "
          f"escala Tk: {float(raiz.tk.call('tk', 'scaling')):.3f} · "
          f"botón plano: {isinstance(v.boton_iniciar, BotonPlano)}")
    for r in v.requisitos:
        print(f"  [{r.estado:5}] {r.nombre}: {r.detalle}")
    dispositivos = v.audio.get("dispositivos")
    print("  Audio:", dispositivos.detalle if dispositivos else "sin revisar")
    print("  Entradas:", [n for _, n in v.entradas])
    print("  Salidas:", [n for _, n in v.salidas])
    bombear(raiz, 2)
    capturar("lanzador.png")
    v.cerrar()
    if not listo:
        print("El lanzador no terminó de revisar en 120 s")
        return False
    estados = {r.clave: r.estado for r in v.requisitos}
    necesarios = ("python", "paquetes", "archivos", "base", "timbre")
    malos = [c for c in necesarios if estados.get(c) != "ok"]
    if malos:
        print("Revisiones que deberían estar bien y no lo están:", malos)
    return not malos


def panel():
    import tema
    from control import Controlador
    from enlace import Enlace
    from modelo import Preferencias
    from vista import Panel
    with tempfile.TemporaryDirectory() as t:
        raiz = tk.Tk()
        tema.preparar_ventana(raiz)
        enlace = Enlace(Path(t) / "panel_clave.txt")
        control = Controlador(enlace, Preferencias(Path(t) / "ajustes_panel.json"))
        p = Panel(raiz, control, ventana_max=lambda visible: None, grabaciones=Path(t))
        tema.traer_al_frente(raiz)
        bombear(raiz, 4)
        print("Panel:", p.titulo.texto)
        capturar("panel.png")
        p.cerrar()
    return True


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace", line_buffering=True)
    except AttributeError:
        pass
    try:
        prueba = tk.Tk()
        prueba.destroy()
    except tk.TclError as e:
        print(f"OMITIDA: tkinter no puede abrir ventanas aquí ({e})")
        return 0
    print("Tk", tk.Tcl().eval("info patchlevel"))
    ok = True
    for nombre, prueba in (("Lanzador", lanzador), ("Panel", panel)):
        print(f"--- {nombre} ---")
        try:
            ok = prueba() and ok
        except Exception:
            traceback.print_exc()
            ok = False
    print("HUMO:", "bien" if ok else "falló")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
