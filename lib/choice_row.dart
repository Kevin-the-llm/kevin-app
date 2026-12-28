// One of several things that fit, on a card. A tap picks it.
import 'package:material_ui/material_ui.dart';

import 'look.dart';

class ChoiceRow extends StatelessWidget {
  const ChoiceRow(
    this.title, {
    super.key,
    required this.details,
    required this.onTap,
  });
  final String title;
  final String details;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shape = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: KevinColors.of(context).chip,
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium),
                Text(details, style: text.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
