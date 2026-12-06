import 'package:flutter/material.dart';

import '../../../data/services/favorite_cities_service.dart';
import '../../../data/turkey_cities_districts.dart';

class CitySelectionScreen extends StatefulWidget {
  const CitySelectionScreen({
    super.key,
    required this.currentCity,
    this.initialProvince,
    this.allowFavoriteEditing = true,
  });

  final String? currentCity;
  final TurkeyProvince? initialProvince;
  final bool allowFavoriteEditing;

  @override
  State<CitySelectionScreen> createState() => _CitySelectionScreenState();
}

class _CitySelectionScreenState extends State<CitySelectionScreen> {
  final FavoriteCitiesService _favoriteCitiesService = FavoriteCitiesService();
  final TextEditingController _searchController = TextEditingController();

  String _query = '';
  Set<String> _favoriteCities = <String>{};
  TurkeyProvince? _selectedProvince;

  @override
  void initState() {
    super.initState();
    _selectedProvince = widget.initialProvince;
    _loadFavoriteCities();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<TurkeyProvince> get _filteredProvinces {
    final query = normalizeTurkeyLocationText(_query);
    final sortedProvinces = List<TurkeyProvince>.from(turkeyProvinces)
      ..sort(
        (first, second) => compareTurkeyLocationText(first.name, second.name),
      );
    if (query.isEmpty) {
      return sortedProvinces;
    }

    return sortedProvinces
        .where(
          (province) =>
              normalizeTurkeyLocationText(province.name).contains(query),
        )
        .toList();
  }

  List<TurkeyLocationSelection> get _filteredFavoritePlaces {
    final query = normalizeTurkeyLocationText(_query);
    final favoritePlaces = <String, TurkeyLocationSelection>{};

    for (final favoriteCity in _favoriteCities) {
      final location = TurkeyLocationSelection.tryParse(favoriteCity);
      if (location == null) {
        continue;
      }

      if (query.isNotEmpty &&
          !normalizeTurkeyLocationText(location.displayName).contains(query)) {
        continue;
      }

      favoritePlaces[location.displayName] = location;
    }

    return favoritePlaces.values.toList()..sort(
      (first, second) =>
          compareTurkeyLocationText(first.displayName, second.displayName),
    );
  }

  List<String> get _filteredDistricts {
    final province = _selectedProvince;
    if (province == null) {
      return <String>[];
    }

    final query = normalizeTurkeyLocationText(_query);
    final sortedDistricts = List<String>.from(province.districts)
      ..sort(compareTurkeyLocationText);
    if (query.isEmpty) {
      return sortedDistricts;
    }

    return sortedDistricts
        .where(
          (district) => normalizeTurkeyLocationText(district).contains(query),
        )
        .toList();
  }

  TurkeyLocationSelection? get _currentLocation {
    final currentCity = widget.currentCity;
    if (currentCity == null) {
      return null;
    }

    return TurkeyLocationSelection.tryParse(currentCity);
  }

  Future<void> _loadFavoriteCities() async {
    final favoriteCities = await _favoriteCitiesService.readFavoriteCities();
    if (!mounted) {
      return;
    }

    setState(() {
      _favoriteCities = favoriteCities
          .map(TurkeyLocationSelection.tryParse)
          .whereType<TurkeyLocationSelection>()
          .map((location) => location.displayName)
          .toSet();
    });
  }

  Future<void> _toggleFavoriteCity(String displayName) async {
    final favoriteCities = Set<String>.from(_favoriteCities);
    if (favoriteCities.contains(displayName)) {
      favoriteCities.remove(displayName);
    } else {
      favoriteCities.add(displayName);
    }

    setState(() {
      _favoriteCities = favoriteCities;
    });
    await _favoriteCitiesService.saveFavoriteCities(favoriteCities.toList());
  }

  void _selectProvince(TurkeyProvince province) {
    _searchController.clear();
    setState(() {
      _selectedProvince = province;
      _query = '';
    });
  }

  void _clearSelectedProvince() {
    _searchController.clear();
    setState(() {
      _selectedProvince = null;
      _query = '';
    });
  }

  String _displayNameFor({required String province, required String district}) {
    return TurkeyLocationSelection(
      province: province,
      district: district,
    ).displayName;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selectedProvince = _selectedProvince;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          selectedProvince == null ? 'İl Seçimi' : selectedProvince.name,
        ),
        leading: selectedProvince == null
            ? null
            : IconButton(
                tooltip: 'İl listesine dön',
                icon: const Icon(Icons.arrow_back),
                onPressed: _clearSelectedProvince,
              ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: selectedProvince == null ? 'İl ara' : 'İlçe ara',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.search,
              onChanged: (value) {
                setState(() {
                  _query = value;
                });
              },
            ),
          ),
          Expanded(
            child: selectedProvince == null
                ? _ProvinceList(
                    favoritePlaces: _filteredFavoritePlaces,
                    provinces: _filteredProvinces,
                    currentLocation: _currentLocation,
                    colorScheme: colorScheme,
                    onFavoritePlaceSelected: (displayName) {
                      Navigator.of(context).pop(displayName);
                    },
                    onFavoritePressed: widget.allowFavoriteEditing
                        ? _toggleFavoriteCity
                        : null,
                    onProvinceSelected: _selectProvince,
                  )
                : _DistrictList(
                    province: selectedProvince,
                    districts: _filteredDistricts,
                    currentLocation: _currentLocation,
                    favoriteCities: _favoriteCities,
                    colorScheme: colorScheme,
                    displayNameFor: _displayNameFor,
                    onDistrictSelected: (displayName) {
                      Navigator.of(context).pop(displayName);
                    },
                    onFavoritePressed: widget.allowFavoriteEditing
                        ? _toggleFavoriteCity
                        : null,
                  ),
          ),
        ],
      ),
    );
  }
}

