# Night Runner en Roblox

Versión de Roblox del juego. La versión web (carpeta de arriba) **no se toca**:
quedó guardada en GitHub con la etiqueta `version-web`.

El código está en Luau dentro de `src/` y se pasa a Roblox Studio con
**Rojo** (gratis), así todo queda guardado en GitHub y no solo dentro de Studio.

## Qué hay por ahora (partes 1 a 4)

- El pasillo infinito con los huecos, generado igual que en la web
  (cambia en cada partida). Las casillas son cuadradas: las imágenes de las
  paredes ya no se estiran.
- **W**: un paso adelante · **S**: mirar atrás · **A / D**: mirar a un hueco.
- Contador de pasos `歩` y avisos `◄ A` / `D ►`.
- Niebla negra y piso a cuadros. La puerta del paso 1000 (por ahora solo una pared roja).
- **F** linterna · **E** recoger · **TAB** inventario · **M** mapa.
- **Bob** (desde el paso 100): aparece detrás tuyo. Si no lo mirás se acerca;
  mirarlo con **S** lo frena y con la linterna prendida lo deshace. Si llega,
  te atrapa: susto, pantalla final y **W** para volver a empezar.
- **La Muñeca** (desde el paso 12): aparece en un hueco adelante. Mirarla sin
  luz o quedarte quieto al lado de su hueco hace que te atrape; con la linterna
  se deshace. En Roblox es la foto de una muñeca antigua (la cara de la web
  tiene sangre y Roblox no la permite). Hay dos fotos: `look` en
  `Config.ENTITY_TYPES.muneca` elige "oscura" o "clara".

### Modo de prueba (barra de comandos de Studio, durante Play)

- `workspace:SetAttribute("PruebaIr", 120)` → salta a la columna 120.
- `workspace:SetAttribute("PruebaMirar", math.pi)` → mira hacia atrás (0 = adelante).
- `workspace:SetAttribute("PruebaBob", true)` → Bob aparece ya.
- `workspace:SetAttribute("PruebaDar", "linterna")` → te da la linterna (o "mapa").
- `workspace:SetAttribute("PruebaEntidad", "muneca")` → la Muñeca aparece ya;
  `workspace:GetAttribute("PruebaEntidadEn")` dice en qué columna y lado.
- `workspace:SetAttribute("PruebaMuneca", "clara")` → cambia la foto de la Muñeca.
- `workspace:SetAttribute("PruebaPuerta", true)` → el pasillo sigue después de la
  puerta del paso 1000 sin pasar por la tienda.
- `workspace:SetAttribute("PruebaTienda", true)` → entrás a la tienda ya.
- `workspace:SetAttribute("PruebaTiendaPos", Vector3.new(x, y, ángulo))` → dentro de la
  tienda (o la trastienda), te para en esa casilla mirando hacia ese ángulo.
  Con `PruebaDar` "llaveStaff" se abre la puerta "SOLO PERSONAL" (5.5, 1.8, -math.pi/2).
- `workspace:SetAttribute("PruebaDar", "llave")` → te da la llave de la puerta del
  paso 1000 (con `PruebaIr` 1000 quedás a un paso de ella). Sin llave, quedarte
  4 s frente a la puerta (o apretar E) dispara el final con el Corredor.
- `workspace:SetAttribute("PruebaCalma", true)` → no aparecen entidades (para probar tranquilo).
- `workspace:SetAttribute("PruebaNueva", "novia")` → aparece ya una entidad nueva ("novia",
  "colgado", "hueco", "oyente", "devoradora"); `NuevaActiva` dice cuál está y en qué fase.
- `workspace:SetAttribute("PruebaLinterna", true)` / `false` → prende o apaga la linterna.
- `workspace:SetAttribute("PruebaReiniciar", true)` → vuelve a empezar (sin apretar W).
- `workspace:GetAttribute("Monedas")` → cuántas monedas juntaste.
- `workspace:SetAttribute("PruebaSusto", "muneca")` → el susto de esa entidad ya ("ojo" = Bob,
  "muneca", "sombra" = Boba, "corredor", "asaltador", y las nuevas); W para volver a empezar.
- `workspace:GetAttribute("PresionHuecos")` → cuántos huecos con entidad dejaste atrás
  (cada uno hace que todas las entidades, menos el maniquí, aparezcan un poco más seguido).
