// The look of "Kevin's place": warm colours, round white cards with a soft
// edge under them, and a few small parts that every screen uses.
import 'package:material_ui/material_ui.dart';

@immutable
class KevinColors extends ThemeExtension<KevinColors> {
  const KevinColors({
    required this.bg,
    required this.peach,
    required this.card,
    required this.edge,
    required this.peachEdge,
    required this.ink,
    required this.soft,
    required this.coral,
    required this.coralDeep,
    required this.chip,
    required this.chipInk,
  });

  /// bg: the screen. peach: the hill and the lower part of the home screen.
  /// edge / peachEdge: the line under a card, on bg and on peach.
  final Color bg, peach, card, edge, peachEdge, ink, soft;
  final Color coral, coralDeep, chip, chipInk;

  static const light = KevinColors(
    bg: Color(0xFFFFF6EC),
    peach: Color(0xFFFFD9C4),
    card: Colors.white,
    edge: Color(0xFFEAD9C6),
    peachEdge: Color(0xFFEDBFA6),
    ink: Color(0xFF3B2219),
    soft: Color(0xFF7A5A4C),
    coral: Color(0xFFF0603F),
    coralDeep: Color(0xFFB5401F),
    chip: Color(0xFFFFF1E6),
    chipInk: Color(0xFF8A3B22),
  );
  static const dark = KevinColors(
    bg: Color(0xFF1F1512),
    peach: Color(0xFF3A2620),
    card: Color(0xFF2F211C),
    edge: Color(0xFF120B09),
    peachEdge: Color(0xFF22140F),
    ink: Color(0xFFF6E3D6),
    soft: Color(0xFFC9AC9E),
    coral: Color(0xFFF0603F),
    coralDeep: Color(0xFF9E3518),
    chip: Color(0xFF46322B),
    chipInk: Color(0xFFFFC9B3),
  );

  static KevinColors of(BuildContext context) =>
      Theme.of(context).extension<KevinColors>() ?? light;

  @override
  KevinColors copyWith() => this;
  @override
  KevinColors lerp(KevinColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

/// A white, round card with a soft edge under it.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.onPeach = false,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
    this.radius = const BorderRadius.all(Radius.circular(26)),
    this.margin = const EdgeInsets.only(bottom: 12),
  });
  final Widget child;
  final bool onPeach;
  final EdgeInsets padding, margin;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: k.card,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: onPeach ? k.peachEdge : k.edge,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

enum TagKind { yellow, blue, green, purple }

const _tagColors = {
  TagKind.yellow: (Color(0xFFFFE7A8), Color(0xFF6B4A00)),
  TagKind.blue: (Color(0xFFCFEBFF), Color(0xFF0B4A75)),
  TagKind.green: (Color(0xFFD7F3D0), Color(0xFF22591A)),
  TagKind.purple: (Color(0xFFEBDDFF), Color(0xFF4D2A8A)),
};

/// A small coloured label, like "Question".
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.icon, this.kind = TagKind.yellow});
  final String label;
  final IconData? icon;
  final TagKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _tagColors[kind]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A coloured square with an icon: the picture of one errand.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, this.kind, {super.key});
  final IconData icon;
  final TagKind kind;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _tagColors[kind]!;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Icon(icon, color: fg, size: 28),
    );
  }
}

/// A square white button with an icon, and maybe a small number on it.
class SquareButton extends StatelessWidget {
  const SquareButton(
    this.icon, {
    super.key,
    required this.tooltip,
    required this.onTap,
    this.count = 0,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    // One label for a screen reader: the name, then the number on the badge.
    // Without it, Android reads only the badge's "1".
    final label = count > 0 ? '$tooltip, $count waiting' : tooltip;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: _tip(k),
    );
  }

