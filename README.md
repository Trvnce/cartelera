<p align="center">
  <img src="branding/readme/cabecera.png" alt="Cartelera" width="640">
</p>

# Cartelera Madrid

Cartelera personal de cine para Madrid, centrada en salas de autor, ciclos, reestrenos y
pases especiales. Lee la web de cada cine, junta los pases en un formato común, marca lo
especial y lo enseña en una app para Android y en una web estática que se abre con doble clic.

## Descargar

<p>
  <a href="https://play.google.com/store/apps/details?id=io.github.trvnce.cartelera"><img alt="Disponible en Google Play" src="https://play.google.com/intl/en_us/badges/static/images/badges/es_badge_web_generic.png" height="72"></a>
</p>

Descárgala en [Google Play](https://play.google.com/store/apps/details?id=io.github.trvnce.cartelera)
o con el APK de la [última versión](https://github.com/Trvnce/cartelera/releases/latest). La app avisa
cuando hay una nueva.

## Capturas

<table>
  <tr>
    <td><img src="branding/readme/01_peliculas.jpg" alt="Películas" width="240"></td>
    <td><img src="branding/readme/02_ficha.jpg" alt="Ficha de una película" width="240"></td>
    <td><img src="branding/readme/03_pases.jpg" alt="Pases por cine" width="240"></td>
  </tr>
  <tr>
    <td align="center">Películas</td>
    <td align="center">Ficha</td>
    <td align="center">Pases</td>
  </tr>
  <tr>
    <td><img src="branding/readme/04_agenda.jpg" alt="Agenda" width="240"></td>
    <td><img src="branding/readme/05_favoritas.jpg" alt="Favoritas" width="240"></td>
    <td><img src="branding/readme/06_filtros.jpg" alt="Filtros" width="240"></td>
  </tr>
  <tr>
    <td align="center">Agenda</td>
    <td align="center">Favoritas</td>
    <td align="center">Filtros</td>
  </tr>
</table>

## Uso (lectores en Python y web)

```bash
python -m pip install -r requirements.txt
python -m cartelera.run            # lee todas las fuentes y regenera web/data.js
```

Después, abre `web/index.html` en el navegador (no hace falta servidor).

- `python -m cartelera.run golem cba`: lee solo esas fuentes.
- `python -m cartelera.run --fresh`: ignora la caché (por defecto no repite una petición durante 3 h).
- El código de salida es 1 si alguna fuente falla. La web avisa en el pie y, de esa fuente,
  sigue mostrando lo último que se leyó bien.

## Fuentes (MVP)

| id | Cine | De dónde | Sala | Precio |
|---|---|---|---|---|
| `filmoteca` | Cine Doré | tienda sacatuentrada (HTML, todas sus páginas: hasta final de mes) | sí | 3 € general |
| `cineteca` | Cineteca Madrid | /programacion + ficha de cada título | sí | — |
| `renoir` | Princesa, Retiro, Plaza de España | /cine/<cine>/cartelera/?fecha= | sí | tarifa online por día |
| `golem` | Golem Madrid | /golem/golem-madrid/AAAAMMDD | no | tarifa por día y hora |
| `embajadores` | Embajadores Glorieta y Río | /madrid/ (atributos data-*) | sí | — |
| `verdi` | Verdi Madrid | JSON de su web /api/get-events | no | **precio de cada pase** |
| `cba` | Cine Estudio (Círculo de Bellas Artes) | /cine-estudio/ (2 semanas) | única | ciclo 5,50 € · estreno 8 € |
| `academia` | Academia de Cine | /actividades/ | única | — (muchos pases solo para académicos) |
| `berlanga` | Sala Berlanga | API WordPress (actividades de cine) + ficha | única | — (avisa si está agotado) |
| `equis` | Sala Equis | PDF mensual, leído por columnas + carteles de /taquilla/ | única | — |
| `casamerica` | Casa de América (Sala Iberia) | /cine + ficha | Iberia | gratis si es entrada libre |
| `pce` | Pequeño Cine Estudio | /en-cartel (Wix, la semana entera); todo en V.O. | única | — |
| `artistic` | Artistic Metropol | API de su calendario WordPress (un evento por pase, sin los privados) | sí | — |
| `callao` | Cines Callao | horarios de ReservaEntradas (sala, butacas, 3D, compra directa) + /cartelera-de-cine/ y ficha (ciclo, versión, director) | sí | tarifa por día |
| `mk2palacio` | mk2 Palacio de Hielo | /es/cartelera (una página, ~8 días + eventos sueltos; VOSE marcada) | no | — |
| `plazacoslada` | Cines Plaza Coslada | tienda sacatuentrada (/es/hoy trae todos los días) + ficha (versión, director) | no | — |
| `larambla` | Cines La Rambla (Coslada) | venta de Kinetike, día a día (formulario) + ficha (versión) | sí | — |
| `spazio` | Spazio Cines (Parla) | spaziocines.es, portada + ficha; solo el día en curso | sí | — |
| `ecartelera` | mk2 Cine Paz, Yelmo Ideal, Cinesa Príncipe Pío, Kinépolis Ciudad de la Imagen, Yelmo Rivas H2O | eCartelera, una página por cine y día | no | tarifa publicada en eCartelera |

Las tarifas calculadas (Renoir, Golem, Círculo, Callao, eCartelera) no conocen festivos ni descuentos personales.
eCartelera no tiene sesiones (medido el 17-11-2026) de Pequeño Cine Estudio, Callao, Capitol,
Palacio de la Prensa, Zoco Majadahonda, Artistic, Arapiles ni Casa de México: esas salas
necesitan lector propio. Pequeño Cine Estudio, Artistic y Callao ya lo tienen (09-12-2026).
mk2 Palacio de Hielo también (09-12-2026): eCartelera solo daba 2 días sueltos y su web trae 8.
SensaCine sí las lista, pero en su HTML solo trae el día de hoy (el resto lo carga por
JavaScript desde /_/, que su robots.txt prohíbe) y marca «doblada» pases que son VOSE.

**Pósters**: cada lector guarda el cartel que da su web; si no lo da, se reutiliza el de otro cine
con el mismo título o se lee una vez la `og:image` de la ficha (`cartelera/posters.py`, guardado en
la tabla `posters` de SQLite).

## TMDB y Letterboxd (app)

La app completa cada película con su ficha de **TMDB** (póster, sinopsis en castellano, reparto,
género, país, nota y tráiler) y con **Letterboxd** (nota media, enlace, watchlist y vistas).

- TMDB necesita una clave de su API: se pasa al compilar con `--dart-define=TMDB_API_KEY=…`
  (en GitHub, el secreto `TMDB_API_KEY`). Nunca va en el código. Sin ella la app funciona igual,
  sin fichas. El emparejamiento usa el IMDb del cine si lo da y, si no, título + director o año;
  ante la duda deja la película sin ficha (`app/lib/data/meta/tmdb.dart`).
- Letterboxd se lee de la web pública del perfil (watchlist y vistas, sin contraseña), despacio,
  o de la app de Letterboxd parcheada con el puente si está instalada (`app/lib/data/meta/letterboxd.dart`).
- Filtros «Solo mi watchlist» y «Ocultar las que ya he visto», orden «Mejor nota», aviso
  «Watchlist · ya hay sesión» en la cartelera y notificación cuando una película de la
  watchlist llega a algún cine.

This product uses the TMDB API but is not endorsed or certified by TMDB.

## Cómo está hecho

- `cartelera/sources/*.py`: un lector por cine; todos devuelven `Session` (`cartelera/model.py`).
- `cartelera/classify.py`: etiquetas de cinéfilo (coloquio, presentación, preestreno, 35/70 mm,
  restaurada, festival, clásico, reestreno si la película tiene 15 años o más, ciclo).
- `cartelera/http.py`: una petición cada 1,5 s por web, caché en `cache/`, certificados del sistema
  (`truststore`; Embajadores no envía el intermedio).
- `data/cartelera.db`: histórico en SQLite (cada pase con su primera y última vez vista, y un
  registro de cada lectura por fuente).
- `web/`: `index.html` + `app.js` + `style.css`; lee `web/data.js`.

## Siguientes pasos posibles

1. Pequeño Cine Estudio, Zoco Majadahonda, Conde Duque, La Casa Encendida, Reina Sofía, Cineclub de Toledo.
2. Programa mensual completo de la Filmoteca (PDF) para ver más allá de 3 días.
3. Contraste con la agenda abierta del Ayuntamiento (datos.madrid.es, dataset 206974) y con eCartelera.
4. Ejecución diaria programada (Programador de tareas de Windows o el NAS).

