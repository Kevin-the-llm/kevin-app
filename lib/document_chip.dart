// A file in the chat: its name next to a small paper, with an x when it can
// still be taken off the message.
import 'package:material_ui/material_ui.dart';

class DocumentChip extends StatelessWidget {
  const DocumentChip(
    this.name, {
    super.key,
    required this.color,
    required this.background,
    this.onRemove,
  });
  final String name;
  final Color color;
  final Color background;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final onRemove = this.onRemove;
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.description_outlined, size: 20, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
          if (onRemove != null)
            InkWell(
              customBorder: const CircleBorder(),
              onTap: onRemove,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.close,
                  size: 18,
                  color: color,
                  semanticLabel: 'Remove $name',
                ),
              ),
            ),
        ],
      ),
    );
  }
}
