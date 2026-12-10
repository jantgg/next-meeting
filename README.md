# NextMeeting

App nativa de barra de menús para macOS que muestra tu **próxima reunión de Google Calendar**,
te avisa un minuto antes y te deja entrar al Meet, Zoom o Teams con un clic.

```
📅 Daily en 25 min
```

Nace como alternativa ligera a Notion Calendar: es Swift + AppKit sin navegador embebido,
así que ocupa **unos 15–50 MB de RAM** en lugar de cientos.

## Qué hace

- **Barra de menús:** la próxima reunión con cuenta atrás («Daily en 25 min»), hasta 12 h vista.
  Durante una reunión: «Daily · quedan 10 min».
- **Menú:** reuniones de hoy y mañana. Clic en una para entrar a la videollamada
  (o abrir el evento si no tiene). Atajo **⌘J** para unirte a la siguiente.
- **Avisos:** notificación de macOS 1 minuto antes; al pulsarla entras a la llamada.
- **Filtra el ruido:** ignora eventos de día completo, los que has rechazado,
  «fuera de la oficina» y «ubicación de trabajo».
- **Detecta enlaces** de Google Meet, Zoom, Teams, Webex y Whereby (en la conferencia,
  la ubicación o la descripción del evento).
- **Privada:** solo pide permiso de **lectura** del calendario, habla directamente con Google
  (sin servidores intermedios) y guarda el token en el Llavero de macOS.

## Requisitos

- macOS 13 o superior
- Herramientas de línea de comandos de Xcode:

  ```bash
  xcode-select --install
  ```

## Instalación

```bash
git clone https://github.com/jantgg/next-meeting.git
cd next-meeting
./scripts/build-app.sh --install
```

Compila la app, la copia a `/Applications` y la abre. Verás un icono de calendario en la barra de menús.

## Configuración de Google (una sola vez, ~10 min)

La app necesita sus propias credenciales OAuth de Google. Son **gratis**: no hace falta tarjeta
ni activar facturación, y la API de Calendar no tiene coste.

### 1. Crear un proyecto

1. Entra en <https://console.cloud.google.com/projectcreate> con la cuenta de Google cuyo calendario quieres ver.
2. Ponle un nombre (por ejemplo `next-meeting`) y pulsa **Crear**.

### 2. Activar la API de Google Calendar

1. Con el proyecto seleccionado, ve a
   [APIs y servicios → Biblioteca → Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com).
2. Pulsa **Habilitar** y comprueba que el estado pasa a **Habilitada**.

### 3. Configurar la pantalla de consentimiento

