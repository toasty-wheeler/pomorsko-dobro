# Where Croatia's beach concession data lives

Research for the Pomorsko dobro app, December 2026. 7 research agents covered
national sources and the 7 coastal counties with their cities and municipalities.

> **Verification status.** This environment's network blocked Croatian
> government sites, so the agents worked from **web-search results (titles,
> URLs, snippets)**. They did not open the documents. URLs are real search hits.
> Claims about what a document *contains* (columns, parcel numbers) are
> **unverified** unless marked ✔ (seen in a snippet). Verify before building a
> parser on any of them.

## Verified directly (18 Dec 2026)

After the hosts were allowed, the top leads were opened directly:

| Source | Result |
|---|---|
| **MFIN Registar koncesija**: public search at `servisi.fina.hr/regkonc/index.do` (linked from the MFIN page) | ✔ Public and free. Per the official user guide (v1.2, 2018), each record has: grantor, grantor OIB, **location (free text)**, concessionaire, type, name, start date, end date, fee coefficient, note. Search by grantor, concessionaire, type, administrative unit, start date. **No export**, 10 results per page, and an "I'm not a robot" tick box, so it is built for people, not bulk download. **No parcel numbers.** Bulk data: ask registar.koncesija@mfin.hr. |
| **Crikvenica Plan 2024–2028** | ✔ **81 parcel references.** Each permit micro-location is numbered, with k.č. + k.o., e.g. "10. Plaža Riviera (mikrolokacija Saponia) (k.č.br. 3887, 732/19 k.o. Dramalj)", followed by rows of activity, equipment count, term ("5 godina") and start year. Some parcels are marked "dio" (part of) or "i dr." (and others). **Directly importable** with the existing CSV importer after a PDF-to-CSV step. |
| **Istria "Izvješće o danim koncesijama" (2018)** | ✔ Table "Popis sklopljenih ugovora o koncesiji": grantor, type and subject **including k.č. + k.o.** (e.g. "plaže na dijelu k.č.br. 2067/2 k.o. Rovinj – Valdaliso"), municipality, start date, end date (20-year terms), fixed and variable fee. **It does not name the concessionaire.** Match holders via the MFIN register (same dates and location). Only 3 contracts were signed in 2018, so the active set has to be rebuilt from ~20 yearly reports. |
| **"Pomorsko je dobro" portal (SDŽ)** | The site is live but **refuses automated clients** (HTTP 403 "Access is denied" from the site itself). I stopped there rather than work around it. Getting this data means asking Split-Dalmatia County for an export or API access. |

## National maritime-domain GIS portal (MMPI, imported 20 Dec 2026)
Launched 7 Dec 2026 at https://pomorsko-dobro.mmpi.hr/ (OpenLayers, EPSG:3765). Layer config:
`/config/layers.json`. Data comes from a GeoServer behind `/services/wms`; the proxy passes only
`GetMap` and `GetFeatureInfo` (no WFS, no GetCapabilities). **`GetMap` with
`FORMAT=application/vnd.google-earth.kml+xml&format_options=KMSCORE:100;KMATTR:true` returns the full
vector features with every attribute**, so `tool/sources/mmpi_portal.py` reads the whole coast in four
requests. Also `/services/getAllKoncesije` (JSON, bbox only) and `/services/search-text?searchText=`.
- `mppi_koncesija_podrucje` – 258 state concession areas: 51 marinas, 27 fish/shellfish farms,
  20 fuel stations, 16 shipyards, 97 infrastructure (cables, pipelines, bridges), 29 non-profit
  (anchorages, public bodies), a few sport/industrial/fishing ports, and **3 beaches** (Žnjan Split,
  Kostabela Rijeka, hotel Medena Seget Donji). Holder with OIB, end date, decision links (Narodne novine).
