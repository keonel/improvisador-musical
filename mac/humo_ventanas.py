"""Prueba de humo: abre unos segundos el lanzador y el panel de una copia instalada.

    <python del entorno> mac/humo_ventanas.py <carpeta Programa> [carpeta para capturas]

No abre Max (el lanzador solo revisa). En el panel revisa además los atajos con Cmd, que
escribir no haga nada y que ningún botón corte su texto. Si el Mac no tiene sesión gráfica (tkinter no puede
abrir ventanas), lo dice con «OMITIDA» y termina con 0. Termina con 1 si una ventana no se
puede construir o si fallan las revisiones que no dependen de Max ni del audio.
"""
import os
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
    if os.environ.get("IMPROVISADOR_SIN_NODE"):      # el Mac de GitHub trae Node; el de un músico, no
        plataforma.buscar_ejecutable = lambda *a, **k: None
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
    necesarios = ("python", "paquetes", "archivos", "base", "timbre", "motor", "licencia")
    malos = [c for c in necesarios if estados.get(c) != "ok"]
    malos += [c for c, e in estados.items() if e == "aviso" and c not in malos]    # nada en amarillo
    if malos:
        print("Revisiones que deberían estar bien y no lo están:", malos)
    return not malos


def revisar_atajos(raiz, p, hechas):
    """Cmd + tecla hace lo suyo, escribir no hace nada y ningún texto queda cortado."""
    from tkinter import font
    esperado = {"<Command-Return>": "empezar_o_pausar", "<Command-e>": "alternar_en_vivo", "<Command-t>": "nueva_toma",
                "<Command-k>": "calibrar", "<Command-r>": "grabar", "<Command-d>": "demostracion",
                "<Command-E>": "alternar_en_vivo", "<Escape>": "silencio"}
    solas = ["<space>", "<Return>"] + [f"<KeyPress-{x}>" for x in "dcrvektDCRVEKT"]
    raiz.focus_force()
    bombear(raiz, 0.5)
    malos = []
    for evento in solas + list(esperado):
        hechas.clear()
        raiz.event_generate(evento)
        raiz.update()
        raiz.event_generate("<KeyRelease-e>")
        raiz.update()
        if hechas != ([esperado[evento]] if evento in esperado else []):
            malos.append(f"{evento}: {hechas}")
    normal = raiz.geometry()
    raiz.geometry("%dx%d" % raiz.minsize())
    bombear(raiz, 0.5)
    for b in (p.boton_empezar, p.boton_vivo, p.boton_toma, *p.acciones.values()):
        ancho = font.Font(font=b.cget("font")).measure(b.cget("text"))
        print(f"  {b.cget('text')}: {ancho} de {b.winfo_width()} px")
        if ancho > b.winfo_width():
            malos.append("texto cortado: " + b.cget("text"))
    capturar("panel_minimo.png")
    raiz.geometry(normal)
    bombear(raiz, 0.5)
    print("Atajos:", "bien" if not malos else malos)
    return not malos