  Widget _tip(KevinColors k) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: k.card,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: k.edge, offset: const Offset(0, 2)),
                ],
              ),
              child: Icon(icon, color: k.ink),
            ),
            if (count > 0)
              Positioned(
                top: -5,
                right: -5,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 21,
                    minHeight: 21,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: k.coral,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The round coral button (send, add).
class RoundButton extends StatelessWidget {
  const RoundButton(
    this.icon, {
    super.key,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final on = onTap != null;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: on ? k.coral : k.coral.withValues(alpha: 0.45),
            shape: BoxShape.circle,
            boxShadow: on
                ? [BoxShadow(color: k.coralDeep, offset: const Offset(0, 3))]
                : null,
          ),
          child: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

/// A small soft button inside a card: "Save", "Undo".
class SoftChip extends StatelessWidget {
  const SoftChip(this.label, {super.key, this.icon, required this.onTap});
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Material(
      color: k.chip,
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: k.chipInk),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  color: k.chipInk,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A big button with a hard edge under it. [primary] is the coral one.
class PushButton extends StatelessWidget {
  const PushButton(
    this.label, {
    super.key,
    required this.onTap,
    this.primary = true,
  });
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? k.coral : k.chip,
          borderRadius: BorderRadius.circular(99),
          boxShadow: primary
              ? [BoxShadow(color: k.coralDeep, offset: const Offset(0, 3))]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: primary ? Colors.white : k.chipInk,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

/// The white pill at the bottom of a screen. A tap starts a chat.
class AskBar extends StatelessWidget {
  const AskBar(
    this.hint, {
    super.key,
    required this.onTap,
    this.icon = Icons.arrow_upward,
    this.onPeach = false,
    this.onMic,
  });
  final String hint;
  final VoidCallback onTap;
  final IconData icon;
  final bool onPeach;

  /// With this, the round button is a microphone that starts a spoken talk.
  /// A tap on the rest of the bar still opens the place to type.
  final VoidCallback? onMic;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
        decoration: BoxDecoration(
          color: k.card,
          borderRadius: BorderRadius.circular(99),
          boxShadow: [
            BoxShadow(
              color: onPeach ? k.peachEdge : k.edge,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: k.soft.withValues(alpha: 0.75),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            onMic != null
                ? RoundButton(
                    Icons.mic,
                    tooltip: 'Talk with Kevin',
                    onTap: onMic,
                  )
                : IgnorePointer(
                    child: RoundButton(icon, tooltip: hint, onTap: () {}),
                  ),
          ],
        ),
      ),
    );
  }
}

/// The top of a screen: a back button, the name of the screen, and one
/// more thing on the right.
class Header extends StatelessWidget {
  const Header(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Row(
        children: [
          if (Navigator.of(context).canPop()) ...[
            SquareButton(
              Icons.arrow_back,
              tooltip: 'Back',
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: k.ink,
                fontSize: 21,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// "Now | Diary": pick one of a few lists.
class Segments extends StatelessWidget {
  const Segments(
    this.labels, {
    super.key,
    required this.index,
    required this.onPick,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 12),
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onPick;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: k.peach,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onPick(i),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 9,
                    horizontal: 6,
                  ),
                  alignment: Alignment.center,
                  decoration: i == index
                      ? BoxDecoration(
                          color: k.card,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: [
                            BoxShadow(
                              color: k.peachEdge,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        )
                      : null,
                  // One line: a long word shrinks to fit, it never breaks.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: i == index ? k.ink : k.chipInk,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// On a tablet the screen is much wider than a hand. Words and buttons stay
/// in a column in the middle, as wide as on a big phone.
class Narrow extends StatelessWidget {
  const Narrow({super.key, required this.child, this.max = wide});
  final Widget child;
  final double max;

  /// The most that a column of words and cards is wide.
  static const wide = 720.0;

  /// The space at each side of a column that is at most [max] wide and has
  /// at least [least] of space.
  static double side(double width, {double max = wide, double least = 16}) =>
      width - 2 * least > max ? (width - max) / 2 : least;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: max),
      child: child,
    ),
  );
}

/// The body of a screen: away from the edges of the phone, and not too wide.
class NarrowSafeArea extends StatelessWidget {
  const NarrowSafeArea({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(child: Narrow(child: child));
}

/// A form that can scroll, in a narrow column.
class NarrowScroll extends StatelessWidget {
  const NarrowScroll({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: padding,
    child: Narrow(max: 480, child: child),
  );
}

/// [time] in words, 12-hour ("3:41 PM") or 24-hour ("15:41"), as the person
/// set it on the phone.
String phoneTime(BuildContext context, TimeOfDay time) {
  final use24Hours = MediaQuery.alwaysUse24HourFormatOf(context);
  return MaterialLocalizations.of(
    context,
  ).formatTimeOfDay(time, alwaysUse24HourFormat: use24Hours);
}