- `mppi_potkoncesija_podrucje` – 27 sub-concessions (holder only).
- `mppi_lucko_podrucje` – 66 port areas (file class, municipality).
- `mppi_pomorsko_dobro_podrucje` – 562 determined maritime-domain boundaries, almost all as the
  landward boundary line.
- In the app: the 3 beaches are concession beaches (`data/mmpi/`); everything else is the
  anchor-button layer (`assets/data/maritime.geojson`). The county beach concessions (Istria, Zrće …)
  and municipal permits are still not on the portal, and there is no no-fishing-zone layer.
- Šibenik-Knin also runs its own public system at https://skz.open-sea.hr/ (boundaries + concessions).

## Imported so far
- **Grad Crikvenica**: 35 of 39 permit micro-locations from the 2024–2028 plan, drawn on DGU parcels
  (see README, "Bundled data"). This confirmed that a plan with k.č. + k.o. can be imported end to end
  in about a minute.
- **Istria (county concessions)**: 50 of 53 beach locations from the county's **"Pregled važećih
  koncesija i posebne upotrebe na pomorskom dobru"** (September 2026, 21 pages, 51 contracts in force):
  https://www.istra-istria.hr/media/filer_public/d6/02/d602d5e6-30d9-4216-ab56-2c24589b8674/260903_iz_pregled_vazecih_koncesija_i_posebne_upotrebe_na_pomorskom_dobru_rujan_2026.pdf
  This is **better than the yearly reports listed below**: it covers every valid contract, *names
  the concessionaire*, and lists parcels with areas per beach. An earlier edition from March 2022 also exists.
  Other counties may publish similar overviews; search for "pregled važećih koncesija".

## County concession lists (search, 18 Dec 2026)
Searched every coastal county for a list of concessions in force like Istria's.

| County | Best list found | In force? | Holders | Dates | Parcels | Beach concessions |
|---|---|---|---|---|---|---|
| Istarska | *Pregled važećih koncesija* (Sept 2026) | ✔ all | ✔ | ✔ | ✔ | 53 locations, **imported** |
| Ličko-senjska | *Plan davanja koncesija 2026.–2028.*, Tablica 3 "Istek danih koncesija" — https://licko-senjska.hr/images/stories/4_25/11.pdf | ✔ all (expiry dates to 2070) | ✔ | expiry ✔ | ✗ (k.o. only for some) | 4: Zrće (NAŠA IDEJA d.o.o., to 2037), Straško, Planjka-Trinćel, Rača |
| Šibensko-kninska | *Plan upravljanja PD 2024.–2028.* (prijedlog), Tablica 3 "Redovni nadzori" — https://www.sibensko-kninska-zupanija.hr/upload/informacije/3801/prijedlogplana2024-2028.pdf | ✔ all ~113 contracts (each inspected once in 5 years) | ✔ | ✗ | ✗ | 7 (Solaris, Krapano/Spongiola, Cirus/Adriatic Primošten, BTP Plitka Vala, Školjić Lovišća, Hostin Gračina, Kruščica Podglavica) |
| Dubrovačko-neretvanska | *Srednjoročni plan davanja koncesija 2024.–2026.* | ✗ only new + expiring | partly | expiring only | ✗ | — |
| Zadarska | yearly *Plan davanja koncesija* (2025, 2026) | ✗ only new | ✗ | ✗ | ✗ | — |
| Splitsko-dalmatinska | individual decisions; dalmacija.hr refuses automated downloads (403) | — | — | — | — | — |
| Primorsko-goranska | county executive report (117 concessions in force at end of 2022) and plan 2026–2028 | not opened: connection to www2.pgz.hr dropped on 3 attempts | | | | |

**Follow-up (decisions in the county gazettes):** 3 of these 11 were imported: Zrće, Straško and Spongiola.
Decisions often list the boundary as **HTRS96 or old Gauss-Krüger coordinates**, which are more precise
than parcels. Zrće's coordinates reproduce the decision's areas exactly. Several concessions on the
in-force lists had already expired by December 2026 (Rača, Gračina, probably Lovišća and Podglavica).
A list of contracts "in force" can be out of date within a year.
The Lika-Senj and Šibenik beach lists are saved in `data/leads/`, with the reason for each beach not imported.
They still need locations: the parcels are in each concession *decision* in the county gazette
(Županijski glasnik LSŽ / Službeni vjesnik ŠKŽ).

