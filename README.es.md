# Mac Manager

<details>
<summary>Español · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · **Español** · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Versiones](https://github.com/wenkesong-li/MacManager/releases) · [Guía en chino](docs/USER_GUIDE.zh-CN.md)

Autor [文可颂](https://github.com/wenkesong-li) · [Repositorios del autor](https://github.com/wenkesong-li?tab=repositories) · [Repositorio del proyecto](https://github.com/wenkesong-li/MacManager)

Consulta el espacio libre o inicia un servicio desde la barra de menús. En la ventana principal puedes comparar versiones instaladas y organizar compilaciones por proyecto.

![Espacio libre y uso de CPU y memoria](assets/locales/es.jpg)

## Primeros pasos

> El paquete tiene una firma local y no está notarizado por Apple.

1. Esta guía corresponde al código 3.0.0. Revisa la versión, la arquitectura y las notas de firma antes de arrastrar **Mac Manager.app** a **Aplicaciones**.
2. Haz clic en [**M**](assets/menu_bar.png) para ver el estado del sistema y los accesos favoritos. El doble clic abre la ventana principal y el clic derecho muestra las herramientas.
3. En la biblioteca puedes reordenar u ocultar herramientas. En Ajustes, elige uno de los tres temas, configura atajos y concede solo los permisos necesarios.

**Actualizar desde la app** · Si instalaste la versión 1.38.28 desde un DMG, ve a **Ajustes → Información y actualizaciones → Buscar actualizaciones**. Mac Manager descarga solo los cambios cuando es posible o el paquete completo si es necesario. Antes de instalarlo, verifica la firma.

## Personaliza tu espacio

- En el panel M, abre la paleta para elegir el tema y el aspecto claro, oscuro o del sistema. La app sigue el orden de idiomas del Mac. En Ajustes puedes elegir entre 21 idiomas. Algunos detalles se muestran en inglés.
- Pulsa el disco para explorar el espacio o CPU y memoria para ordenar los procesos por consumo. El nombre que edites en Inicio también aparece en el panel M.
- Inicio sugiere hasta tres herramientas que hayas abierto al menos tres veces en 14 días. Usa el botón secundario para quitar una sugerencia. Desactivarlas borra los recuentos locales y conserva los accesos fijados.

<img src="assets/tray-theme.png" width="340" alt="Personaliza tu espacio">

## Dónde encontrar cada función

| Sección | Acciones |
| --- | --- |
| **Limpieza** | Revisa cachés, registros, la papelera y los resultados del análisis de malware. Consulta procesos e ítems de inicio en Rendimiento. |
| **Apps y privacidad** | Comprueba las apps y extensiones antes de eliminarlas, busca actualizaciones y revisa los permisos. |
| **Archivos** | Encuentra duplicados y archivos grandes, compara carpetas en paralelo, descomprime archivos y añade acciones al Finder. |
| **Herramientas diarias** | [Selecciona una zona](assets/capture.png) para anotar, reconocer texto, traducir o grabar. [Recorta o gira imágenes](assets/viewer.png) y busca en el historial del portapapeles. |
| **Evitar el reposo** | [Programa un temporizador](assets/awake.png). Para trabajar con la tapa cerrada se necesita alimentación externa y autorizar el asistente. |

## Entorno de desarrollo local

Abre **Developer → Environments → Quick scan**. Añade la carpeta de instalación si falta alguna herramienta. Verifica la versión y la ruta del ejecutable antes de iniciar un servicio.

![Servicios detectados con su versión y estado](assets/environment.png)

- [Inicia o reinicia](assets/service-start.png) instalaciones compatibles de MySQL, Redis, Nginx, MinIO y Nacos. Activa el inicio de Mac Manager al iniciar sesión antes de automatizar el de apps o servicios independientes.
- Detén el servicio gestionado antes de [cambiar puertos](assets/service-ports.png). Las opciones de contraseña dependen del servicio. Revisa de nuevo el inicio automático tras cambiar la configuración.
- Compara las versiones instaladas de JDK, Node.js y Python con las [publicadas](assets/versions.png) e instala las compatibles. Cambiar la versión predeterminada solo afecta a terminales nuevos.
- Instala paquetes con Homebrew o despliega contenedores compatibles de MySQL, PostgreSQL y Redis con Docker local.
- Revisa el origen de los Skills antes de actualizarlos en lote. En [AI Cache & Builds](assets/ai-builds.png), comprueba en el Finder las compilaciones por proyecto y versión antes de enviarlas a la papelera.

> Al salir, Mac Manager detiene los servicios independientes que inició directamente. Homebrew gestiona los suyos. Detén las compilaciones y haz una copia de los datos importantes antes de borrar de forma permanente.

## Compilar desde el código fuente

En un Mac con chip de Apple, prepara Git, Swift 6 y Python 3. Omite `--app-only` para crear un DMG. Las actualizaciones firmadas requieren [configuración adicional](docs/IN_APP_UPDATES.md).

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Verifica tú mismo que no hay telemetría</summary>

Las consultas de versiones y la instalación de paquetes pueden contactar con los proveedores. Los comandos siguientes examinan el paquete instalado.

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

</details>

## Condiciones de uso

Los contenidos originales nuevos de Mac Manager 3.0 son exclusivamente para uso no comercial. El código de terceros y el código preexistente conservan sus licencias originales. [LICENSE](LICENSE) · [Seguridad y privacidad](SECURITY.md)
