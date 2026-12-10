# NextMeeting

App nativa de barra de menús para macOS que muestra tu próxima reunión de Google Calendar
(«Daily en 25 min»), te avisa un minuto antes y te deja entrar al Meet/Zoom/Teams con un clic.

- Swift + AppKit, sin navegador interno: unos 15–30 MB de RAM.
- Lee Google Calendar directamente por su API (solo lectura). No hace falta añadir la cuenta al Mac.
- El token de Google se guarda en el Llavero de macOS.
- Ignora eventos de día completo, rechazados, «fuera de la oficina» y «ubicación de trabajo».

## Requisitos

- macOS 13 o superior
- Herramientas de línea de comandos de Xcode: `xcode-select --install`

## Configuración

La app necesita unas credenciales OAuth de Google (gratis, sin tarjeta):

1. Entra en <https://console.cloud.google.com/> con tu cuenta de trabajo y crea un proyecto (p. ej. `next-meeting`).
2. **APIs y servicios → Biblioteca** → busca **Google Calendar API** → **Habilitar**.
3. **Google Auth Platform → Branding / Pantalla de consentimiento**: pon un nombre (NextMeeting) y tu email.
   En **Audiencia** elige **Interno** si te deja (cuentas de Google Workspace); así no hace falta verificar la app.
   Si solo te deja **Externo**, añádete como usuario de prueba.
4. **Clientes → Crear cliente** → tipo **App de escritorio** → **Crear** → **Descargar JSON**.
5. Guarda ese archivo como:

   ```
   ~/Library/Application Support/NextMeeting/credentials.json
   ```

   (Desde el menú de la app: **Abrir carpeta de configuración**.)

6. En el menú de la app: **Iniciar sesión con Google…**

## Compilar e instalar

```bash
./scripts/build-app.sh --install
```

Compila, copia `NextMeeting.app` a `/Applications` y la abre. En el menú puedes activar **Abrir al iniciar sesión**.

## Ajustes en el código

En `Sources/NextMeeting/AppDelegate.swift`:

- `notifyLead`: cuánto antes avisa (60 s por defecto).
- `titleHorizon`: hasta cuántas horas vista muestra la próxima reunión en la barra (12 h).
- `maxTitleLength`: longitud máxima del título en la barra.