## The short version

1. **There is no single public, machine-readable register of beach concessions.**
   The data is split across three tiers of government, almost all in PDF/DOCX.
2. **The one aggregated source is Split-Dalmatia County's "Pomorsko je dobro"
   portal** (`pomorskodobro.dalmacija.hr`). At launch (2019) it covered ~1,418
   micro-locations, concessions and permits, from 32 cities and municipalities, plus
   a GIS (2021). Whether it has an API is unknown. **This is the first thing to inspect.**
3. **The national Ministry of Finance Registar koncesija is public by law** and
   covers every concession contract (~1,589 active maritime-domain contracts
   of 5,761, per a Nov 2026 press report). It most likely has **no parcel/location
   fields**, so it is the completeness checklist, not the map source.
4. **Municipal permits follow one mandated template.** Every coastal municipality
   has a *Plan upravljanja pomorskim dobrom 2024–2028* (Pravilnik NN 150/2023)
   with a "plan davanja dozvola" table (micro-location, activity, term). Each year
   by 1 February it must publish a tender, followed by an award decision naming the holders.
   Locations are usually **numbered micro-locations on map PDFs**, not parcels.
   Crikvenica is the exception: its plan lists k.č. + k.o. ✔
5. **County concessions** (hotel, camp and city beaches) are individual decisions in each
   county gazette, usually with k.o. + k.č. Istria also publishes a **yearly
   table of concessions granted**, which is the best county-level structured source.

## Who grants what (Zakon o pomorskom dobru i morskim lukama, NN 83/2023)

| Tier | Instrument | Typical beach use | Where it's published |
|---|---|---|---|
| Government | Concession (large/long) | Big resorts, ports | Narodne novine, Vlada session docs |
| County (županija) | Concession (*koncesija*), up to ~20 years | Hotel/camp beaches, city beaches (e.g. Bačvice, Kupari, Crikvenica city beach) | County gazette, assembly minutes; MFIN Registar koncesija |
| City/municipality | Permit (*dozvola na pomorskom dobru*, 2–5 years; replaced *koncesijsko odobrenje*) | Sunbed/parasol rental, kiosks, water sports at numbered micro-locations | Municipal plan 2024–2028, yearly tender (by 1 Feb), award decision |
| County port authorities (ŽLU) | Permits inside port areas | Moorings, port-area beaches | ŽLU plans (e.g. ŽLU Mali Lošinj, ŽLU Krk) |

- All grantors must enter concessions and permits into the **Jedinstvena nacionalna baza podataka
  pomorskog dobra** (MMPI) within 30 days (snippet; article number unverified).
  That database is **not public**. It would be the ideal source, so file an FOI request for it.
- The **maritime-domain boundary register** (Evidencija granica pomorskog dobra,
  MMPI) is GIS data available "on special request" only (NIPP registry entry).
- Zadar news (Feb/Jun 2026): under the new law beaches may no longer be fenced
  or charged for entry, and only ~5 old-law beach concessions remain in Zadar
  County. **Most beaches will be general public use with permit micro-locations
  on them.** The app should probably show permits as a third category.

## Ranked leads for importers

