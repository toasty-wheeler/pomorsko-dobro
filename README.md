<p align="center"><img src="assets/icon/icon.png" width="160" alt="Pomorsko dobro app icon"></p>

# Pomorsko dobro

Flutter app (Android 8.0+ / iOS 16+) that maps beaches on Croatia's maritime
domain and shows whether each one is **in general public use** (opća upotreba)
or **under concession** (koncesija – borrowed from the state).

## Download
Android 8.0+: get the APK from the [latest release](https://github.com/toasty-wheeler/pomorsko-dobro/releases/latest).

## Features
- Map of Croatia (OpenStreetMap). The overview (zoom 6–8) is bundled with the app
  (`assets/tiles`, `tool/fetch_overview_tiles.py`), so it shows instantly and offline.
  Panning keeps the map centre over Croatia's land and sea (`lib/ui/map_limits.dart`),
  so the map can't be dragged over to Italy, Bosnia or Hungary.
- **State maritime-domain layer** (anchor button), from pomorsko-dobro.mmpi.hr:
  marinas, fish farms, fuel stations, shipyards, infrastructure and other state
  concessions with holder, end date and decision links; sub-concessions; port areas;
  and determined maritime-domain boundaries. Dots when zoomed out, outlines from zoom 12;
  tap one for its details. Refresh with `tool/sources/mmpi_portal.py`.
- Every beach is a pin: **green / umbrella = public**, **blue / shop = public with
  municipal permits** (dozvole: sunbed rental, kiosks…), **orange / key = concession**,
  **grey / clock = concession expired** (counts as public again).
- **Every other beach on the coast** (about 3,200, from OpenStreetMap and the IZOR
  testing sites) is a **green dot = public, nothing registered**, with its outline from
  zoom 13. Only concessions and permits are registered; all other maritime domain is in
  general use by law. The app's concession and permit data does not yet cover every
  municipality, and the beach panel says so.
- **Sea quality** (water-drop button): IZOR's bathing-water testing sites coloured by
  the season's annual grade (blue excellent, green good, yellow sufficient, red poor).
  Tap a dot for the site, or open any beach: its panel shows the nearest testing site
  within 500 m and links to all its samples on IZOR's map.
- **Filters** ("Filteri" chip): surface (sand, pebble, rock, paved) and amenities
  (naturist, dogs allowed, wheelchair access, lifeguard, shower) from OpenStreetMap tags,
  plus "Izvrsno more" (nearest IZOR site graded excellent). Surfaces are alternatives,
  amenities must all match; the sheet shows the live match count. OSM tagging is
  incomplete (about 1,700 beaches have a surface, a few dozen have amenities), so a
  filter hides beaches nobody has tagged yet.
- **Weather and sea forecast** in every beach panel: now plus 5 days of weather, air
  temperature, rain chance, UV, wind with its Adriatic name (bura, jugo, maestral…),
  sea temperature and waves, from [Open-Meteo](https://open-meteo.com) (free, no key;
  its free tier is for non-commercial use, so a commercial release needs their paid plan).
- **"Vodi me" guidance, works offline:** follows GPS towards the beach with a dashed
  line, distance and direction ("1,2 km sjeverozapadno"), "Stigli ste!" on arrival.
  GPS needs no internet, and flutter_map keeps every map tile you have viewed in an
  on-device cache (up to 1 GB), so browse the area once on Wi-Fi before you go.
  "Google karte" still opens turn-by-turn directions.
- Several micro-locations on one parcel share a pin; tapping it shows a chooser.
  Icons differ too, so the distinction doesn't rely on colour alone.
- Tap a pin (or a drawn concession area) → bottom panel with status, what it
  means for you, concessionaire, activity, validity (days remaining / expired),
  area, grantor, decision number, cadastral parcels, facilities, directions,
  and a button to check the parcel in the official OSS map.
- Filter: All / Public / Permits / Concessions (Public includes the unregistered beaches). Search by beach, place or concessionaire.
- "?" explainer: maritime domain vs concession (Zakon o pomorskom dobru i
  morskim lukama, NN 83/2023).
- Cadastral parcels layer (layers button): real parcel outlines from DGU,
  loaded at zoom ≥ 16. Tap a parcel → parcel number, cadastral municipality
  code, area, link to OSS. Each beach panel also looks up the official parcel
  under the beach live.
- "My location" + distance to beach.

## Run
```bash
flutter pub get
flutter run                       # demo data
flutter run --dart-define=BEACHES_URL=https://your.server/beaches.geojson --dart-define=DEMO_DATA=false
```
Built with Flutter 3.50 (Dart 3.14). Targets: `minSdk = 26` in `android/app/build.gradle.kts`,
`IPHONEOS_DEPLOYMENT_TARGET = 16.0` in the Xcode project. Run `pod install`
on a Mac before the first iOS build (also set `platform :ios, '16.0'` in the
generated `ios/Podfile`).

## Bundled data (real)
`assets/data/beaches.geojson` = `tool/merge_geojson.py data/*/*.geojson` (outlines simplified to 0.5 m).

### Sea quality and the rest of the coast
- `assets/data/sea_quality.json`: snapshot of IZOR's annual grades
  (`tool/sources/sea_quality.py`), 1,125 coastal sites for 2026. The app fetches the
  same endpoint live (`vrtlac.izor.hr/ords/kakvoca/kakvoce_sve_json`, override with
  `SEA_QUALITY_URL`) and falls back to this file offline; before a season's first
  samples it uses the previous year. Inland lakes and rivers are left out.
- `data/obala/obala.geojson`: every beach on the coast without legal status
  (`tool/sources/coast_beaches.py`): OpenStreetMap `natural=beach` within 250 m of the
  coastline (outlines, surface, nudism/dogs/showers tags), plus IZOR sites with no OSM
  beach within 200 m. Town and county come from the nearest IZOR site.
  `merge_geojson.py` drops these where a beach with a known status covers the spot.

### Istria: county beach concessions
**50 of the 53 beach locations** in section III "Morske plaže" of Istria County's
*Pregled važećih koncesija … na pomorskom dobru* (September 2026): 16 contracts held by
Plava Laguna, Valamar, Maistra, Aminess, Arena and others, each with concessionaire,
validity, decision (Službene novine IŽ) and parcels.

- Pipeline: `tool/sources/istria_concessions.py` (PDF → CSV) → `tool/import_concessions.py`.
  The files are in `data/istra/`.
- **Cadastral municipality check.** Older contracts name only the town, and parcel
  numbers repeat across municipalities. Each candidate k.o. is checked against DGU:
  every parcel must exist, none may be more than 10 % smaller than the area granted on
  it, and exact area matches confirm the choice. A neighbouring k.o. needs at least one
  exact match. That check moved "Rezidencija Skiper" to Savudrija; the first guess had put it inland.
  The evidence is written into each beach's note.
- **Not imported (3):** Melia Coral (parcel 1226 is 111 m² in DGU, but the list grants
  1,112 m², probably a typo), Park Umag (k.č. 1936/57, 1659/10) and Kanegra (k.č. 460/69).
  Those parcels exist in no nearby cadastral municipality.
- Ports, fish farms, aquagans and infrastructure (sections I, II, IV, V) are left out.

### Lika-Senj and Šibenik-Knin: located beach concessions
Three beaches from the counties' lists of concessions in force (see `docs/data-sources.md`),
located from each concession *decision* in the county gazette:
- **Zrće** (NAŠA IDEJA d.o.o., to 27.04.2037). The outline comes from the decision's HTRS96 boundary
  points (`tool/sources/htrs_outline.py`); the land part and sea area match the decision's areas to
  the m². The main parcels 1827/2–3 no longer exist after a resurvey, so they aren't drawn (see the note).
- **Straško** (HADRIA d.o.o., to 16.06.2037). Parcels in k.o. Novalja. The 2017 decision allows fencing and entry fees.
- **Spongiola, Krapanj** (KRAPANO d.o.o., 13.06.2019–13.06.2027). Parcels in k.o. Krapanj.

The other eight on those lists are in `data/leads/`, each with the reason it wasn't imported:
the concession has expired (Rača, Gračina, probably Lovišća and Podglavica) or the decision wasn't found
(Planjka-Trinćel, Solaris, Adriatic, Plitka Vala).

The importer also takes an optional `poligon` column: a WGS84 GeoJSON outline, used alongside or instead of parcels.

### Općina Posedarje: municipal permits
- Source: *Plan upravljanja pomorskim dobrom Općine Posedarje 2025.–2028.* (adopted 26.02.2025), a scanned PDF:
  permit tables in čl. 12, aerial micro-location maps in Prilog 1.
- Imported: the two Vinjerac permit spots, **Plaža Podmorje** and **Plaža Pištac** (one beach bar with
  a terrace up to 20 m² each, 5 years). The plan names no parcels and the beach strips are not cadastral
  parcels, so each is a point placed from the plan's map (neighbouring k.č. 753/101–102 and 165/18,
  k.o. Vinjerac) and moved onto the shore using the OSM coastline. The holders are not published.
