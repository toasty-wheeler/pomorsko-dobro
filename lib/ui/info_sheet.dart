import 'package:material_ui/material_ui.dart';

import 'status_style.dart';

/// Explains the difference between maritime domain in general use and
/// maritime domain under concession.
Future<void> showInfoSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: const [
          _Title('Što je pomorsko dobro?'),
          _P(
            'Pomorsko dobro je opće dobro od interesa za Republiku Hrvatsku i '
            'ima njezinu osobitu zaštitu. Čine ga more, morska obala, '
            'plaže i drugi dijelovi obale. Ne može biti u privatnom vlasništvu.',
          ),
          SizedBox(height: 16),
          _StatusCard(
            style: StatusStyle.public,
            title: 'Opća upotreba (javno)',
            points: [
              'Svatko ga smije koristiti u skladu s njegovom naravi.',
              'Nema koncesionara – za boravak na plaži nitko ne naplaćuje.',
              'O održavanju se u pravilu brine grad ili općina.',
            ],
          ),
          SizedBox(height: 12),
          _StatusCard(
            style: StatusStyle.permit,
            title: 'Opća upotreba s dozvolama',
            points: [
              'Plaža je i dalje javna – u općoj upotrebi.',
              'Grad ili općina na određenim mikrolokacijama izdaje dozvole na '
                  'pomorskom dobru za usluge: ležaljke i suncobrane, kiosk, '
                  'najam sandolina i sl. (do 5 godina).',
              'Dozvola daje pravo obavljati tu djelatnost, a ne isključivo '
                  'korištenje plaže.',
              'Planovi navode što se smije dozvoliti; tko je dobio dozvolu, '
                  'objavljuje se u odluci nakon natječaja.',
            ],
          ),
          SizedBox(height: 12),
          _StatusCard(
            style: StatusStyle.concession,
            title: 'Koncesija (posebna upotreba)',
            points: [
              'Država je dio pomorskog dobra na određeno vrijeme dala '
                  'koncesionaru na posebnu upotrebu ili gospodarsko korištenje.',
              'Koncesionar plaća naknadu državi, a može naplaćivati usluge '
                  '(npr. ležaljke, suncobrane, sportsku opremu).',
              'Pomorsko dobro i tada ostaje u vlasništvu države – koncesijom '
                  'ne postaje privatno.',
              'Što je točno dopušteno (npr. ograničenje pristupa) piše u '
                  'odluci o koncesiji – broj odluke vidljiv je u detaljima plaže.',
            ],
          ),
          SizedBox(height: 12),
          _StatusCard(
            style: StatusStyle.expired,
            title: 'Istekla koncesija',
            points: [
              'Rok koncesije je prošao. Dok se ne dodijeli nova, prostor se '
                  'prikazuje kao opća upotreba.',
            ],
          ),
          SizedBox(height: 12),
          _StatusCard(
            style: StatusStyle.unregistered,
            title: 'Javne plaže bez upisa (točke)',
            points: [
              'Upisuju se samo koncesije i dozvole; sve ostalo pomorsko dobro '
                  'po zakonu je u općoj upotrebi.',
              'Plaže bez koncesije ili dozvole u našim podacima zato su '
                  'javne. Podaci o dozvolama još ne pokrivaju sve općine.',
            ],
          ),
          SizedBox(height: 20),
          _Title('Kakvoća mora'),
          _P(
            'Gumb s kapljicom prikazuje točke na kojima Institut za '
            'oceanografiju i ribarstvo (IZOR) od sredine svibnja do kraja '
            'rujna ispituje more za kupanje. Boja je godišnja ocjena: plava '
            'izvrsna, zelena dobra, žuta zadovoljavajuća, crvena '
            'nezadovoljavajuća. Detalji plaže prikazuju najbližu točku '
            '(do 500 m).',
          ),
          SizedBox(height: 20),
          _Title('Filteri, vrijeme i vođenje'),
          _P(
            'Filteri: vrsta plaže (pijesak, šljunak, stijene, uređena obala), '
            'sadržaji (naturistička, za pse, pristupačna, spasilac, tuš) i '
            'izvrsno more. Podaci dolaze iz OpenStreetMapa i nisu potpuni.',
          ),
          _P(
            'Detalji plaže prikazuju vrijeme, temperaturu mora, vjetar i '
            'valove za 5 dana (Open-Meteo) – za to treba internet.',
          ),
          _P(
            '„Vodi me“ prati GPS i pokazuje udaljenost i smjer do plaže, i '
            'bez interneta. Karta radi bez interneta za područja koja ste '
            'već pregledali: dijelovi karte spremaju se na uređaj.',
          ),
          SizedBox(height: 20),
          _P(
            'Pravni okvir: Zakon o pomorskom dobru i morskim lukama '
            '(NN 83/2023). Ova aplikacija je informativna; mjerodavni su '
            'službeni registri i odluke o koncesiji.',
          ),
        ],
      ),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

class _P extends StatelessWidget {
  const _P(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.style,
    required this.title,
    required this.points,
  });
  final StatusStyle style;
  final String title;
  final List<String> points;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.08),
        border: Border(left: BorderSide(color: style.color, width: 4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(style.icon, color: style.color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: style.color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final p in points)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(child: Text(p)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