1. Ve a [Google Auth Platform](https://console.cloud.google.com/auth/overview) y pulsa **Comenzar**.
2. **Información de la app:** nombre `NextMeeting` y tu email como correo de asistencia.
3. **Público:**
   - **Interno** si usas una cuenta de Google Workspace (empresa). Es lo más cómodo:
     no hay que verificar la app y el acceso no caduca.
   - **Usuarios externos** si usas una cuenta personal de Gmail. En ese caso, en **Público → Usuarios de prueba**,
     añade tu propio email. (En modo prueba, Google caduca el acceso cada 7 días y tendrás que volver a iniciar sesión.)
4. **Información de contacto:** tu email.
5. Acepta la política de datos de usuario y pulsa **Crear**.

### 4. Crear el cliente OAuth

1. Ve a [Google Auth Platform → Clientes → Crear cliente](https://console.cloud.google.com/auth/clients/create).
2. **Tipo de aplicación:** **App de escritorio**. Nombre: el que quieras.
3. Pulsa **Crear** y luego **Descargar JSON**.

### 5. Darle las credenciales a la app

Guarda el JSON descargado con este nombre exacto:

```
~/Library/Application Support/NextMeeting/credentials.json
```

Puedes abrir esa carpeta desde el menú de la app → **Abrir carpeta de configuración**, o con:

```bash
mkdir -p ~/Library/Application\ Support/NextMeeting
mv ~/Downloads/client_secret_*.json ~/Library/Application\ Support/NextMeeting/credentials.json
```

> ⚠️ Ese archivo contiene el secreto de tu cliente OAuth: no lo subas a ningún repositorio.
> El `.gitignore` ya lo excluye.

### 6. Iniciar sesión

1. Menú de NextMeeting → **Iniciar sesión con Google…**
2. Se abre el navegador: elige tu cuenta y pulsa **Permitir**.
3. Cuando veas «Listo ✅», cierra la pestaña. En unos segundos aparecerá tu próxima reunión.
4. Si macOS pregunta si NextMeeting puede enviar notificaciones, di que **sí**.

Para que arranque sola: menú → **Abrir al iniciar sesión**.

## Problemas frecuentes

**No veo el icono en la barra de menús.**
macOS esconde los iconos que no caben (sobre todo en MacBooks con notch) o los manda a la zona de
iconos ocultos (la flechita). Soluciones:

- Mantén **⌘** y arrastra el icono de NextMeeting a la parte visible de la barra.
- Revisa **Ajustes del Sistema → Barra de menús** y deja NextMeeting como permitida/visible.
- Mientras tanto, abre NextMeeting desde **Spotlight** (⌘ + Espacio → «NextMeeting»):
  el menú aparece junto al ratón.

**Al iniciar sesión, Google dice «Acceso bloqueado» o «app no verificada».**
- Si elegiste **Usuarios externos**, comprueba que tu email está en **Usuarios de prueba**.
- Si elegiste **Interno**, la cuenta con la que inicias sesión tiene que ser de la misma organización
  que el proyecto.
- Los cambios en Google Cloud pueden tardar unos minutos en aplicarse: espera y vuelve a intentarlo.

**Sale «⚠️ Calendar API 403».**
La API de Google Calendar no está habilitada en el proyecto (paso 2).

**No me llegan los avisos.**
Revisa **Ajustes del Sistema → Notificaciones → NextMeeting** y que no tengas activo un modo
de concentración (No molestar).

**macOS pide acceso al Llavero tras recompilar.**
Es normal: cada compilación lleva una firma local nueva. Pulsa **Permitir siempre**.

**Quiero cambiar de cuenta.**
Menú → **Cerrar sesión de Google** y vuelve a iniciar sesión.

## Personalizar

En [`Sources/NextMeeting/AppDelegate.swift`](Sources/NextMeeting/AppDelegate.swift):

| Ajuste | Por defecto | Qué controla |
| --- | --- | --- |
| `notifyLead` | `60` s | Cuánto antes de la reunión salta el aviso |
| `titleHorizon` | `12` h | Hasta cuántas horas vista se muestra la próxima reunión en la barra |
| `maxTitleLength` | `24` | Longitud máxima del título en la barra |

Después, vuelve a compilar e instalar:

```bash
./scripts/build-app.sh --install
```

## Desinstalar

```bash
pkill -x NextMeeting
rm -rf /Applications/NextMeeting.app ~/Library/Application\ Support/NextMeeting
```

Y, si quieres, borra la entrada `com.jantgg.NextMeeting` desde la app Llaveros.

## Cómo funciona

| Archivo | Qué hace |
| --- | --- |
| `AppDelegate.swift` | Icono y menú de la barra, temporizadores y notificaciones |
| `GoogleAuth.swift` | OAuth 2.0 para apps de escritorio (redirección a `127.0.0.1` + PKCE) |
| `LoopbackServer.swift` | Mini servidor HTTP local que recibe la respuesta de Google al iniciar sesión |
| `CalendarService.swift` | Llama a la API de Google Calendar y filtra los eventos |
| `Keychain.swift` | Guarda el refresh token en el Llavero |

La app consulta el calendario principal cada 2 minutos (y al despertar el Mac), y actualiza
la cuenta atrás cada 15 segundos.