- Also imported, same method, one point per beach listing all its permits: **Uvala Žabokrek** (Ž1–Ž10:
  beach bars, fast food, massage, terraces up to 200 m², boat and diving gear rental, aquapark, 50
  parasols/sunbeds), **Plaža Punta**, **Promenadna šetnica**, **Plaža Tunjarice**, **Plaža Pavlinka**
  (Posedarje, placed by the k.č. drawn on the maps, k.o. Posedarje 334871), **Plaža Bokulja** (Slivnica),
  **Plaža Gradina** (Podgradina, next to k.č. 3003/39–41) and **Plaža Divojačka poljica** (Ždrilo, approximate:
  the map shows no parcels). The plan's table calls the Divojačka poljica and Gradina spots "Bokulja 1", a
  copy error; the map labels (DP, Gradina) were followed.
- Data: `data/posedarje/posedarje.csv`.

### Grad Novi Vinodolski: municipal permits
- Source: draft *Plan upravljanja pomorskim dobrom na području Grada Novog Vinodolskog 2024.–2028.*
  (published for consultation, October 2023):
  https://novi-vinodolski.hr/wp-content/uploads/2023/10/Plan-upravljanja-pomorskim-dobrom-2024_2028.-godine.pdf .
  No adopted version was found online, so each note says the source is a draft.
