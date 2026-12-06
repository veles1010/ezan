import 'package:flutter/material.dart';

import '../../../../data/turkey_cities_districts.dart';
import '../../../city_selection/presentation/city_selection_screen.dart';

enum _LocationAction { confirm, change }

Future<String?> confirmLocationSuggestion(
  BuildContext context, {
  required TurkeyLocationSelection? suggestion,
  required String? currentCity,
}) async {
  var selection = suggestion;
  while (true) {
    if (!context.mounted) {
      return null;
    }
    final proposedPlace = selection;
    final hasDistrict = proposedPlace?.district != null;
    final action = await showDialog<_LocationAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Konumu doğrula'),
        content: Text(
          proposedPlace == null
              ? 'Konumdan il veya ilçe bulunamadı. Konumunuzu elle seçebilirsiniz.'
              : hasDistrict
              ? 'Önerilen konum: ${proposedPlace.displayName}. '
                    'Namaz vakitleri için bu konumu kullanmak ister misiniz?'
              : '${proposedPlace.province} ili bulundu. Devam etmek için '
                    'ilçenizi seçin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('İptal'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_LocationAction.change),
            child: const Text('Değiştir'),
          ),
          FilledButton(
            onPressed: hasDistrict
                ? () => Navigator.of(dialogContext).pop(_LocationAction.confirm)
                : null,
            child: const Text('Onayla'),
          ),
        ],
      ),
    );

    if (action == _LocationAction.confirm) {
      return proposedPlace?.displayName;
    }
    if (action != _LocationAction.change || !context.mounted) {
      return null;
    }

    final selectedCity = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => CitySelectionScreen(
          currentCity: proposedPlace?.displayName ?? currentCity,
          initialProvince: proposedPlace == null
              ? null
              : findTurkeyProvince(proposedPlace.province),
          allowFavoriteEditing: false,
        ),
      ),
    );
    if (selectedCity == null) {
      return null;
    }
    selection = TurkeyLocationSelection.tryParse(selectedCity);
  }
}