def teclas_reales(raiz, hechas):
    """Lo mismo con el teclado del sistema (System Events), de principio a fin. Las teclas
    solas no pueden hacer nada; si las de Cmd no llegan, solo se informa (puede faltar el
    permiso de Accesibilidad o el foco)."""
    bien = True
    for orden, esperado in (('keystroke "d"', []), ('keystroke "cv "', []), ("key code 36", []),
                            ('keystroke "e" using command down', ["alternar_en_vivo"]),
                            ('keystroke "t" using command down', ["nueva_toma"]),
                            ('keystroke "k" using command down', ["calibrar"]),
                            ('keystroke "r" using command down', ["grabar"]),
                            ('keystroke "d" using command down', ["demostracion"]),
                            ("key code 36 using command down", ["empezar_o_pausar"]),
                            ("key code 53", ["silencio"])):
        hechas.clear()
        p = subprocess.Popen(["osascript", "-e", f'tell application "System Events" to {orden}'],
                             stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        if not bombear(raiz, 15, lambda: p.poll() is not None):
            p.kill()
        bombear(raiz, 0.4)
        error = p.stderr.read().strip()
        if error:
            print("Teclas reales: omitidas,", error[:160])
            return bien
        print(f"  tecla real {orden}: {hechas} {'' if hechas == esperado else '(se esperaba %s)' % esperado}")
        if not esperado and hechas:
            bien = False
    return bien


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
        hechas = []
        for nombre in ("empezar_o_pausar", "alternar_en_vivo", "nueva_toma", "calibrar", "grabar", "demostracion",
                       "silencio"):                  # sin Max no harían nada: se anota cuál se pidió
            setattr(control, nombre, lambda *a, n=nombre: hechas.append(n))
        p = Panel(raiz, control, ventana_max=lambda visible: None, grabaciones=Path(t))
        tema.traer_al_frente(raiz)
        bombear(raiz, 4)
        print("Panel:", p.titulo.texto)
        capturar("panel.png")
        bien = revisar_atajos(raiz, p, hechas)
        bien = teclas_reales(raiz, hechas) and bien
        p.cerrar()
    return bien


def varios_musicos():
    """El panel con tres músicos: pestañas, y que ningún texto quede cortado."""
    from tkinter import font
    import musicos
    import tema
    from enlace import Enlace
    from grupo import Grupo
    from vista import Panel
    config = musicos.limpiar({"musicos": [{"nombre": n, "entrada": i + 1} for i, n in enumerate(("Ana", "Bruno", "Carla"))],
                              "fugas": []})
    with tempfile.TemporaryDirectory() as t:
        raiz = tk.Tk()
        tema.preparar_ventana(raiz)
        p = Panel(raiz, Grupo(Enlace(Path(t) / "panel_clave.txt"), config, [None] * 3, carpeta_tomas=t),
                  ventana_max=lambda visible: None, grabaciones=Path(t))
        tema.traer_al_frente(raiz)
        bombear(raiz, 2)
        p.elegir_musico(1)
        raiz.geometry("%dx%d" % raiz.minsize())
        bombear(raiz, 1)
        malos = [b.cget("text") for b in (*p.pestanas, p.boton_toma, p.boton_callar)
                 if font.Font(font=b.cget("font")).measure(b.cget("text")) > b.winfo_width()]
        print("Tres músicos:", [b.cget("text") for b in p.pestanas], "bien" if not malos else malos)
        capturar("panel_tres.png")
        elegido = p.c.elegido
        p.cerrar()
    return not malos and elegido == 1


def mis_instrumentos():
    """Agrega un instrumento de verdad (en una carpeta temporal) y lo muestra en su ventana."""
    from tkinter import font
    import numpy as np
    import soundfile as sf
    import tema
    from biblioteca import Biblioteca
    from control import Controlador
    from enlace import Enlace
    from mis_instrumentos import MisInstrumentos
    from vista import Panel
    with tempfile.TemporaryDirectory() as t:
        t = Path(t)
        (t / "programa" / "bases").mkdir(parents=True)
        sonidos = t / "Flauta dulce"
        sonidos.mkdir()
        x = np.arange(40000) / 44100
        for k in range(12):
            y = 0.3 * np.sin(2 * np.pi * 261.6 * 2 ** (k / 12) * x) * np.exp(-2 * x)
            sf.write(str(sonidos / f"nota {k + 1:02}.{('wav', 'flac', 'mp3', 'ogg')[k % 4]}"), y, 44100)
        raiz = tk.Tk()
        tema.preparar_ventana(raiz)
        mios = MisInstrumentos(Biblioteca(t / "programa", t / "Música ñandú"))
        p = Panel(raiz, Controlador(Enlace(t / "panel_clave.txt"), mios=mios), ventana_max=lambda visible: None,
                  grabaciones=t, pedir_texto=lambda *a, initialvalue="", **k: initialvalue)
        tema.traer_al_frente(raiz)
        bombear(raiz, 1)
        p.abrir_mios()
        bombear(raiz, 1)
        capturar("mis_instrumentos_guia.png")
        p.agregar_rutas([str(sonidos)])
        bombear(raiz, 60, lambda: mios.trabajo is None)
        bombear(raiz, 1)
        capturar("mis_instrumentos.png")
        cortados = []

        def mirar(w):
            for h in w.winfo_children():
                if "text" in h.keys() and str(h.winfo_class()) in ("Button", "Label") and str(h.cget("wraplength")) in ("", "0"):
                    if h.winfo_ismapped() and font.Font(font=h.cget("font")).measure(h.cget("text")) > h.winfo_width() + 2:
                        cortados.append(h.cget("text"))
                mirar(h)
        mirar(p.ventana_mios)
        lista = [(i["nombre"], i["fragmentos"]) for i in mios.lista]
        print("Mis instrumentos:", lista, "bien" if not cortados else cortados)
        p.cerrar()
        mios.cerrar()
    return lista == [("Flauta dulce", 12)] and not cortados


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
    for nombre, prueba in (("Lanzador", lanzador), ("Panel", panel), ("Varios músicos", varios_musicos),
                           ("Mis instrumentos", mis_instrumentos)):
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
