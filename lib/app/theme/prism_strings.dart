import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class PrismStrings extends prism.UiLocalizations {
  PrismStrings(this._strings);

  static const delegate = _PrismStringsDelegate();
  final AppLocalizations _strings;

  @override
  String get back => _strings.back;
  @override
  String get cancel => _strings.cancel;
  @override
  String get clearSearch => _strings.clearSearchText;
  @override
  String get close => _strings.close;
  @override
  String get copy => _strings.textCopy;
  @override
  String get cut => _strings.textCut;
  @override
  String get dialog => _strings.dialogLabel;
  @override
  String get hidePassword => _strings.hidePasswordLabel;
  @override
  String get more => _strings.moreLabel;
  @override
  String get noSearchResults => _strings.noResults;
  @override
  String get paste => _strings.textPaste;
  @override
  String get reset => _strings.resetFilters;
  @override
  String get select => _strings.textSelect;
  @override
  String get search => _strings.search;
  @override
  String get selectAll => _strings.textSelectAll;
  @override
  String get showLess => _strings.showLessLabel;
  @override
  String get showMore => _strings.showMoreLabel;
  @override
  String get showPassword => _strings.showPasswordLabel;
  @override
  String get sort => _strings.sortLabel;
  @override
  String get submit => _strings.apply;
}

class _PrismStringsDelegate
    extends LocalizationsDelegate<prism.UiLocalizations> {
  const _PrismStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.delegate.isSupported(locale);

  @override
  Future<prism.UiLocalizations> load(Locale locale) =>
      SynchronousFuture(PrismStrings(lookupAppLocalizations(locale)));

  @override
  bool shouldReload(_PrismStringsDelegate old) => false;
}