- Imported: the **11 beaches** whose permit micro-locations name parcels, each drawn on its DGU parcels
  (k.o. Novi, Ledenice, Krmpote): Zagori, Obala Petra Krešimira IV, Rivica–Lopar, Grabrova,
  Povile (Brajda, Puntica), Klenovica (Ribarska koliba, Školjić), Smokvica and Sibinj. **Uvala Mala draga**
  is a point, because its parcel 3347/3 k.o. Ledenice covers the whole bay (76,000 m²).
  Permits run 2 years; holders are not published.
- Data: `data/novi-vinodolski/novi-vinodolski.csv`.

### Grad Dubrovnik: municipal permits
- Source: *Plan upravljanja pomorskim dobrom na području Grada Dubrovnika 2024.–2028.* (adopted 19.03.2024): https://www.dubrovnik.hr/uploads/PLAN-UPRAVLJANJA-POMORSKIM-DOBROM.docx
- Imported: **32 beach micro-locations**, from Veliki žal near Brsečine through Zaton, Lapad and the
  old town to the Elafiti islands (Šipan, Lopud, Koločep). Each lists its permits.
  - **On DGU parcels (22):** k.o. Dubrovnik Nova 339385 (the Lapad parcels the plan places in "k.o. Dubrovnik" are there
    now), Dubrovnik 306410, Zaton, Mokošica, Brsečine, Suđurađ, Šipanska Luka, Lopud and Koločep.
  - **Points (10):** where the plan names a kilometre-long strip parcel, land in front of the beach, or
    a parcel the cadastre wouldn't return (Dubravica).
- Not imported: terraces in harbours and on rivas that aren't beaches (Rožat, Komolac, Pile harbour,
  old port, Komarda), Trsteno, Orašac Hawai (1 jet ski) and Vrbica (vending only), and the 20-day
  filming/event permits. Holders are not published. Data: `data/dubrovnik/dubrovnik.csv`.

### Grad Zadar: municipal permits
- Source: *Plan upravljanja pomorskim dobrom na području Grada Zadra 2024.–2028.* (adopted 26.03./22.04.2024),
  čl. 13, in Glasnik Grada Zadra 5/2024: https://www.grad-zadar.hr/repos/doc/2024_GLASNIK%205.pdf