class _ProvinceList extends StatelessWidget {
  const _ProvinceList({
    required this.favoritePlaces,
    required this.provinces,
    required this.currentLocation,
    required this.colorScheme,
    required this.onFavoritePlaceSelected,
    required this.onFavoritePressed,
    required this.onProvinceSelected,
  });

  final List<TurkeyLocationSelection> favoritePlaces;
  final List<TurkeyProvince> provinces;
  final TurkeyLocationSelection? currentLocation;
  final ColorScheme colorScheme;
  final ValueChanged<String> onFavoritePlaceSelected;
  final ValueChanged<String>? onFavoritePressed;
  final ValueChanged<TurkeyProvince> onProvinceSelected;

  @override
  Widget build(BuildContext context) {
    final hasFavoritePlaces = favoritePlaces.isNotEmpty;
    final hasProvinces = provinces.isNotEmpty;

    if (!hasFavoritePlaces && !hasProvinces) {
      return const Center(child: Text('İl bulunamadı.'));
    }

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        if (hasFavoritePlaces) ...[
          const _SectionTitle(title: 'Favori Yerler'),
          for (final favoritePlace in favoritePlaces)
            _FavoritePlaceTile(
              location: favoritePlace,
              selected:
                  favoritePlace.displayName == currentLocation?.displayName,
              colorScheme: colorScheme,
              onTap: onFavoritePlaceSelected,
              onFavoritePressed: onFavoritePressed,
            ),
          if (hasProvinces) const Divider(height: 16),
        ],
        if (hasProvinces) ...[
          if (hasFavoritePlaces) const _SectionTitle(title: 'İller'),
          for (final province in provinces)
            ListTile(
              selected: province.name == currentLocation?.province,
              selectedColor: colorScheme.primary,
              selectedTileColor: colorScheme.primaryContainer,
              title: Text(province.name),
              subtitle: Text('${province.districts.length} ilçe'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onProvinceSelected(province),
            ),
        ],
      ],
    );
  }
}

