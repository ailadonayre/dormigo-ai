import 'package:material_ui/material_ui.dart';

import '../models/pantry_item.dart';
import '../providers/pantry_provider.dart';
import '../utils/theme.dart';

/// What the user chose when removing an item.
/// [mistake] removes it without logging, so wrong entries don't skew waste stats.
enum RemovalChoice { used, discarded, mistake }

/// Asks "Used it or threw it away?". Returns null if the user cancels.
Future<RemovalChoice?> askRemovalOutcome(
  BuildContext context,
  String itemName,
) {
  return showDialog<RemovalChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Remove $itemName'),
      content: const Text('Used it or threw it away?'),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, RemovalChoice.mistake),
          style: TextButton.styleFrom(foregroundColor: AppColors.textMuted),
          child: const Text('Added by mistake'),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, RemovalChoice.discarded),
              style: TextButton.styleFrom(foregroundColor: AppColors.alertText),
              child: const Text('Threw it away'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, RemovalChoice.used),
              child: const Text('Used it'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Applies [choice]: used/discarded mark the item and log a pantry_events row;
/// mistake deletes it without logging.
Future<void> removeWithOutcome(
  PantryProvider provider,
  PantryItem item,
  RemovalChoice choice,
) {
  return switch (choice) {
    RemovalChoice.used => provider.resolveItem(item.id, RemovalOutcome.used),
    RemovalChoice.discarded => provider.resolveItem(
      item.id,
      RemovalOutcome.discarded,
    ),
    RemovalChoice.mistake => provider.deleteItem(item.id),
  };
}

String removalMessage(PantryItem item, RemovalChoice choice) {
  return switch (choice) {
    RemovalChoice.used => 'Marked ${item.name} as used!',
    RemovalChoice.discarded => 'Logged ${item.name} as thrown away',
    RemovalChoice.mistake => 'Removed ${item.name} from pantry',
  };
}
