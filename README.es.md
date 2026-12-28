<p align="center"><img src="assets/app_icon.png" alt="" width="100"></p>
<h1 align="center">Mac Manager</h1>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <a href="https://github.com/wenkesong-li/MacManager/releases/latest">GitHub Releases</a></p>

Mac Manager reúne herramientas de mantenimiento y desarrollo en la barra de menús de macOS. Haz clic en **M** para consultar la CPU, la memoria y el espacio disponible. Haz doble clic para abrir la ventana principal o clic derecho para acceder a la lista de herramientas.

![Panel principal de Mac Manager con datos de ejemplo](assets/demo.png)

## Instalación

En un Mac con chip de Apple y macOS 14 o posterior, abre el [DMG](https://github.com/wenkesong-li/MacManager/releases/latest) y arrastra **Mac Manager** a **Aplicaciones**. Concede los permisos cuando uses cada función, por ejemplo, el de grabación de pantalla para hacer capturas.

El paquete 1.38.22 tiene una firma local y carece de notarización de Apple. macOS puede bloquear su apertura. Consulta las notas de la versión antes de instalarlo.

## Uso diario

- **Limpieza.** Inicia un análisis y comprueba las rutas y los tamaños antes de mover a la Papelera los elementos seleccionados.
- **Capturas.** Selecciona un área para añadir anotaciones, extraer texto o grabar un vídeo. Si solo quieres copiar una imagen al portapapeles, activa la copia y desactiva el guardado en disco.
- **Escritorio.** Fija tus accesos rápidos, activa el historial del portapapeles cuando lo necesites o evita el reposo mientras termina una tarea. También puedes explorar carpetas en varios paneles y comprimir archivos.

## Servicios locales

En **Developer Tools → Environment Control**, inicia una búsqueda rápida y revisa las rutas de instalación. Puedes gestionar MySQL, Redis y Nginx. El código fuente **1.38.23** añade el inicio directo de MinIO y Nacos 3.3.1. Para Nacos se usa Oracle JDK 17. Estas dos opciones aún no están disponibles en el DMG 1.38.22.

![Servicios locales y opciones de inicio de sesión en un entorno de ejemplo](assets/environment.png)

Para iniciar un servicio al entrar en tu cuenta, configura también Mac Manager para que se abra al iniciar sesión. La aplicación solo puede detener y reiniciar las instancias independientes que ella misma haya iniciado. En las pestañas contiguas puedes actualizar varios Skills y revisar paquetes de compilaciones anteriores conservando la versión más reciente de cada grupo.

## Verifica tú mismo que no hay telemetría

Las consultas de actualizaciones y de Skills pueden acceder a sus fuentes en Internet. Después de iniciar MinIO o Nacos, la aplicación comprueba su disponibilidad mediante la interfaz de red local.

La descarga de firmas de MalwareBazaar es opcional. Si hay una coincidencia con un archivo firmado, macOS puede consultar a Apple mediante OCSP para saber si el certificado de firma fue revocado.

Con la aplicación abierta, ejecuta este comando para consultar las conexiones de los procesos del paquete. La consulta solo muestra las conexiones abiertas en ese momento.

```bash
(
  app=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
  pids=$(ps -ww -axo pid=,comm= | awk -v prefix="$app/" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (index($0, prefix) == 1) print pid }' | paste -sd, -)
  if [ -n "$pids" ]; then
    ps -p "$pids" -o pid=,comm=
    lsof -nP -a -p "$pids" -i
  else
    echo "Mac Manager no está en ejecución."
  fi
)
```

Desde la raíz del repositorio, comprueba también las API de red y las URL incluidas en la aplicación y en sus componentes de actualización (`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`).

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

---

[Seguridad y privacidad](SECURITY.md) · [BSD-3-Clause](LICENSE)