- Imported: the **9 beach spots** of the permit table. Kolovare, Karma (Kolovare), Puntamika at the
  lighthouse, Diklo and Kuline (Kožino) are drawn on their DGU parcels (k.o. Zadar 335193, Diklo 334634).
  Petrčane, Punta Skala and Ist sit on kilometre-long strip parcels (83/1 k.o. Petrčane, 2797 k.o. Ist),
  and Vitrenjak has no parcel, so these four are points.
- Not imported: terraces on rivas and in harbours that aren't beaches (Punta Bajlo, Jazine, Foša,
  Zapuntel, Silba, Rava, k.č. 9359/1). Holders are not published. Data: `data/zadar/zadar.csv`.

### Grad Novalja: municipal permits
- Source: *Plan upravljanja pomorskim dobrom na području Grada Novalje 2024.–2028.* (adopted 26.03.2024),
  čl. 11: https://www.novalja.hr/db/db_dir/news/extra_dir/280320245493/plan_upravljanja_pomorskim_dobrom_na_podrucju_grada_novalje_za_razdoblje_od_2024_do_2028_godi.pdf
- Imported: **all 17 beaches** of the permit table, each listing its permits (mostly 5 years).
  - **Drawn on DGU parcels (11):** Škuncini stani, Vrtić–Straško, Stara Novalja, Jadra and Dabovi stani
    (k.o. Novalja-Nova 338117 and Novalja 321524); Vidalići, Kustići, Plat, Metajna and Ručica
    (k.o. Barbati 321494; the plan sometimes writes "Barbat", which is a different k.o. on Rab); and
    Jakišnica (k.o. Lun 324426).
  - **Points (6):** Gaj, Babe and Lokunje sit on 1 km+ coastal strip parcels (954/1, 1760/1761/1), and
    Trinćel–Planjka on 13027, a 1.1 km strip. For Gajac (1807/3–4) and Caska (1935) the parcels aren't in
    the cadastre. These are placed on the OSM beach or town (Gajac is approximate).
- Holders are not published. Data: `data/novalja/novalja.csv`.

### Općina Brela: municipal permits
- Source: *Plan upravljanja pomorskim dobrom na području Općine Brela 2024.–2028.* (adopted 27.02.2024):
  https://opcina-brela.hr/wp-content/uploads/2024/03/PLAN-FINAL-KATARINA-1.pdf . Its čl. 16 table gives
  every permit's micro-location as a parcel in k.o. Brela.