- `PruebaTemblor`, `PruebaAviso` (el aviso de 4 entidades) → pasan ya. `PruebaVidrio` → la
  pared "help" más cercana empieza a romperse (`PruebaVidrioEn` dice cuál).
- `PruebaObservador` / `PruebaNino` (con una columna), `PruebaCorredor`,
  `PruebaAlucinacion`, `PruebaAsaltador`, `PruebaManiqui`, `PruebaCartel` → aparecen ya.

## Cómo probarlo

1. Instalá **Roblox Studio** (https://create.roblox.com).
2. Bajá **Rojo**: en https://github.com/rojo-rbx/rojo/releases bajá el archivo
   `rojo-...-windows-x86_64.zip`, descomprimilo y dejá `rojo.exe` en esta carpeta
   (`Juego/roblox`).
3. Abrí una terminal en `Juego/roblox` y ejecutá:

   ```
   .\rojo.exe build -o NightRunner.rbxl
   ```

4. Abrí `NightRunner.rbxl` con Roblox Studio y apretá **Play** (F5).

### Para trabajar sin tener que reconstruir cada vez (opcional)

1. En Studio: **Toolbox → Plugins → buscar "Rojo"** e instalarlo.
2. En la terminal: `.\rojo.exe serve`
3. En Studio, en la pestaña del plugin Rojo: **Connect**. Cada cambio en `src/`
   aparece solo en Studio.

## Subir imágenes y sonidos

Roblox no usa los archivos directamente: hay que subirlos y usar su ID.

1. En Studio: **View → Asset Manager → Import** (o "Bulk Import") y elegí, por
   ejemplo, `imagenes/Gatito.webp` (si no lo acepta, convertilo a PNG).
2. Clic derecho sobre la imagen subida → **Copy Asset ID**.
3. Pegalo en `src/shared/Config.luau`, por ejemplo:
   `Gato = "rbxassetid://1234567890",`
4. Igual para los pasos (`sonidos/footstep_concrete_000.ogg` …) en
   `Config.SOUNDS.Pasos`.

Roblox revisa (modera) todo lo que se sube. Los sonidos tienen un límite de
subidas por mes según la cuenta.

## Lo que falta (próximas partes)

1. Entidades, una por una (el Observador, Boba, el Corredor,
   Niño, el Asaltador, alucinaciones, el maniquí del pasillo, el cartel…).
2. Eventos: temblor, vidrio, gatito, aviso de entidades, ambiente.
3. La tienda (con el maniquí 3D) y la habitación del personal.
4. Pasar los sonidos generados por código a archivos de audio.

## Menú, idiomas, rankings y donaciones

- El juego arranca en el menú (`src/client/Menu.luau`): JUGAR, OPCIONES (idioma), TOP RANKINGS
  (top mundial, top semanal con filtros 100/50/20/10, tus pasos) y DONACIONES (5 a 1.000.000 R$ y top de donadores).
- Idiomas en `src/shared/Lang.luau`: inglés (predeterminado), español, portugués y japonés.
- El servidor (`src/server/Datos.server.luau`) guarda récords, rankings, idioma y donaciones en DataStores.
  **Solo funciona con el juego publicado**; sin publicar, el menú avisa "funciona cuando el juego esté publicado".
- Al publicar: activar "Habilitar acceso de Studio a servicios de API", crear 8 productos de desarrollador
  (uno por monto) y poner sus números en `Config.DONACIONES`.
- En la pantalla de muerte, M vuelve al menú.
- Prueba: `workspace:SetAttribute("PruebaMenu", "opciones")` (también `rankings`, `mios`, `donaciones`,
  `lista:mundial`, `lista:semanal`, `lista:donadores`, `filtro:20`, `idioma:es`, `jugar`).

## Compras con monedas (ventana de error cada 500 pasos)

- `src/client/Ventana.luau` dibuja la ventana; la lógica está en el bloque `ofertas` de `Main.client.luau`.
- Paso 500: escudo (3) y llave (4). Desde el paso 1500 (en el 1000 está la puerta): escudo si no lo tenés
  y un boost de pasos por 1 minuto (1500 → x2, 2000 → x3 … 4000 → x7; cuesta x+1 monedas). Con escudo: dos boosts.
- Se cuentan los pasos caminados (casillas), así el boost no adelanta ventanas ni dificultad.
- La ventana espera a que no haya entidades; abierta no se camina ni aparece nada, y después hay 4 s de gracia.
- Dificultad (`Config.AGRESIVIDAD`): desde el paso 1000, cada 1000 pasos las esperas entre entidades bajan
  un 8 % (tope 35 %); con 2 entidades el aumento se frena y con 3 no aparece ninguna.
- Las monedas las cuenta el servidor (`Moneda`, `Comprar`) y son de cada partida: al morir volvés a 0.
- Cada opción muestra la imagen del objeto (o un cartel "x4" para los boosts).

## Celular (modo táctil)

- `src/client/Tactil.luau` detecta pantalla táctil sin teclado y el juego se pone solo en modo celular.
- Botones (`Tactil` ScreenGui): abajo a la izquierda ▲ avanzar y ▼ mirar atrás; abajo a la derecha ◄ ►,
  y arriba de esos la linterna y el mapa si los tenés. Van sobre los costados con ojos; si no hay
  costados anchos, en las esquinas. En la tienda ▲▼ caminan y ◄ ► giran mientras se mantienen.
- Lo demás se toca directamente: los avisos ("abrir la puerta", "esconderse"), los objetos del
  inventario, la pestaña TAB, el diálogo y sus respuestas, "saltear", y en la pantalla de muerte
  cada mitad del texto (otra vez / menú). Los botones llaman a las mismas funciones que el teclado.
- Al lado del último objeto hay una pestañita ◄ que esconde los objetos (como TAB); queda una ► para volver a mostrarlos.
- Se apaga el joystick de Roblox (`GuiService.TouchControlsEnabled = false`).
- Prueba en Studio: `workspace:SetAttribute("PruebaCelular", true)` (false o nil para volver).
- Vertical: `StarterGui.ScreenOrientation = Sensor` (en `default.project.json`) deja girar el celular.
  Con la pantalla parada, `layoutScreen` pone la vista del pasillo alta en el medio (FOV ajustado),
  y todos los botones en la franja de abajo: ▲ y ▼ a la izquierda, ◄ ► a la derecha, linterna y mapa
  arriba de esos. El menú se centra dentro de la vista y la ventana de compra se achica para entrar.
- Las GUIs usan `ScreenInsets = None` y miden con `AbsoluteSize`, así las franjas negras tapan también
  el notch y la barra de inicio (el área segura se lee de una ScreenGui "ZonaSegura" y se limita).

## Imágenes de los objetos (ítems clásicos de Roblox)

- `Config.IMAGES` usa miniaturas del catálogo (`rbxthumb://type=Asset&id=…`): gratis, no hay que subir nada,
  y con fondo transparente. `Config.cropIcon` recorta el margen de la miniatura en los íconos.
- Linterna: Flashlight (116040770) · Mapa: pergamino (125013830) · Mapa actualizado: brújula (14864611) ·
  Llave: llave esqueleto (2506343663) · Llave personal: llave dorada (1016142422) · Escudo: escudo de Redcliff (2257540882).

## Descansos (la tienda otra vez en los pasos 3000 y 5000)

- `Config.DESCANSOS`: en esos pasos hay otra puerta; se abre sin llave (ya desbloqueaste la tienda en el 1000).
- Adentro no hay cinemática ("また来ましたね :)") y, además de los objetos de siempre, hay tres cajones
  con boosts gratis x3, x4 y x5 (`TIENDA.BOOST_STOCK`, ítems `boost3/4/5`).
- Al salir (por EXIT o porque se acaba el tiempo) arrancan en cadena: x5, después x4, después x3,
  un minuto cada uno. Un boost que tenías se pausa en la tienda y entra en la cadena.
- El servidor acepta los pasos de más con `Comprar("regalo", m)`: como mucho un regalo de cada tipo
  por descanso alcanzado.
- Antes de cada puerta de descanso tampoco aparecen entidades (`SHOP_CALM_COLUMNS`).
- Pruebas: `PruebaMonedas` (fija el saldo, solo Studio), `PruebaOferta` (abre la de ese paso),
  `PruebaComprar` (1, 2 o 3 = cancelar).