| # | Source | Covers | Format | Location | Why |
|---|---|---|---|---|---|
| 1 | **"Pomorsko je dobro" portal, Split-Dalmatia County**: https://www.pomorskodobro.dalmacija.hr/en | Concessions **and** permits, ~1,418 micro-locations, 32 local units | Web app + GIS (ISPD) | Micro-locations, possibly polygons | Only aggregated source in Croatia. Blocks automated access, so **request an export/API from the county** |
| 2 | **MFIN Registar koncesija**: https://mfin.gov.hr/istaknute-teme/koncesije-i-drzavne-potpore/registar-koncesija/454 → `servisi.fina.hr/regkonc` | All concession contracts, nationwide | Web search, no export ✔ | Free-text location ✔ | Legally public; the only source of **holder names** for county concessions. Request bulk data by email |
| 3 | **Istria yearly "Izvješće o danim koncesijama na pomorskom dobru"**, e.g. https://zdrava-sana.istra-istria.hr/fileadmin/dokumenti/novosti/Akti_zupana/2019/05/05-26.pdf | County concessions granted each year | PDF table ✔ | k.č. + k.o. ✔ | Dates and fees, but no holder; rebuild the active set from yearly reports |
| 4 | **Crikvenica plan 2024–2028**: https://www.crikvenica.hr/wp-content/uploads/2024/05/7.-Plan-upravljanja-pomorskim-dobrom-na-podrucju-Grada-Crikvenice-za-razdo.godine.pdf | Municipal permits | PDF ✔ | **k.č. + k.o.** ✔ (81 references) | Plugs straight into the existing importer (k.o./k.č. → DGU parcels) |
| 5 | **Permit award decisions** (actual holders): Pag 2026 https://mail.pag.hr/images/2026/javni-natjecaji/pomorsko/ODLUKA_-_odabir_najpovoljniih_ponuda.pdf · Murter-Kornati 2026 https://murter.hr/wp-content/uploads/2026/02/Odluka-o-odabiru-najpovoljnijih-ponuditelja-za-dodjelu-pomorskih-dozvola.pdf · Vrsar 2024 https://www.vrsar.hr/wp-content/uploads/2024/05/odluka_o_utvrdjivanju_najpovoljnijeg_ponuditelja-pomorsko-dobro-II.doc | Who holds each permit | PDF/DOC | Micro-location names | Rare documents that name holders |
| 6 | **County gazettes** with concession decisions: Istria (`brojNN-od-DD-MM-YYYY.pdf`), DNZ (`/wp-content/uploads/YYYY/MM/Sluzbeni-glasnik-…`), Lika-Senj (`/images/uploads/3811/broj_N_YYYY.pdf`), SN PGŽ (`sn.pgz.hr/download.asp?id=N`), SG SDŽ | County concessions | PDF | k.o. + k.č. usually | Predictable URLs, so they can be crawled; one decision per item |
| 7 | **State Audit Office 2017 annexes**, "Aktivne koncesije … koncem 2016" (one PDF per county under `revizija.hr/…/UPRAVLJANJE_POMORSKIM_DOBROM/POJEDINACNA_IZVJESCA/`) | County concessions as of end-2016 | PDF tables | Probably k.o. | Stale, but a seed list of long-running (10–30 year) hotel-beach concessions |

## By county