- Imported: **11 beaches**, each drawn on its DGU parcels and listing all its permits (boats, jet skis,
  parasols and sunbeds by zone, boards, aqua parks, kiosks, terraces in m²): Jakiruša, Podcrkavlje,
  Stomarica, Šćit, Listkamen, Punta rata, in front of Hotel Brela, Maestral, Soline, Za puntom and
  Berulia–Loznica. Most Berulia spots have no recorded parcel, so the Loznica and U.O. Obala parcels are
  drawn. Not imported: **Medvidina** (10 parasols, 20 sunbeds, no parcel, and the name can't be located).
  The OCR'd PDF reads "ć" as "d" (Šdit, Mačid, Obid); the names were corrected. Holders are not published.
- Data: `data/brela/brela.csv`.

### Grad Crikvenica: municipal permits
**35 of the 39 micro-locations** from Crikvenica's
*Plan upravljanja pomorskim dobrom 2024.–2028.*: 34 with planned permits, plus Kačjak,
under concession until 13.07.2028. Each spot is drawn on its real DGU parcels.
The plan lists **what may be permitted, not who holds the permits**, and it doesn't
name the concessionaire for Kačjak.

- Pipeline: `tool/sources/crikvenica_plan.py` (PDF → CSV) → `tool/import_concessions.py`
  (CSV → GeoJSON). The CSV and import report are in `data/crikvenica/`.
- The 4 spots not imported cite parcel numbers that aren't in today's register under
  that cadastral municipality: Plaža hotela Kaštel (k.č. 9517), Plaža Jadranka (7807/6),
  Plaža Bazeni Selce (7921/10), Plaža za pse Uvala Slana (7947/1, 7947/2). Add
  `lat`/`lon` or corrected parcel numbers to the CSV to include them.
- 4 parcels have been split since the plan (e.g. 8502 → 8502/1–4). The importer
  detects this and uses all the sub-parcels.
- Where the plan says "dio" (part of a parcel), the whole parcel is drawn, and the spot's
  note says so.
- A banner states the coverage. The invented demo set is still available:
  `--dart-define=BEACHES_ASSET=assets/data/beaches.sample.geojson --dart-define=DEMO_DATA=true`.

Re-create it:
```bash
pip install pdfplumber
python3 tool/sources/crikvenica_plan.py plan.pdf -o data/crikvenica/crikvenica.csv
python3 tool/import_concessions.py data/crikvenica/crikvenica.csv -o data/crikvenica/crikvenica.geojson
python3 tool/sources/istria_concessions.py pregled.pdf -o data/istra/istra.csv
python3 tool/import_concessions.py data/istra/istra.csv -o data/istra/istra.geojson
python3 tool/sources/sea_quality.py --year 2026 -o assets/data/sea_quality.json
python3 tool/sources/coast_beaches.py --sea assets/data/sea_quality.json -o data/obala/obala.geojson
python3 tool/merge_geojson.py data/*/*.geojson -o assets/data/beaches.geojson
```

## Where the data comes from (important)
- **Licences.** Beach outlines in `data/obala/` and the merged
  `assets/data/beaches.geojson` contain OpenStreetMap data: © OpenStreetMap contributors,
  available under the [Open Database Licence](https://opendatacommons.org/licenses/odbl/).
  Sea-quality grades are published by IZOR (Institut za oceanografiju i ribarstvo) for the
  Ministry; the app credits both in its map attribution. Forecasts: Open-Meteo.com
  (CC BY 4.0), credited under the forecast.
- **Plaja.hr is not a source.** Its beach list, photos and descriptions are its own
  work with no open licence or API, so none of it is copied; the filters, forecast and
  offline guidance here are built from the open sources above instead.
- **oss.uredjenazemlja.hr/map** is the land-registry / cadastre viewer. It has
  parcels, not concessions. Its own services (`OssWebServices/wms|wfs`)
  require a token issued by DGU (Državna geodetska uprava). The app therefore uses DGU's
  **anonymous INSPIRE parcels WFS** (`api.uredjenazemlja.hr/services/inspire/cp/wfs`,
  type `cp:CadastralParcel`, GeoJSON output), the same parcel data. Its WMS
  counterpart is switched off on DGU's server ("Service WMS is disabled").
  Override with `CADASTRE_WFS_URL`.
- Measured Dec 2026: every WFS request takes ~15–17 s on DGU's side, whatever its
  size. The app shows a progress bar, fetches a padded area and caches it.
  For production, put parcel numbers into your beach GeoJSON (`cadastre`)
  so the beach panel doesn't depend on that service.
- **Concessions** are recorded in the Ministry of Finance's *Registar koncesija*
  and in the counties' / cities' concession decisions and permits (koncesijska odobrenja).
  No public GeoJSON of them exists, so the app reads a **GeoJSON file you host**
  (`BEACHES_URL`), built from those registers plus the parcel geometry from the
  cadastre.
- `assets/data/beaches.sample.geojson` is **DEMO data**: approximate locations,
  invented concessionaires and decision numbers. A banner says so in the app
  until you build with `DEMO_DATA=false`.

## Importing real concessions (`tool/import_concessions.py`)
Turns a CSV export of concessions (Registar koncesija, county/city decisions,
koncesijska odobrenja) into the GeoJSON the app reads. Python 3.9+, standard
library only.

```bash
python3 tool/import_concessions.py --template > koncesije.csv   # blank template (also in tool/)
python3 tool/import_concessions.py koncesije.csv -o beaches.geojson
```
Then host `beaches.geojson` and build the app with
`--dart-define=BEACHES_URL=https://…/beaches.geojson --dart-define=DEMO_DATA=false`.

What it does:
- **Location from the cadastre:** for `ko` (name such as `Bol`, or code such as
  `301558`) plus `kc` (one or more parcels, `753/1; 744/1`; use `3997@Dramalj; 9155@Crikvenica`
  when one spot spans several cadastral municipalities; `dio 1442/1` marks a partly covered
  parcel) it fetches the real parcel shapes from DGU. Pins go inside fully covered parcels
  where possible, because a shared coastal parcel would stack several beaches on one point.
  Parcels split since the source was written are found via their sub-parcels. A concession becomes a MultiPolygon with one tappable area
  per parcel. Without parcels, `lat`/`lon` gives a point.
- **Pin inside the parcel:** coastal parcels are often curved strips whose centre
  lies in the sea, so the pin is placed at a computed point inside the largest parcel
  (or at `lat`/`lon` if given).
- **Accepts real-world exports:** `;`, `,` or tab separated; UTF-8 or Windows-1250;
  Croatian or English headers with many spellings (`Naziv plaže`, `K.O.`, `K.Č.`,
  `Datum isteka`, `Koncesionar`, `OIB`…); dates `31.12.2030.` or `2030-12-31`;
  numbers `4.200,50`.
- **Checks every row** and writes `<output>.report.md`. Errors skip the row:
  no location, unknown or ambiguous cadastral municipality, impossible dates, concession
  without holder, coordinates outside Croatia. Warnings keep the row:
  expired concession, swapped lat/lon (fixed), duplicate id, parcel not found.
  `--strict` exits with code 1 when there are errors (useful in CI).
- **Statuses:** `javno`, `dozvola` (municipal permits; `koncesijsko odobrenje` is
  read as this too), `koncesija`. Optional `dozvole` column (permitted activities,
  separated by `|`) and `napomena` (caveats shown in the app).
- **Fast re-runs:** DGU takes ~15 s per request, so parcels are fetched per cadastral
  municipality, scoped to its bounding box (unscoped filters time out), and cached in `tool/.dgu_cache.json`. Re-runs only fetch new parcels;
  `--offline` uses the cache only.

Tests: `python3 -m unittest discover -s tool/tests` (offline, uses real DGU responses
and rows from the Crikvenica PDF).

## Data format
GeoJSON FeatureCollection, WGS84. Geometry: `Point`, `Polygon` or `MultiPolygon`
(every part is drawn and tappable). The pin goes at `properties.pin` (`[lon, lat]`)
if present, else at the centre of the largest part.
```json
{
  "type": "Feature",
  "geometry": { "type": "Point", "coordinates": [16.6345, 43.2557] },
  "properties": {
    "id": "hr-sdz-bol-01",
    "name": "…",
    "status": "concession",            // or "public"
    "place": "Bol", "municipality": "Općina Bol", "county": "Splitsko-dalmatinska županija",
    "beachType": "uređena",            // or "prirodna"
    "facilities": ["ležaljke", "tuš"],
    "concession": {                    // only for status=concession
      "holder": "…", "activity": "…",
      "validFrom": "2022-01-01", "validTo": "2031-12-31",
      "areaM2": 4200, "grantor": "…", "decision": "KLASA: …", "annualFee": "…"
    },
    "cadastre": [{ "ko": "Bol", "kc": "1234/5" }],
    "source": "…", "updated": "2026-12-01"
  }
}
```

## Code map
- `lib/config.dart` – endpoints and build-time switches
- `lib/models/beach.dart` – model, GeoJSON parsing, point-in-polygon
- `lib/data/beach_repository.dart` – remote GeoJSON with fallback to bundled asset
- `lib/ui/map_screen.dart` – map, pins, search, filters, legend, layers, location
- `lib/ui/beach_sheet.dart` – tap-to-open detail panel
- `lib/ui/filter_sheet.dart` – surface/amenity/sea filters
- `lib/models/weather.dart`, `lib/data/weather_service.dart`, `lib/ui/weather_view.dart` – Open-Meteo forecast
- `lib/models/guide.dart` – distance/direction for offline guidance
- `lib/ui/info_sheet.dart` – public vs concession explainer
- `lib/data/cadastre_service.dart`, `lib/models/parcel.dart` – DGU parcels WFS
- `test/widget_test.dart` – parsing, parcel fixture (real DGU response), detail panel
- `test/live_cadastre_test.dart` – calls the real DGU service:
  `LIVE=1 flutter test test/live_cadastre_test.dart`
