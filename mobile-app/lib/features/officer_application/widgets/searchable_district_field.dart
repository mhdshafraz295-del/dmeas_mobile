import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';

/// Searchable dropdown field for selecting one of the 25 official Sri Lankan
/// districts.
class SearchableDistrictField extends FormField<String> {
  SearchableDistrictField({
    super.key,
    super.initialValue,
    super.validator,
    required ValueChanged<String> onSelected,
    bool enabled = true,
  }) : super(
         builder: (FormFieldState<String> state) {
           final BuildContext context = state.context;
           final ColorScheme colorScheme = Theme.of(context).colorScheme;
           final String? selected = state.value;

           return InkWell(
             borderRadius: AppRadii.inputRadius,
             onTap: enabled
                 ? () async {
                     final String? picked = await _showDistrictSearchSheet(
                       context: context,
                       currentSelection: selected,
                     );
                     if (picked != null) {
                       state.didChange(picked);
                       onSelected(picked);
                     }
                   }
                 : null,
             child: InputDecorator(
               isEmpty: selected == null || selected.isEmpty,
               decoration: InputDecoration(
                 labelText: AppStrings.districtLabel,
                 hintText: AppStrings.districtHint,
                 prefixIcon: const Icon(Icons.location_city_outlined),
                 suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
                 errorText: state.errorText,
                 enabled: enabled,
               ),
               child: Text(
                 selected ?? '',
                 style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                   color: selected == null
                       ? colorScheme.onSurfaceVariant
                       : colorScheme.onSurface,
                 ),
               ),
             ),
           );
         },
       );

  static Future<String?> _showDistrictSearchSheet({
    required BuildContext context,
    String? currentSelection,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return _DistrictSearchSheet(currentSelection: currentSelection);
      },
    );
  }
}

class _DistrictSearchSheet extends StatefulWidget {
  const _DistrictSearchSheet({this.currentSelection});

  final String? currentSelection;

  @override
  State<_DistrictSearchSheet> createState() => _DistrictSearchSheetState();
}

class _DistrictSearchSheetState extends State<_DistrictSearchSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<String> filtered = AppConstants.sriLankaDistricts
        .where(
          (String district) =>
              district.toLowerCase().contains(_query.trim().toLowerCase()),
        )
        .toList();

    final double bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outline,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Select District',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _searchController,
                    autofocus: false,
                    onChanged: (String value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: 'Search 25 Sri Lankan districts...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              icon: const Icon(Icons.close_rounded),
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Text(
                        'No matching district found.',
                        style: Theme.of(context).textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext context, int index) {
                        final String district = filtered[index];
                        final bool isSelected =
                            district == widget.currentSelection;
                        return ListTile(
                          title: Text(district),
                          trailing: isSelected
                              ? Icon(
                                  Icons.check_rounded,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(district),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