class _DistrictList extends StatelessWidget {
  const _DistrictList({
    required this.province,
    required this.districts,
    required this.currentLocation,
    required this.favoriteCities,
    required this.colorScheme,
    required this.displayNameFor,
    required this.onDistrictSelected,
    required this.onFavoritePressed,
  });

  final TurkeyProvince province;
  final List<String> districts;
  final TurkeyLocationSelection? currentLocation;
  final Set<String> favoriteCities;
  final ColorScheme colorScheme;
  final String Function({required String province, required String district})
  displayNameFor;
  final ValueChanged<String> onDistrictSelected;
  final ValueChanged<String>? onFavoritePressed;

  @override
  Widget build(BuildContext context) {
    if (districts.isEmpty) {
      return const Center(child: Text('İlçe bulunamadı.'));
    }

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        for (final district in districts)
          _DistrictTile(
            province: province.name,
            district: district,
            currentLocation: currentLocation,
            favorite: favoriteCities.contains(
              displayNameFor(province: province.name, district: district),
            ),
            colorScheme: colorScheme,
            displayNameFor: displayNameFor,
            onTap: onDistrictSelected,
            onFavoritePressed: onFavoritePressed,
          ),
      ],
    );
  }
}

class _FavoritePlaceTile extends StatelessWidget {
  const _FavoritePlaceTile({
    required this.location,
    required this.selected,
    required this.colorScheme,
    required this.onTap,
    required this.onFavoritePressed,
  });

  final TurkeyLocationSelection location;
  final bool selected;
  final ColorScheme colorScheme;
  final ValueChanged<String> onTap;
  final ValueChanged<String>? onFavoritePressed;

  @override
  Widget build(BuildContext context) {
    final displayName = location.displayName;

    return ListTile(
      selected: selected,
      selectedColor: colorScheme.primary,
      selectedTileColor: colorScheme.primaryContainer,
      leading: IconButton(
        tooltip: 'Favorilerden çıkar',
        onPressed: onFavoritePressed == null
            ? null
            : () => onFavoritePressed!(displayName),
        icon: Icon(Icons.star, color: colorScheme.primary),
      ),
      title: Text(displayName),
      trailing: selected
          ? Icon(Icons.check_circle, color: colorScheme.primary)
          : Icon(Icons.radio_button_unchecked, color: colorScheme.outline),
      onTap: () => onTap(displayName),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
  }
}

class _DistrictTile extends StatelessWidget {
  const _DistrictTile({
    required this.province,
    required this.district,
    required this.currentLocation,
    required this.favorite,
    required this.colorScheme,
    required this.displayNameFor,
    required this.onTap,
    required this.onFavoritePressed,
  });

  final String province;
  final String district;
  final TurkeyLocationSelection? currentLocation;
  final bool favorite;
  final ColorScheme colorScheme;
  final String Function({required String province, required String district})
  displayNameFor;
  final ValueChanged<String> onTap;
  final ValueChanged<String>? onFavoritePressed;

  @override
  Widget build(BuildContext context) {
    final displayName = displayNameFor(province: province, district: district);
    final selected = currentLocation?.displayName == displayName;

    return ListTile(
      selected: selected,
      selectedColor: colorScheme.primary,
      selectedTileColor: colorScheme.primaryContainer,
      leading: IconButton(
        tooltip: favorite ? 'Favorilerden çıkar' : 'Favorilere ekle',
        onPressed: onFavoritePressed == null
            ? null
            : () => onFavoritePressed!(displayName),
        icon: Icon(
          favorite ? Icons.star : Icons.star_border,
          color: favorite ? colorScheme.primary : colorScheme.outline,
        ),
      ),
      title: Text(district),
      trailing: selected
          ? Icon(Icons.check_circle, color: colorScheme.primary)
          : Icon(Icons.radio_button_unchecked, color: colorScheme.outline),
      onTap: () => onTap(displayName),
    );
  }
}
