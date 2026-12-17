import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const moodLabels = [
  'Journée difficile',
  'Journée maussade',
  'Journée ordinaire',
  'Belle journée',
  'Très belle journée',
];

const _moodColors = [
  [Color(0xFF8A5A6B), Color(0xFFD9A3B5)],
  [Color(0xFF8C6A4F), Color(0xFFD6B08F)],
  [Color(0xFF6E6A55), Color(0xFFBFB999)],
  [Color(0xFF4F7358), Color(0xFFA0CBA9)],
  [Color(0xFF2F5D62), Color(0xFF93C3C6)],
];

/// Visage de l'humeur [mood], de 1 à 5.
class MoodFace extends StatelessWidget {
  const MoodFace(this.mood, {super.key, this.size = 30});

  final int mood;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _FacePainter(
      mood,
      _moodColors[mood - 1][Theme.of(context).brightness == Brightness.light
          ? 0
          : 1],
    ),
  );
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.mood, this.color);

  final int mood;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(12, 12), 10, line);
    canvas.drawLine(const Offset(9, 9), const Offset(9, 9.5), line);
    canvas.drawLine(const Offset(15, 9), const Offset(15, 9.5), line);
    // Coins et creux de la bouche, de la moue au grand sourire.
    final (corner, control) = const [
      (17.0, 13.0),
      (16.0, 14.0),
      (15.5, 15.5),
      (14.5, 17.5),
      (14.0, 20.0),
    ][mood - 1];
    canvas.drawPath(
      Path()
        ..moveTo(8, corner)
        ..quadraticBezierTo(12, control, 16, corner),
      line,
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.mood != mood || old.color != color;
}

const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];
const _days = [
  'Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche', //
];

/// La date en grand. L'heure est celle écrite : le décalage est ignoré.
class DateHeader extends StatelessWidget {
  const DateHeader(this.iso, {super.key, this.fallback = '', this.onTap});

  final String iso;

  /// Affiché si [iso] n'est pas une date.
  final String fallback;

  /// Rend la date modifiable.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = RegExp(r'^(\d{4}-\d\d-\d\d)(?:[T ](\d\d):(\d\d))?')
        .firstMatch(iso);
    final d = m == null ? null : DateTime.tryParse(m[1]!);
    final year = d == null || d.year == DateTime.now().year ? '' : ' ${d.year}';
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (d != null)
          Text(
            m![2] == null
                ? _days[d.weekday - 1]
                : '${_days[d.weekday - 1]} · ${m[2]} h ${m[3]}',
            style: TextStyle(fontSize: 15, color: theme.colorScheme.primary),
          ),
        Semantics(
          header: true,
          child: Text(
            d == null ? fallback : '${d.day} ${_months[d.month - 1]}$year',
            style: const TextStyle(
              fontFamily: serif,
              fontSize: 36,
              fontVariations: [FontVariation.weight(600)],
              height: 1.2,
            ),
          ),
        ),
      ],
    );
    if (onTap == null) return header;
    return Tooltip(
      message: 'Modifier la date',
      child: InkWell(onTap: onTap, child: header),
    );
  }
}

/// Une personne : son icône et son prénom.
const personIcon = Icon(Icons.person_outline, size: 18);

/// Appelle [refresh] toutes les 10 s, sauf en arrière-plan. `inactive` compte
/// comme premier plan : sur PC, la fenêtre sans focus reste visible.
Timer refreshTimer(VoidCallback refresh) =>
    Timer.periodic(const Duration(seconds: 10), (_) {
      switch (WidgetsBinding.instance.lifecycleState) {
        case AppLifecycleState.hidden ||
            AppLifecycleState.paused ||
            AppLifecycleState.detached:
          return;
        case _:
          refresh();
      }
    });