### Istarska
- **County:** yearly concessions-granted report (lead #3); Službene novine IŽ decisions with holder, k.č., k.o., KLASA
  (e.g. part of k.č. 4497 k.o. Poreč); Plan PD 2024–2028 (planning, boundary works);
  Regionalni program uređenja plaža 2018 (beach inventory). The county's own register
  ("AX koncesije") is internal, per the 2017 audit.
- **Municipalities:** Pula (plan + 2026 tender), Rovinj (plan 2024–28), Vrsar (award decisions),
  Marčana, Novigrad, Poreč, Raša, Ližnjan. **Nothing found:** Umag, Medulin, Labin, Funtana,
  Tar-Vabriga, Fažana, Bale, Vodnjan, Brtonigla, Kršan.

### Primorsko-goranska
- **County:** Plan PD 2024–2028 (SN PGŽ 10/24; 39 concessions planned over 5 years per news)
  https://www2.pgz.hr/doc/dokumenti/2024/Plan-upravljanjaSN10-24.pdf; annual *Plan davanja koncesija*;
  decisions republished in Narodne novine (ELI URLs); boundary proposals under
  `www2.pgz.hr/doc/pomorstvo/prijedlozi-granica-pomorskog-dobra/<year>/`. No public maritime-domain GIS layer found.
- **Municipalities:** **Crikvenica (k.č. ✔)**, **Novi Vinodolski (k.č. ✔**, draft plan 2024–2028,
  Oct 2023: https://novi-vinodolski.hr/wp-content/uploads/2023/10/Plan-upravljanja-pomorskim-dobrom-2024_2028.-godine.pdf ;
  k.o. Novi 302678, Ledenice 302660, Krmpote 302651; 11 beaches imported**)**, Rijeka (plan; 41 permits in force per news, map-only locations), Opatija (map-only), Baška, Kraljevica, Mošćenička Draga (DOC), Lovran, Kostrena and Lopar (tenders).
  Many publish via the shared SN PGŽ gazette. **Nothing found:** Malinska, Omišalj, Punat, Vrbnik,
  Matulji, Mali Lošinj (city), Rab (2024–28 plan).

### Ličko-senjska
- **County:** Plan PD 2024–2028 https://licko-senjska.hr/images/uploads/PLAN_UPRAVLJANJA_P_D_2024_2028.pdf;
  gazette by URL pattern. Zrće concession (procedure opened 2016; current status unverified).
- **Municipalities:** Senj (plan + **permit-location map**, no parcels), **Novalja (k.č. ✔**, plan 2024–2028 adopted 26.03.2024: https://www.novalja.hr/db/db_dir/news/extra_dir/280320245493/plan_upravljanja_pomorskim_dobrom_na_podrucju_grada_novalje_za_razdoblje_od_2024_do_2028_godi.pdf ; 17 beaches imported, 11 on parcels, 6 as points**)**, Karlobag.

### Zadarska
- **County:** draft *Plan davanja koncesija na PD za 2026.* (consultation, likely scanned);
  boundary public-inspection files. Few beach concessions remain (news).
- **Municipalities:** **Zadar (k.č. ✔**, adopted plan in Glasnik 5/2024: https://www.grad-zadar.hr/repos/doc/2024_GLASNIK%205.pdf ; the DOCX on the site is the draft; 9 beach spots imported**)**, **Pag (2026 award decision)**, Povljana, Kali, Sali (DOCX),
  Sukošan, PP Telašćica (plan + map), **Posedarje** (plan 2025–2028, adopted 26.02.2025:
  https://opcina-posedarje.hr/dokumenti/pomorsko-dobro/item/download/1269_7fad6431302a7430496c5fff6d726b46 ;
  scanned PDF, permit tables pp. 8–13 and aerial micro-location maps with k.č. labels pp. 17–23; Vinjerac =
  k.o. 335142: Podmorje P1 next to k.č. 753/101–102, Pištac next to k.č. 165/18; Posedarje = k.o. 334871: Žabokrek k.č. 3229, Punta 874/1 and 875/3, Promenada 857/12 and 857/24, Tunjarice 893–914/25, Pavlinka 940/49–940/105, Gradina 3003/39–41; Divojačka poljica (Ždrilo) has no parcels on its map; all 10 beaches imported as points; no award decision found).
  **Nothing found:** Nin, Biograd, Preko, Tkon, Pakoštane, Ražanac, Novigrad, Jasenice, Kolan, Vir, Starigrad, Bibinje, Privlaka, Pašman, Kukljica.

### Šibensko-kninska
- **County:** draft Plan PD 2024–2028 with "Tablica 2" (planned concessions)
  https://www.sibensko-kninska-zupanija.hr/upload/informacije/3801/prijedlogplana2024-2028.pdf.
  Concessions are tendered on EOJN. The 2017 audit found the county's records did not match the national register.
- **Municipalities:** Tisno (most current: amendments up to III/2026 + micro-location maps),
  **Murter-Kornati (2026 award decision)**, Šibenik, Vodice, Rogoznica. **Nothing found:** Primošten,
  Pirovac, Tribunj, Skradin, Bilice.

### Splitsko-dalmatinska
- **County:** **"Pomorsko je dobro" portal + ISPD GIS (lead #1)**; gazette decisions (e.g. Bačvice,
  k.o. Split, terminated 69/20); HHI coastline WFS (coastline only).
- **Municipalities:** Supetar (2026 tender + annex, best documented), Kaštela (2026 tender),
  Makarska (plan DOCX + map), Trogir, Omiš, Baška Voda, **Brela (k.č. ✔**, plan 2024–2028 adopted 27.02.2024: https://opcina-brela.hr/wp-content/uploads/2024/03/PLAN-FINAL-KATARINA-1.pdf ; k.o. Brela 317004; 11 beaches imported, Medvidina has no parcel**)**, Tučepi, Podgora, Postira, Pučišća,
  Stari Grad, Jelsa, Sućuraj, Vis, Marina; Split (mayor's decision on Bačvice micro-locations).
  **Nothing found:** Hvar (town), Bol (Zlatni rat concession annulled 2017), Komiža, Šolta, Okrug,
  Seget, Podstrana, Dugi Rat, Selca, Nerežišća.

### Dubrovačko-neretvanska
- **County:** Plan PD 2024–2028 (concessions listed by k.o. + place name)
  https://www.dnz.hr/wp-content/uploads/2023/11/Plan-upravljanja-pomorskim-dobrom-na-podrucju-DNZ-za-2024-2028.pdf;
  county gazette (also carries the plans of Janjina and Dubrovačko primorje); assembly minutes (Komarna, Cavtat).
- **Municipalities:** **Dubrovnik (k.č. ✔**, plan 2024–2028 adopted 19.03.2024: https://www.dubrovnik.hr/uploads/PLAN-UPRAVLJANJA-POMORSKIM-DOBROM.docx ; 32 beach spots imported, 22 on parcels; 2026 tender DOCX**)**, **Vela Luka (2026 tender with
  micro-location table)**, Korčula, Župa dubrovačka (map), Blato, Smokvica, Lastovo, Ploče.
  **Nothing found:** Konavle, Ston, Slivno, Orebić, Trpanj, Mljet; Opuzen only 2021.

## Dead ends (national)
- **data.gov.hr:** no concession, beach or permit dataset.
- **No public WMS/WFS** for maritime-domain boundaries or concessions anywhere; only spatial-plan rasters.
- The old *Upisnik koncesija na pomorskom dobru* (NN 176/04) has no public interface.

## What this means for the app and importer
1. **Add a third status: "permit" (dozvola).** Most commercial activity on beaches is now municipal
   permits on public-use beaches, not concessions. Users should see "public beach, with a licensed
   sunbed rental here", which is different from a concession.
2. **Importer inputs to support next:** (a) whatever the SDŽ portal serves; (b) DOCX tables
   (Makarska, Zadar, Dubrovnik, Mošćenička Draga, Sali); (c) PDF tables (Istria report, Crikvenica).
   The CSV importer already handles k.o. + k.č. → DGU parcel geometry.
3. **Micro-locations without parcels** (most permit plans) need geocoding: digitise the map annexes
   once per municipality, then reuse the IDs across yearly tenders.
4. **Requests worth sending** (*zahtjev za pristup informacijama*, Zakon o pravu na pristup informacijama):
   - MMPI: export of the *Jedinstvena nacionalna baza podataka pomorskog dobra* and a WMS/WFS of maritime-domain boundaries.
   - Each county maritime department: its concession register as a spreadsheet with k.o./k.č.
   - Split-Dalmatia County: API or data export of the "Pomorsko je dobro" portal (it blocks automated access).
   - Ministry of Finance (registar.koncesija@mfin.hr): bulk export of public Registar koncesija data,
     filtered to maritime-domain concessions.
